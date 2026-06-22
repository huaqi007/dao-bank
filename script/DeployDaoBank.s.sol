// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Script, console} from "forge-std/Script.sol";
import {VoteToken} from "../src/VoteToken.sol";
import {Bank} from "../src/Bank.sol";
import {Gov} from "../src/Gov.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";
import {IVotes} from "@openzeppelin/contracts/governance/utils/IVotes.sol";

/**
 * @title DeployDaoBank
 * @notice Deploy the full DAO Bank governance system.
 *
 * Deployment order:
 *   1. VoteToken — mint initial supply to deployer
 *   2. TimelockController — deployer as initial proposer/executor/admin
 *   3. Gov — governance contract using VoteToken and Timelock
 *   4. Grant Timelock roles to Gov, revoke from deployer
 *   5. Bank — Timelock as owner
 *   6. Token sale — setSaleConfig + transfer sale reserve to VoteToken contract
 *
 * Usage:
 *   forge script script/DeployDaoBank.s.sol --broadcast --rpc-url <RPC_URL>
 */
contract DeployDaoBank is Script {
    // --- Configurable Parameters ---
    uint256 constant INITIAL_SUPPLY = 1_000_000e18;
    uint48 constant VOTING_DELAY = 7200; // ~1 day in blocks (12s/block)
    uint32 constant VOTING_PERIOD = 50400; // ~1 week in blocks
    uint256 constant PROPOSAL_THRESHOLD = 10_000e18; // 10k tokens
    uint256 constant QUORUM_NUMERATOR = 4; // 4%
    uint256 constant TIMELOCK_MIN_DELAY = 2 days;

    // Token sale
    uint256 constant TOKEN_PRICE = 1000e18; // 1000 tokens per 1 ETH
    uint256 constant SALE_RESERVE = 500_000e18; // 500k tokens for public sale

    function run() public {
        vm.startBroadcast();

        // 1. Deploy VoteToken
        VoteToken token = new VoteToken("VoteToken", "VOTE", INITIAL_SUPPLY);
        console.log("VoteToken deployed at:", address(token));

        // 2. Deploy TimelockController with deployer as admin
        address[] memory proposers = new address[](1);
        proposers[0] = msg.sender;
        address[] memory executors = new address[](1);
        executors[0] = msg.sender;

        TimelockController timelock = new TimelockController(
            TIMELOCK_MIN_DELAY,
            proposers,
            executors,
            msg.sender
        );
        console.log("TimelockController deployed at:", address(timelock));

        // 3. Deploy Gov
        Gov gov = new Gov(
            IVotes(address(token)),
            timelock,
            VOTING_DELAY,
            VOTING_PERIOD,
            PROPOSAL_THRESHOLD,
            QUORUM_NUMERATOR
        );
        console.log("Gov deployed at:", address(gov));

        // 4. Grant Timelock roles to Gov, then revoke from deployer
        bytes32 proposerRole = timelock.PROPOSER_ROLE();
        bytes32 executorRole = timelock.EXECUTOR_ROLE();
        bytes32 cancellerRole = timelock.CANCELLER_ROLE();

        timelock.grantRole(proposerRole, address(gov));
        timelock.grantRole(executorRole, address(gov));
        timelock.grantRole(cancellerRole, address(gov));

        timelock.revokeRole(proposerRole, msg.sender);
        timelock.revokeRole(executorRole, msg.sender);
        timelock.revokeRole(cancellerRole, msg.sender);

        console.log("Timelock roles configured");

        // 5. Deploy Bank — Timelock is the owner
        Bank bank = new Bank(address(timelock));
        console.log("Bank deployed at:", address(bank));

        // 6. Configure token sale: users buy VOTE with ETH → ETH enters Bank
        token.setSaleConfig(address(bank), TOKEN_PRICE);
        token.transfer(address(token), SALE_RESERVE);
        console.log("Token sale configured: %s tokens at %s per ETH", SALE_RESERVE, TOKEN_PRICE);
        console.log("Sale reserve funded: %s tokens", token.balanceOf(address(token)));

        vm.stopBroadcast();

        // --- Log Summary ---
        console.log("\n=== Deployment Summary ===");
        console.log("Token:", address(token));
        console.log("Timelock:", address(timelock));
        console.log("Governor:", address(gov));
        console.log("Bank:", address(bank));
        console.log("Bank owner:", bank.owner());
        console.log("Token price:", TOKEN_PRICE);
        console.log("Sale reserve:", SALE_RESERVE);
        console.log("Gov proposer role on Timelock:", timelock.hasRole(proposerRole, address(gov)));
    }
}
