// ============================================
// Data Structures
// ============================================
// Structs used for getter return values and data organization.

/// @title JettonData
/// @notice Data structure returned by get_jetton_data() getter
/// @dev TEP-74 compatible getter response
/// @param totalSupply Total amount of jettons in circulation
/// @param mintable Whether new tokens can be minted
/// @param owner Address of the master contract owner
/// @param content Metadata content cell (name, symbol, decimals, etc.)
/// @param walletCode Code cell for JettonWallet contract
struct JettonData {
    totalSupply: Int as coins;
    mintable: Bool;
    owner: Address;
    content: Cell;
    walletCode: Cell;
}

/// @title JettonWalletData
/// @notice Data structure returned by get_wallet_data() getter
/// @dev TEP-74 compatible getter response
/// @param balance Current token balance of the wallet
/// @param owner Address of the wallet owner (EOA)
/// @param master Address of the JettonMaster contract
/// @param walletCode Code cell for JettonWallet contract
struct JettonWalletData {
    balance: Int as coins;
    owner: Address;
    master: Address;
    walletCode: Cell;
}

/// @title MiddlewareData
/// @notice Data structure returned by middlewareData() getter
/// @param frozen Whether transfers are currently frozen
/// @param master Address of the JettonMaster contract
struct MiddlewareData {
    frozen: Bool;
    master: Address;
}
