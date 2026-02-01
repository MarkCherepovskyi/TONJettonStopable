// ============================================
// Custom Middleware Messages
// ============================================
// Messages specific to the stop/resume middleware functionality.
// These enable the freeze feature by routing all transfers through
// a middleware contract that can block transfers when stopped.
//
// NOTE: Stop/Resume functionality uses @stdlib/stoppable trait.
// The Middleware receives "Stop" and "Resume" text messages from Master.
// No custom Freeze/Unfreeze messages are needed.

import "./opcodes";

/// @title MiddlewareTransfer
/// @notice Transfer request routed through middleware for validation
/// @dev Opcode: 0x4a5c7fde (OP_MIDDLEWARE_TRANSFER)
/// @dev Sent from JettonWallet to JettonMiddleware
/// @dev If frozen: rejected, tokens returned to sender
/// @dev If not frozen: forwarded to destination wallet
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons to transfer
/// @param from Address of the sender wallet contract
/// @param fromOwner Address of the sender wallet owner (EOA)
/// @param destinationOwner Address of the destination wallet owner (EOA) - middleware computes wallet address
/// @param responseDestination Address to send excess TON to
/// @param forwardTonAmount Amount of TON to forward with notification
/// @param forwardPayload Payload to forward to destination (remaining slice)
message(0x4a5c7fde) MiddlewareTransfer {
    queryId: Int as uint64;
    amount: Int as coins;
    from: Address;
    fromOwner: Address;
    destinationOwner: Address;
    responseDestination: Address;
    forwardTonAmount: Int as coins;
    forwardPayload: Slice as remaining;
}

/// @title TransferRejected
/// @notice Message sent back to wallet when transfer is rejected (frozen)
/// @dev Opcode: 0x5a5c8fde (OP_TRANSFER_REJECTED)
/// @dev Sent from JettonMiddleware to sender JettonWallet
/// @dev Wallet must restore the deducted balance upon receiving this
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons to restore
/// @param to Original intended destination (for logging/debugging)
message(0x5a5c8fde) TransferRejected {
    queryId: Int as uint64;
    amount: Int as coins;
    to: Address;
}

// NOTE: MiddlewareForward is no longer used.
// Middleware now sends standard TokenTransferInternal for TEP-74 compliance.

/// @title Mint
/// @notice Message to mint new tokens
/// @dev Opcode: 0x15 (OP_MINT)
/// @dev Only callable by master contract owner
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons to mint
/// @param receiver Address to receive the minted tokens
message(0x15) Mint {
    queryId: Int as uint64;
    amount: Int as coins;
    receiver: Address;
}

/// @title DeployMiddleware
/// @notice Message to deploy the middleware contract
/// @dev Opcode: 0x16 (OP_DEPLOY_MIDDLEWARE)
/// @dev Only callable by master contract owner, should be called once after master deployment
message(0x16) DeployMiddleware {
}
