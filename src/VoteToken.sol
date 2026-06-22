// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {ERC20Votes} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import {Nonces} from "@openzeppelin/contracts/utils/Nonces.sol";

/**
 * @title VoteToken
 * @notice ERC20 governance token with vote delegation and permit support.
 * @dev Combines ERC20Permit (gasless approvals) and ERC20Votes (vote delegation/tracking).
 */
contract VoteToken is ERC20, ERC20Permit, ERC20Votes {
    /**
     * @param name_ Token name
     * @param symbol_ Token symbol
     * @param initialSupply Initial token supply (in wei, 18 decimals)
     */
    constructor(
        string memory name_,
        string memory symbol_,
        uint256 initialSupply
    ) ERC20(name_, symbol_) ERC20Permit(name_) {
        _mint(msg.sender, initialSupply);
    }

    /**
     * @dev Hook override required by both ERC20 and ERC20Votes.
     */
    function _update(
        address from,
        address to,
        uint256 value
    ) internal override(ERC20, ERC20Votes) {
        super._update(from, to, value);
    }

    /**
     * @dev Resolve nonces() diamond inheritance between ERC20Permit and Nonces.
     */
    function nonces(
        address owner
    ) public view override(ERC20Permit, Nonces) returns (uint256) {
        return super.nonces(owner);
    }
}
