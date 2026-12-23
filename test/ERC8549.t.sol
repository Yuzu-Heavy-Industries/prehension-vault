// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {PrehensionVault} from "../src/PrehensionVault.sol";
import {PrehensionSafeGuard} from "../src/PrehensionSafeGuard.sol";
import {PrehensionSafe8549Handler} from "../src/PrehensionSafe8549Handler.sol";
import {IPostQuantumAccount, IERC165} from "../src/interfaces/IPostQuantumAccount.sol";
import {WotsRef} from "./WotsRef.sol";
import {VmFork, ISafeProxyFactory, IRealSafe, ForkMarker} from "./PrehensionSafeFork.t.sol";

interface VmLogs {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
    function store(address, bytes32, bytes32) external;
    function etch(address, bytes calldata) external;
}

interface ISafeMore {
    function setFallbackHandler(address handler) external;
    function setModuleGuard(address guard) external;
    function enableModule(address module) external;
    function isModuleEnabled(address module) external view returns (bool);
    function getOwners() external view returns (address[] memory);
    function execTransactionFromModule(address to, uint256 value, bytes memory data, uint8 operation)
        external
        returns (bool success);
}

interface IERC1271 {
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
}

interface ICompatHandler {
    function getMessageHashForSafe(address safe, bytes memory message) external view returns (bytes32);
}

/// The ERC-8549 tracker procedure (draft, ethereum/ERCs PR 2327), in order, stopping at the first match.
library Tracker {
    string constant NOT_STATED = "not stated";
    string constant CLASSICAL = "classical";
    string constant UPGRADEABLE = "upgradeable by others";
    string constant HYBRID = "hybrid";
    string constant PQ_ONLY = "post-quantum only";

    function label(address a) internal view returns (string memory) {
        // 1. raw code: empty, or an EIP-7702 designator (0xef0100 || address)
        bytes memory code = a.code;
        if (code.length == 0) return CLASSICAL;
        if (code.length == 23 && bytes3(code) == 0xef0100) return CLASSICAL;
        // 2. does it answer ERC-165 for this interface?
        (bool ok, bytes memory r) = a.staticcall(abi.encodeCall(IERC165.supportsInterface, (bytes4(0xe8c2c2bc))));
        if (!ok || r.length < 32 || abi.decode(r, (uint256)) != 1) return NOT_STATED;
        // 3. any classical authority
        if (IPostQuantumAccount(a).classicalAuthorities().length != 0) return CLASSICAL;
        // 4. any upgrade authority other than the account itself
        address[] memory u = IPostQuantumAccount(a).upgradeAuthorities();
        for (uint256 i; i < u.length; ++i) if (u[i] != a) return UPGRADEABLE;
        // 5. any classical co-signer; 6. otherwise
        return IPostQuantumAccount(a).classicalCosigners().length != 0 ? HYBRID : PQ_ONLY;
    }
}

