# Architecture Deep Dive

This document explains the core concepts and design decisions behind the Jetton with Middleware implementation.

## Table of Contents
1. [The Core Problem](#the-core-problem)
2. [The Middleware Pattern](#the-middleware-pattern)
3. [How Address Computation Works](#how-address-computation-works)
4. [Message Flow Explained](#message-flow-explained)
5. [The Freeze Mechanism](#the-freeze-mechanism)
6. [Security Model](#security-model)
7. [TON-Specific Considerations](#ton-specific-considerations)

---

## The Core Problem

### Standard Jetton Flow

In the standard TEP-74 Jetton implementation, tokens move directly between wallets:

```
┌─────────────────────────────────────────────────────────────────┐
│                     STANDARD JETTON FLOW                        │
└─────────────────────────────────────────────────────────────────┘

    Alice's Wallet ─────────────────────────► Bob's Wallet
                    TokenTransferInternal
                    
    Problem: No way to intervene or validate this transfer!
```

### Why This Is Limited

1. **No Global Control**: Once deployed, transfers cannot be paused
2. **No Validation Point**: Cannot add compliance checks
3. **No Emergency Stop**: Security incidents require wallet-by-wallet response
4. **Regulatory Issues**: Cannot freeze tokens for legal compliance

---

## The Middleware Pattern

### The Solution

Insert a **middleware contract** between all transfers:

```
┌─────────────────────────────────────────────────────────────────┐
│                    MIDDLEWARE JETTON FLOW                        │
└─────────────────────────────────────────────────────────────────┘

    Alice's Wallet ────► Middleware ────► Bob's Wallet
                           │
                           ▼
                    ┌─────────────┐
                    │ Check:      │
                    │ - Frozen?   │
                    │ - Valid?    │
                    │ - Allowed?  │
                    └─────────────┘
```

### Key Benefits

| Benefit | Description |
|---------|-------------|
| **Single Control Point** | One contract controls all transfers |
| **Instant Freeze** | One transaction freezes everything |
| **Extensible** | Add validation logic without changing wallets |
| **Auditable** | All transfers pass through one point |

### The Middleware Contract

```tact
contract JettonMiddleware {
    frozen: Bool;      // Global freeze switch
    owner: Address;    // For computing master address
    content: Cell;     // For computing master address
    
    receive(msg: MiddlewareTransfer) {
        if (self.frozen) {
            // Reject: Send tokens back to sender
        } else {
            // Forward: Send tokens to destination
        }
    }
}
```

---

## How Address Computation Works

### The Solution: Master Deploys Middleware

The cleanest way to solve the address dependency is to have **Master deploy Middleware**:

```
┌─────────────────────────────────────────────────────────────────┐
│                   DEPLOYMENT FLOW                                │
└─────────────────────────────────────────────────────────────────┘

Step 1: Deploy Master
        Master.init(owner, content)
        master_address = hash(master_code, owner, content)

Step 2: Master deploys Middleware
        Middleware.init(master_address)  ← Master passes its own address!
        middleware_address = hash(middleware_code, master_address)

Step 3: Wallet computes Middleware address
        middleware = hash(middleware_code, master_address)
        └── Wallet knows master, can compute middleware!
```

### Why This Works

```tact
// Master knows its own address
contract JettonMaster {
    fun middlewareAddress(): Address {
        return contractAddress(initOf JettonMiddleware(myAddress()));
    }
    
    // Master deploys Middleware
    receive(msg: DeployMiddleware) {
        send(SendParameters{
            to: self.middlewareAddress(),
            code: middlewareInit.code,
            data: middlewareInit.data
        });
    }
}

// Middleware knows Master (deployer)
contract JettonMiddleware {
    master: Address;  // Set during init by Master
    
    init(master: Address) {
        self.master = master;  // Master's address passed directly!
    }
}

// Wallet computes Middleware from Master
contract JettonWallet {
    master: Address;
    
    fun expectedMiddleware(): Address {
        return contractAddress(initOf JettonMiddleware(self.master));
    }
}
```

### No Circular Dependency!

```
Master ──deploys──► Middleware
   │                    │
   │                    └── knows Master (deployer)
   │
   └── knows Middleware (computes from self)

Wallet
   │
   └── knows Master ──computes──► Middleware address
```

---

## Message Flow Explained

### Transfer Flow (Detailed)

```
┌─────────────────────────────────────────────────────────────────┐
│                    COMPLETE TRANSFER FLOW                        │
└─────────────────────────────────────────────────────────────────┘

User A (EOA)
    │
    │ 1. Send TokenTransfer message
    │    "Transfer 100 tokens to User B"
    ▼
┌─────────────────┐
│  Wallet A       │
│                 │
│  balance: 1000  │──┐
│  ↓              │  │
│  balance: 900   │  │  2. Deduct 100 tokens immediately
└─────────────────┘  │
                     │
                     │  3. Send MiddlewareTransfer
                     │     - amount: 100
                     │     - from: Wallet A address
                     │     - fromOwner: User A address
                     │     - destinationOwner: User B address
                     ▼
              ┌─────────────────┐
              │   Middleware    │
              │                 │
              │  4. Verify:     │
              │     - Is sender │
              │       a valid   │
              │       wallet?   │
              │                 │
              │  5. Compute:    │
              │     - Wallet B  │
              │       address   │
              │                 │
              │  6. Check:      │
              │     - frozen?   │
              └────────┬────────┘
                       │
          ┌────────────┴────────────┐
          │                         │
          ▼ (not frozen)            ▼ (frozen)
   ┌─────────────┐           ┌─────────────┐
   │ Send        │           │ Send        │
   │ Middleware  │           │ Transfer    │
   │ Forward     │           │ Rejected    │
   │ to Wallet B │           │ to Wallet A │
   └──────┬──────┘           └──────┬──────┘
          │                         │
          ▼                         ▼
   ┌─────────────┐           ┌─────────────┐
   │  Wallet B   │           │  Wallet A   │
   │             │           │             │
   │  +100       │           │  +100       │
   │  tokens     │           │  (restored) │
   └─────────────┘           └─────────────┘
```

### Why Deduct First?

```tact
// In Wallet:
receive(msg: TokenTransfer) {
    self.balance = self.balance - msg.amount;  // Deduct FIRST
    send(MiddlewareTransfer);                  // Then send
}
```

**Reason:** TON's asynchronous message model means we can't wait for confirmation. By deducting first:
- If transfer succeeds → balance is correct
- If transfer fails → bounced handler restores balance

---

## The Freeze Mechanism

### How Freeze Works

```
┌─────────────────────────────────────────────────────────────────┐
│                      FREEZE MECHANISM                            │
└─────────────────────────────────────────────────────────────────┘

Owner (EOA)
    │
    │ 1. Send "Freeze" message
    ▼
┌─────────────────┐
│    Master       │
│                 │
│ 2. Check:       │
│    sender ==    │
│    owner?       │
│                 │
│ 3. Send         │
│    UpdateFrozen │
│    State        │
└────────┬────────┘
         │
         │ UpdateFrozenState { frozen: true }
         ▼
┌─────────────────┐
│   Middleware    │
│                 │
│ 4. Verify:      │
│    sender ==    │
│    expected     │
│    master?      │
│                 │
│ 5. Set:         │
│    frozen=true  │
└─────────────────┘

Now ALL transfers are rejected until Unfreeze is called!
```

### Why Route Through Master?

**Question:** Why not let Owner call Middleware directly?

**Answer:** Separation of concerns and single source of truth:

```
┌─────────────────────────────────────────────────────────────────┐
│                   AUTHORITY FLOW                                 │
└─────────────────────────────────────────────────────────────────┘

Owner ──► Master ──► Middleware ──► Wallets
          │
          └── Master is the single authority
              for all token operations
```

---

## Security Model

### Trust Boundaries

```
┌─────────────────────────────────────────────────────────────────┐
│                    TRUST BOUNDARIES                              │
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│  TRUSTED (Owner controlled)                                      │
│  ┌─────────┐    ┌────────────┐    ┌─────────────┐              │
│  │ Master  │◄──►│ Middleware │◄──►│   Wallets   │              │
│  └─────────┘    └────────────┘    └─────────────┘              │
└─────────────────────────────────────────────────────────────────┘
                          │
                          │ Messages can come from anywhere
                          ▼
┌─────────────────────────────────────────────────────────────────┐
│  UNTRUSTED (External)                                            │
│  ┌─────────────────────────────────────────────────────────────┐│
│  │  - Any EOA can send messages                                ││
│  │  - Malicious contracts can spoof messages                   ││
│  │  - Message data can be manipulated                          ││
│  └─────────────────────────────────────────────────────────────┘│
└─────────────────────────────────────────────────────────────────┘
```

### Verification Chain

Every contract verifies its sender:

```tact
// Master verifies Owner
receive(msg: Freeze) {
    require(sender() == self.owner);  // ✓
}

// Middleware verifies Master
receive(msg: UpdateFrozenState) {
    require(sender() == self.expectedMaster());  // ✓
}

// Middleware verifies Wallet
receive(msg: MiddlewareTransfer) {
    let expected = contractAddress(initOf JettonWallet(...));
    require(sender() == expected);  // ✓
}

// Wallet verifies Middleware
receive(msg: MiddlewareForward) {
    require(sender() == self.middleware);  // ✓
}
```

---

## TON-Specific Considerations

### Asynchronous Messages

TON uses asynchronous message passing. This means:

```
┌─────────────────────────────────────────────────────────────────┐
│              SYNCHRONOUS (Ethereum-style)                        │
└─────────────────────────────────────────────────────────────────┘

    A.transfer() ──► B.receive() ──► return success ──► A continues
    
    Everything happens in ONE transaction

┌─────────────────────────────────────────────────────────────────┐
│              ASYNCHRONOUS (TON-style)                            │
└─────────────────────────────────────────────────────────────────┘

    A.transfer() ──► [Message Queue] ──► B.receive() (separate tx)
                                              │
                                              ▼
                      [Message Queue] ◄── B.response()
                           │
                           ▼
                      A.callback() (another separate tx)
    
    Each arrow is a SEPARATE transaction!
```

### Implications for Our Design

1. **Balance Deduction**: Must deduct before sending (can't wait for confirmation)
2. **Bounced Messages**: Must handle failed message delivery
3. **Gas Management**: Each hop costs gas; optimize message path
4. **State Consistency**: Design for eventual consistency

### Bounced Message Limitation

TON limits bounced message data to 224 bits:

```
┌─────────────────────────────────────────────────────────────────┐
│              BOUNCED MESSAGE STRUCTURE                           │
└─────────────────────────────────────────────────────────────────┘

Original message:
┌──────────────────────────────────────────────────────────────┐
│ opcode │ queryId │ amount │ from │ to │ ... more data ...   │
│ 32 bits│ 64 bits │~124 bit│267 b │267b│                      │
└──────────────────────────────────────────────────────────────┘

Bounced message (only first 224 bits):
┌────────────────────────────────────────┐
│ 0xFFFFFFFF │ opcode │ queryId │ amount │  ← Only this is kept
│   32 bits  │ 32 bits│ 64 bits │~96 bits│
└────────────────────────────────────────┘
                                    │
                                    └── "from" address is LOST!
```

**Our Mitigation:**
- Wallet's `bounced<MiddlewareTransfer>` can restore balance (amount is within 224 bits)
- Middleware's `bounced<MiddlewareForward>` cannot be handled (from address exceeds limit)
- Ensure sufficient gas to prevent bounces

---

## Summary

### Key Design Decisions

| Decision | Rationale |
|----------|-----------|
| Middleware pattern | Single point of control for all transfers |
| Runtime master computation | Avoids circular dependency |
| Deduct-then-send | Works with async messages |
| Sender verification at every hop | Prevents spoofing attacks |
| Destination computed by middleware | Prevents malicious wallet deployment |

### Trade-offs

| Trade-off | Benefit | Cost |
|-----------|---------|------|
| Extra message hop | Central control | +1 message per transfer |
| Balance deducted early | Async compatibility | Risk if bounce not handled |
| Middleware computation | No circular dependency | Gas cost for computation |

---

## Further Reading

- [TEP-74: Jetton Standard](https://github.com/ton-blockchain/TEPs/blob/master/text/0074-jettons-standard.md)
- [TEP-64: Token Data Standard](https://github.com/ton-blockchain/TEPs/blob/master/text/0064-token-data-standard.md)
- [Tact Language Documentation](https://docs.tact-lang.org/)
- [TON Blockchain Documentation](https://docs.ton.org/)
