# Security Analysis - Jetton with Middleware

This document outlines potential attack vectors and security considerations for the Jetton implementation with middleware freeze functionality.

## Table of Contents
1. [Critical Vulnerabilities Found](#critical-vulnerabilities-found)
2. [Medium Risk Issues](#medium-risk-issues)
3. [Low Risk Issues](#low-risk-issues)
4. [Attack Scenarios](#attack-scenarios)
5. [Recommendations](#recommendations)

---

## Critical Vulnerabilities Found (FIXED)

### 1. ✅ FIXED: Middleware Now Verifies Sender Wallet Authenticity

**Location:** `JettonMiddleware.receive(msg: MiddlewareTransfer)`

**Original Issue:** The middleware accepted `MiddlewareTransfer` messages from ANY address without verifying the sender is a legitimate JettonWallet.

**Fix Applied:**
```tact
receive(msg: MiddlewareTransfer) {
    // CRITICAL: Verify sender is a legitimate JettonWallet
    let expectedWalletInit: StateInit = initOf JettonWallet(
        msg.fromOwner, 
        self.expectedMaster(), 
        myAddress()
    );
    let expectedWalletAddress: Address = contractAddress(expectedWalletInit);
    require(sender() == expectedWalletAddress, "Invalid sender wallet");
    require(sender() == msg.from, "Sender address mismatch");
    // ...
}
```

---

### 2. ✅ FIXED: Destination Wallet Init Is Now Computed By Middleware

**Location:** `JettonMiddleware.receive(msg: MiddlewareTransfer)`

**Original Issue:** The middleware blindly trusted `destinationInitCode` and `destinationInitData` provided in the message.

**Fix Applied:**
- Removed `destinationInitCode` and `destinationInitData` from `MiddlewareTransfer` message
- Changed `destination` to `destinationOwner` (EOA address)
- Middleware now computes destination wallet init itself:

```tact
// SECURITY: Compute destination wallet init ourselves - don't trust input
let destinationInit: StateInit = initOf JettonWallet(
    msg.destinationOwner,
    self.expectedMaster(),
    myAddress()
);
let destinationAddress: Address = contractAddress(destinationInit);
```

---

## Medium Risk Issues

### 3. 🟠 No Sender Verification in MiddlewareForward

**Location:** `JettonWallet.receive(msg: MiddlewareForward)`

**Issue:** While the wallet checks `sender() == self.middleware`, an attacker could create a fake JettonWallet with a different middleware address pointing to their malicious contract.

```tact
receive(msg: MiddlewareForward) {
    require(sender() == self.middleware, "Only middleware can forward");
    self.balance = self.balance + msg.amount;  // Balance increased!
}
```

**Attack Vector:**
1. Attacker deploys fake JettonWallet with `middleware = attacker_contract`
2. Attacker's contract sends MiddlewareForward to fake wallet
3. Fake wallet credits the balance

**Mitigation:** This is partially mitigated because:
- The fake wallet won't be recognized by the legitimate Master
- Tokens can't be transferred out through legitimate middleware

**Remaining Risk:** Could confuse users or off-chain systems.

---

### 4. 🟠 Balance Deducted Before Transfer Confirmation

**Location:** `JettonWallet.receive(msg: TokenTransfer)`

**Issue:** Balance is deducted immediately before the transfer is confirmed:

```tact
self.balance = self.balance - msg.amount;  // Deducted immediately

send(SendParameters{
    to: self.middleware,
    // ...
});
```

If the middleware or destination fails but doesn't send back `TransferRejected`, the tokens are lost.

**Attack Vector:**
1. Transfer while contract is frozen
2. Middleware sends rejection but transaction runs out of gas
3. `TransferRejected` message bounces
4. Balance is never restored

**Impact:** Permanent token loss.

**Fix:** Add bounced message handler to restore balance.

---

### 5. 🟡 Partial Bounced Message Handling (Partially Fixed)

**Issue:** TON has a 224-bit limit on bounced message data.

**What's Fixed:**
- `JettonWallet`: Now handles bounced `MiddlewareTransfer` to restore balance

**Known Limitation:**
- `JettonMiddleware`: Cannot handle bounced `MiddlewareForward` because the `from` field exceeds the 224-bit bounced message limit. This is a TON protocol limitation.

**Mitigation:** Ensure sufficient gas is always provided for transfers. The gas calculation uses `readForwardFee() * 3 + 0.005 TON` as a buffer.

---

### 6. 🟠 Reentrancy via Forward Payload

**Location:** `JettonWallet.receive(msg: TokenTransferInternal)` and `MiddlewareForward`

**Issue:** The `forwardPayload` is sent to the owner, which could be a malicious contract:

```tact
send(SendParameters{
    to: self.owner,  // Could be a contract!
    body: TokenNotification{
        forwardPayload: msg.forwardPayload  // Attacker-controlled
    }.toCell()
});
```

**Attack Vector:**
1. Attacker's contract is the wallet owner
2. When receiving notification, attacker's contract could:
   - Re-enter the wallet with another transfer
   - Manipulate state during callback

**Impact:** Potential state manipulation, though limited by TON's message ordering.

---

## Low Risk Issues

### 7. 🟡 No Rate Limiting on Freeze/Unfreeze

**Issue:** Owner can spam freeze/unfreeze, potentially causing issues for users mid-transfer.

**Impact:** Griefing, potential front-running of user transfers.

---

### 8. 🟡 Content Cell Not Validated

**Location:** `JettonMiddleware.init()`

**Issue:** The `content` cell is stored without validation. A malicious owner could set invalid content that causes issues in off-chain systems.

---

### 9. 🟡 No Maximum Supply Check

**Location:** `JettonMaster.receive(msg: Mint)`

**Issue:** Owner can mint unlimited tokens. No maximum supply enforcement.

```tact
self.totalSupply = self.totalSupply + msg.amount;  // No max check
```

---

### 10. 🟡 Integer Overflow in Balance

**Issue:** While Tact handles big integers, extremely large mints could cause issues:

```tact
self.balance = self.balance + msg.amount;  // Could overflow in extreme cases
```

---

## Attack Scenarios

### Scenario A: Token Theft via Fake MiddlewareTransfer

```
1. Attacker observes victim's wallet with 1000 tokens
2. Attacker deploys malicious contract
3. Malicious contract calls middleware with:
   MiddlewareTransfer {
       from: victim_wallet_address,
       fromOwner: victim_address,
       destination: attacker_wallet_address,
       amount: 1000
   }
4. Middleware (not frozen) forwards to attacker's wallet
5. Attacker now has 1000 tokens they didn't own
```

### Scenario B: Fake Wallet Deployment

```
1. Attacker creates malicious wallet code that always returns their address as owner
2. Attacker sends MiddlewareTransfer with malicious init code
3. Middleware deploys fake wallet with attacker's code
4. Fake wallet can manipulate balances arbitrarily
```

### Scenario C: Front-Running Freeze

```
1. User initiates large transfer
2. Owner sees pending transaction
3. Owner front-runs with Freeze
4. User's transfer is rejected
5. Owner unfreezes and initiates their own transfer
```

---

## Recommendations

### Critical Fixes ✅ COMPLETED

1. ✅ **Verify sender in MiddlewareTransfer** - DONE
2. ✅ **Compute destination init in middleware** - DONE  
3. ✅ **Add bounced message handler for wallet** - DONE (MiddlewareTransfer bounce handled)

### Medium Priority (TODO)

4. Add events/logging for security monitoring
5. Implement transfer limits per time period
6. Add emergency pause mechanism separate from freeze
7. Handle middleware bounced messages (blocked by TON 224-bit limit)

### Nice to Have (TODO)

8. Maximum supply limit
9. Whitelist/blacklist functionality
10. Multi-sig owner support

---

## Audit Status

⚠️ **This contract has NOT been audited by professional security researchers.**

The vulnerabilities listed above were found through manual code review. Additional vulnerabilities may exist. A professional audit is strongly recommended before mainnet deployment.

---

## Disclosure

If you discover a security vulnerability, please report it responsibly by contacting the development team before public disclosure.
