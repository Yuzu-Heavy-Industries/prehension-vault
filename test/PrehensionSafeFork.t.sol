// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../src/PrehensionVault.sol";
import "../src/PrehensionVaultFactory.sol";
import "../src/PrehensionSafeGuard.sol";
import "./WotsRef.sol";

/// Fork-only cheatcodes (kept out of WotsRef so the local suites stay unchanged).
interface VmFork {
    function envOr(string calldata, string calldata) external view returns (string memory);
    function createSelectFork(string calldata) external returns (uint256);
    function skip(bool) external;
    function load(address, bytes32) external view returns (bytes32);
}

interface ISafeProxyFactory {
    function createProxyWithNonce(address singleton, bytes memory initializer, uint256 saltNonce)
        external
        returns (address proxy);
}

interface IRealSafe {
    function VERSION() external view returns (string memory);
    function setup(
        address[] calldata owners,
        uint256 threshold,
        address to,
        bytes calldata data,
        address fallbackHandler,
        address paymentToken,
        uint256 payment,
        address payable paymentReceiver
    ) external;
    function setGuard(address guard) external;
    function nonce() external view returns (uint256);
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
    ) external view returns (bytes32);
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
    ) external payable returns (bool success);
}

contract ForkMarker {
    uint256 public hits;

    function hit() external {
        ++hits;
    }
}

