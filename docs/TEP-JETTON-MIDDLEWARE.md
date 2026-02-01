# TEP-XXX: Jetton with Middleware Freeze Functionality

| TEP | XXX |
|-----|-----|
| Title | Jetton with Middleware Freeze Functionality |
| Type | Contract Standard |
| Status | Draft |
| Created | 2025-01-31 |
| Requires | TEP-74 (Jetton Standard) |

## Abstract

This proposal extends the standard Jetton (TEP-74) implementation with a **middleware-based freeze mechanism**. By routing all token transfers through an intermediary contract, token issuers gain the ability to freeze and unfreeze all transfers globally without modifying individual wallet contracts.

## Motivation

### Problem Statement

The standard TEP-74 Jetton implementation allows direct wallet-to-wallet transfers:

```
Wallet A ──────────────────────► Wallet B
         (TokenTransferInternal)
```

This design has limitations for regulated tokens or tokens requiring administrative controls:

1. **No Global Freeze**: Cannot pause all transfers simultaneously
2. **No Transfer Validation**: Cannot validate transfers against external rules
3. **No Compliance Hooks**: Cannot integrate AML/KYC checks
4. **Emergency Response**: Cannot quickly halt transfers during security incidents

### Solution

Introduce a **Middleware Contract** that sits between all wallet transfers:

```
Wallet A ────► Middleware ────► Wallet B
         (if not frozen)
         
Wallet A ◄──── Middleware
         (if frozen - rejected)
```

This architecture enables:
- ✅ Global freeze/unfreeze with a single transaction
- ✅ Centralized transfer validation
- ✅ Extensible compliance hooks
- ✅ Emergency response capability
- ✅ Backward compatibility with TEP-74 interfaces

## Specification

### Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                         OWNER (EOA)                              │
└─────────────────────────────────────────────────────────────────┘
                    │                           
                    │ Freeze/Unfreeze/Mint/DeployMiddleware
                    ▼                           
┌─────────────────────────────────────────────────────────────────┐
│                       JettonMaster                               │
│                                                                  │
│  - totalSupply: Int                                              │
│  - owner: Address                                                │
│  - content: Cell                                                 │
│                                                                  │
│  Manages supply, minting, and DEPLOYS Middleware                 │
└──────────────────────────────┬──────────────────────────────────┘
                               │
            ┌──────────────────┼──────────────────┐
            │ DeployMiddleware │                  │ TokenTransferInternal
            │ UpdateFrozenState│                  │ (minting)
            ▼                  │                  ▼
┌─────────────────────────┐    │      ┌─────────────────────────────┐
│    JettonMiddleware     │    │      │      JettonWallet           │
│                         │    │      │                             │
│  - frozen: Bool         │    │      │  - balance: Int             │
│  - master: Address ─────┼────┘      │  - owner: Address           │
│    (set by deployer)    │           │  - master: Address          │
│                         │           │    (computes middleware)    │
│  Validates transfers    │           │                             │
│  Routes or rejects      │           │  Holds user's tokens        │
└─────────────────────────┘           └─────────────────────────────┘
            │       ▲                       │           ▲
            │       │     MiddlewareTransfer│           │MiddlewareForward
            │       │                       ▼           │ (or TransferRejected)
            │       └───────────────────────────────────┘
            │
            │ MiddlewareForward (with wallet init)
            ▼
