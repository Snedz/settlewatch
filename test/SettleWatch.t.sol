// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { SettleWatchReactive } from "../src/SettleWatchReactive.sol";
import { SettlementRegistry } from "../src/SettlementRegistry.sol";
import { MockSystemContract } from "./mocks/MockSystemContract.sol";

contract SettleWatchTest is Test {
    address constant SYSTEM = 0x8888888888888888888888888888888888888888;
    uint256 constant IGNORE = 0xa65f96fc951c35ead38878e0f0b7a3c744a6f5ccc1476b313353ce31712313ad;
    uint256 constant T0 = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;
    uint256 constant ORIGIN = 11155111;
    address constant TOKEN = address(0xAAA1); address constant ESC = address(0xE5C); address constant PAYEE = address(0xBEEF);
    address constant PAYER = address(0xCAFE); address constant PROXY = address(0xCB);

    MockSystemContract sys; SettleWatchReactive r; SettlementRegistry reg;

    function setUp() public {
        vm.etch(SYSTEM, address(new MockSystemContract()).code);
        sys = MockSystemContract(payable(SYSTEM));
        r = new SettleWatchReactive(ORIGIN, ORIGIN, TOKEN, PAYER, ESC, PAYEE, 50);
        reg = new SettlementRegistry(PROXY, address(r));
        r.setDestination(address(reg));
        r.watch();
    }

    function _log(address from, address to, uint256 amt, uint256 blk, uint256 txh) internal pure returns (IReactive.LogRecord memory l) {
        l = IReactive.LogRecord(ORIGIN, TOKEN, T0, uint256(uint160(from)), uint256(uint160(to)), 0, abi.encode(amt), blk, 3, 0, txh, 0);
    }
    function _react(IReactive.LogRecord memory l) internal { vm.prank(SYSTEM); r.react(l); }
    function _sel() internal view returns (bytes4 s) { bytes memory p = sys.lastPayload(); assembly { s := mload(add(p, 32)) } }

    // ---- subscriptions & wiring ----
    function test_watchCreatesTwoExactSubscriptions() public view {
        assertEq(sys.subsLength(), 2);
        (uint256 c, address a, uint256 t0, uint256 t1, uint256 t2, uint256 t3) = sys.subs(0);
        assertEq(c, ORIGIN); assertEq(a, TOKEN); assertEq(t0, T0);
        assertEq(t1, uint256(uint160(PAYER))); assertEq(t2, uint256(uint160(ESC))); assertEq(t3, IGNORE);
        (, , t0, t1, t2, t3) = sys.subs(1);
        assertEq(t0, T0); assertEq(t1, uint256(uint160(ESC))); assertEq(t2, uint256(uint160(PAYEE))); assertEq(t3, IGNORE);
    }
    function test_wiringIsOwnerOnlyAndOneShot() public {
        SettleWatchReactive r2 = new SettleWatchReactive(ORIGIN, ORIGIN, TOKEN, PAYER, ESC, PAYEE, 50);
        vm.expectRevert(SettleWatchReactive.DestinationNotSet.selector); r2.watch();
        vm.prank(address(0xBAD)); vm.expectRevert(SettleWatchReactive.NotOwner.selector); r2.setDestination(address(reg));
        r2.setDestination(address(reg));
        vm.expectRevert(SettleWatchReactive.AlreadySet.selector); r2.setDestination(address(reg));
        r2.watch(); vm.expectRevert(SettleWatchReactive.AlreadySet.selector); r2.watch();
    }
    function test_reactIsSystemOnly() public {
        IReactive.LogRecord memory l = _log(PAYER, ESC, 1, 1, 1);
        vm.expectRevert(); r.react(l);
    }

    // ---- verdicts ----
    function test_matchedEmitsCallbackAndRegistryRecords() public {
        _react(_log(PAYER, ESC, 100e6, 10, 1));
        assertEq(sys.callbackCount(), 0);
        vm.expectEmit(true, false, false, true, address(r));
        emit SettleWatchReactive.Resolved(true, SettleWatchReactive.Reason.None, 1, 2, 100e6);
        _react(_log(ESC, PAYEE, 100e6, 12, 2));
        assertEq(sys.callbackCount(), 1); assertEq(sys.lastRecipient(), address(reg)); assertEq(sys.lastChainId(), ORIGIN); assertEq(sys.lastGas(), 1_000_000);
        assertEq(_sel(), SettlementRegistry.settlementMatched.selector);
        assertTrue(r.resolved());
        // destination side: replay the payload through the proxy, with the proxy-injected reactive address
        vm.prank(PROXY); reg.settlementMatched(address(r), 1, 2, 100e6);
        assertEq(uint8(reg.state()), 1); assertEq(reg.amount(), 100e6); assertEq(reg.reason(), 0);
    }
    function test_amountMismatchIsException() public {
        _react(_log(PAYER, ESC, 100e6, 10, 1)); _react(_log(ESC, PAYEE, 99e6, 11, 2));
        assertEq(_sel(), SettlementRegistry.settlementException.selector);
        (, bytes memory tail) = _decodeException(); assertEq(uint8(abi.decode(tail, (uint8))), 1);
    }
    function test_lateLegIsException() public {
        _react(_log(PAYER, ESC, 100e6, 10, 1)); _react(_log(ESC, PAYEE, 100e6, 61, 2));
        assertEq(_sel(), SettlementRegistry.settlementException.selector);
        (, bytes memory tail) = _decodeException(); assertEq(uint8(abi.decode(tail, (uint8))), 2);
    }
    function test_windowBoundaryInclusive() public {
        _react(_log(PAYER, ESC, 5, 10, 1)); _react(_log(ESC, PAYEE, 5, 60, 2));
        assertEq(_sel(), SettlementRegistry.settlementMatched.selector);
    }
    function test_leg2BeforeLeg1IsException() public {
        _react(_log(ESC, PAYEE, 100e6, 5, 2)); _react(_log(PAYER, ESC, 100e6, 10, 1));
        assertEq(_sel(), SettlementRegistry.settlementException.selector);
        (, bytes memory tail) = _decodeException(); assertEq(uint8(abi.decode(tail, (uint8))), 3);
    }
    function _decodeException() internal view returns (bytes memory, bytes memory) {
        bytes memory p = sys.lastPayload(); bytes memory args = new bytes(p.length - 4);
        for (uint256 i; i < args.length; i++) args[i] = p[i + 4];
        (, , , , uint8 rs) = abi.decode(args, (address, uint256, uint256, uint256, uint8));
        return (args, abi.encode(rs));
    }

    // ---- payer pinning ----
    function test_pinnedPayerIgnoresDustFromStrangers() public {
        _react(_log(address(0xD00D), ESC, 1, 9, 7));            // dust from a stranger must not become leg 1
        (bool seen,) = _leg1Seen(); assertFalse(seen);
        _react(_log(PAYER, ESC, 100e6, 10, 1)); _react(_log(ESC, PAYEE, 100e6, 11, 2));
        assertEq(_sel(), SettlementRegistry.settlementMatched.selector);
    }
    function test_anyPayerModeWhenZero() public {
        SettleWatchReactive open = new SettleWatchReactive(ORIGIN, ORIGIN, TOKEN, address(0), ESC, PAYEE, 50);
        open.setDestination(address(reg)); open.watch();
        (, , , uint256 t1, , ) = sys.subs(2); assertEq(t1, IGNORE);
        vm.startPrank(SYSTEM); open.react(_log(address(0xD00D), ESC, 5, 1, 1)); open.react(_log(ESC, PAYEE, 5, 2, 2)); vm.stopPrank();
        assertEq(sys.callbackCount(), 1);
    }

    function test_constructorRejectsEscrowEqualsPayee() public {
        vm.expectRevert(SettleWatchReactive.EscrowIsPayee.selector);
        new SettleWatchReactive(ORIGIN, ORIGIN, TOKEN, PAYER, ESC, ESC, 50);
    }
    function test_constructorRejectsPayerEqualsPayee() public {
        vm.expectRevert(SettleWatchReactive.EscrowIsPayee.selector);
        new SettleWatchReactive(ORIGIN, ORIGIN, TOKEN, PAYEE, ESC, PAYEE, 50);
    }
    function test_payeeAsPayerIsNotLeg1() public {
        SettleWatchReactive open = new SettleWatchReactive(ORIGIN, ORIGIN, TOKEN, address(0), ESC, PAYEE, 50);
        open.setDestination(address(reg)); open.watch();
        vm.prank(SYSTEM); open.react(_log(PAYEE, ESC, 5, 1, 1));   // a refund-shaped transfer must not count as leg 1
        (, , , bool seen) = open.leg1(); assertFalse(seen);
    }
    function test_resendOwnerOnlyAfterResolved() public {
        vm.expectRevert(SettleWatchReactive.NotResolved.selector); r.resend();
        _react(_log(PAYER, ESC, 100e6, 10, 1)); _react(_log(ESC, PAYEE, 100e6, 11, 2));
        assertEq(sys.callbackCount(), 1);
        vm.prank(address(0xBAD)); vm.expectRevert(SettleWatchReactive.NotOwner.selector); r.resend();
        r.resend(); assertEq(sys.callbackCount(), 2); assertEq(_sel(), SettlementRegistry.settlementMatched.selector);
    }
    function test_logWithoutOpCodeStillWorks() public {   // we do not depend on LogRecord.opCode semantics
        IReactive.LogRecord memory l = _log(PAYER, ESC, 5, 1, 1); l.opCode = 0; _react(l);
        (bool seen,) = _leg1Seen(); assertTrue(seen);
    }

    // ---- robustness: never revert, ignore noise ----
    function test_irrelevantLogsIgnored() public {
        _react(_log(PAYER, address(0x1234), 5, 1, 9)); _react(_log(address(0x77), PAYEE, 5, 1, 9));
        _react(_log(ESC, ESC, 5, 1, 9)); // escrow->escrow is not a payer leg
        assertEq(sys.callbackCount(), 0); assertFalse(r.resolved());
    }
    function test_wrongChainContractTopicShortDataIgnored() public {
        IReactive.LogRecord memory l = _log(PAYER, ESC, 5, 1, 9);
        l.chainId = 1; _react(l); l.chainId = ORIGIN; l.contractAddress = address(0x1); _react(l);
        l.contractAddress = TOKEN; l.topic0 = 7; _react(l); l.topic0 = T0; l.data = hex"01"; _react(l);
        (bool seen,) = _leg1Seen(); assertFalse(seen);
    }
    function _leg1Seen() internal view returns (bool, uint256) { (uint256 a, , , bool s) = r.leg1(); return (s, a); }
    function test_firstLegWinsDuplicatesIgnored() public {
        _react(_log(PAYER, ESC, 100e6, 10, 1)); _react(_log(address(0xD00D), ESC, 7e6, 11, 3));
        (, uint256 a) = _leg1Seen(); assertEq(a, 100e6);
        _react(_log(ESC, PAYEE, 100e6, 12, 2)); assertEq(sys.callbackCount(), 1);
        _react(_log(ESC, PAYEE, 100e6, 13, 4)); _react(_log(PAYER, ESC, 100e6, 14, 5)); // after resolve: no second callback
        assertEq(sys.callbackCount(), 1);
    }
    function test_noCallbackBeforeBothLegs() public {
        _react(_log(PAYER, ESC, 100e6, 10, 1)); assertEq(sys.callbackCount(), 0);
    }
    function test_coverDebtPaysSystem() public {
        vm.deal(address(r), 1 ether); sys.setDebt(address(r), 0.1 ether);
        r.coverDebt(); assertEq(SYSTEM.balance, 0.1 ether);
    }

    // ---- registry ----
    function test_registryRejectsNonProxyAndWrongSender() public {
        vm.expectRevert(); reg.settlementMatched(address(r), 1, 2, 3);                                   // not the proxy
        vm.prank(PROXY); vm.expectRevert(); reg.settlementMatched(address(0xBAD), 1, 2, 3);             // wrong reactive sender
        vm.prank(PROXY); vm.expectRevert(); reg.settlementException(address(0xBAD), 1, 2, 3, 1);
    }
    function test_registryOneShot() public {
        vm.startPrank(PROXY); reg.settlementMatched(address(r), 1, 2, 3);
        vm.expectRevert(SettlementRegistry.AlreadyResolved.selector); reg.settlementException(address(r), 1, 2, 3, 1);
        vm.expectRevert(SettlementRegistry.AlreadyResolved.selector); reg.settlementMatched(address(r), 1, 2, 3);
    }
    function test_registryExceptionRecordsReason() public {
        vm.prank(PROXY); reg.settlementException(address(r), 1, 2, 99, 2);
        assertEq(uint8(reg.state()), 2); assertEq(reg.reason(), 2); assertEq(reg.amount(), 99);
    }

    // ---- property: matched iff equal amount, in order, within window ----
    function testFuzz_verdict(uint128 a1, uint128 a2, uint32 b1, uint32 gap, bool swap) public {
        uint256 blk1 = uint256(b1) + 100; uint256 blk2 = swap ? blk1 - 1 : blk1 + uint256(gap);
        _react(_log(PAYER, ESC, a1, blk1, 1)); _react(_log(ESC, PAYEE, a2, blk2, 2));
        bool expectMatch = !swap && a1 == a2 && gap <= 50;
        assertEq(_sel(), expectMatch ? SettlementRegistry.settlementMatched.selector : SettlementRegistry.settlementException.selector);
    }
}
