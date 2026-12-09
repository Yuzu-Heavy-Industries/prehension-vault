// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../src/PrehensionVault.sol";
import "../src/PrehensionVaultFactory.sol";
import "./WotsRef.sol";

contract Counter {
    uint256 public n;

    function inc() external {
        ++n;
    }
}

contract Boom {
    function boom() external pure {
        revert("boom");
    }
}

contract PrehensionVaultTest is WotsRef {
    uint256 constant GAS = 200_000;

    PrehensionVaultFactory factory;
    PrehensionVault vault;
    bytes32 C0;
    bytes32 R0;
    address bob = address(0xB0B);

    function setUp() public {
        factory = new PrehensionVaultFactory();
        C0 = _commit(SEED, P, 0);
        R0 = _commit(RSEED, R, 0);
        vault = factory.create(PKS, C0, R0, 3 days, bytes32(0));
        vm.deal(address(vault), 10 ether);
    }

    function _exec(uint256 n, PrehensionVault.Call[] memory calls) internal returns (bool ok) {
        bytes32 next = _commit(SEED, P, n + 1);
        bytes32 d = vault.executeDigest(calls, GAS, next);
        (ok,) = vault.execute(calls, GAS, next, _sign(SEED, P, n, d));
    }

    // ---------------- deployment ----------------
    function test_factoryPredictsAddress() public view {
        require(address(vault) == factory.predict(PKS, C0, R0, 3 days, bytes32(0)), "predict");
        require(vault.PK_SEED() == PKS && vault.primary() == C0 && vault.recoveryDelay() == 3 days, "init");
    }

    function test_factorySaltBindsPkSeed() public {
        address other = factory.predict(keccak256("other pk seed"), C0, R0, 3 days, bytes32(0));
        require(other != address(vault), "pkSeed not in salt");
        PrehensionVault v2 = factory.create(keccak256("other pk seed"), C0, R0, 3 days, bytes32(0));
        require(address(v2) == other, "predict v2");
    }

    function test_constructorGuards() public {
        vm.expectRevert(PrehensionVault.DelayTooShort.selector);
        factory.create(PKS, C0, keccak256("r"), 1 hours, bytes32(0));
        vm.expectRevert(PrehensionVault.BadCommitment.selector);
        factory.create(PKS, bytes32(0), bytes32(0), 0, bytes32(0));
        vm.expectRevert(PrehensionVault.BadSeed.selector);
        factory.create(bytes32(0), C0, R0, 3 days, bytes32(uint256(7)));
    }

    // ---------------- primary ----------------
    function test_executeRotatesAndReplayFails() public {
        PrehensionVault.Call[] memory calls = _one(bob, 1 ether, "");
        bytes32 next = _commit(SEED, P, 1);
        bytes32 d = vault.executeDigest(calls, GAS, next);
        bytes32[67] memory sig = _sign(SEED, P, 0, d);
        (bool ok,) = vault.execute(calls, GAS, next, sig);
        require(ok && bob.balance == 1 ether, "exec");
        require(vault.primary() == next && vault.primaryNonce() == 1, "rotated");

        vm.expectRevert(PrehensionVault.BadCommitment.selector); // spent key is gone
        vault.execute(calls, GAS, next, sig);

        require(_exec(1, _one(bob, 2 ether, "")), "second");
        require(bob.balance == 3 ether && vault.primaryNonce() == 2, "second state");
    }

    function test_tamperedActionRejected() public {
        PrehensionVault.Call[] memory calls = _one(bob, 1 ether, "");
        bytes32 next = _commit(SEED, P, 1);
        bytes32[67] memory sig = _sign(SEED, P, 0, vault.executeDigest(calls, GAS, next));
        vm.expectRevert(PrehensionVault.BadSignature.selector);
        vault.execute(_one(address(0xBAD), 1 ether, ""), GAS, next, sig);
        vm.expectRevert(PrehensionVault.BadSignature.selector);
        vault.execute(calls, GAS, keccak256("attacker key"), sig);
        vm.expectRevert(PrehensionVault.BadSignature.selector);
        vault.execute(calls, GAS + 1, next, sig);
    }

    /// Advancing a revealed chain forges higher digits, but the checksum chains would have to run backwards.
    function test_cannotForgeByAdvancingChain() public view {
        bytes32 d = bytes32(uint256(keccak256("x")) & ~(uint256(15) << 252)); // first digit 0
        bytes32[67] memory sig = _sign(SEED, P, 0, d);
        require(vault.wotsRoot(P, 0, d, sig) == C0, "valid");
        bytes32 d2 = bytes32(uint256(d) | (uint256(1) << 252)); // first digit 1
        sig[0] = _f(P, 0, 0, 0, sig[0]);
        require(vault.wotsRoot(P, 0, d2, sig) != C0, "forged");
    }

    function test_batchAtomicAndKeyStillSpent() public {
        Counter c = new Counter();
        Boom b = new Boom();
        PrehensionVault.Call[] memory calls = new PrehensionVault.Call[](2);
        calls[0] = PrehensionVault.Call(address(c), 0, abi.encodeCall(Counter.inc, ()));
        calls[1] = PrehensionVault.Call(address(b), 0, abi.encodeCall(Boom.boom, ()));
        require(!_exec(0, calls), "should fail");
        require(c.n() == 0, "rolled back");
        require(vault.primaryNonce() == 1 && vault.primary() == _commit(SEED, P, 1), "key spent");
    }

    function test_batchSucceeds() public {
        Counter c = new Counter();
        PrehensionVault.Call[] memory calls = new PrehensionVault.Call[](3);
        calls[0] = PrehensionVault.Call(address(c), 0, abi.encodeCall(Counter.inc, ()));
        calls[1] = PrehensionVault.Call(address(c), 0, abi.encodeCall(Counter.inc, ()));
        calls[2] = PrehensionVault.Call(bob, 1 ether, "");
        require(_exec(0, calls), "batch");
        require(c.n() == 2 && bob.balance == 1 ether, "effects");
    }

    function test_runBatchOnlySelf() public {
        vm.expectRevert(PrehensionVault.OnlySelf.selector);
        vault.runBatch(_one(bob, 1 ether, ""));
    }

    function test_relayerCannotStarveBatch() public {
        PrehensionVault.Call[] memory calls = _one(bob, 1 ether, "");
        bytes32 next = _commit(SEED, P, 1);
        uint256 callGas = 5_000_000;
        bytes32[67] memory sig = _sign(SEED, P, 0, vault.executeDigest(calls, callGas, next));
        vm.expectRevert(PrehensionVault.InsufficientGas.selector);
        vault.execute{gas: 1_500_000}(calls, callGas, next, sig);
        require(vault.primaryNonce() == 0, "key not burned");
    }

    // ---------------- tweak binding (FIPS 205-style ADRS) ----------------
    function test_signatureBoundToRoleNonceChainAndPkSeed() public {
        bytes32 d = keccak256("bound");
        bytes32[67] memory sig = _sign(SEED, P, 0, d);
        require(vault.wotsRoot(P, 0, d, sig) == C0, "valid");
        require(vault.wotsRoot(P, 1, d, sig) != C0, "nonce not bound");
        require(vault.wotsRoot(R, 0, d, sig) != C0, "role not bound");
        PrehensionVault v2 = factory.create(keccak256("other pk seed"), C0, R0, 3 days, bytes32(0));
        require(v2.wotsRoot(P, 0, d, sig) != C0, "pkSeed not bound");
        vm.chainId(8453);
        require(vault.wotsRoot(P, 0, d, sig) != C0, "chain id not bound");
    }

    function test_adrsLayout() public view {
        bytes32 a = vault.adrs(2, 0x0102030405060708, 0x4142, 0x0e, 1);
        bytes32 want = bytes32(
            (uint256(uint64(block.chainid)) << 192) | (uint256(2) << 184) | (uint256(0x0102030405060708) << 120)
                | (uint256(0x4142) << 104) | (uint256(0x0e) << 96) | (uint256(1) << 88)
        );
        require(a == want, "layout");
        require(uint256(a) & ((uint256(1) << 88) - 1) == 0, "low bits zero");
    }

    function testFuzz_adrsMatchesReference(uint8 role, uint64 n, uint16 i, uint8 j, uint8 t) public view {
        require(vault.adrs(role, n, i, j, t) == _adrs(role, n, i, j, t), "adrs");
    }

    // ---------------- recovery ----------------
    function _initRecovery(bytes32 newP) internal {
        bytes32 nextR = _commit(RSEED, R, 1);
        bytes32 d = vault.recoveryDigest(newP, nextR);
        vault.initiateRecovery(newP, nextR, _sign(RSEED, R, 0, d));
    }

    function test_recoveryAfterDelay() public {
        bytes32 newP = _commit(NSEED, P, 0);
        _initRecovery(newP);
        require(vault.recovery() == _commit(RSEED, R, 1) && vault.recoveryNonce() == 1, "recovery rotated");
        vm.expectRevert(PrehensionVault.RecoveryNotReady.selector);
        vault.finalizeRecovery();
        vm.warp(block.timestamp + 3 days);
        vault.finalizeRecovery();
        require(vault.primary() == newP, "new primary");

        PrehensionVault.Call[] memory calls = _one(bob, 1 ether, "");
        bytes32 next = _commit(NSEED, P, 1);
        bytes32 d = vault.executeDigest(calls, GAS, next);
        vm.expectRevert(PrehensionVault.BadSignature.selector);
        vault.execute(calls, GAS, next, _sign(SEED, P, 0, d));
        (bool ok,) = vault.execute(calls, GAS, next, _sign(NSEED, P, 0, d));
        require(ok && bob.balance == 1 ether, "new key exec");
    }

    /// The new primary must be committed at the nonce it will be used at: primaryNonce.
    function test_recoveryAtNonzeroPrimaryNonce() public {
        require(_exec(0, _one(bob, 1 ether, "")), "use primary once");
        bytes32 newP = _commit(NSEED, P, 1);
        _initRecovery(newP);
        vm.warp(block.timestamp + 3 days);
        vault.finalizeRecovery();
        PrehensionVault.Call[] memory calls = _one(bob, 1 ether, "");
        bytes32 next = _commit(NSEED, P, 2);
        (bool ok,) = vault.execute(calls, GAS, next, _sign(NSEED, P, 1, vault.executeDigest(calls, GAS, next)));
        require(ok && bob.balance == 2 ether, "recovered key at nonce 1");
    }

    function test_primaryVetoesRecovery() public {
        _initRecovery(_commit(NSEED, P, 0));
        require(_exec(0, new PrehensionVault.Call[](0)), "noop rotation");
        require(vault.pendingReadyAt() == 0, "cancelled");
        vm.warp(block.timestamp + 3 days);
        vm.expectRevert(PrehensionVault.NoPendingRecovery.selector);
        vault.finalizeRecovery();
        require(vault.primary() == _commit(SEED, P, 1), "primary kept");
    }

    function test_noRecoveryConfigured() public {
        PrehensionVault v = factory.create(PKS, C0, bytes32(0), 0, bytes32(uint256(1)));
        bytes32[67] memory sig;
        vm.expectRevert(PrehensionVault.NoRecovery.selector);
        v.initiateRecovery(keccak256("p"), keccak256("n"), sig);
    }

    // ---------------- off-chain signer vectors (scripts/wots.mjs; HTML signer checked against it) ----------------
    function test_offchainToolMatches() public view {
        require(vm.parseBytes32(vm.readFile("vectors/commit0.txt")) == C0, "commit mismatch");
        bytes32[] memory s = vm.parseJsonBytes32Array(vm.readFile("vectors/sig.json"), ".sig");
        bytes32[67] memory sig;
        for (uint256 i; i < 67; ++i) sig[i] = s[i];
        require(vault.wotsRoot(P, 0, keccak256("vector digest"), sig) == C0, "node sig mismatch");
    }

    function test_offchainDigestsMatch() public view {
        string memory j = vm.readFile("vectors/digests.json");
        bytes32 next = _commit(SEED, P, 1);
        require(vm.parseJsonBytes32(j, ".commit1") == next, "commit1");
        address v = address(0xc0ffe);
        PrehensionVault.Call[] memory calls = new PrehensionVault.Call[](2);
        calls[0] = PrehensionVault.Call(address(0xb0b), 1 ether, "");
        calls[1] = PrehensionVault.Call(address(0xaa), 0, hex"deadbeef0102");
        bytes32 dom = vault.DOMAIN();
        require(
            vm.parseJsonBytes32(j, ".execute")
                == keccak256(abi.encode(dom, block.chainid, v, uint8(1), uint256(3), keccak256(abi.encode(calls)), uint256(250000), next)),
            "execute digest"
        );
        require(
            vm.parseJsonBytes32(j, ".rotate")
                == keccak256(
                    abi.encode(dom, block.chainid, v, uint8(1), uint256(3), keccak256(abi.encode(new PrehensionVault.Call[](0))), uint256(0), next)
                ),
            "rotate digest"
        );
        require(
            vm.parseJsonBytes32(j, ".recovery")
                == keccak256(abi.encode(dom, block.chainid, v, uint8(2), uint256(2), keccak256("new primary"), next)),
            "recovery digest"
        );
    }

    /// The formula the vectors are checked against is the vault's own.
    function test_vaultDigestFormula() public view {
        PrehensionVault.Call[] memory calls = _one(bob, 1 ether, hex"01");
        bytes32 next = keccak256("n");
        require(
            vault.executeDigest(calls, 7, next)
                == keccak256(abi.encode(vault.DOMAIN(), block.chainid, address(vault), uint8(1), uint256(0), keccak256(abi.encode(calls)), uint256(7), next)),
            "executeDigest"
        );
        require(
            vault.recoveryDigest(C0, next)
                == keccak256(abi.encode(vault.DOMAIN(), block.chainid, address(vault), uint8(2), uint256(0), C0, next)),
            "recoveryDigest"
        );
    }

    // ---------------- signature scheme fuzz ----------------
    function testFuzz_roundtrip(bytes32 d) public view {
        require(vault.wotsRoot(P, 0, d, _sign(SEED, P, 0, d)) == C0, "roundtrip");
    }

    function testFuzz_tamperedElementRejected(bytes32 d, uint256 idx, bytes32 junk) public view {
        bytes32[67] memory sig = _sign(SEED, P, 0, d);
        idx = idx % 67;
        vm.assume(junk != sig[idx]);
        sig[idx] = junk;
        require(vault.wotsRoot(P, 0, d, sig) != C0, "tamper accepted");
    }

    function testFuzz_wrongDigestRejected(bytes32 d, bytes32 d2) public view {
        vm.assume(d != d2);
        require(vault.wotsRoot(P, 0, d2, _sign(SEED, P, 0, d)) != C0, "cross-digest accepted");
    }
}