┌─────────────────────────────────────────────────────────────────┐
│                    Destination JettonWallet                      │
│                    (deployed if not exists)                      │
└─────────────────────────────────────────────────────────────────┘
```

**Key Relationships:**
- **Master deploys Middleware** → Middleware knows Master address
- **Wallet knows Master** → Wallet computes Middleware address
- **No circular dependency!**

### Contract Specifications

#### 1. JettonMaster

The master contract manages token supply and deploys/controls the middleware.

**Storage:**
| Field | Type | Description |
|-------|------|-------------|
| `totalSupply` | `coins` | Total tokens in circulation |
| `mintable` | `Bool` | Whether minting is enabled |
| `owner` | `Address` | Contract owner (admin) |
| `content` | `Cell` | Token metadata (TEP-64) |

**Messages Received:**
| Message | Sender | Description |
|---------|--------|-------------|
| `DeployMiddleware` | Owner | Deploy the middleware contract |
| `Mint` | Owner | Mint new tokens to an address |
| `Freeze` | Owner | Freeze all transfers |
| `Unfreeze` | Owner | Unfreeze transfers |
| `TokenBurnNotification` | Wallet | Process burn notification |
| `TokenUpdateContent` | Owner | Update metadata |

**Key Feature:** Master computes Middleware address and deploys it:
```tact
fun middlewareAddress(): Address {
    return contractAddress(initOf JettonMiddleware(myAddress()));
}
```

#### 2. JettonWallet

Individual wallet contracts hold tokens for users. Computes middleware address from master.

**Storage:**
| Field | Type | Description |
|-------|------|-------------|
| `balance` | `coins` | Token balance |
| `owner` | `Address` | Wallet owner (EOA) |
| `master` | `Address` | Master contract address |

**Messages Received:**
| Message | Sender | Description |
|---------|--------|-------------|
| `TokenTransfer` | Owner | Initiate transfer (routes to middleware) |
| `TokenTransferInternal` | Master | Receive minted tokens |
| `MiddlewareForward` | Middleware | Receive transferred tokens |
| `TransferRejected` | Middleware | Restore balance (transfer was frozen) |
| `TokenBurn` | Owner | Burn tokens |

**Key Security Feature:** Wallet computes expected middleware address:
```tact
fun expectedMiddleware(): Address {
    return contractAddress(initOf JettonMiddleware(self.master));
}
```

#### 3. JettonMiddleware

The middleware is DEPLOYED BY Master and validates all transfers.

**Storage:**
| Field | Type | Description |
|-------|------|-------------|
| `frozen` | `Bool` | Global freeze state |
| `master` | `Address` | Master contract address (the deployer) |

**Messages Received:**
| Message | Sender | Description |
|---------|--------|-------------|
| `UpdateFrozenState` | Master | Update freeze state |
| `MiddlewareTransfer` | Wallet | Process transfer request |

**Key Design:** Middleware knows Master because Master deploys it:
```tact
init(master: Address) {
    self.master = master;  // Set by deployer (Master)
}
```

**No circular dependency** - Master deploys Middleware, passing its own address.

### Message Flows

#### Flow 1: Token Transfer (Not Frozen)

```
┌──────────┐    TokenTransfer     ┌──────────┐
│  User A  │─────────────────────►│ Wallet A │
│  (EOA)   │                      │          │
└──────────┘                      └────┬─────┘
                                       │
                                       │ 1. Deduct balance
                                       │ 2. Send MiddlewareTransfer
                                       ▼
                               ┌──────────────┐
                               │  Middleware  │
                               │              │
                               │ frozen=false │
                               └──────┬───────┘
                                      │
                                      │ 3. Verify sender wallet
                                      │ 4. Compute destination
                                      │ 5. Send MiddlewareForward
                                      ▼
                               ┌──────────────┐
                               │  Wallet B    │
                               │              │
                               │ +balance     │
                               └──────┬───────┘
                                      │
                                      │ 6. Send TokenNotification
                                      │    (if forwardTonAmount > 0)
                                      ▼
                               ┌──────────────┐
                               │   User B     │
                               │   (EOA)      │
                               └──────────────┘
```

#### Flow 2: Token Transfer (Frozen - Rejected)

```
┌──────────┐    TokenTransfer     ┌──────────┐
│  User A  │─────────────────────►│ Wallet A │
│  (EOA)   │                      │          │
└──────────┘                      └────┬─────┘
     ▲                                 │
     │                                 │ 1. Deduct balance
     │                                 │ 2. Send MiddlewareTransfer
     │                                 ▼
     │                          ┌──────────────┐
     │   5. TokenExcesses       │  Middleware  │
     │      (cashback)          │              │
     │                          │ frozen=true  │
     │                          └──────┬───────┘
     │                                 │
     └─────────────────────────────────┤ 3. Reject: Send TransferRejected
                                       │    to Wallet A
                                       │ 4. Send cashback to User A
                                       ▼
                               ┌──────────────┐
                               │  Wallet A    │
                               │              │
                               │ +balance     │ (restored)
                               └──────────────┘
```

#### Flow 3: Freeze Operation

```
┌──────────┐      Freeze          ┌──────────┐
│  Owner   │─────────────────────►│  Master  │
│  (EOA)   │                      │          │
└──────────┘                      └────┬─────┘
                                       │
                                       │ 1. Verify sender == owner
                                       │ 2. Send UpdateFrozenState
                                       ▼
                               ┌──────────────┐
                               │  Middleware  │
                               │              │
                               │ 3. Verify    │
                               │    sender    │
                               │ 4. frozen=   │
                               │    true      │
                               └──────────────┘
