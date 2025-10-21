import { Clarinet, Tx, Chain, Account, types } from 'https://deno.land/x/clarinet@v1.0.0/index.ts';
import { assertEquals } from 'https://deno.land/std@0.90.0/testing/asserts.ts';

const contractName = "member-governance";

Clarinet.test({
    name: "Bootstrap: Can add members and finalize",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        
        // Add first member
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(100)
            ], deployer.address)
        ]);
        block.receipts[0].result.expectOk().expectBool(true);
        
        // Add second member
        block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(200)
            ], deployer.address)
        ]);
        block.receipts[0].result.expectOk().expectBool(true);
        
        // Check members are added
        let call = chain.callReadOnlyFn(contractName, "is-member", [types.principal(wallet1.address)], deployer.address);
        call.result.expectBool(true);
        
        call = chain.callReadOnlyFn(contractName, "member-weight", [types.principal(wallet1.address)], deployer.address);
        call.result.expectUint(100);
        
        // Finalize bootstrap
        block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        block.receipts[0].result.expectOk().expectBool(true);
        
        // Check governance parameters
        call = chain.callReadOnlyFn(contractName, "get-governance-params", [], deployer.address);
        const params = call.result.expectTuple();
        assertEquals(params["total-weight"], types.uint(300));
        assertEquals(params["bootstrapped"], types.bool(true));
    }
});

Clarinet.test({
    name: "Bootstrap: Only deployer can add members",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        
        // Non-deployer tries to add member
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(100)
            ], wallet1.address)
        ]);
        block.receipts[0].result.expectErr().expectUint(1001); // ERR-NOT-MEMBER
    }
});

Clarinet.test({
    name: "Bootstrap: Cannot add members after finalization",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        
        // Add member and finalize
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(100)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        block.receipts[0].result.expectOk();
        block.receipts[1].result.expectOk();
        
        // Try to add another member after finalization
        block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(200)
            ], deployer.address)
        ]);
        block.receipts[0].result.expectErr().expectUint(1007); // ERR-BOOTSTRAP-CLOSED
    }
});

Clarinet.test({
    name: "Proposals: Can create and vote on proposal",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        
        // Bootstrap members
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(100)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(200)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create proposal to update voting period (action kind 1)
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Update voting period"),
                types.ascii("Increase voting period to 2000 blocks"), 
                types.uint(1), // action kind: update voting-period
                types.none(),
                types.some(types.uint(2000))
            ], wallet1.address)
        ]);
        block.receipts[0].result.expectOk().expectUint(1);
        
        // Check proposal was created
        let call = chain.callReadOnlyFn(contractName, "get-proposal", [types.uint(1)], deployer.address);
        const proposal = call.result.expectSome().expectTuple();
        assertEquals(proposal["proposer"], types.principal(wallet1.address));
        assertEquals(proposal["action-kind"], types.uint(1));
        
        // Advance blockchain to voting period
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        // Vote on proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [
                types.uint(1),
                types.uint(1) // vote for
            ], wallet1.address),
            Tx.contractCall(contractName, "vote", [
                types.uint(1),
                types.uint(1) // vote for
            ], wallet2.address)
        ]);
        block.receipts[0].result.expectOk();
        block.receipts[1].result.expectOk();
        
        // Check vote receipts
        call = chain.callReadOnlyFn(contractName, "get-receipt", [types.uint(1), types.principal(wallet1.address)], deployer.address);
        const receipt = call.result.expectSome().expectTuple();
        assertEquals(receipt["voted"], types.bool(true));
        assertEquals(receipt["support"], types.uint(1));
        assertEquals(receipt["weight"], types.uint(100));
    }
});

Clarinet.test({
    name: "Proposals: Cannot vote outside voting window",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        
        // Bootstrap
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(100)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Test proposal"),
                types.ascii("Test description"), 
                types.uint(1),
                types.none(),
                types.some(types.uint(2000))
            ], wallet1.address)
        ]);
        
        // Try to vote before voting period starts
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [
                types.uint(1),
                types.uint(1)
            ], wallet1.address)
        ]);
        block.receipts[0].result.expectErr().expectUint(1003); // ERR-NOT-IN-WINDOW
    }
});