abstract contract ERC8549Base is WotsRef {
    VmLogs constant vml = VmLogs(address(uint160(uint256(keccak256("hevm cheat code")))));
    bytes32 constant GUARD_SLOT = 0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8;
    bytes32 constant MODULE_GUARD_SLOT = 0xb104e0b93118902c651344349b610029d694cfdec91c589c91ebafbcd0289947;
    uint256 constant GAS = 300_000;

    PrehensionVault vault;
    PrehensionSafeGuard guard;
    PrehensionSafe8549Handler handler;
    uint256 pn;

    function _newVault() internal {
        vault = new PrehensionVault(PKS, _commit(SEED, P, 0), _commit(RSEED, R, 0), 3 days);
    }

    function _vaultCall(address to, bytes memory data) internal {
        PrehensionVault.Call[] memory calls = _one(to, 0, data);
        bytes32 next = _commit(SEED, P, pn + 1);
        (bool ok,) = vault.execute(calls, GAS, next, _sign(SEED, P, pn, vault.executeDigest(calls, GAS, next)));
        require(ok, "vault call");
        ++pn;
    }

    function _assertLabel(address a, string memory want) internal view {
        string memory got = Tracker.label(a);
        require(keccak256(bytes(got)) == keccak256(bytes(want)), string.concat("label: ", got, ", want: ", want));
    }

    function _eq(address[] memory a, address[] memory b, string memory what) internal pure {
        require(keccak256(abi.encode(a)) == keccak256(abi.encode(b)), what);
    }

    function _list(address a) internal pure returns (address[] memory l) {
        l = new address[](1);
        l[0] = a;
    }

    function _join(address[] memory a, address b) internal pure returns (address[] memory l) {
        l = new address[](a.length + 1);
        for (uint256 i; i < a.length; ++i) l[i] = a[i];
        l[a.length] = b;
    }

    function _facts(address a, address[] memory auth, address[] memory cos, address[] memory upg) internal view {
        IPostQuantumAccount q = IPostQuantumAccount(a);
        _eq(q.classicalAuthorities(), auth, "classicalAuthorities");
        _eq(q.classicalCosigners(), cos, "classicalCosigners");
        _eq(q.upgradeAuthorities(), upg, "upgradeAuthorities");
    }

    function _forwardsKey(address a) internal view {
        IPostQuantumAccount q = IPostQuantumAccount(a);
        require(keccak256(bytes(q.pqScheme())) == keccak256("wots+-keccak256-w16"), "scheme");
        require(q.pqKeyCommitment() == vault.primary() && q.pqKeyIndex() == vault.primaryNonce(), "key");
    }

    function _noKey(address a) internal view {
        IPostQuantumAccount q = IPostQuantumAccount(a);
        require(bytes(q.pqScheme()).length == 0 && q.pqKeyCommitment() == 0 && q.pqKeyIndex() == 0, "key not cleared");
    }
}

/// Local Safe stand-in: same slots, same paging, handler reached by CALL with the caller appended.
contract SafeStub {
    string public VERSION;
    address[] internal owners;
    address[] internal modules;
    address public handler;

    constructor(string memory v, address[] memory o) {
        VERSION = v;
        owners = o;
    }

    function setHandler(address h) external {
        handler = h;
    }

    function addModule(address m) external {
        modules.push(m);
    }

    function getOwners() external view returns (address[] memory) {
        return owners;
    }

    function getStorageAt(uint256 offset, uint256 length) external view returns (bytes memory r) {
        r = new bytes(length * 32);
        for (uint256 i; i < length; ++i) {
            assembly {
                mstore(add(add(r, 32), mul(i, 32)), sload(add(offset, i)))
            }
        }
    }

    function getModulesPaginated(address start, uint256 size) external view returns (address[] memory a, address next) {
        require(start == address(1), "stub pages from the sentinel only");
        uint256 n = modules.length < size ? modules.length : size;
        a = new address[](n);
        for (uint256 i; i < n; ++i) a[i] = modules[i];
        next = n == modules.length ? address(1) : a[n - 1];
    }

    receive() external payable {}

    fallback(bytes calldata data) external returns (bytes memory) {
        (bool ok, bytes memory r) = handler.call(abi.encodePacked(data, msg.sender));
        if (!ok) {
            assembly {
                revert(add(r, 32), mload(r))
            }
        }
        return r;
    }
}

/// Claims whatever it is told to, to drive the tracker through every branch.
contract FactsMock {
    address[] public auth;
    address[] public cos;
    address[] public upg;

    function set(address[] memory a, address[] memory c, address[] memory u) external {
        (auth, cos, upg) = (a, c, u);
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == 0xe8c2c2bc;
    }

    function classicalAuthorities() external view returns (address[] memory) {
        return auth;
    }

    function classicalCosigners() external view returns (address[] memory) {
        return cos;
    }

    function upgradeAuthorities() external view returns (address[] memory) {
        return upg;
    }
}

contract Reverter {
    fallback() external {
        revert("no");
    }
}