```

### Operation Codes

| Operation | Code | Description |
|-----------|------|-------------|
| `TokenTransfer` | `0xf8a7ea5` | TEP-74: Initiate transfer |
| `TokenTransferInternal` | `0x178d4519` | TEP-74: Internal transfer |
| `TokenNotification` | `0x7362d09c` | TEP-74: Transfer notification |
| `TokenBurn` | `0x595f07bc` | TEP-74: Burn tokens |
| `TokenBurnNotification` | `0x7bdd97de` | TEP-74: Burn notification |
| `TokenExcesses` | `0xd53276db` | TEP-74: Excess refund |
| `TokenUpdateContent` | `0x4` | TEP-74: Update metadata |
| `DeployMiddleware` | `0x16` | Deploy middleware contract |
| `Freeze` | `0x1` | Freeze all transfers |
| `Unfreeze` | `0x2` | Unfreeze transfers |
| `UpdateFrozenState` | `0x3` | Internal freeze state update |
| `MiddlewareTransfer` | `0x4a5c7fde` | Transfer via middleware |
| `TransferRejected` | `0x5a5c8fde` | Transfer rejection |
| `MiddlewareForward` | `0x6a5c9fde` | Forward to destination |
| `Mint` | `0x15` | Mint new tokens |

### Security Considerations

#### 1. Sender Verification

The middleware MUST verify that `MiddlewareTransfer` messages come from legitimate wallets:

```tact
receive(msg: MiddlewareTransfer) {
    let expectedWallet = initOf JettonWallet(msg.fromOwner, self.expectedMaster(), myAddress());
    require(sender() == contractAddress(expectedWallet), "Invalid sender");
    require(sender() == msg.from, "Address mismatch");
    // ...
}
```

**Rationale:** Without this check, an attacker could send fake `MiddlewareTransfer` messages to steal tokens.

#### 2. Destination Computation

The middleware MUST compute the destination wallet address itself:

```tact
let destinationInit = initOf JettonWallet(msg.destinationOwner, self.expectedMaster(), myAddress());
let destinationAddress = contractAddress(destinationInit);
```

**Rationale:** If the middleware trusted destination init code from the message, an attacker could deploy malicious wallet contracts.

#### 3. Bounced Message Handling

Wallets MUST handle bounced `MiddlewareTransfer` messages to restore balance:

```tact
bounced(msg: bounced<MiddlewareTransfer>) {
    self.balance = self.balance + msg.amount;
}
```

**Limitation:** TON's 224-bit bounced message limit prevents handling `MiddlewareForward` bounces. Mitigation: Ensure sufficient gas for all transfers.

#### 4. Gas Calculation

When rejecting transfers, calculate gas dynamically:

```tact
let fwdFee = context().readForwardFee();
let gasForWallet = fwdFee * 3 + ton("0.005");
```

### Deployment

#### Step 1: Deploy Master

```typescript
const master = await JettonMaster.fromInit(ownerAddress, content);
await master.send(deployer, { value: toNano('0.1') }, { $$type: 'Deploy', queryId: 0n });
```

#### Step 2: Deploy Middleware (via Master)

```typescript
// Master deploys Middleware - no circular dependency!
await master.send(deployer, { value: toNano('0.2') }, { $$type: 'DeployMiddleware', queryId: 1n });

// Middleware address can be computed
const middleware = await JettonMiddleware.fromInit(master.address);
```

**Key Design:**
- Master deploys Middleware, passing its own address
- Middleware stores Master address directly (the deployer)
- Wallets compute Middleware address from Master address
- **No circular dependency!**

### Backward Compatibility

This standard is **partially compatible** with TEP-74:

| Feature | Compatible | Notes |
|---------|------------|-------|
| `get_jetton_data()` | ✅ Yes | Standard getter |
| `get_wallet_address()` | ✅ Yes | Standard getter |
| `get_wallet_data()` | ✅ Yes | Standard getter |
| Direct wallet transfer | ❌ No | Must go through middleware |
| Standard opcodes | ✅ Yes | Same opcodes used |

**Migration:** Existing TEP-74 wallets cannot be upgraded. A new deployment is required.

### Extensions

This architecture enables future extensions:

1. **Whitelist/Blacklist**: Middleware can check against address lists
2. **Transfer Limits**: Implement daily/transaction limits
3. **Multi-sig Freeze**: Require multiple signatures to freeze
4. **Compliance Hooks**: Integrate external validation services
5. **Fee Collection**: Deduct fees during transfer

### Reference Implementation

See the accompanying Tact implementation:
- `contracts/jetton_master.tact` - Master, Wallet, and Middleware contracts
- `contracts/interfaces/` - Message definitions and opcodes
- `tests/jetton.spec.ts` - Comprehensive test suite


