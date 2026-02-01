import "@stdlib/deploy";
import "./messages";
import "./jetton_wallet";
import "./jetton_middleware";

// ============================================
// Jetton Master Contract
// ============================================
// Main token contract that manages total supply and minting.
// Deploys and controls the Middleware contract for freeze functionality.
// TEP-74 compatible.

contract JettonMaster with Deployable {
    totalSupply: Int as coins;
    mintable: Bool;
    owner: Address;
    content: Cell;

    init(owner: Address, content: Cell) {
        self.totalSupply = 0;
        self.mintable = true;
        self.owner = owner;
        self.content = content;
    }

    // ============================================
    // Compute Middleware address (deployed by this contract)
    // ============================================
    fun getMiddlewareInit(): StateInit {
        return initOf JettonMiddleware(myAddress());
    }

    fun middlewareAddress(): Address {
        return contractAddress(self.getMiddlewareInit());
    }

    // ============================================
    // Deploy Middleware (called once after Master deployment)
    // ============================================
    receive(msg: DeployMiddleware) {
        require(sender() == self.owner, "Only owner can deploy middleware");
        
        let middlewareInit: StateInit = self.getMiddlewareInit();
        
        send(SendParameters{
            to: contractAddress(middlewareInit),
            value: 0,
            mode: SendRemainingValue,
            body: Deploy{queryId: 0}.toCell(),
            code: middlewareInit.code,
            data: middlewareInit.data
        });
    }

    // ============================================
    // Stop/Resume Functions (Freeze/Unfreeze)
    // ============================================
    // Uses @stdlib/stoppable pattern - sends "Stop" and "Resume" 
    // string messages to the Middleware contract.
    
    // Stop (freeze) all transfers - only owner can call
    receive("Stop") {
        require(sender() == self.owner, "Only owner can stop");
        
        // Forward stop command to middleware
        send(SendParameters{
            to: self.middlewareAddress(),
            value: 0,
            mode: SendRemainingValue,
            body: "Stop".asComment()
        });
    }

    // Resume (unfreeze) transfers - only owner can call
    receive("Resume") {
        require(sender() == self.owner, "Only owner can resume");
        
        // Forward resume command to middleware
        send(SendParameters{
            to: self.middlewareAddress(),
            value: 0,
            mode: SendRemainingValue,
            body: "Resume".asComment()
        });
    }

    // ============================================
    // Minting
    // ============================================
    
    receive(msg: Mint) {
        require(sender() == self.owner, "Only owner can mint");
        require(self.mintable, "Minting is disabled");

        // Increase total supply
        self.totalSupply = self.totalSupply + msg.amount;

        // Calculate wallet address for receiver
        let walletInit: StateInit = self.getJettonWalletInit(msg.receiver);
        let walletAddress: Address = contractAddress(walletInit);

        // Send internal transfer to the wallet
        send(SendParameters{
            to: walletAddress,
            value: 0,
            mode: SendRemainingValue,
            body: TokenTransferInternal{
                queryId: msg.queryId,
                amount: msg.amount,
                from: myAddress(),
                responseDestination: self.owner,
                forwardTonAmount: 0,
                forwardPayload: emptySlice()
            }.toCell(),
            code: walletInit.code,
            data: walletInit.data
        });
    }

    // Handle burn notifications from wallets
    receive(msg: TokenBurnNotification) {
        // Verify sender is a valid wallet
        let walletInit: StateInit = self.getJettonWalletInit(msg.owner);
        let walletAddress: Address = contractAddress(walletInit);
        require(sender() == walletAddress, "Invalid sender");

        // Decrease total supply
        self.totalSupply = self.totalSupply - msg.amount;

        // Send excess back
        if (msg.responseDestination != newAddress(0, 0)) {
            send(SendParameters{
                to: msg.responseDestination,
                value: 0,
                mode: SendRemainingValue,
                body: TokenExcesses{queryId: msg.queryId}.toCell()
            });
        }
    }

    // Update token content - only owner
    receive(msg: TokenUpdateContent) {
        require(sender() == self.owner, "Only owner can update content");
        self.content = msg.content;
    }

    // ============================================
    // Internal Functions
    // ============================================
    
    fun getJettonWalletInit(owner: Address): StateInit {
        return initOf JettonWallet(owner, myAddress());
    }

    // ============================================
    // Getters (TEP-74 Standard)
    // ============================================
    
    get fun get_jetton_data(): JettonData {
        return JettonData{
            totalSupply: self.totalSupply,
            mintable: self.mintable,
            owner: self.owner,
            content: self.content,
            walletCode: self.getJettonWalletInit(self.owner).code
        };
    }

    get fun get_wallet_address(owner: Address): Address {
        return contractAddress(self.getJettonWalletInit(owner));
    }

    get fun owner(): Address {
        return self.owner;
    }

    get fun middleware(): Address {
        return self.middlewareAddress();
    }

    get fun totalSupply(): Int {
        return self.totalSupply;
    }
}
