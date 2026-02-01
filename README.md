# TON Jetton with Middleware Freeze Functionality

A Tact implementation of the Jetton (TEP-74) token standard on the TON blockchain with an additional Middleware contract that enables freeze/unfreeze functionality.

## Documentation

| Document | Description |
|----------|-------------|
| [TEP Specification](docs/TEP-JETTON-MIDDLEWARE.md) | Formal specification (BIP/TEP style) |
| [Architecture Deep Dive](docs/ARCHITECTURE.md) | Concepts and design decisions explained |
| [Security Analysis](SECURITY.md) | Vulnerabilities and mitigations |

## Overview

This project implements a Jetton token system with the following architecture:

```
┌─────────────────┐
│  JettonMaster   │──────────► Manages total supply, minting
│   (Owner)       │            Sends Freeze/Unfreeze to Middleware
└────────┬────────┘
         │
         │ UpdateFrozenState
         ▼
┌─────────────────┐
│ JettonMiddleware│──────────► Validates transfers (frozen check)
│                 │            Routes transfers between wallets
└────────┬────────┘
         │
         │ MiddlewareTransfer / MiddlewareForward / TransferRejected
         ▼
┌─────────────────┐     ┌─────────────────┐
│ JettonWallet A  │◄───►│ JettonWallet B  │
│   (User 1)      │     │   (User 2)      │
└─────────────────┘     └─────────────────┘
```

### Transfer Flow

**Normal (Unfrozen) Transfer:**
1. User initiates `TokenTransfer` on their JettonWallet
2. JettonWallet sends `MiddlewareTransfer` to Middleware
3. Middleware validates `isFrozen == false`
4. Middleware sends `MiddlewareForward` to destination JettonWallet
5. Destination wallet receives tokens

**Frozen Transfer (Rejected):**
1. User initiates `TokenTransfer` on their JettonWallet
2. JettonWallet sends `MiddlewareTransfer` to Middleware
3. Middleware validates `isFrozen == true`
4. Middleware sends `TransferRejected` back to sender JettonWallet
5. Sender wallet restores the balance

## Contracts

### JettonMaster

The main token contract that:
- Manages total supply
- Handles minting (owner only)
- Sends `Freeze`/`Unfreeze` commands to Middleware
- Deploys JettonWallet contracts

**Key Messages:**
- `Mint` - Mint new tokens (owner only)
- `Freeze` - Freeze all transfers (owner only)
- `Unfreeze` - Unfreeze transfers (owner only)
- `TokenBurnNotification` - Receives burn notifications from wallets

### JettonMiddleware

The middleware contract that:
- Stores the `isFrozen` state
- Computes expected master address at runtime (no circular dependency)
- Receives transfer requests from JettonWallets
- Validates frozen state and either forwards or rejects transfers

**Key Messages:**
- `UpdateFrozenState` - Update frozen state (from Master only, verified by computing expected address)
- `MiddlewareTransfer` - Incoming transfer request from wallet

### JettonWallet

Individual wallet contracts that:
- Hold token balances for specific owners
- Route all transfers through Middleware
- Handle rejected transfers by restoring balance

**Key Messages:**
- `TokenTransfer` - Initiate a transfer (owner only)
- `TokenTransferInternal` - Receive tokens (from Master during mint)
- `MiddlewareForward` - Receive forwarded tokens (from Middleware)
- `TransferRejected` - Handle rejected transfer (from Middleware)
- `TokenBurn` - Burn tokens

## Project Structure

```
ton/
├── contracts/
│   ├── messages.tact        # Shared messages and structs
│   └── jetton_master.tact   # Master, Wallet, and Middleware contracts
├── tests/
│   └── jetton.spec.ts       # Test suite
├── output/                  # Compiled contracts (generated)
├── tact.config.json         # Tact compiler configuration
├── package.json             # NPM dependencies
├── tsconfig.json            # TypeScript configuration
└── jest.config.js           # Jest test configuration
```

## Installation

```bash
# Install dependencies
npm install

# Build contracts
npm run build
```

## Testing

