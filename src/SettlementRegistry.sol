// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import 'reactive-lib/src/abstract-base/AbstractCallback.sol';

/// @notice Destination-chain record of what the reactive contract observed. The first argument is the RVM id
/// (injected by Reactive Network, overwritten with the deployer's RVM address) and is checked by rvmIdOnly.
contract SettlementRegistry is AbstractCallback {
    enum State { None, Matched, Exception }
    State public state;
    uint256 public leg1Tx; uint256 public leg2Tx; uint256 public amount;
    event SettlementMatched(uint256 indexed leg1Tx, uint256 indexed leg2Tx, uint256 amount);
    event SettlementException(uint256 indexed leg1Tx, uint256 indexed leg2Tx, uint256 leg2Amount);

    constructor(address callbackSender) AbstractCallback(callbackSender) payable {}

    function settlementMatched(address rvm, uint256 a, uint256 b, uint256 amt) external authorizedSenderOnly rvmIdOnly(rvm) {
        require(state == State.None, 'already resolved');
        state = State.Matched; leg1Tx = a; leg2Tx = b; amount = amt;
        emit SettlementMatched(a, b, amt);
    }
    function settlementException(address rvm, uint256 a, uint256 b, uint256 amt) external authorizedSenderOnly rvmIdOnly(rvm) {
        require(state == State.None, 'already resolved');
        state = State.Exception; leg1Tx = a; leg2Tx = b; amount = amt;
        emit SettlementException(a, b, amt);
    }
}
