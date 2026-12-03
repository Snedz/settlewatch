// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

interface IERC20Min { function transfer(address, uint256) external returns (bool); }

/// @notice TESTNET-ONLY escrow for the demo: holds tokens (leg 1 lands here) and its owner releases them to the payee (leg 2).
contract DemoEscrow {
    address public immutable owner = msg.sender;
    function release(address token, address to, uint256 amt) external {
        require(msg.sender == owner, "owner");
        require(IERC20Min(token).transfer(to, amt), "transfer");
    }
}
