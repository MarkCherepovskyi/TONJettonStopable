import "@stdlib/deploy";
import "@stdlib/ownable";
import "@stdlib/stoppable";
import "./messages";
import "./jetton_wallet";

// ============================================
// Jetton Middleware Contract
// ============================================
// This contract is DEPLOYED BY the JettonMaster contract.
// It acts as a middleware between Jetton wallets to enforce
// freeze (stop) functionality. All transfers go through this contract.
//
// Uses @stdlib/stoppable (Resumable trait) for stop/resume functionality.
// Key: Middleware knows Master because Master deploys it.
//      No circular dependency!

contract JettonMiddleware with Deployable, Resumable {
    // Required by Ownable trait (used by Resumable)
    owner: Address;
    // Required by Stoppable/Resumable traits
    stopped: Bool;
    // Master contract address (the deployer)
    master: Address;

    init(master: Address) {
        self.master = master;
        self.owner = master;  // Master is the owner (can stop/resume)
        self.stopped = false;
    }

    // ============================================
    // Receive MiddlewareTransfer from JettonWallet
    // ============================================
    receive(msg: MiddlewareTransfer) {
        // CRITICAL: Verify sender is a legitimate JettonWallet
        // Compute expected wallet address from fromOwner and master
        let expectedWalletInit: StateInit = initOf JettonWallet(
            msg.fromOwner, 
            self.master
        );
        let expectedWalletAddress: Address = contractAddress(expectedWalletInit);
        require(sender() == expectedWalletAddress, "Invalid sender wallet");
        require(sender() == msg.from, "Sender address mismatch");
        
        // SECURITY: Compute destination wallet init ourselves - don't trust input
        let destinationInit: StateInit = initOf JettonWallet(
            msg.destinationOwner,
            self.master
        );
        let destinationAddress: Address = contractAddress(destinationInit);
        
        // Check if the contract is stopped (frozen)
        if (self.stopped) {
            // Calculate gas needed for the wallet message
            // Forward fee covers message delivery, add compute gas for processing
            let ctx: Context = context();
            let fwdFee: Int = ctx.readForwardFee();
            let gasForWallet: Int = fwdFee * 3 + ton("0.005"); // 3x forward fee + small buffer for compute

            // Reject transfer - send message to wallet to restore balance
            send(SendParameters{
                to: msg.from,  // Send to sender wallet to restore balance
                value: gasForWallet,
                mode: SendPayGasSeparately,
                body: TransferRejected{
                    queryId: msg.queryId,
                    amount: msg.amount,
                    to: destinationAddress
                }.toCell()
            });
            
            // Send maximum cashback directly to the user (responseDestination)
            // This saves gas by skipping the wallet hop for the refund
            if (msg.responseDestination != newAddress(0, 0)) {
                send(SendParameters{
                    to: msg.responseDestination,
                    value: 0,
                    mode: SendRemainingValue + SendIgnoreErrors,
                    body: TokenExcesses{queryId: msg.queryId}.toCell()
                });
            }
        } else {
            // Forward the transfer to destination wallet using standard TokenTransferInternal
            // This is TEP-74 compliant - same message used for minting and transfers
            send(SendParameters{
                to: destinationAddress,
                value: 0,
                mode: SendRemainingValue,
                body: TokenTransferInternal{
                    queryId: msg.queryId,
                    amount: msg.amount,
                    from: msg.from,  // Original sender wallet address
                    responseDestination: msg.responseDestination,
                    forwardTonAmount: msg.forwardTonAmount,
                    forwardPayload: msg.forwardPayload
                }.toCell(),
                code: destinationInit.code,
                data: destinationInit.data
            });
        }
    }

    // ============================================
    // Getters
    // ============================================
    
    // Note: stopped() getter is provided by Resumable trait
    
    get fun isFrozen(): Bool {
        return self.stopped;
    }

    get fun master(): Address {
        return self.master;
    }

    get fun middlewareData(): MiddlewareData {
        return MiddlewareData{
            frozen: self.stopped,
            master: self.master
        };
    }
}
