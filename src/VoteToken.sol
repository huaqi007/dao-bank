// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {ERC20Votes} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import {Nonces} from "@openzeppelin/contracts/utils/Nonces.sol";

/**
 * @title VoteToken
 * @notice ERC20 governance token with vote delegation, permit support,
 *         and an ETH purchase mechanism that forwards funds to the Bank.
 * @dev Combines ERC20Permit (gasless approvals) and ERC20Votes (vote delegation/tracking).
 *
 *      Purchase flow:
 *        1. Deployer calls setSaleConfig(bank, tokenPrice) once.
 *        2. Deployer transfers tokens to this contract as the sale reserve.
 *        3. Users call buy() with ETH → receive tokens, ETH sent to Bank.
 */
contract VoteToken is ERC20, ERC20Permit, ERC20Votes {
    // ============ Sale State ============

    /// @notice The Bank contract that receives ETH from token purchases.
    address public bank;

    /// @notice Number of tokens (in wei) received per 1 ETH.
    ///         e.g., 1000e18 = 1000 tokens per 1 ETH.
    uint256 public tokenPrice;

    // ============ Events ============

    /// @notice Emitted when the sale configuration is set.
    event SaleConfigSet(address indexed bank, uint256 tokenPrice);

    /// @notice Emitted when tokens are purchased with ETH.
    event TokensPurchased(
        address indexed buyer,
        uint256 ethAmount,
        uint256 tokenAmount
    );

    // ============ Constructor ============

    /**
     * @param name_ Token name.
     * @param symbol_ Token symbol.
     * @param initialSupply Initial token supply minted to deployer (in wei, 18 decimals).
     */
    constructor(
        string memory name_,
        string memory symbol_,
        uint256 initialSupply
    ) ERC20(name_, symbol_) ERC20Permit(name_) {
        _mint(msg.sender, initialSupply);
    }

    // ============ Sale Configuration ============

    /**
     * @notice Configure the token sale. Callable once by the deployer.
     * @param bank_ The Bank contract address that receives purchase ETH.
     * @param tokenPrice_ Tokens per 1 ETH (in wei). e.g., 1000e18 = 1000 tokens/ETH.
     */
    function setSaleConfig(address bank_, uint256 tokenPrice_) external {
        require(bank == address(0), "SaleConfig: already set");
        require(bank_ != address(0), "SaleConfig: invalid bank");
        require(tokenPrice_ > 0, "SaleConfig: invalid price");
        bank = bank_;
        tokenPrice = tokenPrice_;
        emit SaleConfigSet(bank_, tokenPrice_);
    }

    // ============ Token Purchase ============

    /**
     * @notice Buy governance tokens with ETH.
     *         The ETH is automatically forwarded to the Bank contract,
     *         creating a direct link: buy tokens → fund the DAO treasury.
     * @return tokenAmount The amount of tokens purchased (in wei).
     */
    function buy() external payable returns (uint256 tokenAmount) {
        require(msg.value > 0, "Buy: must send ETH");
        require(bank != address(0), "Buy: sale not configured");

        // Calculate tokens: (ETH * tokenPrice) / 1e18
        tokenAmount = (msg.value * tokenPrice) / 1 ether;
        require(tokenAmount > 0, "Buy: ETH amount too small");
        require(
            balanceOf(address(this)) >= tokenAmount,
            "Buy: insufficient reserve"
        );

        // Transfer tokens from this contract's reserve to buyer
        _transfer(address(this), msg.sender, tokenAmount);

        // Forward ETH to the Bank (DAO treasury)
        (bool success, ) = bank.call{value: msg.value}("");
        require(success, "Buy: ETH transfer to bank failed");

        emit TokensPurchased(msg.sender, msg.value, tokenAmount);
    }

    // ============ Required Overrides ============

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