Clarinet.test({
    name: "Proposals: Cannot double vote",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        
        // Bootstrap
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(100)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Test proposal"),
                types.ascii("Test description"), 
                types.uint(1),
                types.none(),
                types.some(types.uint(2000))
            ], wallet1.address)
        ]);
        
        // Advance to voting period
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        // Vote once
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [
                types.uint(1),
                types.uint(1)
            ], wallet1.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Try to vote again
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [
                types.uint(1),
                types.uint(0) // vote against
            ], wallet1.address)
        ]);
        block.receipts[0].result.expectErr().expectUint(1002); // ERR-ALREADY-VOTED
    }
});

Clarinet.test({
    name: "Delegation: Can delegate and vote on behalf",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        const wallet3 = accounts.get("wallet_3")!;
        
        // Bootstrap members
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(100)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(200)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet3.address), 
                types.uint(150)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Test delegation"),
                types.ascii("Test description"), 
                types.uint(2), // update quorum
                types.none(),
                types.some(types.uint(3000))
            ], wallet1.address)
        ]);
        
        // wallet2 delegates to wallet1 for this proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "delegate", [
                types.uint(1),
                types.principal(wallet1.address)
            ], wallet2.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Check delegation
        let call = chain.callReadOnlyFn(contractName, "get-delegation", [
            types.uint(1), 
            types.principal(wallet2.address)
        ], deployer.address);
        call.result.expectSome().expectPrincipal(wallet1.address);
        
        // Advance to voting period
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        // wallet1 votes as delegate for wallet2
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote-as", [
                types.uint(1),
                types.uint(1), // vote for
                types.list([types.principal(wallet2.address)])
            ], wallet1.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Check that wallet2's vote was recorded
        call = chain.callReadOnlyFn(contractName, "get-receipt", [
            types.uint(1), 
            types.principal(wallet2.address)
        ], deployer.address);
        const receipt = call.result.expectSome().expectTuple();
        assertEquals(receipt["voted"], types.bool(true));
    }
});

Clarinet.test({
    name: "Queue and Execute: Full proposal lifecycle",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        
        // Bootstrap with sufficient voting weight to meet quorum (20% = 2000 bps)
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(5000) // 50% of total
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(5000) // 50% of total  
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create proposal to update voting period
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Update voting period"),
                types.ascii("Change voting period to 2000 blocks"), 
                types.uint(1), // update voting-period
                types.none(),
                types.some(types.uint(2000))
            ], wallet1.address)
        ]);
        
        // Advance to voting period
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        // Both members vote in favor (total = 10000, quorum = 2000, both vote for = 10000)
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [types.uint(1), types.uint(1)], wallet1.address),
            Tx.contractCall(contractName, "vote", [types.uint(1), types.uint(1)], wallet2.address)
        ]);
        
        // Advance to end of voting period
        chain.mineEmptyBlockUntil(chain.blockHeight + 1440 + 1);
        
        // Queue the proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "queue", [types.uint(1)], wallet1.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Check proposal is queued
        let call = chain.callReadOnlyFn(contractName, "get-proposal", [types.uint(1)], deployer.address);
        const proposal = call.result.expectSome().expectTuple();
        assertEquals(proposal["eta"].expectSome().expectUint(chain.blockHeight + 1440), true);
        
        // Advance to execution time
        chain.mineEmptyBlockUntil(chain.blockHeight + 1440 + 1);
        
        // Execute the proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "execute", [types.uint(1)], wallet1.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Check that voting period was updated
        call = chain.callReadOnlyFn(contractName, "get-governance-params", [], deployer.address);
        const params = call.result.expectTuple();
        assertEquals(params["voting-period"], types.uint(2000));
        
        // Check proposal is marked as executed
        call = chain.callReadOnlyFn(contractName, "get-proposal", [types.uint(1)], deployer.address);
        const updatedProposal = call.result.expectSome().expectTuple();
        assertEquals(updatedProposal["executed"], types.bool(true));
    }
});

