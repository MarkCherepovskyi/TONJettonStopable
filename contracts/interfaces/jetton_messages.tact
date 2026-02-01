// ============================================
// TEP-74 Standard Jetton Messages
// ============================================
// Standard messages for Jetton (fungible token) operations
// as defined in TON Enhancement Proposal 74.

import "./opcodes";

/// @title TokenTransfer
/// @notice Message sent to JettonWallet to initiate a transfer
/// @dev Opcode: 0xf8a7ea5 (OP_TOKEN_TRANSFER)
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons to transfer
/// @param destination Address of the new owner of the jettons
/// @param responseDestination Address to send response/excess to
/// @param customPayload Optional custom payload (application-specific)
/// @param forwardTonAmount Amount of TON to forward with transfer notification
/// @param forwardPayload Payload to forward to destination (remaining slice)
message(0xf8a7ea5) TokenTransfer {
    queryId: Int as uint64;
    amount: Int as coins;
    destination: Address;
    responseDestination: Address;
    customPayload: Cell?;
    forwardTonAmount: Int as coins;
    forwardPayload: Slice as remaining;
}

/// @title TokenTransferInternal
/// @notice Internal message for transferring jettons between wallets
/// @dev Opcode: 0x178d4519 (OP_TOKEN_TRANSFER_INTERNAL)
/// @dev Used during minting (from master) and wallet-to-wallet transfers
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons being transferred
/// @param from Address of the sender wallet
/// @param responseDestination Address to send excess TON to
/// @param forwardTonAmount Amount of TON to forward to owner
/// @param forwardPayload Payload to forward to owner (remaining slice)
message(0x178d4519) TokenTransferInternal {
    queryId: Int as uint64;
    amount: Int as coins;
    from: Address;
    responseDestination: Address;
    forwardTonAmount: Int as coins;
    forwardPayload: Slice as remaining;
}

/// @title TokenNotification
/// @notice Notification sent to the new owner after successful transfer
/// @dev Opcode: 0x7362d09c (OP_TOKEN_NOTIFICATION)
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons received
/// @param from Address of the sender (previous owner)
/// @param forwardPayload Application-specific payload (remaining slice)
message(0x7362d09c) TokenNotification {
    queryId: Int as uint64;
    amount: Int as coins;
    from: Address;
    forwardPayload: Slice as remaining;
}

/// @title TokenBurn
/// @notice Message to burn tokens from wallet
/// @dev Opcode: 0x595f07bc (OP_TOKEN_BURN)
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons to burn
/// @param responseDestination Address to send excess TON to
/// @param customPayload Optional custom payload
message(0x595f07bc) TokenBurn {
    queryId: Int as uint64;
    amount: Int as coins;
    responseDestination: Address;
    customPayload: Cell?;
}

/// @title TokenBurnNotification
/// @notice Notification sent to master after burning tokens
/// @dev Opcode: 0x7bdd97de (OP_TOKEN_BURN_NOTIFICATION)
/// @param queryId Arbitrary request number for tracking
/// @param amount Amount of jettons burned
/// @param owner Address of the wallet owner who burned tokens
/// @param responseDestination Address to send excess TON to
message(0x7bdd97de) TokenBurnNotification {
    queryId: Int as uint64;
    amount: Int as coins;
    owner: Address;
    responseDestination: Address;
}

/// @title TokenExcesses
/// @notice Excess TON refund notification
/// @dev Opcode: 0xd53276db (OP_TOKEN_EXCESSES)
/// @param queryId Arbitrary request number for tracking
message(0xd53276db) TokenExcesses {
    queryId: Int as uint64;
}

/// @title TokenUpdateContent
/// @notice Message to update jetton metadata content
/// @dev Opcode: 0x4 (OP_TOKEN_UPDATE_CONTENT)
/// @dev Only callable by master contract owner
/// @param content New metadata content cell
message(0x4) TokenUpdateContent {
    content: Cell;
}
