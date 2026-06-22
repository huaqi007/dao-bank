// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Test, console} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {VoteToken} from "../src/VoteToken.sol";
import {Bank} from "../src/Bank.sol";
import {Gov} from "../src/Gov.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IGovernor} from "@openzeppelin/contracts/governance/IGovernor.sol";
import {IVotes} from "@openzeppelin/contracts/governance/utils/IVotes.sol";

/**
 * @title DaoBankTest
 * @notice Full integration test for the DAO Bank governance system.
 *
 * Flow tested:
 *   1. Contract deployment & role setup
 *   2. Token delegation & voting power verification
 *   3. Proposal creation
 *   4. Voting (For / Against / Abstain)
 *   5. Queue (after voting ends)
 *   6. Execute (after timelock delay)
 *   7. Fund transfer verification
 */
contract DaoBankTest is Test {
    // --- Contracts ---
    VoteToken public token;
    TimelockController public timelock;
    Gov public gov;
    Bank public bank;

    // --- Test addresses ---
    address public deployer;
    address public proposer;
    address public voter1;
    address public voter2;
    address public voter3;
    address public recipient;

    // --- Constants ---
    uint256 constant INITIAL_SUPPLY = 1_000_000e18; // 1 million tokens
    uint256 constant PROPOSER_TOKENS = 20_000e18; // 2% of supply
    uint256 constant VOTER1_TOKENS = 300_000e18; // 30% of supply
    uint256 constant VOTER2_TOKENS = 200_000e18; // 20% of supply
    uint256 constant VOTER3_TOKENS = 50_000e18; // 5% of supply
    uint256 constant WITHDRAW_AMOUNT = 30 ether;

    // Token sale parameters
    uint256 constant TOKEN_PRICE = 1000e18; // 1000 tokens per 1 ETH
    // Total tokens reserved for public sale
    uint256 constant SALE_RESERVE = VOTER1_TOKENS + VOTER2_TOKENS + VOTER3_TOKENS; // 550k
    // ETH needed by each voter
    uint256 constant VOTER1_ETH = VOTER1_TOKENS / (TOKEN_PRICE / 1 ether); // 300 ETH
    uint256 constant VOTER2_ETH = VOTER2_TOKENS / (TOKEN_PRICE / 1 ether); // 200 ETH
    uint256 constant VOTER3_ETH = VOTER3_TOKENS / (TOKEN_PRICE / 1 ether); // 50 ETH

    // Governance parameters
    uint48 constant VOTING_DELAY = 1; // 1 block
    uint32 constant VOTING_PERIOD = 100; // 100 blocks
    uint256 constant PROPOSAL_THRESHOLD = 10_000e18; // 1% of supply
    uint256 constant QUORUM_NUMERATOR = 4; // 4% quorum
    uint256 constant TIMELOCK_MIN_DELAY = 1 seconds;

    /// @notice Deploy all contracts and set up roles & initial state.
    function setUp() public {
        deployer = address(this);
        proposer = makeAddr("proposer");
        voter1 = makeAddr("voter1");
        voter2 = makeAddr("voter2");
        voter3 = makeAddr("voter3");
        recipient = makeAddr("recipient");

        // 1. Deploy token — mint all to deployer first
        token = new VoteToken("VoteToken", "VOTE", INITIAL_SUPPLY);

        // 2. Deploy TimelockController
        //    proposers: [deployer] (temp, will grant to Gov and revoke deployer)
        //    executors: [deployer] (temp)
        //    admin: deployer
        address[] memory proposers = new address[](1);
        proposers[0] = deployer;
        address[] memory executors = new address[](1);
        executors[0] = deployer;
        timelock = new TimelockController(
            TIMELOCK_MIN_DELAY,
            proposers,
            executors,
            deployer
        );

        // 3. Deploy Gov
        gov = new Gov(
            IVotes(address(token)),
            timelock,
            VOTING_DELAY,
            VOTING_PERIOD,
            PROPOSAL_THRESHOLD,
            QUORUM_NUMERATOR
        );

        // 4. Grant Timelock roles to Gov, revoke from deployer
        bytes32 proposerRole = timelock.PROPOSER_ROLE();
        bytes32 executorRole = timelock.EXECUTOR_ROLE();
        bytes32 cancellerRole = timelock.CANCELLER_ROLE();

        timelock.grantRole(proposerRole, address(gov));
        timelock.grantRole(executorRole, address(gov));
        timelock.grantRole(cancellerRole, address(gov));

        timelock.revokeRole(proposerRole, deployer);
        timelock.revokeRole(executorRole, deployer);
        timelock.revokeRole(cancellerRole, deployer);

        // 5. Deploy Bank — Timelock is the owner (DAO controls withdrawals)
        bank = new Bank(address(timelock));

        // 6. Configure token sale: ETH purchases → Bank (DAO treasury)
        token.setSaleConfig(address(bank), TOKEN_PRICE);
        // Transfer sale reserve tokens to the VoteToken contract itself
        token.transfer(address(token), SALE_RESERVE);
        assertEq(token.balanceOf(address(token)), SALE_RESERVE);

        // 7. Distribute tokens & delegate voting power.
        //    Voters buy tokens with ETH → ETH flows into Bank.
        _distributeTokens();

        // 8. Advance block so delegation checkpoints are in a past block.
        //    The Governor looks up votes at `clock() - 1`, so the current
        //    block's delegations would show 0 past votes otherwise.
        vm.roll(block.number + 1);
    }

    /// @notice Transfer tokens to proposer; voters purchase tokens via buy().
    function _distributeTokens() internal {
        // Proposer gets tokens directly from deployer (e.g., team allocation)
        token.transfer(proposer, PROPOSER_TOKENS);
        vm.prank(proposer);
        token.delegate(proposer);

        // --- Voters purchase tokens with ETH ---
        // Give each voter ETH, then they call buy().
        // The ETH is forwarded to the Bank, funding the DAO treasury.

        // Voter1 buys 300k tokens with 300 ETH
        vm.deal(voter1, VOTER1_ETH);
        vm.prank(voter1);
        token.buy{value: VOTER1_ETH}();
        vm.prank(voter1);
        token.delegate(voter1);

        // Voter2 buys 200k tokens with 200 ETH
        vm.deal(voter2, VOTER2_ETH);
        vm.prank(voter2);
        token.buy{value: VOTER2_ETH}();
        vm.prank(voter2);
        token.delegate(voter2);

        // Voter3 buys 50k tokens with 50 ETH
        vm.deal(voter3, VOTER3_ETH);
        vm.prank(voter3);
        token.buy{value: VOTER3_ETH}();
        vm.prank(voter3);
        token.delegate(voter3);
    }

    // ==================== Deployment Tests ====================

    /// @notice Verify all contracts are deployed with correct initial state.
    function test_InitialState() public view {
        // Token
        assertEq(token.name(), "VoteToken");
        assertEq(token.symbol(), "VOTE");
        assertEq(token.totalSupply(), INITIAL_SUPPLY);

        // Bank — funded by token purchases (550 ETH from voter buys)
        uint256 expectedBankBalance = VOTER1_ETH + VOTER2_ETH + VOTER3_ETH;
        assertEq(bank.owner(), address(timelock));
        assertEq(bank.getBalance(), expectedBankBalance);

        // Gov
        assertEq(gov.votingDelay(), VOTING_DELAY);
        assertEq(gov.votingPeriod(), VOTING_PERIOD);
        assertEq(gov.proposalThreshold(), PROPOSAL_THRESHOLD);
        // quorum() calls getPastTotalSupply which needs a past timepoint
        assertEq(gov.quorum(block.number - 1), (INITIAL_SUPPLY * QUORUM_NUMERATOR) / 100);

        // Timelock
        assertEq(timelock.getMinDelay(), TIMELOCK_MIN_DELAY);
        assertTrue(
            timelock.hasRole(timelock.PROPOSER_ROLE(), address(gov))
        );
        assertTrue(
            timelock.hasRole(timelock.EXECUTOR_ROLE(), address(gov))
        );
    }

    /// @notice Verify token delegation produces correct voting power.
    function test_DelegationAndVotingPower() public view {
        assertEq(token.getVotes(proposer), PROPOSER_TOKENS);
        assertEq(token.getVotes(voter1), VOTER1_TOKENS);
        assertEq(token.getVotes(voter2), VOTER2_TOKENS);
        assertEq(token.getVotes(voter3), VOTER3_TOKENS);

        // Total delegated = sum of all delegated tokens
        uint256 totalDelegated = PROPOSER_TOKENS
            + VOTER1_TOKENS
            + VOTER2_TOKENS
            + VOTER3_TOKENS;
        // Also includes deployer balance (not delegated)
        uint256 deployerBalance = INITIAL_SUPPLY - totalDelegated;
        assertEq(token.balanceOf(deployer), deployerBalance);
        // Deployer didn't delegate, so votes = 0
        assertEq(token.getVotes(deployer), 0);
    }

    /// @notice Verify non-owner cannot call Bank.withdraw().
    function test_BankWithdrawUnauthorized_Revert() public {
        vm.prank(voter1);
        vm.expectRevert(); // Ownable: caller is not the owner
        bank.withdraw(voter1, 1 ether);
    }

    // ==================== Full Governance Flow ====================

    /// @notice Complete end-to-end test: propose → vote → queue → execute → verify.
    function test_FullProposalFlow_WithdrawFromBank() public {
        // ---- Step 1: Create Proposal ----
        address[] memory targets = new address[](1);
        targets[0] = address(bank);

        uint256[] memory values = new uint256[](1);
        values[0] = 0; // No ETH sent with the call

        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            WITHDRAW_AMOUNT
        );

        string memory description = "Proposal #1: Withdraw 30 ETH from Bank to recipient";

        vm.prank(proposer);
        uint256 proposalId = gov.propose(targets, values, calldatas, description);

        // Verify proposal created
        assertEq(uint256(gov.state(proposalId)), uint256(IGovernor.ProposalState.Pending));
        assertEq(gov.proposalProposer(proposalId), proposer);

        // ---- Step 2: Voting ----
        uint256 snapshotBlock = gov.proposalSnapshot(proposalId);

        // Warp past voting delay so voting becomes active
        vm.roll(snapshotBlock + 1);

        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Active)
        );

        // Voter1 votes FOR (30% of supply — enough alone to pass quorum at 4%)
        vm.prank(voter1);
        gov.castVote(proposalId, 1); // 1 = For

        // Voter2 votes FOR (20% of supply)
        vm.prank(voter2);
        gov.castVote(proposalId, 1); // 1 = For

        // Voter3 votes AGAINST (5% of supply)
        vm.prank(voter3);
        gov.castVote(proposalId, 0); // 0 = Against

        // Verify voting records
        assertTrue(gov.hasVoted(proposalId, voter1));
        assertTrue(gov.hasVoted(proposalId, voter2));
        assertTrue(gov.hasVoted(proposalId, voter3));
        assertFalse(gov.hasVoted(proposalId, proposer));

        // Check vote counts
        (uint256 againstVotes, uint256 forVotes, uint256 abstainVotes) = gov
            .proposalVotes(proposalId);
        assertEq(forVotes, VOTER1_TOKENS + VOTER2_TOKENS); // 500k
        assertEq(againstVotes, VOTER3_TOKENS); // 50k
        assertEq(abstainVotes, 0);

        // ---- Step 3: Warp past voting period ----
        uint256 deadline = gov.proposalDeadline(proposalId);
        vm.roll(deadline + 1);

        // Proposal should now be Succeeded
        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Succeeded)
        );

        // ---- Step 4: Queue the proposal ----
        bytes32 descriptionHash = keccak256(bytes(description));
        gov.queue(targets, values, calldatas, descriptionHash);

        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Queued)
        );

        // ---- Step 5: Wait for timelock delay ----
        uint256 eta = gov.proposalEta(proposalId);
        vm.warp(eta + 1);

        // ---- Step 6: Execute ----
        uint256 recipientBalanceBefore = recipient.balance;
        uint256 bankBalanceBefore = address(bank).balance;

        gov.execute(targets, values, calldatas, descriptionHash);

        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Executed)
        );

        // ---- Step 7: Verify ----
        assertEq(recipient.balance - recipientBalanceBefore, WITHDRAW_AMOUNT);
        assertEq(
            address(bank).balance,
            bankBalanceBefore - WITHDRAW_AMOUNT
        );
        assertEq(bank.getBalance(), bankBalanceBefore - WITHDRAW_AMOUNT);
    }

    /// @notice Test that a proposal is Defeated when Against > For.
    function test_ProposalDefeated_NotEnoughForVotes() public {
        address[] memory targets = new address[](1);
        targets[0] = address(bank);

        uint256[] memory values = new uint256[](1);
        values[0] = 0;

        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            WITHDRAW_AMOUNT
        );

        string memory description = "Proposal: Should be defeated";

        vm.prank(proposer);
        uint256 proposalId = gov.propose(targets, values, calldatas, description);

        uint256 snapshotBlock = gov.proposalSnapshot(proposalId);
        vm.roll(snapshotBlock + 1);

        // Voter2 votes Against (20%), Voter1 votes For (30%)
        // But Voter3 also votes Against (5%), total Against = 25% < For = 30%
        // Let's make it so Against > For:
        // Voter1 (30%) votes Against
        // Voter2 (20%) votes For
        // Voter3 (5%) votes Against
        // Total: Against = 35%, For = 20% → Defeated

        vm.prank(voter1);
        gov.castVote(proposalId, 0); // Against

        vm.prank(voter2);
        gov.castVote(proposalId, 1); // For

        vm.prank(voter3);
        gov.castVote(proposalId, 0); // Against

        uint256 deadline = gov.proposalDeadline(proposalId);
        vm.roll(deadline + 1);

        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Defeated)
        );
    }

    /// @notice Test that a proposal fails when quorum is not reached.
    function test_ProposalDefeated_QuorumNotReached() public {
        address[] memory targets = new address[](1);
        targets[0] = address(bank);

        uint256[] memory values = new uint256[](1);
        values[0] = 0;

        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            1 ether
        );

        string memory description = "Proposal: Quorum not reached";

        vm.prank(proposer);
        uint256 proposalId = gov.propose(targets, values, calldatas, description);

        uint256 snapshotBlock = gov.proposalSnapshot(proposalId);
        vm.roll(snapshotBlock + 1);

        // Only proposer votes (2% of supply) — below 4% quorum
        vm.prank(proposer);
        gov.castVote(proposalId, 1); // For

        uint256 deadline = gov.proposalDeadline(proposalId);
        vm.roll(deadline + 1);

        // Should be Defeated because quorum not reached
        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Defeated)
        );
    }

    /// @notice Test that vote abstention works correctly.
    function test_VoteAbstain() public {
        address[] memory targets = new address[](1);
        targets[0] = address(bank);

        uint256[] memory values = new uint256[](1);
        values[0] = 0;

        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            1 ether
        );

        string memory description = "Proposal: Testing abstain";

        vm.prank(proposer);
        uint256 proposalId = gov.propose(targets, values, calldatas, description);

        uint256 snapshotBlock = gov.proposalSnapshot(proposalId);
        vm.roll(snapshotBlock + 1);

        // Voter1 votes Abstain
        vm.prank(voter1);
        gov.castVote(proposalId, 2); // 2 = Abstain

        // Voter2 votes For
        vm.prank(voter2);
        gov.castVote(proposalId, 1); // For

        uint256 deadline = gov.proposalDeadline(proposalId);
        vm.roll(deadline + 1);

        // For (20%) + Abstain (30%) count toward quorum = 50% > 4%
        // For votes (20%) > Against (0%) → Succeeded
        assertEq(
            uint256(gov.state(proposalId)),
            uint256(IGovernor.ProposalState.Succeeded)
        );

        (, , uint256 abstainVotes) = gov.proposalVotes(proposalId);
        assertEq(abstainVotes, VOTER1_TOKENS);
    }

    /// @notice Test multiple proposals (proposal ID sequencing).
    function test_MultipleProposals() public {
        // Proposal 1
        address[] memory targets = new address[](1);
        targets[0] = address(bank);
        uint256[] memory values = new uint256[](1);
        values[0] = 0;
        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            1 ether
        );

        string memory desc1 = "Proposal 1";
        vm.prank(proposer);
        uint256 pid1 = gov.propose(targets, values, calldatas, desc1);

        string memory desc2 = "Proposal 2";
        vm.prank(proposer);
        uint256 pid2 = gov.propose(targets, values, calldatas, desc2);

        // Proposal IDs should be different
        assertTrue(pid1 != pid2);
        assertEq(gov.proposalProposer(pid1), proposer);
        assertEq(gov.proposalProposer(pid2), proposer);
    }

    /// @notice Test that only a holder with enough tokens can create a proposal.
    function test_ProposalCreation_InsufficientTokens_Revert() public {
        // Give a small holder just 1 token (below threshold of 10,000)
        address smallHolder = makeAddr("smallHolder");
        token.transfer(smallHolder, 1e18);
        vm.prank(smallHolder);
        token.delegate(smallHolder);

        // Advance block so the delegation is in a past checkpoint
        vm.roll(block.number + 1);

        address[] memory targets = new address[](1);
        targets[0] = address(bank);
        uint256[] memory values = new uint256[](1);
        values[0] = 0;
        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            1 ether
        );

        vm.prank(smallHolder);
        // The Governor checks votes at clock() - 1, so we expect 1e18 votes
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovernor.GovernorInsufficientProposerVotes.selector,
                smallHolder,
                1e18,
                PROPOSAL_THRESHOLD
            )
        );
        gov.propose(targets, values, calldatas, "Should revert");
    }

    /// @notice Test that a voter cannot vote twice on the same proposal.
    function test_DoubleVote_Revert() public {
        address[] memory targets = new address[](1);
        targets[0] = address(bank);
        uint256[] memory values = new uint256[](1);
        values[0] = 0;
        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = abi.encodeWithSelector(
            Bank.withdraw.selector,
            recipient,
            1 ether
        );

        vm.prank(proposer);
        uint256 proposalId = gov.propose(
            targets,
            values,
            calldatas,
            "Test double vote"
        );

        uint256 snapshotBlock = gov.proposalSnapshot(proposalId);
        vm.roll(snapshotBlock + 1);

        vm.prank(voter1);
        gov.castVote(proposalId, 1); // First vote

        vm.prank(voter1);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovernor.GovernorAlreadyCastVote.selector,
                voter1
            )
        );
        gov.castVote(proposalId, 1); // Second vote should revert
    }

    /// @notice Test that the Bank balance checks work correctly in withdraw.
    function test_BankWithdrawInsufficientBalance_Revert() public {
        // Direct call to Bank as Timelock (simulating what proposal execution does)
        // Over-withdraw should revert
        uint256 totalBalance = bank.getBalance();
        vm.prank(address(timelock));
        vm.expectRevert("Bank: insufficient balance");
        bank.withdraw(recipient, totalBalance + 1 ether);
    }

    // ==================== Buy (ETH → Token) Tests ====================

    /// @notice Verify buying tokens with ETH transfers correct amounts
    ///         and forwards ETH to the Bank.
    function test_BuyTokens() public {
        // Top up the sale reserve (the setUp reserve was sold to voters 1-3)
        token.transfer(address(token), 20_000e18);

        address buyer = makeAddr("buyer");
        uint256 buyEth = 10 ether;
        uint256 expectedTokens = (buyEth * TOKEN_PRICE) / 1 ether; // 10,000 tokens

        uint256 bankBalanceBefore = bank.getBalance();
        uint256 reserveBefore = token.balanceOf(address(token));

        vm.deal(buyer, buyEth);
        vm.prank(buyer);
        uint256 received = token.buy{value: buyEth}();

        // Verify token amount
        assertEq(received, expectedTokens);
        assertEq(token.balanceOf(buyer), expectedTokens);
        // Verify sale reserve decreased
        assertEq(token.balanceOf(address(token)), reserveBefore - expectedTokens);
        // Verify ETH forwarded to Bank
        assertEq(bank.getBalance(), bankBalanceBefore + buyEth);
    }

    /// @notice Delegating after buying should activate voting power.
    function test_BuyTokens_ThenDelegate() public {
        // Top up the sale reserve
        token.transfer(address(token), 10_000e18);

        address buyer = makeAddr("buyer");
        uint256 buyEth = 5 ether;
        uint256 expectedTokens = (buyEth * TOKEN_PRICE) / 1 ether;

        vm.deal(buyer, buyEth);
        vm.prank(buyer);
        token.buy{value: buyEth}();

        // Before delegation, votes should be 0
        assertEq(token.getVotes(buyer), 0);

        // Delegate to self
        vm.prank(buyer);
        token.delegate(buyer);

        // Advance block so checkpoint settles
        vm.roll(block.number + 1);

        assertEq(token.getVotes(buyer), expectedTokens);
        assertEq(token.balanceOf(buyer), expectedTokens);
    }

    /// @notice Buying with 0 ETH should revert.
    function test_BuyTokens_ZeroETH_Revert() public {
        vm.expectRevert("Buy: must send ETH");
        token.buy{value: 0}();
    }

    /// @notice Buying more tokens than the reserve holds should revert.
    function test_BuyTokens_InsufficientReserve_Revert() public {
        address whale = makeAddr("whale");
        uint256 reserveSize = token.balanceOf(address(token));
        // Calculate ETH needed to buy entire reserve + 1 more token
        uint256 whaleEth = ((reserveSize + 1 ether) * 1 ether) / TOKEN_PRICE + 1 ether;

        vm.deal(whale, whaleEth);
        vm.prank(whale);
        vm.expectRevert("Buy: insufficient reserve");
        token.buy{value: whaleEth}();
    }
}