/// Runs PrehensionSafeGuard against the REAL canonical Safe bytecode on a fork.
/// Set FORK_RPC_URL (any chain with the canonical Safe deployments, e.g. Base). Without it
/// every test here is skipped, so plain `forge test` stays offline.
contract PrehensionSafeForkTest is WotsRef {
    VmFork constant vmf = VmFork(address(uint160(uint256(keccak256("hevm cheat code")))));

    // canonical Safe deployments (safe-global/safe-deployments), same address on every chain
    address constant FACTORY_141 = 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    address constant SAFE_L2_141 = 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762;
    address constant FACTORY_150 = 0x14F2982D601c9458F93bd70B218933A6f8165e7b;
    address constant SAFE_L2_150 = 0xEdd160fEBBD92E350D4D398fb636302fccd67C7e;
    // keccak256("guard_manager.guard.address")
    bytes32 constant GUARD_SLOT = 0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8;

    uint256 constant GAS = 300_000;
    uint256 constant K1 = 0xA11CE;
    uint256 constant K2 = 0xB0B0B;

    bool forked;
    PrehensionVault vault;
    PrehensionSafeGuard guard;
    IRealSafe safe;
    ForkMarker marker;
    uint256 pn;

    function setUp() public {
        string memory rpc = vmf.envOr("FORK_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return;
        vmf.createSelectFork(rpc);
        forked = true;
    }

    // ---------------- setup per version ----------------
    /// @return ok false if this Safe version is not deployed on the fork chain
    function _deploy(address factory, address singleton, string memory version) internal returns (bool ok) {
        if (!forked) {
            vmf.skip(true);
            return false;
        }
        if (factory.code.length == 0 || singleton.code.length == 0) {
            emit log_named_uint(string.concat("Safe ", version, " not deployed on this chain, skipped. chainid"), block.chainid);
            vmf.skip(true);
            return false;
        }
        require(keccak256(bytes(IRealSafe(singleton).VERSION())) == keccak256(bytes(version)), "VERSION mismatch");

        address[] memory owners = new address[](2);
        (owners[0], owners[1]) = vm.addr(K1) < vm.addr(K2) ? (vm.addr(K1), vm.addr(K2)) : (vm.addr(K2), vm.addr(K1));
        bytes memory init = abi.encodeCall(
            IRealSafe.setup, (owners, 2, address(0), "", address(0), address(0), 0, payable(address(0)))
        );
        safe = IRealSafe(ISafeProxyFactory(factory).createProxyWithNonce(singleton, init, uint256(keccak256("pv-fork"))));
        vm.deal(address(safe), 1 ether);

        PrehensionVaultFactory vf = new PrehensionVaultFactory();
        vault = vf.create(PKS, _commit(SEED, P, 0), _commit(RSEED, R, 0), 3 days, bytes32(0));
        pn = 0;
        guard = new PrehensionSafeGuard(address(vault), address(safe), 2); // MODE_ALL
        marker = new ForkMarker();

        // real Safe.setGuard: checks ERC-165 for the guard interface, then writes the guard slot
        require(_exec(address(safe), 0, abi.encodeCall(IRealSafe.setGuard, (address(guard)))), "setGuard");
        require(_guardSlot() == address(guard), "guard slot");
        return true;
    }

    // ---------------- helpers ----------------
    function _guardSlot() internal view returns (address) {
        return address(uint160(uint256(vmf.load(address(safe), GUARD_SLOT))));
    }

    function _hash(address to, uint256 value, bytes memory data, uint256 n) internal view returns (bytes32) {
        return safe.getTransactionHash(to, value, data, 0, 0, 0, 0, address(0), address(0), n);
    }

    function _sigs(bytes32 h) internal pure returns (bytes memory) {
        (uint256 a, uint256 b) = vm.addr(K1) < vm.addr(K2) ? (K1, K2) : (K2, K1);
        (uint8 v1, bytes32 r1, bytes32 s1) = vm.sign(a, h);
        (uint8 v2, bytes32 r2, bytes32 s2) = vm.sign(b, h);
        return abi.encodePacked(r1, s1, v1, r2, s2, v2);
    }

    function _exec(address to, uint256 value, bytes memory data) internal returns (bool) {
        bytes memory s = _sigs(_hash(to, value, data, safe.nonce()));
        return safe.execTransaction(to, value, data, 0, 0, 0, 0, address(0), payable(address(0)), s);
    }

    /// valid owner ECDSA sigs are built first, then the real Safe tx must revert with `err`
    function _expectFail(address to, uint256 value, bytes memory data, bytes memory err) internal {
        bytes memory s = _sigs(_hash(to, value, data, safe.nonce()));
        vm.expectRevert(err);
        safe.execTransaction(to, value, data, 0, 0, 0, 0, address(0), payable(address(0)), s);
    }

    function _vaultCall(address to, bytes memory data) internal {
        PrehensionVault.Call[] memory calls = _one(to, 0, data);
        bytes32 next = _commit(SEED, P, pn + 1);
        (bool ok,) = vault.execute(calls, GAS, next, _sign(SEED, P, pn, vault.executeDigest(calls, GAS, next)));
        require(ok, "vault call");
        ++pn;
    }

    // ---------------- scenarios ----------------
    function _unauthorizedReverts() internal {
        bytes memory hit = abi.encodeCall(ForkMarker.hit, ());
        uint256 n = safe.nonce();
        _expectFail(
            address(marker), 0, hit, abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, _hash(address(marker), 0, hit, n))
        );
        bytes memory unguard = abi.encodeCall(IRealSafe.setGuard, (address(0)));
        _expectFail(
            address(safe), 0, unguard, abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, _hash(address(safe), 0, unguard, n))
        );
        _expectFail(address(this), 0.5 ether, "", abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, _hash(address(this), 0.5 ether, "", n)));
        require(safe.nonce() == n && marker.hits() == 0 && _guardSlot() == address(guard), "nothing ran");
    }

    function _approvedRunsOnce() internal {
        bytes memory hit = abi.encodeCall(ForkMarker.hit, ());
        uint256 n = safe.nonce();
        bytes32 h = _hash(address(marker), 0, hit, n); // the real Safe EIP-712 hash
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (h)));
        require(guard.approved(h), "approved");
        bytes memory s = _sigs(h);
        require(safe.execTransaction(address(marker), 0, hit, 0, 0, 0, 0, address(0), payable(address(0)), s), "exec");
        require(marker.hits() == 1 && safe.nonce() == n + 1, "ran");
        require(!guard.approved(h), "consumed");
        // identical payload at the next nonce has no approval
        _expectFail(
            address(marker), 0, hit, abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, _hash(address(marker), 0, hit, n + 1))
        );
        // vault-approved guard removal works on real bytecode too
        bytes memory unguard = abi.encodeCall(IRealSafe.setGuard, (address(0)));
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (_hash(address(safe), 0, unguard, n + 1))));
        require(_exec(address(safe), 0, unguard), "unguard");
        require(_guardSlot() == address(0), "guard removed");
    }

    function _panicBlocks() internal {
        bytes memory hit = abi.encodeCall(ForkMarker.hit, ());
        bytes32 h = _hash(address(marker), 0, hit, safe.nonce());
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (h)));
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setPanicLock, (true)));
        bytes memory panic = abi.encodeWithSelector(PrehensionSafeGuard.PanicLockActive.selector);
        _expectFail(address(marker), 0, hit, panic);
        _expectFail(address(safe), 0, abi.encodeCall(IRealSafe.setGuard, (address(0))), panic);
        require(marker.hits() == 0 && _guardSlot() == address(guard), "frozen");
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setPanicLock, (false)));
        require(_exec(address(marker), 0, hit) && marker.hits() == 1, "after unlock");
    }

    // ---------------- Safe v1.4.1 ----------------
    function test_fork141_setGuard() public {
        if (!_deploy(FACTORY_141, SAFE_L2_141, "1.4.1")) return;
        emit log_named_uint("Safe 1.4.1 guard installed on chainid", block.chainid);
    }

    function test_fork141_unauthorizedReverts() public {
        if (_deploy(FACTORY_141, SAFE_L2_141, "1.4.1")) _unauthorizedReverts();
    }

    function test_fork141_approvedRunsOnce() public {
        if (_deploy(FACTORY_141, SAFE_L2_141, "1.4.1")) _approvedRunsOnce();
    }

    function test_fork141_panicBlocks() public {
        if (_deploy(FACTORY_141, SAFE_L2_141, "1.4.1")) _panicBlocks();
    }

    // ---------------- Safe v1.5.0 ----------------
    function test_fork150_setGuard() public {
        if (!_deploy(FACTORY_150, SAFE_L2_150, "1.5.0")) return;
        emit log_named_uint("Safe 1.5.0 guard installed on chainid", block.chainid);
    }

    function test_fork150_unauthorizedReverts() public {
        if (_deploy(FACTORY_150, SAFE_L2_150, "1.5.0")) _unauthorizedReverts();
    }

    function test_fork150_approvedRunsOnce() public {
        if (_deploy(FACTORY_150, SAFE_L2_150, "1.5.0")) _approvedRunsOnce();
    }

    function test_fork150_panicBlocks() public {
        if (_deploy(FACTORY_150, SAFE_L2_150, "1.5.0")) _panicBlocks();
    }
}
