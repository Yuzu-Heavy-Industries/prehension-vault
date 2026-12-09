// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../src/PrehensionVault.sol";
import "../src/PrehensionVaultFactory.sol";
import "../src/PrehensionSafeGuard.sol";
import "./WotsRef.sol";

/// Minimal Safe stand-in with the exact guard call order of Safe v1.3 - v1.5 execTransaction:
/// verify owner ECDSA signatures over the Safe tx hash, nonce++, guard.checkTransaction,
/// execute (call or delegatecall), guard.checkAfterExecution(txHash, success).
/// Real Safe EIP-712 hashing is replaced by a keccak of the same fields (the guard only ever
/// reads the hash back from the Safe, so the guard logic under test is the same).
contract MockSafe {
    address[] public owners;
    uint256 public threshold;
    uint256 public nonce;
    address public guard;
    address public module;
    uint256 public marker;

    error GS013();

    constructor(address[] memory owners_, uint256 threshold_) {
        owners = owners_;
        threshold = threshold_;
    }

    receive() external payable {}

    modifier authorized() {
        require(msg.sender == address(this), "GS031");
        _;
    }

    function setGuard(address g) external authorized {
        guard = g;
    }

    function enableModule(address m) external authorized {
        module = m;
    }

    function changeThreshold(uint256 t) external authorized {
        threshold = t;
    }

    function getTransactionHash(
        address to,
        uint256 value,
        bytes calldata data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address refundReceiver,
        uint256 _nonce
    ) public view returns (bytes32) {
        return keccak256(
            abi.encode(
                block.chainid, address(this), to, value, keccak256(data), operation, safeTxGas, baseGas, gasPrice, gasToken,
                refundReceiver, _nonce
            )
        );
    }

    function execTransaction(
        address to,
        uint256 value,
        bytes calldata data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address payable refundReceiver,
        bytes memory signatures
    ) external payable returns (bool success) {
        bytes32 h;
        {
            h = getTransactionHash(to, value, data, operation, safeTxGas, baseGas, gasPrice, gasToken, refundReceiver, nonce);
            _checkSigs(h, signatures);
            nonce++;
        }
        {
            // forward the same args plus msg.sender to the guard, as Safe does
            address g = guard;
            if (g != address(0)) {
                (bool ok, bytes memory r) = g.call(_guardCalldata(msg.data[4:]));
                if (!ok) {
                    assembly {
                        revert(add(r, 32), mload(r))
                    }
                }
            }
        }
        success = _run(to, value, data, operation);
        if (guard != address(0)) PrehensionSafeGuard(guard).checkAfterExecution(h, success);
    }

    function _guardCalldata(bytes calldata args) internal view returns (bytes memory) {
        (
            address to,
            uint256 value,
            bytes memory data,
            uint8 operation,
            uint256 safeTxGas,
            uint256 baseGas,
            uint256 gasPrice,
            address gasToken,
            address refundReceiver,
            bytes memory signatures
        ) = abi.decode(args, (address, uint256, bytes, uint8, uint256, uint256, uint256, address, address, bytes));
        return abi.encodeWithSelector(
            PrehensionSafeGuard.checkTransaction.selector,
            to,
            value,
            data,
            operation,
            safeTxGas,
            baseGas,
            gasPrice,
            gasToken,
            refundReceiver,
            signatures,
            msg.sender
        );
    }

    function _run(address to, uint256 value, bytes calldata data, uint8 operation) internal returns (bool success) {
        if (operation == 1) (success,) = to.delegatecall(data);
        else (success,) = to.call{value: value}(data);
    }

    /// Safe v1.5 module path with a module guard.
    function execTransactionFromModule(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        returns (bool success)
    {
        require(msg.sender == module, "GS104");
        address g = guard;
        bytes32 h;
        if (g != address(0)) h = PrehensionSafeGuard(g).checkModuleTransaction(to, value, data, operation, msg.sender);
        (success,) = to.call{value: value}(data);
        if (g != address(0)) PrehensionSafeGuard(g).checkAfterModuleExecution(h, success);
    }

    function _checkSigs(bytes32 h, bytes memory sigs) internal view {
        require(sigs.length >= threshold * 65, "GS020");
        address last;
        for (uint256 k; k < threshold; ++k) {
            bytes32 r;
            bytes32 s;
            uint8 v;
            assembly {
                let p := add(add(sigs, 0x20), mul(k, 65))
                r := mload(p)
                s := mload(add(p, 0x20))
                v := byte(0, mload(add(p, 0x40)))
            }
            address o = ecrecover(h, v, r, s);
            require(o > last && _isOwner(o), "GS026");
            last = o;
        }
    }

    function _isOwner(address o) internal view returns (bool) {
        for (uint256 i; i < owners.length; ++i) if (owners[i] == o) return true;
        return false;
    }
}

contract Marker {
    uint256 public hits;

    function hit() external {
        ++hits;
    }
}

/// Delegatecall payload an attacker would use to rewrite Safe storage (here: guard slot 3).
contract GuardWiper {
    function wipe() external {
        assembly {
            sstore(3, 0)
        }
    }
}

contract PrehensionSafeGuardTest is WotsRef {
    uint256 constant GAS = 300_000;
    uint256 constant K1 = 0xA11CE;
    uint256 constant K2 = 0xB0B0B;

    PrehensionVault vault;
    PrehensionSafeGuard guard;
    MockSafe safe;
    Marker marker;
    uint256 pn; // next primary nonce the test will spend
    address eve = address(0xE7E);

    function setUp() public {
        PrehensionVaultFactory factory = new PrehensionVaultFactory();
        vault = factory.create(PKS, _commit(SEED, P, 0), _commit(RSEED, R, 0), 3 days, bytes32(0));
        address[] memory owners = new address[](2);
        (owners[0], owners[1]) = vm.addr(K1) < vm.addr(K2) ? (vm.addr(K1), vm.addr(K2)) : (vm.addr(K2), vm.addr(K1));
        safe = new MockSafe(owners, 2);
        vm.deal(address(safe), 10 ether);
        marker = new Marker();
        guard = new PrehensionSafeGuard(address(vault), address(safe), 2); // MODE_ALL
        // install: the owners themselves call setGuard (no guard yet, so no approval needed)
        _safeExec(address(safe), 0, abi.encodeCall(MockSafe.setGuard, (address(guard))), 0);
        require(safe.guard() == address(guard), "installed");
    }

    // ---------------- helpers ----------------
    /// Owners sign with ECDSA. In the threat model these keys belong to a quantum attacker.
    function _ownerSigs(bytes32 h) internal pure returns (bytes memory sigs) {
        (uint256 a, uint256 b) = vm.addr(K1) < vm.addr(K2) ? (K1, K2) : (K2, K1);
        (uint8 v1, bytes32 r1, bytes32 s1) = vm.sign(a, h);
        (uint8 v2, bytes32 r2, bytes32 s2) = vm.sign(b, h);
        sigs = abi.encodePacked(r1, s1, v1, r2, s2, v2);
    }

    function _hash(address to, uint256 value, bytes memory data, uint8 op, uint256 n) internal view returns (bytes32) {
        return safe.getTransactionHash(to, value, data, op, 0, 0, 0, address(0), address(0), n);
    }

    function _safeExec(address to, uint256 value, bytes memory data, uint8 op) internal returns (bool) {
        bytes32 h = _hash(to, value, data, op, safe.nonce());
        return safe.execTransaction(to, value, data, op, 0, 0, 0, address(0), payable(address(0)), _ownerSigs(h));
    }

    /// Builds valid owner signatures FIRST, then expects the Safe tx itself to revert.
    function _expectFail(address to, uint256 value, bytes memory data, uint8 op, bytes memory err) internal {
        bytes memory sigs = _ownerSigs(_hash(to, value, data, op, safe.nonce()));
        if (err.length == 0) vm.expectRevert();
        else vm.expectRevert(err);
        safe.execTransaction(to, value, data, op, 0, 0, 0, address(0), payable(address(0)), sigs);
    }

    function _notApproved(address to, uint256 value, bytes memory data, uint8 op) internal view returns (bytes memory) {
        return abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, _hash(to, value, data, op, safe.nonce()));
    }

    bytes4 PANIC = PrehensionSafeGuard.PanicLockActive.selector;

    function _vaultCall(address to, bytes memory data) internal returns (bool ok) {
        PrehensionVault.Call[] memory calls = _one(to, 0, data);
        bytes32 next = _commit(SEED, P, pn + 1);
        (ok,) = vault.execute(calls, GAS, next, _sign(SEED, P, pn, vault.executeDigest(calls, GAS, next)));
        ++pn;
    }

    function _approve(bytes32 h) internal {
        require(_vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (h))), "approve");
    }

    // ---------------- deadbolt ----------------
    function test_approvedTxExecutes() public {
        bytes memory data = abi.encodeCall(Marker.hit, ());
        bytes32 h = _hash(address(marker), 0, data, 0, safe.nonce());
        _approve(h);
        require(guard.approved(h), "approved");
        require(_safeExec(address(marker), 0, data, 0), "exec");
        require(marker.hits() == 1, "effect");
        require(!guard.approved(h), "consumed");
    }

    function test_unapprovedTxRejectedDespiteValidOwnerSigs() public {
        bytes memory data = abi.encodeCall(Marker.hit, ());
        _expectFail(address(marker), 0, data, 0, _notApproved(address(marker), 0, data, 0));
        require(marker.hits() == 0 && safe.nonce() == 1, "nothing ran");
    }

    function test_approvalIsSingleUse() public {
        bytes memory data = abi.encodeCall(Marker.hit, ());
        uint256 n = safe.nonce();
        bytes32 h = _hash(address(marker), 0, data, 0, n);
        _approve(h);
        bytes memory sigs = _ownerSigs(h);
        safe.execTransaction(address(marker), 0, data, 0, 0, 0, 0, address(0), payable(address(0)), sigs);
        // same payload again: Safe moved to a new nonce, so it is a new hash with no approval
        require(safe.nonce() == n + 1, "nonce moved");
        _expectFail(address(marker), 0, data, 0, _notApproved(address(marker), 0, data, 0));
        // the old signatures cannot be replayed either (Safe nonce moved, sig check fails first)
        vm.expectRevert(bytes("GS026"));
        safe.execTransaction(address(marker), 0, data, 0, 0, 0, 0, address(0), payable(address(0)), sigs);
        require(marker.hits() == 1, "ran once");
    }

    function test_approvalForWrongNonceDoesNotUnlock() public {
        bytes memory data = abi.encodeCall(Marker.hit, ());
        _approve(_hash(address(marker), 0, data, 0, safe.nonce() + 5));
        _expectFail(address(marker), 0, data, 0, _notApproved(address(marker), 0, data, 0));
    }

    function test_onlyVaultControlsGuard() public {
        vm.expectRevert(PrehensionSafeGuard.OnlyVault.selector);
        guard.approveSafeTx(bytes32(uint256(1)));
        vm.expectRevert(PrehensionSafeGuard.OnlyVault.selector);
        guard.setPanicLock(false);
        vm.expectRevert(PrehensionSafeGuard.OnlyVault.selector);
        guard.setDeadboltMode(0);
        vm.prank(address(safe));
        vm.expectRevert(PrehensionSafeGuard.OnlyVault.selector);
        guard.setDeadboltMode(0);
        vm.expectRevert(PrehensionSafeGuard.OnlySafe.selector);
        guard.checkTransaction(address(0), 0, "", 0, 0, 0, 0, address(0), payable(address(0)), "", address(0));
        vm.expectRevert(PrehensionSafeGuard.OnlySafe.selector);
        guard.checkAfterExecution(bytes32(0), true);
    }

    // ---------------- panic lock ----------------
    function test_panicLockFreezesCompromisedSafe() public {
        require(_vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setPanicLock, (true))), "lock");
        require(guard.panicLocked(), "locked");
        // even an approved tx with valid owner sigs is frozen
        bytes32 h = _hash(eve, 5 ether, "", 0, safe.nonce());
        _approve(h);
        _expectFail(eve, 5 ether, "", 0, abi.encodePacked(PANIC));
        // attacker tries to remove the guard
        _expectFail(address(safe), 0, abi.encodeCall(MockSafe.setGuard, (address(0))), 0, abi.encodePacked(PANIC));
        require(eve.balance == 0 && safe.guard() == address(guard), "nothing moved");
        // vault unlocks, approved tx now runs
        require(_vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setPanicLock, (false))), "unlock");
        require(_safeExec(eve, 5 ether, "", 0) && eve.balance == 5 ether, "after unlock");
    }

    function test_panicLockBlocksModules() public {
        // owners enable a module with vault approval (config change)
        bytes memory data = abi.encodeCall(MockSafe.enableModule, (address(this)));
        _approve(_hash(address(safe), 0, data, 0, safe.nonce()));
        require(_safeExec(address(safe), 0, data, 0), "module on");
        require(_vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setPanicLock, (true))), "lock");
        vm.expectRevert(PrehensionSafeGuard.PanicLockActive.selector);
        safe.execTransactionFromModule(address(marker), 0, abi.encodeCall(Marker.hit, ()), 0);
    }

    // ---------------- config lock (all modes, including OFF) ----------------
    function test_configChangesNeedVaultEvenWhenModeOff() public {
        require(_vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setDeadboltMode, (0))), "mode off");
        require(!guard.deadboltEnabled(), "off");
        // ordinary call passes without approval
        require(_safeExec(address(marker), 0, abi.encodeCall(Marker.hit, ()), 0), "ordinary");
        // removing the guard, changing threshold, enabling a module, delegatecall: all blocked
        bytes memory d1 = abi.encodeCall(MockSafe.setGuard, (address(0)));
        _expectFail(address(safe), 0, d1, 0, _notApproved(address(safe), 0, d1, 0));
        bytes memory d2 = abi.encodeCall(MockSafe.changeThreshold, (1));
        _expectFail(address(safe), 0, d2, 0, _notApproved(address(safe), 0, d2, 0));
        bytes memory d3 = abi.encodeCall(MockSafe.enableModule, (eve));
        _expectFail(address(safe), 0, d3, 0, _notApproved(address(safe), 0, d3, 0));
        GuardWiper w = new GuardWiper();
        bytes memory d4 = abi.encodeCall(GuardWiper.wipe, ());
        _expectFail(address(w), 0, d4, 1, _notApproved(address(w), 0, d4, 1));
        // calls aimed at the guard itself are config changes too
        bytes memory d5 = abi.encodeCall(PrehensionSafeGuard.setDeadboltMode, (0));
        _expectFail(address(guard), 0, d5, 0, _notApproved(address(guard), 0, d5, 0));
        require(safe.guard() == address(guard) && safe.threshold() == 2 && safe.module() == address(0), "intact");
    }

    function test_highRiskModeGatesValueOnly() public {
        require(_vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setDeadboltMode, (1))), "mode 1");
        require(_safeExec(address(marker), 0, abi.encodeCall(Marker.hit, ()), 0), "plain call ok");
        _expectFail(eve, 1 ether, "", 0, _notApproved(eve, 1 ether, "", 0));
        bytes32 h = _hash(eve, 1 ether, "", 0, safe.nonce());
        _approve(h);
        require(_safeExec(eve, 1 ether, "", 0) && eve.balance == 1 ether, "approved value");
    }

    function test_vaultApprovedGuardRemoval() public {
        bytes memory data = abi.encodeCall(MockSafe.setGuard, (address(0)));
        _approve(_hash(address(safe), 0, data, 0, safe.nonce()));
        require(_safeExec(address(safe), 0, data, 0), "removed");
        require(safe.guard() == address(0), "guard gone");
    }

    function test_moduleTxNeedsApprovalInModeAll() public {
        bytes memory en = abi.encodeCall(MockSafe.enableModule, (address(this)));
        _approve(_hash(address(safe), 0, en, 0, safe.nonce()));
        require(_safeExec(address(safe), 0, en, 0), "module on");
        bytes memory data = abi.encodeCall(Marker.hit, ());
        bytes32 mh = guard.moduleTxHash(address(marker), 0, data, 0, address(this));
        vm.expectRevert(abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, mh));
        safe.execTransactionFromModule(address(marker), 0, data, 0);
        _approve(mh);
        require(safe.execTransactionFromModule(address(marker), 0, data, 0), "module exec");
        vm.expectRevert(abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, mh));
        safe.execTransactionFromModule(address(marker), 0, data, 0);
        require(marker.hits() == 1, "once");
    }

    function test_supportsInterface() public view {
        require(guard.supportsInterface(0xe6d7a83a), "ITransactionGuard");
        require(guard.supportsInterface(type(IModuleGuard).interfaceId), "IModuleGuard");
        require(guard.supportsInterface(0x01ffc9a7), "ERC165");
        require(!guard.supportsInterface(0xffffffff), "none");
    }

    function test_gasGuard() public {
        bytes memory data = abi.encodeCall(Marker.hit, ());
        bytes32 h = _hash(address(marker), 0, data, 0, safe.nonce());
        _approve(h);
        bytes memory sigs = _ownerSigs(h);
        uint256 g = gasleft();
        safe.execTransaction(address(marker), 0, data, 0, 0, 0, 0, address(0), payable(address(0)), sigs);
        emit log_named_uint("mock Safe exec incl. guard (approved, MODE_ALL)", g - gasleft());
        PrehensionVault.Call[] memory calls = _one(address(guard), 0, abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (bytes32(uint256(9)))));
        bytes32 next = _commit(SEED, P, pn + 1);
        bytes32[67] memory s = _sign(SEED, P, pn, vault.executeDigest(calls, GAS, next));
        g = gasleft();
        vault.execute(calls, GAS, next, s);
        emit log_named_uint("vault execute -> approveSafeTx (execution gas)", g - gasleft());
    }
}
