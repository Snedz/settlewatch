// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { AbstractReactive } from "@reactive/src/base/AbstractReactive.sol";

/// @title SettleWatchReactive
/// @notice "Set it and forget it" two-leg settlement matcher for Reactive Omni (Lasna testnet / mainnet).
///   It watches ERC-20 `Transfer` logs on an origin chain:
///     leg 1: payer -> escrow (payer pinned, or any payer if address(0))      leg 2: escrow -> payee
///   When both legs carry the same amount, in order, within `windowBlocks` origin blocks, it asks Reactive to call
///   `SettlementRegistry.settlementMatched` on the destination chain. If anything is off (different amount, late,
///   leg 2 before leg 1) it calls `settlementException` with a reason code instead: hold, never auto-release.
///   No keeper, no cron, no server. One watcher tracks one settlement (first leg 1 and first leg 2 seen win).
/// @dev `react()` never reverts: a reverting reactive transaction is still billed. Deployment order is forced by the
///   registry's immutable callback sender: deploy this, then the registry, then `setDestination`, then `watch`.
contract SettleWatchReactive is AbstractReactive {
    uint256 private constant TRANSFER_TOPIC0 = uint256(keccak256("Transfer(address,address,uint256)"));
    /// @dev Requests below 100,000 gas are ignored by the network; 1,000,000 is the documented default.
    uint64 private constant GAS_LIMIT = 1_000_000;

    enum Reason { None, AmountMismatch, Late, OutOfOrder }

    struct Leg { uint256 amount; uint256 blockNumber; uint256 txHash; bool seen; }

    address public immutable owner;
    uint256 public immutable originChainId;
    uint256 public immutable destinationChainId;
    address public immutable token;
    /// @notice Expected payer for leg 1; address(0) = accept any payer (open to dust-griefing, see README).
    address public immutable payer;
    address public immutable escrow;
    address public immutable payee;
    uint256 public immutable windowBlocks;

    address public destination; // SettlementRegistry on the destination chain (set once)
    bool public watching;
    Leg public leg1;
    Leg public leg2;
    bool public resolved;
    Reason public verdictReason;

    event LegObserved(uint8 indexed leg, uint256 amount, uint256 originBlock, uint256 originTx);
    event Resolved(bool indexed matched, Reason reason, uint256 leg1Tx, uint256 leg2Tx, uint256 amount);

    error NotOwner();
    error ZeroAddress();
    error AlreadySet();
    error DestinationNotSet();
    error EscrowIsPayee(); // also used for payer == payee
    error NotResolved();

    constructor(
        uint256 originChainId_, uint256 destinationChainId_, address token_, address payer_,
        address escrow_, address payee_, uint256 windowBlocks_
    ) payable {
        if (token_ == address(0) || escrow_ == address(0) || payee_ == address(0)) revert ZeroAddress();
        if (escrow_ == payee_ || payer_ == payee_) revert EscrowIsPayee(); // payer == payee could never form leg 1
        owner = msg.sender;
        originChainId = originChainId_; destinationChainId = destinationChainId_; token = token_; payer = payer_;
        escrow = escrow_; payee = payee_; windowBlocks = windowBlocks_;
    }

    /// @notice Set the destination registry. Owner only, once.
    function setDestination(address registry_) external {
        if (msg.sender != owner) revert NotOwner();
        if (registry_ == address(0)) revert ZeroAddress();
        if (destination != address(0)) revert AlreadySet();
        destination = registry_;
    }

    /// @notice Create the two log subscriptions. Owner only, once, after `setDestination`.
    function watch() external {
        if (msg.sender != owner) revert NotOwner();
        if (destination == address(0)) revert DestinationNotSet();
        if (watching) revert AlreadySet();
        watching = true;
        // leg 1: payer (or any payer) -> escrow  (topic2 == escrow)
        SYSTEM.subscribe(originChainId, token, TRANSFER_TOPIC0, payer == address(0) ? REACTIVE_IGNORE : uint256(uint160(payer)), uint256(uint160(escrow)), REACTIVE_IGNORE);
        // leg 2: escrow -> payee  (topic1 == escrow, topic2 == payee)
        SYSTEM.subscribe(originChainId, token, TRANSFER_TOPIC0, uint256(uint160(escrow)), uint256(uint160(payee)), REACTIVE_IGNORE);
    }

    /// @inheritdoc IReactive
    function react(LogRecord calldata log_) external override onlySystem {
        if (resolved || destination == address(0)) return;
        if (log_.chainId != originChainId || log_.contractAddress != token || log_.topic0 != TRANSFER_TOPIC0) return;
        if (log_.data.length < 32) return; // an ERC-20 Transfer carries a 32-byte amount (ERC-721 has empty data: ignored)
        uint256 amount = abi.decode(log_.data, (uint256));

        if (log_.topic2 == uint256(uint160(escrow)) && log_.topic1 != uint256(uint160(escrow)) && log_.topic1 != uint256(uint160(payee))
            && (payer == address(0) || log_.topic1 == uint256(uint160(payer)))) {
            if (leg1.seen) return;
            leg1 = Leg(amount, log_.blockNumber, log_.txHash, true);
            emit LegObserved(1, amount, log_.blockNumber, log_.txHash);
        } else if (log_.topic1 == uint256(uint160(escrow)) && log_.topic2 == uint256(uint160(payee))) {
            if (leg2.seen) return;
            leg2 = Leg(amount, log_.blockNumber, log_.txHash, true);
            emit LegObserved(2, amount, log_.blockNumber, log_.txHash);
        } else {
            return;
        }
        if (!(leg1.seen && leg2.seen)) return;

        resolved = true;
        Reason reason = Reason.None;
        if (leg2.blockNumber < leg1.blockNumber) reason = Reason.OutOfOrder;
        else if (leg2.blockNumber - leg1.blockNumber > windowBlocks) reason = Reason.Late;
        else if (leg1.amount != leg2.amount) reason = Reason.AmountMismatch;
        verdictReason = reason;
        bool matched = reason == Reason.None;

        emit Resolved(matched, reason, leg1.txHash, leg2.txHash, leg2.amount);
        _requestVerdict();
    }

    /// @notice Re-request the verdict callback (owner only) if the destination callback was lost, e.g. the registry ran out of gas
    ///   funds. The registry is one-shot, so a duplicate delivery is a harmless revert.
    function resend() external {
        if (msg.sender != owner) revert NotOwner();
        if (!resolved) revert NotResolved();
        _requestVerdict();
    }

    function _requestVerdict() internal {
        Reason reason = verdictReason;
        // The first argument is the address(0) placeholder: the callback proxy overwrites it with this
        // contract's address, which is how the registry authenticates the sender.
        bytes memory payload = reason == Reason.None
            ? abi.encodeWithSignature("settlementMatched(address,uint256,uint256,uint256)", address(0), leg1.txHash, leg2.txHash, leg2.amount)
            : abi.encodeWithSignature("settlementException(address,uint256,uint256,uint256,uint8)", address(0), leg1.txHash, leg2.txHash, leg2.amount, uint8(reason));
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: destinationChainId, recipient: destination, gasLimit: GAS_LIMIT, payload: payload
            })
        );
    }

    /// @notice Settle any debt to the system contract from this contract's balance (billed per reactive tx).
    function coverDebt() external {
        _coverDebt();
    }
}
