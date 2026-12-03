// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @notice TESTNET-ONLY 6-decimal ERC-20 with a public faucet-style `mint`. Not for production.
contract DemoToken {
    string public constant name = "SettleWatch Demo USD";
    string public constant symbol = "sUSD";
    uint8 public constant decimals = 6;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function mint(address to, uint256 amt) external { totalSupply += amt; balanceOf[to] += amt; emit Transfer(address(0), to, amt); }
    function approve(address s, uint256 amt) external returns (bool) { allowance[msg.sender][s] = amt; emit Approval(msg.sender, s, amt); return true; }
    function transfer(address to, uint256 amt) external returns (bool) { _move(msg.sender, to, amt); return true; }
    function transferFrom(address from, address to, uint256 amt) external returns (bool) {
        uint256 a = allowance[from][msg.sender];
        if (a != type(uint256).max) { require(a >= amt, "allowance"); allowance[from][msg.sender] = a - amt; }
        _move(from, to, amt); return true;
    }
    function _move(address from, address to, uint256 amt) internal {
        require(balanceOf[from] >= amt, "balance");
        balanceOf[from] -= amt; balanceOf[to] += amt; emit Transfer(from, to, amt);
    }
}
