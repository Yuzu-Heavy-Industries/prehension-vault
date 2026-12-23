// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IPostQuantumAccount} from "./interfaces/IPostQuantumAccount.sol";
import {PrehensionSafeGuard, IERC165} from "./PrehensionSafeGuard.sol";

/// The Safe views this handler reads (Safe v1.4.1 and v1.5.0).
interface ISafeFacts {
    function VERSION() external view returns (string memory);
    function getStorageAt(uint256 offset, uint256 length) external view returns (bytes memory);
    function getOwners() external view returns (address[] memory);
    function getModulesPaginated(address start, uint256 pageSize)
        external
        view
        returns (address[] memory array, address next);
}

/// @title PrehensionSafe8549Handler: live ERC-8549 facts for one Safe behind a PrehensionSafeGuard
/// @notice Install with Safe.setFallbackHandler(handler) BEFORE setGuard (afterwards it needs a vault approval).
///         Every answer is derived from the Safe's current state, so removing the guard, lowering the
///         deadbolt mode or enabling a module changes the answers in the same block.
/// @dev    EXPERIMENTAL, UNAUDITED.
///         - A Safe reaches its handler with CALL, not DELEGATECALL: here the Safe is msg.sender and
///           address(this) is the handler. Safe storage is therefore read through Safe.getStorageAt.
///         - Read-only. No ERC-1271, on purpose: Safe's CompatibilityFallbackHandler accepts owner ECDSA
///           signatures in isValidSignature and no guard sees them, so owners could still sign Permit2-style
///           withdrawals. With that path open, an empty classicalAuthorities() would be false.
///         - This REPLACES CompatibilityFallbackHandler. The ERC-721 and ERC-1155 receiver callbacks are kept
///           so safe transfers still arrive. Its other functions (ERC-1271, the ERC-777 tokensReceived hook,
///           simulate and the message helpers) are gone.
///         - PQKeyRotated is emitted by VAULT, never by the Safe. Follow the vault for rotations.
contract PrehensionSafe8549Handler is IPostQuantumAccount, IERC165 {
    /// keccak256("guard_manager.guard.address")
    bytes32 public constant GUARD_STORAGE_SLOT = 0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8;
    /// keccak256("module_manager.module_guard.address"), honoured from Safe v1.5.0
    bytes32 public constant MODULE_GUARD_STORAGE_SLOT =
        0xb104e0b93118902c651344349b610029d694cfdec91c589c91ebafbcd0289947;
    address internal constant SENTINEL = address(1);
    uint8 internal constant MODE_ALL = 2; // PrehensionSafeGuard.MODE_ALL

    PrehensionSafeGuard public immutable GUARD;
    address public immutable SAFE;
    IPostQuantumAccount public immutable VAULT;

    error VaultNotERC8549();

    /// @param guard The guard this handler trusts. Its SAFE and VAULT are immutable, so they are cached here.
    constructor(PrehensionSafeGuard guard) {
        address vault = guard.VAULT();
        if (!IERC165(vault).supportsInterface(type(IPostQuantumAccount).interfaceId)) revert VaultNotERC8549();
        GUARD = guard;
        SAFE = guard.SAFE();
        VAULT = IPostQuantumAccount(vault);
    }

    // ------------------------------------------------------------ ERC-8549

    function pqScheme() external view returns (string memory) {
        return _installed() ? VAULT.pqScheme() : "";
    }

    function pqKeyCommitment() external view returns (bytes32) {
        return _installed() ? VAULT.pqKeyCommitment() : bytes32(0);
    }

    function pqKeyIndex() external view returns (uint256) {
        return _installed() ? VAULT.pqKeyIndex() : 0;
    }

    /// Deadbolt inactive: owners and ALL modules. A module guard does not help there, because
    /// below MODE_ALL the guard lets ordinary module calls through without an approval.
    /// Deadbolt active: only the modules that no guard sees.
    function classicalAuthorities() external view returns (address[] memory) {
        if (!_active()) return _concat(_owners(), _modules());
        return _modulesGuarded() ? new address[](0) : _modules();
    }

    /// Deadbolt active: owners, plus guarded modules (their calls need a vault approval too).
    function classicalCosigners() external view returns (address[] memory) {
        if (!_active()) return new address[](0);
        return _modulesGuarded() ? _concat(_owners(), _modules()) : _owners();
    }

    /// The guard's config lock holds in every mode, so only unguarded modules can get past it.
    function upgradeAuthorities() external view returns (address[] memory) {
        if (!_installed()) return _concat(_owners(), _modules());
        return _modulesGuarded() ? new address[](0) : _modules();
    }

    function supportsInterface(bytes4 id) external pure override returns (bool) {
        return id == type(IERC165).interfaceId || id == type(IPostQuantumAccount).interfaceId
            || id == 0x150b7a02 // ERC721TokenReceiver
            || id == 0x4e2312e0; // ERC1155TokenReceiver
    }

    // ------------------------------------------------------------ NFT receivers (accept only, no state)

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return this.onERC1155BatchReceived.selector;
    }

    // ------------------------------------------------------------ Safe state (msg.sender is the Safe)

    /// The caller is the Safe GUARD is bound to, and GUARD is its transaction guard right now.
    function _installed() internal view returns (bool) {
        return msg.sender == SAFE && _slot(GUARD_STORAGE_SLOT) == address(GUARD);
    }

    /// No owner transaction can run without a vault approval. MODE_HIGH_RISK does not qualify:
    /// it lets zero-value calls through, which includes ERC-20 transfers.
    function _active() internal view returns (bool) {
        return _installed() && (GUARD.deadboltMode() == MODE_ALL || GUARD.panicLocked());
    }

    /// Safe before v1.5 ignores the module guard slot, whatever it holds, so the slot alone proves
    /// nothing. Unknown versions count as unguarded.
    function _modulesGuarded() internal view returns (bool) {
        return keccak256(bytes(ISafeFacts(msg.sender).VERSION())) == keccak256("1.5.0")
            && _slot(MODULE_GUARD_STORAGE_SLOT) == address(GUARD);
    }

    function _slot(bytes32 slot) internal view returns (address) {
        return address(uint160(uint256(bytes32(ISafeFacts(msg.sender).getStorageAt(uint256(slot), 1)))));
    }

    function _owners() internal view returns (address[] memory) {
        return ISafeFacts(msg.sender).getOwners();
    }

    /// The whole list, never a truncated page (ERC-8549 rule 1): grow the page until it reaches the end.
    function _modules() internal view returns (address[] memory list) {
        address next;
        for (uint256 size = 16; next != SENTINEL; size *= 2) {
            (list, next) = ISafeFacts(msg.sender).getModulesPaginated(SENTINEL, size);
        }
    }

    function _concat(address[] memory a, address[] memory b) internal pure returns (address[] memory c) {
        c = new address[](a.length + b.length);
        for (uint256 i; i < a.length; ++i) c[i] = a[i];
        for (uint256 i; i < b.length; ++i) c[a.length + i] = b[i];
    }
}