contract ERC8549Test is ERC8549Base {
    address[] none;
    address[] owners;

    function setUp() public {
        _newVault();
        owners.push(address(0xA1));
        owners.push(address(0xA2));
    }

    // ---------------- interface id ----------------
    function test_interfaceId() public {
        require(type(IPostQuantumAccount).interfaceId == bytes4(0xe8c2c2bc), "id");
        require(type(IERC165).interfaceId == bytes4(0x01ffc9a7), "erc165 id");
        SafeStub s = _stub("1.5.0", 2);
        address[3] memory all = [address(vault), address(handler), address(s)];
        for (uint256 i; i < 3; ++i) {
            require(IERC165(all[i]).supportsInterface(0xe8c2c2bc), "8549");
            require(IERC165(all[i]).supportsInterface(0x01ffc9a7), "165");
            require(!IERC165(all[i]).supportsInterface(0xffffffff), "ffffffff");
        }
        require(IERC165(address(vault)).supportsInterface(0x150b7a02), "721 kept");
        require(IERC165(address(vault)).supportsInterface(0x4e2312e0), "1155 kept");
    }

    // ---------------- tracker ----------------
    function test_trackerEveryBranch() public {
        _assertLabel(address(0xDEAD), Tracker.CLASSICAL); // no code
        address d = address(0x7702);
        vml.etch(d, abi.encodePacked(hex"ef0100", address(vault)));
        _assertLabel(d, Tracker.CLASSICAL); // delegated EOA, although the delegate claims empty lists
        _assertLabel(address(this), Tracker.NOT_STATED);
        _assertLabel(address(new Reverter()), Tracker.NOT_STATED);

        FactsMock m = new FactsMock();
        address[] memory x = _list(address(0xE));
        _assertLabel(address(m), Tracker.PQ_ONLY);
        m.set(none, x, none);
        _assertLabel(address(m), Tracker.HYBRID);
        m.set(none, x, x);
        _assertLabel(address(m), Tracker.UPGRADEABLE);
        m.set(x, x, x);
        _assertLabel(address(m), Tracker.CLASSICAL);
        m.set(none, none, _list(address(m))); // only itself: not "others"
        _assertLabel(address(m), Tracker.PQ_ONLY);
    }

    // ---------------- standalone vault ----------------
    function test_vaultIsPostQuantumOnly() public view {
        _assertLabel(address(vault), Tracker.PQ_ONLY);
        _facts(address(vault), none, none, none);
        _forwardsKey(address(vault));
        require(vault.pqKeyIndex() == 0 && vault.pqKeyCommitment() == _commit(SEED, P, 0), "initial key");
    }

    /// Walks the deployed opcodes: no DELEGATECALL / CALLCODE (no proxy or module path), no STATICCALL
    /// (how solc reaches the ecrecover precompile), no SELFDESTRUCT, no CREATE. ERC-1271 is not answered.
    function test_vaultHasNoClassicalPath() public view {
        bytes memory c = address(vault).code;
        uint256 end = c.length - 2 - ((uint256(uint8(c[c.length - 2])) << 8) | uint8(c[c.length - 1])); // drop CBOR metadata
        uint256 calls;
        for (uint256 i; i < end; ++i) {
            uint8 op = uint8(c[i]);
            if (op >= 0x60 && op <= 0x7f) {
                i += op - 0x5f;
                continue;
            }
            require(op != 0xf4 && op != 0xf2 && op != 0xfa && op != 0xff && op != 0xf0 && op != 0xf5, "forbidden opcode");
            if (op == 0xf1) ++calls;
        }
        require(calls == 2, "only execute -> runBatch and runBatch -> target");
        (bool ok,) = address(vault).staticcall(abi.encodeCall(IERC1271.isValidSignature, (bytes32(0), new bytes(65))));
        require(!ok, "answers ERC-1271");
    }

    /// Exactly one PQKeyRotated(index, next) from the vault in the recorded logs.
    function _oneRotation(uint256 index, bytes32 next) internal {
        VmLogs.Log[] memory l = vml.getRecordedLogs();
        uint256 n;
        for (uint256 i; i < l.length; ++i) {
            if (l[i].topics[0] != IPostQuantumAccount.PQKeyRotated.selector) continue;
            ++n;
            require(l[i].emitter == address(vault) && l[i].topics.length == 2, "emitter");
            require(uint256(l[i].topics[1]) == index && abi.decode(l[i].data, (bytes32)) == next, "rotation args");
        }
        require(n == 1, "want exactly one PQKeyRotated");
    }

    function _run(uint256 n, PrehensionVault.Call[] memory calls) internal returns (bool ok, bytes32 next) {
        next = _commit(SEED, P, n + 1);
        bytes32[67] memory sig = _sign(SEED, P, n, vault.executeDigest(calls, GAS, next));
        vml.recordLogs();
        (ok,) = vault.execute(calls, GAS, next, sig);
        require(vault.pqKeyCommitment() == next && vault.pqKeyIndex() == n + 1, "moved together");
    }

    function test_rotatedOnExecuteAndEmptyBatch() public {
        (bool ok, bytes32 next) = _run(0, _one(address(0xB0B), 0, ""));
        require(ok, "exec");
        _oneRotation(0, next);
        (ok, next) = _run(1, new PrehensionVault.Call[](0));
        require(ok, "empty");
        _oneRotation(1, next);
    }

    /// ERC-8549 rule 3
    function test_rotatedWhenBatchReverts() public {
        (bool ok, bytes32 next) = _run(0, _one(address(new Reverter()), 0, hex"01020304"));
        require(!ok, "batch must fail");
        _oneRotation(0, next);
    }

    function test_rejectedSignatureDoesNotRotate() public {
        bytes32[67] memory junk;
        vm.expectRevert(PrehensionVault.BadSignature.selector);
        vault.execute(new PrehensionVault.Call[](0), 0, keccak256("n"), junk);
        require(vault.pqKeyIndex() == 0 && vault.pqKeyCommitment() == _commit(SEED, P, 0), "moved");
    }

    /// Emits on finalization only. NOTE: v0.1.0 recovery installs the new key at the SAME primaryNonce,
    /// so the commitment changes and the index does not. ERC-8549 rule 2 wants them to change together.
    /// This pins the current behaviour; fixing it means changing which nonce a recovery key is made for.
    function test_rotatedOnRecoveryFinalization() public {
        (, bytes32 cur) = _run(0, new PrehensionVault.Call[](0));
        bytes32 newP = _commit(NSEED, P, 1);
        bytes32 nextR = _commit(RSEED, R, 1);
        bytes32[67] memory sig = _sign(RSEED, R, 0, vault.recoveryDigest(newP, nextR));
        vml.recordLogs();
        vault.initiateRecovery(newP, nextR, sig);
        VmLogs.Log[] memory l = vml.getRecordedLogs();
        for (uint256 i; i < l.length; ++i) {
            require(l[i].topics[0] != IPostQuantumAccount.PQKeyRotated.selector, "rotated early");
        }
        require(vault.pqKeyCommitment() == cur, "changed early");

        vm.warp(block.timestamp + 3 days);
        vml.recordLogs();
        vault.finalizeRecovery();
        _oneRotation(1, newP);
        require(vault.pqKeyCommitment() == newP && vault.pqKeyIndex() == 1, "recovered key, same index");
        _assertLabel(address(vault), Tracker.PQ_ONLY);
    }

    // ---------------- handler on a stub Safe (offline) ----------------
    function _stub(string memory version, uint8 mode) internal returns (SafeStub s) {
        s = new SafeStub(version, owners);
        guard = new PrehensionSafeGuard(address(vault), address(s), mode);
        handler = new PrehensionSafe8549Handler(guard);
        s.setHandler(address(handler));
        _put(s, GUARD_SLOT, address(guard));
    }

    function _put(SafeStub s, bytes32 slot, address v) internal {
        vml.store(address(s), slot, bytes32(uint256(uint160(v))));
    }

    function test_handlerReceivesNfts() public {
        SafeStub s = _stub("1.4.1", 2);
        new SafeTransferProbe().probe(address(s));
        require(IERC165(address(s)).supportsInterface(0x150b7a02), "721 id");
        require(IERC165(address(s)).supportsInterface(0x4e2312e0), "1155 id");
        (bool ok,) = address(s).staticcall(abi.encodeCall(IERC1271.isValidSignature, (bytes32(0), new bytes(65))));
        require(!ok, "answers ERC-1271");
    }

    function test_handlerModes() public {
        SafeStub s = _stub("1.4.1", 2);
        require(guard.MODE_ALL() == 2, "handler's MODE_ALL is stale");
        _facts(address(s), none, owners, none);
        _forwardsKey(address(s));
        _assertLabel(address(s), Tracker.HYBRID);

        for (uint8 mode; mode < 2; ++mode) {
            vm.prank(address(vault));
            guard.setDeadboltMode(mode);
            _facts(address(s), owners, none, none); // config lock still holds: owners cannot upgrade
            _assertLabel(address(s), Tracker.CLASSICAL);
            vm.prank(address(vault));
            guard.setPanicLock(true);
            _facts(address(s), none, owners, none);
            _assertLabel(address(s), Tracker.HYBRID);
            vm.prank(address(vault));
            guard.setPanicLock(false);
        }
    }

    function test_handlerDegradesWithoutItsGuard() public {
        SafeStub s = _stub("1.5.0", 2);
        PrehensionSafeGuard other = new PrehensionSafeGuard(address(vault), address(s), 2);
        address[2] memory g = [address(0), address(other)];
        for (uint256 i; i < 2; ++i) {
            _put(s, GUARD_SLOT, g[i]);
            _facts(address(s), owners, none, owners);
            _noKey(address(s));
            _assertLabel(address(s), Tracker.CLASSICAL);
        }
        // another Safe pointing at this handler and guard is not the Safe the guard is bound to
        SafeStub b = new SafeStub("1.5.0", owners);
        b.setHandler(address(handler));
        _put(b, GUARD_SLOT, address(guard));
        _facts(address(b), owners, none, owners);
        _noKey(address(b));
    }

    function test_handlerModuleMatrix() public {
        address m = address(0x111);
        address[] memory both = _join(owners, m);
        SafeStub s = _stub("1.5.0", 2);
        s.addModule(m);
        _facts(address(s), _list(m), owners, _list(m)); // 1.5 without a module guard
        _put(s, MODULE_GUARD_SLOT, address(guard));
        _facts(address(s), none, both, none);
        _assertLabel(address(s), Tracker.HYBRID);
        // below MODE_ALL a guarded module still makes ordinary calls with no approval: list it
        vm.prank(address(vault));
        guard.setDeadboltMode(0);
        _facts(address(s), both, none, none);

        // v1.4.1 ignores the module guard slot, so a value there must not hide the module
        s = _stub("1.4.1", 2);
        s.addModule(m);
        _put(s, MODULE_GUARD_SLOT, address(guard));
        _facts(address(s), _list(m), owners, _list(m));
        _assertLabel(address(s), Tracker.CLASSICAL);
    }

    function test_handlerListsEveryModule() public {
        uint256[4] memory sizes = [uint256(16), 17, 32, 70];
        for (uint256 k; k < 4; ++k) {
            SafeStub s = _stub("1.4.1", 2);
            address[] memory want = new address[](sizes[k]);
            for (uint256 i; i < sizes[k]; ++i) {
                want[i] = address(uint160(0x1000 + i));
                s.addModule(want[i]);
            }
            _facts(address(s), want, owners, want);
        }
    }

    function test_handlerRefusesVaultWithoutERC8549() public {
        SafeStub s = new SafeStub("1.4.1", owners);
        FactsMock ok = new FactsMock();
        new PrehensionSafe8549Handler(new PrehensionSafeGuard(address(ok), address(s), 2));
        PrehensionSafeGuard bad = new PrehensionSafeGuard(address(_answers165Only()), address(s), 2);
        vm.expectRevert(PrehensionSafe8549Handler.VaultNotERC8549.selector);
        new PrehensionSafe8549Handler(bad);
    }

    /// A contract that answers ERC-165 but not ERC-8549 (like a v0.1.0 vault).
    function _answers165Only() internal returns (PrehensionSafeGuard) {
        return new PrehensionSafeGuard(address(1), address(1), 0);
    }
}