Clarinet.test({
    name: "Queue: Fails without quorum",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        
        // Bootstrap
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(1000) // 10% of total
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet2.address), 
                types.uint(9000) // 90% of total
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Test proposal"),
                types.ascii("Test description"), 
                types.uint(1),
                types.none(),
                types.some(types.uint(2000))
            ], wallet1.address)
        ]);
        
        // Advance to voting period
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        // Only wallet1 votes (1000 votes, but need 2000 for quorum)
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [types.uint(1), types.uint(1)], wallet1.address)
        ]);
        
        // Advance to end of voting period  
        chain.mineEmptyBlockUntil(chain.blockHeight + 1440 + 1);
        
        // Try to queue - should fail due to insufficient quorum
        block = chain.mineBlock([
            Tx.contractCall(contractName, "queue", [types.uint(1)], wallet1.address)
        ]);
        block.receipts[0].result.expectErr().expectUint(1004); // ERR-NO-QUORUM
    }
});

Clarinet.test({
    name: "Execute: Cannot execute before timelock",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        
        // Bootstrap
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(10000)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Create, vote, and queue proposal
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Test proposal"),
                types.ascii("Test description"), 
                types.uint(1),
                types.none(),
                types.some(types.uint(2000))
            ], wallet1.address)
        ]);
        
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [types.uint(1), types.uint(1)], wallet1.address)
        ]);
        
        chain.mineEmptyBlockUntil(chain.blockHeight + 1440 + 1);
        
        block = chain.mineBlock([
            Tx.contractCall(contractName, "queue", [types.uint(1)], wallet1.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Try to execute immediately (before timelock expires)
        block = chain.mineBlock([
            Tx.contractCall(contractName, "execute", [types.uint(1)], wallet1.address)
        ]);
        block.receipts[0].result.expectErr().expectUint(1006); // ERR-TIMELOCK
    }
});

Clarinet.test({
    name: "Member Management: Add and remove members via governance",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get("deployer")!;
        const wallet1 = accounts.get("wallet_1")!;
        const wallet2 = accounts.get("wallet_2")!;
        const wallet3 = accounts.get("wallet_3")!;
        
        // Bootstrap
        let block = chain.mineBlock([
            Tx.contractCall(contractName, "bootstrap-add-member", [
                types.principal(wallet1.address), 
                types.uint(10000)
            ], deployer.address),
            Tx.contractCall(contractName, "bootstrap-finalize", [], deployer.address)
        ]);
        
        // Proposal to add wallet2 as member (action kind 5)
        block = chain.mineBlock([
            Tx.contractCall(contractName, "propose", [
                types.ascii("Add new member"),
                types.ascii("Add wallet2 as governance member"), 
                types.uint(5), // add member
                types.some(types.principal(wallet2.address)),
                types.some(types.uint(5000))
            ], wallet1.address)
        ]);
        
        // Vote, queue, and execute
        chain.mineEmptyBlockUntil(chain.blockHeight + 144 + 1);
        
        block = chain.mineBlock([
            Tx.contractCall(contractName, "vote", [types.uint(1), types.uint(1)], wallet1.address)
        ]);
        
        chain.mineEmptyBlockUntil(chain.blockHeight + 1440 + 1);
        
        block = chain.mineBlock([
            Tx.contractCall(contractName, "queue", [types.uint(1)], wallet1.address)
        ]);
        
        chain.mineEmptyBlockUntil(chain.blockHeight + 1440 + 1);
        
        block = chain.mineBlock([
            Tx.contractCall(contractName, "execute", [types.uint(1)], wallet1.address)
        ]);
        block.receipts[0].result.expectOk();
        
        // Check wallet2 is now a member
        let call = chain.callReadOnlyFn(contractName, "is-member", [types.principal(wallet2.address)], deployer.address);
        call.result.expectBool(true);
        
        call = chain.callReadOnlyFn(contractName, "member-weight", [types.principal(wallet2.address)], deployer.address);
        call.result.expectUint(5000);
        
        // Check total weight updated
        call = chain.callReadOnlyFn(contractName, "get-governance-params", [], deployer.address);
        const params = call.result.expectTuple();
        assertEquals(params["total-weight"], types.uint(15000));
    }
});
