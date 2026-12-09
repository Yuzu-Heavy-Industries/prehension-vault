// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../src/PrehensionVault.sol";
import "../src/PrehensionVaultFactory.sol";
import "./WotsRef.sol";

/// Exposes the internal assembly chain step for differential testing.
contract ChainHarness is PrehensionVault {
    constructor(bytes32 pks) PrehensionVault(pks, bytes32(uint256(1)), bytes32(0), 0) {}

    function chain(uint256 adrsI, bytes32 x, uint256 start) external view returns (bytes32) {
        return _chain(PK_SEED, adrsI, x, start);
    }
}

/// Needs most of the forwarded gas at entry, so a starved batch fails here.
contract Burner {
    bool public hit;

    function burn() external {
        require(gasleft() > 150_000, "starved");
        hit = true;
    }
}

contract PrehensionVaultHardeningTest is WotsRef {
    event RecoveryCancelled(bytes32 indexed newPrimary);

    PrehensionVault vault;
    ChainHarness h;

    function setUp() public {
        PrehensionVaultFactory factory = new PrehensionVaultFactory();
        vault = factory.create(PKS, _commit(SEED, P, 0), _commit(RSEED, R, 0), 3 days, bytes32(0));
        h = new ChainHarness(PKS);
    }

    /// Reference: x = keccak256(abi.encodePacked(PK_SEED, ADRS(role, n, i, j, F), x)) for j = start .. 14
    function _ref(uint8 role, uint256 n, uint256 i, bytes32 x, uint256 start) internal view returns (bytes32) {
        for (uint256 j = start; j < 15; ++j) x = _f(role, n, i, j, x);
        return x;
    }

    // ---------------- 1. assembly chain step vs abi.encodePacked ----------------
    function test_chainDifferentialBoundaries() public view {
        uint256[6] memory idx = [uint256(0), 1, 63, 64, 65, 66];
        uint256[5] memory starts = [uint256(0), 1, 7, 14, 15];
        bytes32[3] memory xs = [bytes32(0), keccak256("x"), bytes32(type(uint256).max)];
        uint64[3] memory ns = [uint64(0), 1, type(uint64).max];
        for (uint256 r = 1; r <= 2; ++r) {
            for (uint256 k; k < 3; ++k) {
                for (uint256 a; a < 3; ++a) {
                    for (uint256 b; b < 6; ++b) {
                        uint256 ai = uint256(_adrs(uint8(r), ns[k], idx[b], 0, 0));
                        for (uint256 c; c < 5; ++c) {
                            require(
                                h.chain(ai, xs[a], starts[c]) == _ref(uint8(r), ns[k], idx[b], xs[a], starts[c]),
                                "chain mismatch"
                            );
                        }
                    }
                }
            }
        }
    }

    function testFuzz_chainDifferential(uint8 role, uint64 n, uint256 i, bytes32 x, uint256 start) public view {
        i = i % 67;
        start = start % 16;
        require(h.chain(uint256(_adrs(role, n, i, 0, 0)), x, start) == _ref(role, n, i, x, start), "chain mismatch");
    }

    /// Different (role, nonce, chain) tweaks give unrelated chains from the same start value.
    function testFuzz_tweaksSeparateChains(bytes32 x, uint64 n) public view {
        bytes32 a = h.chain(uint256(_adrs(1, n, 5, 0, 0)), x, 0);
        require(a != h.chain(uint256(_adrs(2, n, 5, 0, 0)), x, 0), "role");
        require(a != h.chain(uint256(_adrs(1, uint64(uint256(n) + 1), 5, 0, 0)), x, 0), "nonce");
        require(a != h.chain(uint256(_adrs(1, n, 6, 0, 0)), x, 0), "chain index");
    }

    // ---------------- 2. relayer gas boundary ----------------
    function _burnCall(Burner b) internal pure returns (PrehensionVault.Call[] memory calls) {
        calls = new PrehensionVault.Call[](1);
        calls[0] = PrehensionVault.Call(address(b), 0, abi.encodeCall(Burner.burn, ()));
    }

    /// For ANY outer gas: either the batch got its full callGas and succeeded, or the whole
    /// tx reverted and the key is still live. Never a burned key with a starved batch.
    function testFuzz_relayerGasBoundary(uint256 g) public {
        g = 230_000 + (g % 1_000_000);
        Burner b = new Burner();
        PrehensionVault.Call[] memory calls = _burnCall(b);
        bytes32 next = _commit(SEED, P, 1);
        bytes32[67] memory sig = _sign(SEED, P, 0, vault.executeDigest(calls, 200_000, next));
        try vault.execute{gas: g}(calls, 200_000, next, sig) returns (bool ok, bytes memory) {
            require(ok && b.hit(), "key burned on a starved batch");
            require(vault.primaryNonce() == 1, "nonce");
        } catch {
            require(vault.primaryNonce() == 0 && !b.hit(), "partial state");
        }
    }

    /// Control: the Burner really does fail when the SIGNED callGas is too small, so the fuzz test is not vacuous.
    function test_underBudgetedCallGasFailsButSpendsKey() public {
        Burner b = new Burner();
        PrehensionVault.Call[] memory calls = _burnCall(b);
        bytes32 next = _commit(SEED, P, 1);
        bytes32[67] memory sig = _sign(SEED, P, 0, vault.executeDigest(calls, 120_000, next));
        (bool ok,) = vault.execute{gas: 2_000_000}(calls, 120_000, next, sig);
        require(!ok && !b.hit() && vault.primaryNonce() == 1, "signer's own budget is binding");
    }

    // ---------------- 3. execute is not payable ----------------
    function test_executeRejectsAttachedEth() public {
        bytes32[67] memory sig;
        (bool ok,) = address(vault).call{value: 1}(
            abi.encodeCall(PrehensionVault.execute, (new PrehensionVault.Call[](0), 0, keccak256("n"), sig))
        );
        require(!ok, "accepted ETH");
    }

    // ---------------- 4. overwritten recovery is reported ----------------
    function test_recoveryOverwriteEmitsCancel() public {
        bytes32 p1 = _commit(NSEED, P, 0);
        bytes32 r1 = _commit(RSEED, R, 1);
        vault.initiateRecovery(p1, r1, _sign(RSEED, R, 0, vault.recoveryDigest(p1, r1)));

        bytes32 p2 = keccak256("other primary");
        bytes32 r2 = _commit(RSEED, R, 2);
        bytes32[67] memory sig = _sign(RSEED, R, 1, vault.recoveryDigest(p2, r2));
        vm.expectEmit(true, false, false, true);
        emit RecoveryCancelled(p1);
        vault.initiateRecovery(p2, r2, sig);
        require(vault.pendingPrimary() == p2 && vault.recoveryNonce() == 2, "overwritten");
    }

    // ---------------- gas benchmarks (printed with -vvv) ----------------
    function test_gasBenchmarks() public {
        vm.deal(address(vault), 1 ether);
        bytes32 d = keccak256("bench");
        bytes32[67] memory s0 = _sign(SEED, P, 0, d);
        uint256 g = gasleft();
        vault.wotsRoot(P, 0, d, s0);
        emit log_named_uint("wotsRoot (verify only)", g - gasleft());

        PrehensionVault.Call[] memory calls = _one(address(0xB0B), 0.1 ether, "");
        bytes32 next = _commit(SEED, P, 1);
        bytes32[67] memory sig = _sign(SEED, P, 0, vault.executeDigest(calls, 50_000, next));
        g = gasleft();
        vault.execute(calls, 50_000, next, sig);
        emit log_named_uint("execute: 1 ETH transfer (execution gas)", g - gasleft());

        PrehensionVault.Call[] memory none = new PrehensionVault.Call[](0);
        bytes32 next2 = _commit(SEED, P, 2);
        sig = _sign(SEED, P, 1, vault.executeDigest(none, 0, next2));
        g = gasleft();
        vault.execute(none, 0, next2, sig);
        emit log_named_uint("execute: empty rotation (execution gas)", g - gasleft());
    }
}
