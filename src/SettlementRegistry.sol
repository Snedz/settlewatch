// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IPayable } from "@reactive/src/interfaces/IPayable.sol";
import { AbstractCallback } from "@reactive/src/base/AbstractCallback.sol";

/// @title SettlementRegistry
/// @notice Destination-chain record of what `SettleWatchReactive` observed. A callback is accepted only if it comes
///   from the Reactive callback proxy (`onlyServiceProvider`) AND the proxy-injected first argument is our reactive
///   contract (`onlyCallbackSender`). One-shot: the first verdict is final.
contract SettlementRegistry is AbstractCallback {
    enum State { None, Matched, Exception }
    State public state;
    uint256 public leg1Tx;
    uint256 public leg2Tx;
    uint256 public amount;
    uint8 public reason; // 0 = matched, 1 = amount mismatch, 2 = late, 3 = out of order

    event SettlementMatched(uint256 indexed leg1Tx, uint256 indexed leg2Tx, uint256 amount);
    event SettlementException(uint256 indexed leg1Tx, uint256 indexed leg2Tx, uint256 leg2Amount, uint8 reason);

    error AlreadyResolved();

    /// @param callbackProxy_ Reactive callback proxy on this chain (see dev.reactive.network/origins-and-destinations).
    /// @param reactive_ The deployed SettleWatchReactive address.
    constructor(address callbackProxy_, address reactive_)
        payable
        AbstractCallback(IPayable(payable(callbackProxy_)), reactive_)
    {}

    function settlementMatched(address sender_, uint256 a, uint256 b, uint256 amt)
        external onlyServiceProvider onlyCallbackSender(sender_)
    {
        if (state != State.None) revert AlreadyResolved();
        state = State.Matched; leg1Tx = a; leg2Tx = b; amount = amt;
        emit SettlementMatched(a, b, amt);
    }

    function settlementException(address sender_, uint256 a, uint256 b, uint256 amt, uint8 reason_)
        external onlyServiceProvider onlyCallbackSender(sender_)
    {
        if (state != State.None) revert AlreadyResolved();
        state = State.Exception; leg1Tx = a; leg2Tx = b; amount = amt; reason = reason_;
        emit SettlementException(a, b, amt, reason_);
    }

    /// @notice Pay any callback debt owed to the proxy from this contract's balance.
    function coverDebt() external {
        _coverDebt();
    }
}
