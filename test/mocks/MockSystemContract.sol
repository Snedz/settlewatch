// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";

/// @notice Test double for the Reactive system contract; its code is etched at 0x8888...8888 in tests.
contract MockSystemContract {
    struct Sub { uint256 chainId; address contract_; uint256 t0; uint256 t1; uint256 t2; uint256 t3; }
    Sub[] public subs;
    uint256 public callbackCount;
    uint256 public lastChainId; address public lastRecipient; uint64 public lastGas; bytes public lastPayload;
    mapping(address => uint256) public debtOf;
    event CallbackRequested(uint256 chainId, address recipient, uint64 gasLimit, bytes payload);

    function subscribe(uint256 c, address a, uint256 t0, uint256 t1, uint256 t2, uint256 t3) external { subs.push(Sub(c, a, t0, t1, t2, t3)); }
    function unsubscribe(uint256, address, uint256, uint256, uint256, uint256) external {}
    function subsLength() external view returns (uint256) { return subs.length; }
    function requestCallback(ISystemContract.CallbackVersion, bytes memory) external {}
    function requestCallbackV_1_0(ISystemContract.CallbackConfiguration_V_1_0 memory c) external {
        callbackCount++; lastChainId = c.chainId; lastRecipient = c.recipient; lastGas = c.gasLimit; lastPayload = c.payload;
        emit CallbackRequested(c.chainId, c.recipient, c.gasLimit, c.payload);
    }
    function debt(address a) external view returns (uint256) { return debtOf[a]; }
    function setDebt(address a, uint256 d) external { debtOf[a] = d; }
    receive() external payable {}
}