```bash
# Run tests
npm test

# Run tests with coverage
npm test -- --coverage
```

## Usage

### Deploying the Contracts

1. **Deploy JettonMaster first** (with owner and content)
2. **Deploy Middleware via Master** (Master deploys its own Middleware)

The Master deploys the Middleware, passing its own address. No circular dependency!

```typescript
import { JettonMaster } from './output/jetton_JettonMaster';
import { JettonMiddleware } from './output/jetton_JettonMiddleware';

// Step 1: Deploy Master
const master = await JettonMaster.fromInit(ownerAddress, content);
await master.send(deployer, { value: toNano('0.1') }, { $$type: 'Deploy', queryId: 0n });

// Step 2: Deploy Middleware via Master
await master.send(deployer, { value: toNano('0.2') }, { $$type: 'DeployMiddleware', queryId: 1n });

// Middleware knows Master because Master deployed it!
const middleware = await JettonMiddleware.fromInit(master.address);
```

### Minting Tokens

```typescript
await jettonMaster.send(
    owner,
    { value: toNano('0.5') },
    {
        $$type: 'Mint',
        queryId: 1n,
        amount: toNano('1000000'),
        receiver: userAddress,
    }
);
```

### Transferring Tokens

```typescript
await userWallet.send(
    user,
    { value: toNano('0.3') },
    {
        $$type: 'TokenTransfer',
        queryId: 2n,
        amount: toNano('100'),
        destination: recipientAddress,
        responseDestination: userAddress,
        customPayload: null,
        forwardTonAmount: 0n,
        forwardPayload: beginCell().endCell().asSlice(),
    }
);
```

### Freezing/Unfreezing

```typescript
// Freeze (only owner)
await jettonMaster.send(
    owner,
    { value: toNano('0.1') },
    { $$type: 'Freeze', queryId: 3n }
);

// Unfreeze (only owner)
await jettonMaster.send(
    owner,
    { value: toNano('0.1') },
    { $$type: 'Unfreeze', queryId: 4n }
);
```

### Burning Tokens

```typescript
await userWallet.send(
    user,
    { value: toNano('0.1') },
    {
        $$type: 'TokenBurn',
        queryId: 5n,
        amount: toNano('50'),
        responseDestination: userAddress,
        customPayload: null,
    }
);
```

## Message Operation Codes

| Message | Op Code | Description |
|---------|---------|-------------|
| TokenTransfer | 0xf8a7ea5 | Initiate transfer |
| TokenTransferInternal | 0x178d4519 | Internal transfer |
| TokenNotification | 0x7362d09c | Transfer notification |
| TokenBurn | 0x595f07bc | Burn tokens |
| TokenBurnNotification | 0x7bdd97de | Burn notification |
| TokenExcesses | 0xd53276db | Excess refund |
| Freeze | 0x1 | Freeze contract |
| Unfreeze | 0x2 | Unfreeze contract |
| UpdateFrozenState | 0x3 | Update frozen state |
| MiddlewareTransfer | 0x4a5c7fde | Transfer through middleware |
| TransferRejected | 0x5a5c8fde | Transfer rejected |
| MiddlewareForward | 0x6a5c9fde | Forward from middleware |

## Gas Considerations

- **Minting:** ~0.5 TON (includes wallet deployment)
- **Transfer:** ~0.3 TON (goes through middleware)
- **Freeze/Unfreeze:** ~0.1 TON
- **Burn:** ~0.1 TON

## Security Considerations

1. **Owner-only operations:** Freeze, Unfreeze, Mint, and UpdateContent can only be called by the contract owner
2. **Middleware validation:** Only the JettonMaster can update the frozen state in Middleware
3. **Transfer validation:** Wallets validate that transfers go through the correct middleware
4. **Balance restoration:** If a transfer is rejected, the sender's balance is automatically restored

## TEP-74 Compatibility

This implementation is compatible with the TEP-74 Jetton standard with the following modifications:
- Transfers are routed through a Middleware contract instead of directly between wallets
- Additional Freeze/Unfreeze functionality
- Additional message types for middleware communication

## License

MIT
