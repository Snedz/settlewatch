// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import 'reactive-lib/src/interfaces/IReactive.sol';
import 'reactive-lib/src/abstract-base/AbstractReactive.sol';

/// @title SettleWatchReactive
/// @notice "Set it and forget it" two-leg settlement matcher. Watches ERC-20 Transfer logs on an origin chain:
///   leg 1: payer -> escrow, leg 2: escrow -> payee. When both legs carry the same amount within `windowBlocks`
///   it fires a callback marking the settlement matched; if leg 2 differs in amount it fires an exception callback
///   (hold, never auto-release). No keeper, no cron: Reactive Network triggers the destination chain by itself.
contract SettleWatchReactive is IReactive, AbstractReactive {
    uint256 private constant TRANSFER_TOPIC0 = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;
    uint64 private constant GAS_LIMIT = 1_000_000;

    uint256 public immutable originChainId;
    uint256 public immutable destinationChainId;
    address public immutable token;
    address public immutable callbackContract;
    address public immutable escrow;
    address public immutable payee;
    uint256 public immutable windowBlocks;

    struct Leg { uint256 amount; uint256 blockNumber; uint256 txHash; bool seen; }
    Leg public leg1;
    Leg public leg2;
    bool public resolved;

    constructor(
        uint256 _originChainId, uint256 _destinationChainId, address _token, address _callback,
        address _escrow, address _payee, uint256 _windowBlocks
    ) payable {
        originChainId = _originChainId; destinationChainId = _destinationChainId; token = _token;
        callbackContract = _callback; escrow = _escrow; payee = _payee; windowBlocks = _windowBlocks;
        if (!vm) {
            // leg 1: any payer -> escrow
            service.subscribe(_originChainId, _token, TRANSFER_TOPIC0, REACTIVE_IGNORE, uint256(uint160(_escrow)), REACTIVE_IGNORE);
            // leg 2: escrow -> payee
            service.subscribe(_originChainId, _token, TRANSFER_TOPIC0, uint256(uint160(_escrow)), uint256(uint160(_payee)), REACTIVE_IGNORE);
        }
    }

    function react(LogRecord calldata log) external vmOnly {
        if (resolved || log.topic_0 != TRANSFER_TOPIC0 || log.chain_id != originChainId || log._contract != token) return;
        uint256 amount = abi.decode(log.data, (uint256));
        if (log.topic_2 == uint256(uint160(escrow)) && log.topic_1 != uint256(uint160(escrow))) {
            leg1 = Leg(amount, log.block_number, log.tx_hash, true);
        } else if (log.topic_1 == uint256(uint160(escrow)) && log.topic_2 == uint256(uint160(payee))) {
            leg2 = Leg(amount, log.block_number, log.tx_hash, true);
        } else {
            return;
        }
        if (!(leg1.seen && leg2.seen)) return;
        resolved = true;
        bool inWindow = leg2.blockNumber >= leg1.blockNumber && leg2.blockNumber - leg1.blockNumber <= windowBlocks;
        bool matched = leg1.amount == leg2.amount && inWindow;
        bytes memory payload = abi.encodeWithSignature(
            matched ? "settlementMatched(address,uint256,uint256,uint256)" : "settlementException(address,uint256,uint256,uint256)",
            address(0), leg1.txHash, leg2.txHash, matched ? leg2.amount : leg2.amount
        );
        emit Callback(destinationChainId, callbackContract, GAS_LIMIT, payload);
    }
}
