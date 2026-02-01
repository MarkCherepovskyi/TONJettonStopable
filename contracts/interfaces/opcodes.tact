// ============================================
// Operation Codes (Opcodes)
// ============================================
// All message opcodes used in the Jetton system.
// Organized by category for easy reference.

// ============================================
// TEP-74 Standard Jetton Opcodes
// ============================================

/// @dev Transfer jettons from wallet to another address
/// @notice Initiated by wallet owner
const OP_TOKEN_TRANSFER: Int = 0xf8a7ea5;

/// @dev Internal transfer between wallets (minting/forwarding)
/// @notice Used by master during minting and middleware during forwarding
const OP_TOKEN_TRANSFER_INTERNAL: Int = 0x178d4519;

/// @dev Notification sent to new owner after receiving tokens
const OP_TOKEN_NOTIFICATION: Int = 0x7362d09c;

/// @dev Burn tokens from wallet
/// @notice Initiated by wallet owner
const OP_TOKEN_BURN: Int = 0x595f07bc;

/// @dev Notification sent to master after burning tokens
const OP_TOKEN_BURN_NOTIFICATION: Int = 0x7bdd97de;

/// @dev Excess TON refund notification
const OP_TOKEN_EXCESSES: Int = 0xd53276db;

/// @dev Update jetton metadata content
/// @notice Only callable by master owner
const OP_TOKEN_UPDATE_CONTENT: Int = 0x4;

// ============================================
// Stop/Resume (Freeze/Unfreeze)
// ============================================
// Uses @stdlib/stoppable trait standard messages.
// Master forwards "Stop" and "Resume" text messages to Middleware.
// No custom opcodes needed - uses standard comment cell format.

// ============================================
// Middleware Opcodes
// ============================================

/// @dev Transfer request routed through middleware
/// @notice Sent from JettonWallet to Middleware
const OP_MIDDLEWARE_TRANSFER: Int = 0x4a5c7fde;

/// @dev Transfer rejected by middleware (frozen)
/// @notice Sent from Middleware back to sender wallet
const OP_TRANSFER_REJECTED: Int = 0x5a5c8fde;

// NOTE: OP_MIDDLEWARE_FORWARD removed - Middleware now uses standard 
// OP_TOKEN_TRANSFER_INTERNAL (0x178d4519) for TEP-74 compliance

// ============================================
// Minting Opcodes
// ============================================

/// @dev Mint new tokens
/// @notice Only callable by master owner
const OP_MINT: Int = 0x15;

/// @dev Deploy the middleware contract
/// @notice Only callable by master owner, once after deployment
const OP_DEPLOY_MIDDLEWARE: Int = 0x16;

// ============================================
// Bounced Message Opcodes
// ============================================

/// @dev Bounced message indicator (standard TON)
const OP_BOUNCED: Int = 0xffffffff;