interface INFTReceiver {
    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4);
    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external returns (bytes4);
    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        returns (bytes4);
}

/// Does what a token does on a safe transfer: calls the recipient and requires the magic value.
contract SafeTransferProbe {
    function probe(address to) external {
        INFTReceiver r = INFTReceiver(to);
        uint256[] memory a = new uint256[](2);
        require(r.onERC721Received(msg.sender, address(this), 1, "x") == 0x150b7a02, "721");
        require(r.onERC1155Received(msg.sender, address(this), 1, 2, "x") == 0xf23a6e61, "1155");
        require(r.onERC1155BatchReceived(msg.sender, address(this), a, a, "x") == 0xbc197c81, "1155 batch");
    }
}

contract TestModule {
    function run(address safe, address to, uint256 value, bytes calldata data, uint8 op) external returns (bool) {
        return ISafeMore(safe).execTransactionFromModule(to, value, data, op);
    }
}

/// Canonical Safe v1.4.1 and v1.5.0 bytecode on a fork. Set BASE_RPC_URL (or FORK_RPC_URL); skipped otherwise.
contract ERC8549ForkTest is ERC8549Base {
    VmFork constant vmf = VmFork(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant FACTORY_141 = 0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67;
    address constant SAFE_L2_141 = 0x29fcB43b46531BcA003ddC8FCB67FFE91900C762;
    address constant FACTORY_150 = 0x14F2982D601c9458F93bd70B218933A6f8165e7b;
    address constant SAFE_L2_150 = 0xEdd160fEBBD92E350D4D398fb636302fccd67C7e;
    address constant COMPAT_141 = 0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99;
    uint256 constant K1 = 0xA11CE;
    uint256 constant K2 = 0xB0B0B;

    bool forked;
    IRealSafe safe;
    TestModule module;
    ForkMarker marker;
    address[] none;

    function setUp() public {
        string memory rpc = vmf.envOr("BASE_RPC_URL", vmf.envOr("FORK_RPC_URL", string("")));
        if (bytes(rpc).length == 0) return;
        vmf.createSelectFork(rpc);
        forked = true;
    }

    /// Handler, module guard and module go in first: after setGuard each would need a vault approval.
    function _deploy(bool v15, uint8 mode, bool withModule, bool withModuleGuard) internal returns (bool) {
        if (!forked) {
            vmf.skip(true);
            return false;
        }
        address singleton = v15 ? SAFE_L2_150 : SAFE_L2_141;
        require(
            keccak256(bytes(IRealSafe(singleton).VERSION())) == keccak256(bytes(v15 ? "1.5.0" : "1.4.1")), "VERSION"
        );
        address[] memory o = new address[](2);
        (o[0], o[1]) = (vm.addr(K1), vm.addr(K2));
        safe = IRealSafe(
            ISafeProxyFactory(v15 ? FACTORY_150 : FACTORY_141).createProxyWithNonce(
                singleton,
                abi.encodeCall(IRealSafe.setup, (o, 2, address(0), "", address(0), address(0), 0, payable(address(0)))),
                uint256(keccak256("pv-8549"))
            )
        );
        vm.deal(address(safe), 1 ether);
        _newVault();
        pn = 0;
        guard = new PrehensionSafeGuard(address(vault), address(safe), mode);
        handler = new PrehensionSafe8549Handler(guard);
        module = new TestModule();
        marker = new ForkMarker();
        _assertLabel(address(safe), Tracker.NOT_STATED); // plain Safe, no handler

        _self(abi.encodeCall(ISafeMore.setFallbackHandler, (address(handler))));
        _assertLabel(address(safe), Tracker.CLASSICAL); // handler alone claims nothing
        if (withModuleGuard) _self(abi.encodeCall(ISafeMore.setModuleGuard, (address(guard))));
        if (withModule) _self(abi.encodeCall(ISafeMore.enableModule, (address(module))));
        _self(abi.encodeCall(IRealSafe.setGuard, (address(guard))));
        require(IERC165(address(safe)).supportsInterface(0xe8c2c2bc), "supportsInterface through the Safe");
        return true;
    }

    function _owners() internal view returns (address[] memory) {
        return ISafeMore(address(safe)).getOwners();
    }

    function _hash(address to, uint256 value, bytes memory data) internal view returns (bytes32) {
        return safe.getTransactionHash(to, value, data, 0, 0, 0, 0, address(0), address(0), safe.nonce());
    }

    function _sigs(bytes32 h) internal pure returns (bytes memory) {
        (uint256 a, uint256 b) = vm.addr(K1) < vm.addr(K2) ? (K1, K2) : (K2, K1);
        (uint8 v1, bytes32 r1, bytes32 s1) = vm.sign(a, h);
        (uint8 v2, bytes32 r2, bytes32 s2) = vm.sign(b, h);
        return abi.encodePacked(r1, s1, v1, r2, s2, v2);
    }

    function _exec(address to, uint256 value, bytes memory data) internal {
        bytes memory s = _sigs(_hash(to, value, data));
        require(safe.execTransaction(to, value, data, 0, 0, 0, 0, address(0), payable(address(0)), s), "safe exec");
    }

    function _self(bytes memory data) internal {
        _exec(address(safe), 0, data);
    }

    function _approved(address to, bytes memory data) internal {
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (_hash(to, 0, data))));
        _exec(to, 0, data);
    }

    function _ownersBlocked() internal {
        bytes memory hit = abi.encodeCall(ForkMarker.hit, ());
        bytes32 h = _hash(address(marker), 0, hit);
        bytes memory s = _sigs(h);
        vm.expectRevert(abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, h));
        safe.execTransaction(address(marker), 0, hit, 0, 0, 0, 0, address(0), payable(address(0)), s);
    }

    // ---------------- v1.5.0 ----------------
    function test_fork150_deadboltIsHybrid() public {
        if (!_deploy(true, 2, false, true)) return;
        _assertLabel(address(safe), Tracker.HYBRID);
        _facts(address(safe), none, _owners(), none);
        _forwardsKey(address(safe));
        _ownersBlocked();
        _approved(address(marker), abi.encodeCall(ForkMarker.hit, ()));
        require(marker.hits() == 1, "approved tx runs");
        _forwardsKey(address(safe)); // follows the vault's rotation
        require(IPostQuantumAccount(address(safe)).pqKeyIndex() == 1, "index");
    }

    function test_fork150_modeOffIsClassical() public {
        if (!_deploy(true, 2, false, true)) return;
        _assertLabel(address(safe), Tracker.HYBRID);
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.setDeadboltMode, (0)));
        _assertLabel(address(safe), Tracker.CLASSICAL);
        _facts(address(safe), _owners(), none, none);
        _exec(address(marker), 0, abi.encodeCall(ForkMarker.hit, ())); // owners alone really can act
    }

    /// MODE_HIGH_RISK: a zero-value call (an ERC-20 transfer looks the same) needs owners only.
    function test_fork150_highRiskIsClassical() public {
        if (!_deploy(true, 1, false, true)) return;
        _exec(address(marker), 0, abi.encodeCall(ForkMarker.hit, ()));
        require(marker.hits() == 1, "ran without approval");
        _assertLabel(address(safe), Tracker.CLASSICAL);
        _facts(address(safe), _owners(), none, none);
    }

    function test_fork150_guardedModuleIsCosigner() public {
        if (!_deploy(true, 2, true, true)) return;
        _assertLabel(address(safe), Tracker.HYBRID);
        _facts(address(safe), none, _join(_owners(), address(module)), none);
        bytes memory hit = abi.encodeCall(ForkMarker.hit, ());
        bytes32 h = guard.moduleTxHash(address(marker), 0, hit, 0, address(module));
        vm.expectRevert(abi.encodeWithSelector(PrehensionSafeGuard.NotApproved.selector, h));
        module.run(address(safe), address(marker), 0, hit, 0);
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (h)));
        require(module.run(address(safe), address(marker), 0, hit, 0) && marker.hits() == 1, "approved module tx");
    }

    function test_fork150_unguardedModuleIsClassical() public {
        if (!_deploy(true, 2, true, false)) return;
        _assertLabel(address(safe), Tracker.CLASSICAL);
        _facts(address(safe), _list(address(module)), _owners(), _list(address(module)));
    }

    // ---------------- v1.4.1 ----------------
    function test_fork141_deadboltIsHybrid() public {
        if (!_deploy(false, 2, false, false)) return;
        _assertLabel(address(safe), Tracker.HYBRID);
        _facts(address(safe), none, _owners(), none);
        _forwardsKey(address(safe));
        _ownersBlocked();
    }

    function test_fork141_moduleBypassIsClassical() public {
        if (!_deploy(false, 2, true, false)) return;
        address[] memory m = _list(address(module));
        _assertLabel(address(safe), Tracker.CLASSICAL);
        _facts(address(safe), m, _owners(), m);
        _ownersBlocked();
        // the bypass is real: the module moves ETH with no vault approval
        address sink = address(uint160(uint256(keccak256("pv-sink"))));
        require(module.run(address(safe), sink, 1 ether, "", 0) && sink.balance == 1 ether, "bypass");
        // a planted module guard slot changes nothing on v1.4.1, so it must not change the label
        vml.store(address(safe), MODULE_GUARD_SLOT, bytes32(uint256(uint160(address(guard)))));
        _assertLabel(address(safe), Tracker.CLASSICAL);
    }

    /// A module enabled later, by a vault-approved tx, flips the label at once.
    function test_fork141_enablingModuleFlips() public {
        if (!_deploy(false, 2, false, false)) return;
        _assertLabel(address(safe), Tracker.HYBRID);
        _approved(address(safe), abi.encodeCall(ISafeMore.enableModule, (address(module))));
        _assertLabel(address(safe), Tracker.CLASSICAL);
    }

    // ---------------- guard removal ----------------
    function _removal(bool v15) internal {
        if (!_deploy(v15, 2, false, v15)) return;
        _assertLabel(address(safe), Tracker.HYBRID);
        _approved(address(safe), abi.encodeCall(IRealSafe.setGuard, (address(0))));
        _assertLabel(address(safe), Tracker.CLASSICAL);
        _facts(address(safe), _owners(), none, _owners());
        _noKey(address(safe));
    }

    function test_fork141_guardRemovalIsClassical() public {
        _removal(false);
    }

    function test_fork150_guardRemovalIsClassical() public {
        _removal(true);
    }

    // ---------------- ERC-1271 ----------------
    /// With this handler the Safe answers no ERC-1271. With Safe's stock handler, owner ECDSA signatures
    /// alone are accepted even in MODE_ALL: signatures never reach a transaction guard.
    function test_fork141_erc1271ClosedHereOpenOnStockHandler() public {
        if (!_deploy(false, 2, false, false)) return;
        bytes32 h = keccak256("permit");
        bytes memory sig = _sigs(ICompatHandler(COMPAT_141).getMessageHashForSafe(address(safe), abi.encode(h)));
        (bool ok,) = address(safe).staticcall(abi.encodeCall(IERC1271.isValidSignature, (h, sig)));
        require(!ok, "handler answers ERC-1271");
        _approved(address(safe), abi.encodeCall(ISafeMore.setFallbackHandler, (COMPAT_141)));
        require(IERC1271(address(safe)).isValidSignature(h, sig) == 0x1626ba7e, "stock handler");
        _assertLabel(address(safe), Tracker.NOT_STATED);
    }

    // ---------------- NFT receivers on real Safes ----------------
    function _nfts(bool v15) internal {
        if (!_deploy(v15, 2, false, v15)) return;
        new SafeTransferProbe().probe(address(safe));
        require(IERC165(address(safe)).supportsInterface(0x150b7a02), "721 id");
        require(IERC165(address(safe)).supportsInterface(0x4e2312e0), "1155 id");
        _assertLabel(address(safe), Tracker.HYBRID);
    }

    function test_fork141_receivesNfts() public {
        _nfts(false);
    }

    function test_fork150_receivesNfts() public {
        _nfts(true);
    }

    // ---------------- gas (printed with -vvv) ----------------
    function test_fork150_gas() public {
        if (!_deploy(true, 2, false, true)) return;
        bytes memory hit = abi.encodeCall(ForkMarker.hit, ());
        _vaultCall(address(guard), abi.encodeCall(PrehensionSafeGuard.approveSafeTx, (_hash(address(marker), 0, hit))));
        bytes memory s = _sigs(_hash(address(marker), 0, hit));
        uint256 g = gasleft();
        safe.execTransaction(address(marker), 0, hit, 0, 0, 0, 0, address(0), payable(address(0)), s);
        emit log_named_uint("real Safe 1.5.0 guarded tx (execution gas)", g - gasleft());
        g = gasleft();
        Tracker.label(address(safe));
        emit log_named_uint("tracker label read through Safe (eth_call gas)", g - gasleft());
    }
}
