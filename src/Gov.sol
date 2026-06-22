// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Governor} from "@openzeppelin/contracts/governance/Governor.sol";
import {GovernorCountingSimple} from "@openzeppelin/contracts/governance/extensions/GovernorCountingSimple.sol";
import {GovernorVotes} from "@openzeppelin/contracts/governance/extensions/GovernorVotes.sol";
import {GovernorVotesQuorumFraction} from "@openzeppelin/contracts/governance/extensions/GovernorVotesQuorumFraction.sol";
import {GovernorTimelockControl} from "@openzeppelin/contracts/governance/extensions/GovernorTimelockControl.sol";
import {GovernorSettings} from "@openzeppelin/contracts/governance/extensions/GovernorSettings.sol";
import {IVotes} from "@openzeppelin/contracts/governance/utils/IVotes.sol";
import {TimelockController} from "@openzeppelin/contracts/governance/TimelockController.sol";

/**
 * @title Gov
 * @notice DAO Governor that uses VoteToken to manage the Bank through proposals.
 * @dev Inherits the full OZ Governor suite:
 *      - GovernorCountingSimple: For / Against / Abstain voting.
 *      - GovernorVotes: Voting power from VoteToken (IVotes).
 *      - GovernorVotesQuorumFraction: Quorum as % of total token supply.
 *      - GovernorTimelockControl: Execution delayed through TimelockController.
 *      - GovernorSettings: Configurable voting delay, period, and threshold.
 *
 *      The TimelockController owns the Bank. The Gov contract is the proposer
 *      on the Timelock. Successful proposals execute through the Timelock.
 */
contract Gov is
    Governor,
    GovernorCountingSimple,
    GovernorVotes,
    GovernorVotesQuorumFraction,
    GovernorTimelockControl,
    GovernorSettings
{
    /**
     * @param token_ The VoteToken (must implement IVotes).
     * @param timelock_ The TimelockController that executes proposals.
     * @param initialVotingDelay_ Blocks before voting starts (e.g., 1 block = ~12s).
     * @param initialVotingPeriod_ Blocks for the voting window (e.g., 50400 blocks ≈ 1 week).
     * @param initialProposalThreshold_ Tokens required to create a proposal (absolute amount in wei).
     * @param quorumNumerator_ Quorum as numerator/100 (e.g., 4 = 4% of total supply).
     */
    constructor(
        IVotes token_,
        TimelockController timelock_,
        uint48 initialVotingDelay_,
        uint32 initialVotingPeriod_,
        uint256 initialProposalThreshold_,
        uint256 quorumNumerator_
    )
        Governor("BankGovernor")
        GovernorVotes(token_)
        GovernorVotesQuorumFraction(quorumNumerator_)
        GovernorTimelockControl(timelock_)
        GovernorSettings(
            initialVotingDelay_,
            initialVotingPeriod_,
            initialProposalThreshold_
        )
    {}

    // ========== Required Overrides ==========

    /// @dev See {IGovernor-votingDelay}
    function votingDelay()
        public
        view
        override(Governor, GovernorSettings)
        returns (uint256)
    {
        return super.votingDelay();
    }

    /// @dev See {IGovernor-votingPeriod}
    function votingPeriod()
        public
        view
        override(Governor, GovernorSettings)
        returns (uint256)
    {
        return super.votingPeriod();
    }

    /// @dev See {Governor-proposalThreshold}
    function proposalThreshold()
        public
        view
        override(Governor, GovernorSettings)
        returns (uint256)
    {
        return super.proposalThreshold();
    }

    /// @dev See {Governor-quorum}
    function quorum(
        uint256 timepoint
    )
        public
        view
        override(Governor, GovernorVotesQuorumFraction)
        returns (uint256)
    {
        return super.quorum(timepoint);
    }

    /// @dev See {Governor-state}
    function state(
        uint256 proposalId
    )
        public
        view
        override(Governor, GovernorTimelockControl)
        returns (ProposalState)
    {
        return super.state(proposalId);
    }

    /// @dev See {Governor-_queueOperations}
    function _queueOperations(
        uint256 proposalId,
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        bytes32 descriptionHash
    ) internal override(Governor, GovernorTimelockControl) returns (uint48) {
        return
            super._queueOperations(
                proposalId,
                targets,
                values,
                calldatas,
                descriptionHash
            );
    }

    /// @dev See {Governor-_executeOperations}
    function _executeOperations(
        uint256 proposalId,
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        bytes32 descriptionHash
    ) internal override(Governor, GovernorTimelockControl) {
        super._executeOperations(
            proposalId,
            targets,
            values,
            calldatas,
            descriptionHash
        );
    }

    /// @dev See {Governor-_cancel}
    function _cancel(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        bytes32 descriptionHash
    ) internal override(Governor, GovernorTimelockControl) returns (uint256) {
        return super._cancel(targets, values, calldatas, descriptionHash);
    }

    /// @dev See {Governor-_executor}
    function _executor()
        internal
        view
        override(Governor, GovernorTimelockControl)
        returns (address)
    {
        return super._executor();
    }

    /// @dev See {Governor-proposalNeedsQueuing}
    function proposalNeedsQueuing(
        uint256 proposalId
    ) public view override(Governor, GovernorTimelockControl) returns (bool) {
        return super.proposalNeedsQueuing(proposalId);
    }
}
