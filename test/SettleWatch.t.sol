// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import 'forge-std/Test.sol';
import '../src/SettleWatchReactive.sol';
import '../src/SettlementRegistry.sol';

contract SettleWatchTest is Test {
    address constant TOKEN = address(0xAAA1); address constant ESC = address(0xE5C); address constant PAYEE = address(0xBEEF);
    address constant PAYER = address(0xCAFE); address constant PROXY = address(0xCB);
    uint256 constant T0 = 0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef;
    SettleWatchReactive r; SettlementRegistry reg;
    event Callback(uint256 indexed chain_id, address indexed _contract, uint64 indexed gas_limit, bytes payload);

    function setUp() public {
        reg = new SettlementRegistry(PROXY);
        r = new SettleWatchReactive(11155111, 11155111, TOKEN, address(reg), ESC, PAYEE, 50); // no system contract => vm mode
    }
    function _log(address from, address to, uint256 amt, uint256 blk, uint256 txh) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord(11155111, TOKEN, T0, uint256(uint160(from)), uint256(uint160(to)), 0, abi.encode(amt), blk, 0, 0, txh, 0);
    }
    function test_matchedEmitsCallbackAndRegistryRecords() public {
        r.react(_log(PAYER, ESC, 100e6, 10, 1));
        vm.recordLogs();
        r.react(_log(ESC, PAYEE, 100e6, 12, 2));
        Vm.Log[] memory l = vm.getRecordedLogs(); assertEq(l.length, 1);
        bytes memory payload = abi.decode(l[0].data, (bytes));
        // payload selector is settlementMatched
        bytes4 sel; assembly { sel := mload(add(payload, 32)) }
        assertEq(sel, SettlementRegistry.settlementMatched.selector);
        assertTrue(r.resolved());
        // destination side: authorized proxy + correct rvm id (this test contract deployed the registry => rvm_id == address(this))
        vm.prank(PROXY); reg.settlementMatched(address(this), 1, 2, 100e6);
        assertEq(uint8(reg.state()), 1); assertEq(reg.amount(), 100e6);
    }
    function test_amountMismatchRaisesException() public {
        r.react(_log(PAYER, ESC, 100e6, 10, 1)); vm.recordLogs();
        r.react(_log(ESC, PAYEE, 99e6, 11, 2));
        bytes memory payload = abi.decode(vm.getRecordedLogs()[0].data, (bytes)); bytes4 sel; assembly { sel := mload(add(payload, 32)) }
        assertEq(sel, SettlementRegistry.settlementException.selector);
    }
    function test_lateLegIsException() public {
        r.react(_log(PAYER, ESC, 100e6, 10, 1)); vm.recordLogs(); r.react(_log(ESC, PAYEE, 100e6, 61, 2));
        bytes memory payload = abi.decode(vm.getRecordedLogs()[0].data, (bytes)); bytes4 sel; assembly { sel := mload(add(payload, 32)) }
        assertEq(sel, SettlementRegistry.settlementException.selector);
    }
    function test_leg2BeforeLeg1StillMatchesNeverWhenOrderWrong() public {
        r.react(_log(ESC, PAYEE, 100e6, 5, 2)); vm.recordLogs(); r.react(_log(PAYER, ESC, 100e6, 10, 1));
        bytes memory payload = abi.decode(vm.getRecordedLogs()[0].data, (bytes)); bytes4 sel; assembly { sel := mload(add(payload, 32)) }
        assertEq(sel, SettlementRegistry.settlementException.selector); // leg2 preceded leg1: not a valid settlement
    }
    function test_irrelevantLogsIgnored() public {
        vm.recordLogs(); r.react(_log(PAYER, address(0x1234), 5, 1, 9)); r.react(_log(address(0x77), PAYEE, 5, 1, 9));
        assertEq(vm.getRecordedLogs().length, 0); assertFalse(r.resolved());
    }
    function test_registryRejectsUnauthorizedAndWrongRvm() public {
        vm.expectRevert(); reg.settlementMatched(address(this), 1, 2, 3);                 // not the callback proxy
        vm.prank(PROXY); vm.expectRevert(bytes('Authorized RVM ID only')); reg.settlementMatched(address(0xBAD), 1, 2, 3);
    }
    function test_registryOneShot() public {
        vm.startPrank(PROXY); reg.settlementMatched(address(this), 1, 2, 3);
        vm.expectRevert(bytes('already resolved')); reg.settlementException(address(this), 1, 2, 3);
    }
}
