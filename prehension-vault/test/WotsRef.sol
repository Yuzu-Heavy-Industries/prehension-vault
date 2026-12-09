// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../src/PrehensionVault.sol";

interface Vm {
    function warp(uint256) external;
    function deal(address, uint256) external;
    function chainId(uint256) external;
    function prank(address) external;
    function expectRevert() external;
    function expectRevert(bytes4) external;
    function expectRevert(bytes calldata) external;
    function expectEmit(bool, bool, bool, bool) external;
    function assume(bool) external pure;
    function addr(uint256) external pure returns (address);
    function sign(uint256, bytes32) external pure returns (uint8, bytes32, bytes32);
    function readFile(string calldata) external view returns (string memory);
    function parseBytes32(string calldata) external pure returns (bytes32);
    function parseJsonBytes32(string calldata, string calldata) external pure returns (bytes32);
    function parseJsonBytes32Array(string calldata, string calldata) external pure returns (bytes32[] memory);
}

/// Independent Solidity reference of the off-chain signer (scripts/wots.mjs, signer/prehension-signer.html).
abstract contract WotsRef {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    bytes32 constant PKS = keccak256("test pk seed - never use");
    bytes32 constant SEED = keccak256("test seed - never use");
    bytes32 constant RSEED = keccak256("recovery seed - never use");
    bytes32 constant NSEED = keccak256("new primary seed - never use");
    uint8 constant P = 1;
    uint8 constant R = 2;

    event log_named_uint(string key, uint256 val);

    function _adrs(uint8 role, uint256 n, uint256 i, uint256 j, uint8 t) internal view returns (bytes32) {
        return bytes32(
            (uint256(uint64(block.chainid)) << 192) | (uint256(role) << 184) | (uint256(uint64(n)) << 120)
                | (uint256(uint16(i)) << 104) | (uint256(uint8(j)) << 96) | (uint256(t) << 88)
        );
    }

    function _f(uint8 role, uint256 n, uint256 i, uint256 j, bytes32 x) internal view returns (bytes32) {
        return keccak256(abi.encodePacked(PKS, _adrs(role, n, i, j, 0), x));
    }

    function _sk(bytes32 seed, uint8 role, uint256 n, uint256 i) internal view returns (bytes32) {
        return keccak256(abi.encodePacked(seed, PKS, _adrs(role, n, i, 0, 2)));
    }

    function _digits(bytes32 d) internal pure returns (uint256[67] memory m) {
        uint256 b = uint256(d);
        uint256 cs;
        for (uint256 i; i < 64; ++i) {
            m[i] = (b >> (252 - 4 * i)) & 15;
            cs += 15 - m[i];
        }
        m[64] = (cs >> 8) & 15;
        m[65] = (cs >> 4) & 15;
        m[66] = cs & 15;
    }

    function _commit(bytes32 seed, uint8 role, uint256 n) internal view returns (bytes32) {
        bytes32[67] memory pk;
        for (uint256 i; i < 67; ++i) {
            bytes32 x = _sk(seed, role, n, i);
            for (uint256 j; j < 15; ++j) x = _f(role, n, i, j, x);
            pk[i] = x;
        }
        return keccak256(abi.encodePacked(PKS, _adrs(role, n, 0, 0, 1), pk));
    }

    function _sign(bytes32 seed, uint8 role, uint256 n, bytes32 d) internal view returns (bytes32[67] memory s) {
        uint256[67] memory m = _digits(d);
        for (uint256 i; i < 67; ++i) {
            bytes32 x = _sk(seed, role, n, i);
            for (uint256 j; j < m[i]; ++j) x = _f(role, n, i, j, x);
            s[i] = x;
        }
    }

    function _one(address to, uint256 v, bytes memory data) internal pure returns (PrehensionVault.Call[] memory c) {
        c = new PrehensionVault.Call[](1);
        c[0] = PrehensionVault.Call(to, v, data);
    }
}
