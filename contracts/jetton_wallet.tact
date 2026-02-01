import "@stdlib/deploy";
import "./messages";
import "./jetton_middleware";

// ============================================
// Jetton Wallet Contract
// ============================================
// Individual wallet contract that holds tokens for a specific owner.
// Transfers go through the Middleware contract for freeze validation.
// Wallet computes middleware address from master to validate incoming transfers.

contract JettonWallet {
    balance: Int as coins;
    owner: Address;
    master: Address;

    init(owner: Address, master: Address) {
        self.balance = 0;
        self.owner = owner;
        self.master = master;
    }

    // ============================================
    // Compute expected Middleware address
    // ============================================
    fun expectedMiddleware(): Address {
        return contractAddress(initOf JettonMiddleware(self.master));
    }

    // ============================================
    // Transfer Initiation (from owner)
    // ============================================
    
    receive(msg: TokenTransfer) {
        // Only owner can initiate transfers
        require(sender() == self.owner, "Only owner can transfer");
        require(self.balance >= msg.amount, "Insufficient balance");

        // Deduct balance immediately (will be restored if rejected)
        self.balance = self.balance - msg.amount;

        // Send transfer through middleware instead of directly to destination
        // Middleware will compute the destination wallet address and init
        send(SendParameters{
            to: self.expectedMiddleware(),
            value: 0,
            mode: SendRemainingValue,
            body: MiddlewareTransfer{
                queryId: msg.queryId,
                amount: msg.amount,
                from: myAddress(),
                fromOwner: self.owner,
                destinationOwner: msg.destination,  // Send owner address, not wallet address
                responseDestination: msg.responseDestination,
                forwardTonAmount: msg.forwardTonAmount,
                forwardPayload: msg.forwardPayload
            }.toCell()
        });
    }

    // ============================================
    // Receive internal transfer (from master or middleware)
    // ============================================
    
    receive(msg: TokenTransferInternal) {
        // Must be from master (minting) OR middleware (transfers)
        let isFromMaster: Bool = sender() == self.master;
        let isFromMiddleware: Bool = sender() == self.expectedMiddleware();
        require(isFromMaster || isFromMiddleware, "Invalid sender");

        // Add to balance
        self.balance = self.balance + msg.amount;

        // Send notification if forward amount is specified
        if (msg.forwardTonAmount > 0) {
            send(SendParameters{
                to: self.owner,
                value: msg.forwardTonAmount,
                mode: SendPayGasSeparately,
                body: TokenNotification{
                    queryId: msg.queryId,
                    amount: msg.amount,
                    from: msg.from,
                    forwardPayload: msg.forwardPayload
                }.toCell()
            });
        }

        // Send excess back
        if (msg.responseDestination != newAddress(0, 0)) {
            send(SendParameters{
                to: msg.responseDestination,
                value: 0,
                mode: SendRemainingValue + SendIgnoreErrors,
                body: TokenExcesses{queryId: msg.queryId}.toCell()
            });
        }
    }

    // ============================================
    // Handle rejected transfer (frozen)
    // ============================================
    
    receive(msg: TransferRejected) {
        // SECURITY: Validate sender is the legitimate middleware
        require(sender() == self.expectedMiddleware(), "Only middleware can reject");

        // Restore the balance
        self.balance = self.balance + msg.amount;

        // Send any remaining gas to owner (will be minimal since middleware sends cashback directly)
        send(SendParameters{
            to: self.owner,
            value: 0,
            mode: SendRemainingValue + SendIgnoreErrors,
            body: TokenExcesses{queryId: msg.queryId}.toCell()
        });
    }

    // ============================================
    // Burn tokens
    // ============================================
    
    receive(msg: TokenBurn) {
        require(sender() == self.owner, "Only owner can burn");
        require(self.balance >= msg.amount, "Insufficient balance");

        self.balance = self.balance - msg.amount;

        // Notify master about burn
        send(SendParameters{
            to: self.master,
            value: 0,
            mode: SendRemainingValue,
            body: TokenBurnNotification{
                queryId: msg.queryId,
                amount: msg.amount,
                owner: self.owner,
                responseDestination: msg.responseDestination
            }.toCell()
        });
    }

    // ============================================
    // Bounced Message Handlers
    // ============================================
    
    // Handle bounced MiddlewareTransfer - restore balance if transfer failed
    bounced(msg: bounced<MiddlewareTransfer>) {
        // Restore the balance that was deducted
        self.balance = self.balance + msg.amount;
    }

    // ============================================
    // Getters (TEP-74 Standard)
    // ============================================
    
    get fun get_wallet_data(): JettonWalletData {
        return JettonWalletData{
            balance: self.balance,
            owner: self.owner,
            master: self.master,
            walletCode: initOf JettonWallet(self.owner, self.master).code
        };
    }

    get fun balance(): Int {
        return self.balance;
    }

    get fun owner(): Address {
        return self.owner;
    }

    get fun master(): Address {
        return self.master;
    }

    get fun middleware(): Address {
        return self.expectedMiddleware();
    }
}
