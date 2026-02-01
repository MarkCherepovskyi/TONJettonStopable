import { Blockchain, SandboxContract, TreasuryContract } from '@ton/sandbox';
import { Cell, toNano, Address, beginCell } from '@ton/core';
import { JettonMaster } from '../output/jetton_JettonMaster';
import { JettonWallet } from '../output/jetton_JettonWallet';
import { JettonMiddleware } from '../output/jetton_JettonMiddleware';
import '@ton/test-utils';

describe('Jetton with Middleware', () => {
    let blockchain: Blockchain;
    let deployer: SandboxContract<TreasuryContract>;
    let user1: SandboxContract<TreasuryContract>;
    let user2: SandboxContract<TreasuryContract>;
    let jettonMaster: SandboxContract<JettonMaster>;
    let middleware: SandboxContract<JettonMiddleware>;

    let content: Cell;

    beforeEach(async () => {
        blockchain = await Blockchain.create();
        deployer = await blockchain.treasury('deployer');
        user1 = await blockchain.treasury('user1');
        user2 = await blockchain.treasury('user2');

        content = beginCell()
            .storeUint(0x01, 8) // on-chain content
            .storeStringTail('Test Jetton')
            .endCell();

        // Step 1: Deploy Master contract first
        const masterContract = await JettonMaster.fromInit(
            deployer.address,
            content
        );
        jettonMaster = blockchain.openContract(masterContract);

        const masterDeployResult = await jettonMaster.send(
            deployer.getSender(),
            { value: toNano('0.1') },
            { $$type: 'Deploy', queryId: 0n }
        );
        expect(masterDeployResult.transactions).toHaveTransaction({
            from: deployer.address,
            to: jettonMaster.address,
            deploy: true,
            success: true,
        });

        // Step 2: Deploy Middleware via Master (Master deploys Middleware)
        const middlewareContract = await JettonMiddleware.fromInit(jettonMaster.address);
        middleware = blockchain.openContract(middlewareContract);

        const middlewareDeployResult = await jettonMaster.send(
            deployer.getSender(),
            { value: toNano('0.2') },
            { $$type: 'DeployMiddleware' }
        );
        expect(middlewareDeployResult.transactions).toHaveTransaction({
            from: jettonMaster.address,
            to: middleware.address,
            deploy: true,
            success: true,
        });
    });

    describe('Deployment', () => {
        it('should deploy middleware correctly', async () => {
            const middlewareData = await middleware.getMiddlewareData();
            expect(middlewareData.frozen).toBe(false);
            expect(middlewareData.master.equals(jettonMaster.address)).toBe(true);
        });

        it('should deploy master correctly', async () => {
            const jettonData = await jettonMaster.getGetJettonData();
            expect(jettonData.totalSupply).toBe(0n);
            expect(jettonData.mintable).toBe(true);
            expect(jettonData.owner.equals(deployer.address)).toBe(true);
        });
    });

    describe('Minting', () => {
        it('should mint tokens to user', async () => {
            const mintAmount = toNano('1000');
            
            const mintResult = await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.5') },
                {
                    $$type: 'Mint',
                    queryId: 1n,
                    amount: mintAmount,
                    receiver: user1.address,
                }
            );

            expect(mintResult.transactions).toHaveTransaction({
                from: deployer.address,
                to: jettonMaster.address,
                success: true,
            });

            // Check total supply increased
            const jettonData = await jettonMaster.getGetJettonData();
            expect(jettonData.totalSupply).toBe(mintAmount);

            // Get user1's wallet address
            const user1WalletAddress = await jettonMaster.getGetWalletAddress(user1.address);
            const user1Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user1WalletAddress)
            );

            // Check user1's balance
            const walletData = await user1Wallet.getGetWalletData();
            expect(walletData.balance).toBe(mintAmount);
        });

        it('should fail to mint from non-owner', async () => {
            const mintResult = await jettonMaster.send(
                user1.getSender(),
                { value: toNano('0.5') },
                {
                    $$type: 'Mint',
                    queryId: 1n,
                    amount: toNano('1000'),
                    receiver: user1.address,
                }
            );

            expect(mintResult.transactions).toHaveTransaction({
                from: user1.address,
                to: jettonMaster.address,
                success: false,
            });
        });
    });

    describe('Transfer (non-frozen)', () => {
        beforeEach(async () => {
            // Mint tokens to user1
            await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.5') },
                {
                    $$type: 'Mint',
                    queryId: 1n,
                    amount: toNano('1000'),
                    receiver: user1.address,
                }
            );
        });

        it('should transfer tokens through middleware when not frozen', async () => {
            const transferAmount = toNano('100');

            // Get wallet addresses
            const user1WalletAddress = await jettonMaster.getGetWalletAddress(user1.address);
            const user2WalletAddress = await jettonMaster.getGetWalletAddress(user2.address);

            const user1Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user1WalletAddress)
            );

            // Transfer from user1 to user2
            const transferResult = await user1Wallet.send(
                user1.getSender(),
                { value: toNano('0.3') },
                {
                    $$type: 'TokenTransfer',
                    queryId: 2n,
                    amount: transferAmount,
                    destination: user2.address,
                    responseDestination: user1.address,
                    customPayload: null,
                    forwardTonAmount: 0n,
                    forwardPayload: beginCell().endCell().asSlice(),
                }
            );

            // Verify transfer went through middleware
            expect(transferResult.transactions).toHaveTransaction({
                from: user1WalletAddress,
                to: middleware.address,
                success: true,
            });

            // Verify middleware forwarded to destination
            expect(transferResult.transactions).toHaveTransaction({
                from: middleware.address,
                to: user2WalletAddress,
                success: true,
            });

            // Check balances
            const user1WalletData = await user1Wallet.getGetWalletData();
            expect(user1WalletData.balance).toBe(toNano('1000') - transferAmount);

            const user2Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user2WalletAddress)
            );
            const user2WalletData = await user2Wallet.getGetWalletData();
            expect(user2WalletData.balance).toBe(transferAmount);
        });
    });

    describe('Stop/Resume (Freeze/Unfreeze)', () => {
        beforeEach(async () => {
            // Mint tokens to user1
            await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.5') },
                {
                    $$type: 'Mint',
                    queryId: 1n,
                    amount: toNano('1000'),
                    receiver: user1.address,
                }
            );
        });

        it('should stop (freeze) contract when called by owner', async () => {
            // Send "Stop" text message (uses @stdlib/stoppable pattern)
            const stopResult = await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.1') },
                "Stop"
            );

            expect(stopResult.transactions).toHaveTransaction({
                from: deployer.address,
                to: jettonMaster.address,
                success: true,
            });

            expect(stopResult.transactions).toHaveTransaction({
                from: jettonMaster.address,
                to: middleware.address,
                success: true,
            });

            // Check middleware is stopped (frozen)
            const isFrozen = await middleware.getIsFrozen();
            expect(isFrozen).toBe(true);
        });

        it('should fail to stop from non-owner', async () => {
            const stopResult = await jettonMaster.send(
                user1.getSender(),
                { value: toNano('0.1') },
                "Stop"
            );

            expect(stopResult.transactions).toHaveTransaction({
                from: user1.address,
                to: jettonMaster.address,
                success: false,
            });
        });

        it('should reject transfers when stopped', async () => {
            // Stop the contract
            await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.1') },
                "Stop"
            );

            const transferAmount = toNano('100');

            // Get wallet addresses
            const user1WalletAddress = await jettonMaster.getGetWalletAddress(user1.address);

            const user1Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user1WalletAddress)
            );

            // Get initial balance
            const initialBalance = (await user1Wallet.getGetWalletData()).balance;

            // Try to transfer from user1 to user2
            const transferResult = await user1Wallet.send(
                user1.getSender(),
                { value: toNano('0.3') },
                {
                    $$type: 'TokenTransfer',
                    queryId: 4n,
                    amount: transferAmount,
                    destination: user2.address,
                    responseDestination: user1.address,
                    customPayload: null,
                    forwardTonAmount: 0n,
                    forwardPayload: beginCell().endCell().asSlice(),
                }
            );

            // Verify transfer was rejected by middleware
            expect(transferResult.transactions).toHaveTransaction({
                from: middleware.address,
                to: user1WalletAddress,
                success: true, // TransferRejected message processed successfully
            });

            // Check balance is restored
            const finalBalance = (await user1Wallet.getGetWalletData()).balance;
            expect(finalBalance).toBe(initialBalance);
        });

        it('should resume and allow transfers again', async () => {
            // Stop
            await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.1') },
                "Stop"
            );

            // Verify stopped
            expect(await middleware.getIsFrozen()).toBe(true);

            // Resume
            const resumeResult = await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.1') },
                "Resume"
            );

            expect(resumeResult.transactions).toHaveTransaction({
                from: deployer.address,
                to: jettonMaster.address,
                success: true,
            });

            // Verify resumed
            expect(await middleware.getIsFrozen()).toBe(false);

            // Now transfer should work
            const transferAmount = toNano('100');
            const user1WalletAddress = await jettonMaster.getGetWalletAddress(user1.address);
            const user2WalletAddress = await jettonMaster.getGetWalletAddress(user2.address);

            const user1Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user1WalletAddress)
            );

            await user1Wallet.send(
                user1.getSender(),
                { value: toNano('0.3') },
                {
                    $$type: 'TokenTransfer',
                    queryId: 5n,
                    amount: transferAmount,
                    destination: user2.address,
                    responseDestination: user1.address,
                    customPayload: null,
                    forwardTonAmount: 0n,
                    forwardPayload: beginCell().endCell().asSlice(),
                }
            );

            // Check transfer succeeded
            const user2Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user2WalletAddress)
            );
            const user2Balance = (await user2Wallet.getGetWalletData()).balance;
            expect(user2Balance).toBe(transferAmount);
        });
    });

    describe('Burn', () => {
        beforeEach(async () => {
            // Mint tokens to user1
            await jettonMaster.send(
                deployer.getSender(),
                { value: toNano('0.5') },
                {
                    $$type: 'Mint',
                    queryId: 1n,
                    amount: toNano('1000'),
                    receiver: user1.address,
                }
            );
        });

        it('should burn tokens', async () => {
            const burnAmount = toNano('200');
            const user1WalletAddress = await jettonMaster.getGetWalletAddress(user1.address);

            const user1Wallet = blockchain.openContract(
                JettonWallet.fromAddress(user1WalletAddress)
            );

            const burnResult = await user1Wallet.send(
                user1.getSender(),
                { value: toNano('0.1') },
                {
                    $$type: 'TokenBurn',
                    queryId: 6n,
                    amount: burnAmount,
                    responseDestination: user1.address,
                    customPayload: null,
                }
            );

            expect(burnResult.transactions).toHaveTransaction({
                from: user1.address,
                to: user1WalletAddress,
                success: true,
            });

            // Check wallet balance decreased
            const walletData = await user1Wallet.getGetWalletData();
            expect(walletData.balance).toBe(toNano('1000') - burnAmount);

            // Check total supply decreased
            const jettonData = await jettonMaster.getGetJettonData();
            expect(jettonData.totalSupply).toBe(toNano('1000') - burnAmount);
        });
    });
});
