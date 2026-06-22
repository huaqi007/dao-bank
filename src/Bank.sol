// SPDX-License-Identifier: MIT
pragma solidity ^0.8.25;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title Bank
 * @notice Simple ETH vault with admin-restricted withdrawals.
 * @dev Ownable is used for access control. The owner should be set to the
 *      TimelockController (via Gov) so that only DAO-approved proposals can withdraw.
 */
contract Bank is Ownable {
    /// @notice Emitted when the owner withdraws ETH.
    event Withdraw(address indexed to, uint256 amount);
    /// @notice Emitted when ETH is deposited.
    event Deposit(address indexed from, uint256 amount);

    /**
     * @param initialOwner The initial admin (typically the TimelockController address).
     */
    constructor(address initialOwner) Ownable(initialOwner) {}

    /// @notice Accept ETH deposits from anyone.
    receive() external payable {
        emit Deposit(msg.sender, msg.value);
    }

    /**
     * @notice Deposit ETH explicitly.
     */
    function deposit() external payable {
        emit Deposit(msg.sender, msg.value);
    }

    /**
     * @notice Withdraw ETH from the Bank. Only the owner (DAO via Timelock) can call.
     * @param to Recipient address.
     * @param amount Amount of ETH to withdraw (in wei).
     */
    function withdraw(address to, uint256 amount) external onlyOwner {
        require(amount > 0, "Bank: amount must be > 0");
        require(
            address(this).balance >= amount,
            "Bank: insufficient balance"
        );
        (bool success, ) = to.call{value: amount}("");
        require(success, "Bank: ETH transfer failed");
        emit Withdraw(to, amount);
    }

    /**
     * @notice Get the current ETH balance of the Bank.
     */
    function getBalance() external view returns (uint256) {
        return address(this).balance;
    }
}
