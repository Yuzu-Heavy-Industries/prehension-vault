// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IERC165 {
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}

/// Safe v1.3 / v1.4 `Guard`, Safe v1.5 `ITransactionGuard`. Same selectors in all three,
/// interface id 0xe6d7a83a. Safe passes Enum.Operation, which ABI-encodes as uint8.
interface ITransactionGuard {
    function checkTransaction(
        address to,
        uint256 value,
        bytes memory data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address payable refundReceiver,
        bytes memory signatures,
        address msgSender
    ) external;

    function checkAfterExecution(bytes32 hash, bool success) external;
}

/// Safe v1.5 `IModuleGuard`. Safe v1.3 and v1.4 call NO guard for module transactions.
interface IModuleGuard {
    function checkModuleTransaction(address to, uint256 value, bytes memory data, uint8 operation, address module)
        external
        returns (bytes32 moduleTxHash);

    function checkAfterModuleExecution(bytes32 txHash, bool success) external;
}

interface ISafeTxHash {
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
}

/// @title PrehensionSafeGuard: a post-quantum deadbolt for one Safe
/// @notice Bound to one Safe and one PrehensionVault. Only the vault (hash-based one-time keys,
///         no ECDSA) can lock, unlock, change mode or approve. With every ECDSA owner key in an
///         attacker's hands, the Safe still cannot do anything the vault has not allowed:
///         - panic lock: every Safe tx and module tx reverts.
///         - config lock (always on, every mode): delegatecalls and calls to the Safe itself
///           (setGuard, enableModule, owners, threshold, fallback handler, module guard) or to
///           this guard need a vault approval, so ECDSA owners can never remove the deadbolt.
///         - MODE_HIGH_RISK adds native value transfers and gas refunds (gasPrice != 0).
///         - MODE_ALL: every Safe tx needs a vault approval of its exact Safe tx hash.
///         Approvals are single-use: consumed in checkTransaction, cleared again in checkAfterExecution.
/// @dev    EXPERIMENTAL, UNAUDITED. Install with Safe.setGuard(guard). On Safe v1.5 also
///         setModuleGuard(guard). On v1.3 / v1.4 modules bypass every guard: enable none.
contract PrehensionSafeGuard is ITransactionGuard, IModuleGuard, IERC165 {
    uint8 public constant MODE_OFF = 0;
    uint8 public constant MODE_HIGH_RISK = 1;
    uint8 public constant MODE_ALL = 2;
    bytes32 public constant MODULE_TX_TYPEHASH = keccak256("PrehensionSafeGuard.moduleTx.v1");

    address public immutable VAULT;
    address public immutable SAFE;

    bool public panicLocked;
    uint8 public deadboltMode;
    mapping(bytes32 => bool) public approved;

    event PanicLockSet(bool locked);
    event DeadboltModeSet(uint8 mode);
    event TxApproved(bytes32 indexed txHash);
    event TxRevoked(bytes32 indexed txHash);
    event TxConsumed(bytes32 indexed txHash);

    error ZeroAddress();
    error BadMode();
    error OnlyVault();
    error OnlySafe();
    error PanicLockActive();
    error NotApproved(bytes32 txHash);

    constructor(address vault, address safe, uint8 mode) {
        if (vault == address(0) || safe == address(0)) revert ZeroAddress();
        if (mode > MODE_ALL) revert BadMode();
        VAULT = vault;
        SAFE = safe;
        deadboltMode = mode;
        emit DeadboltModeSet(mode);
    }

    // ------------------------------------------------------------ vault controls

    modifier onlyVault() {
        if (msg.sender != VAULT) revert OnlyVault();
        _;
    }

    function setPanicLock(bool locked) external onlyVault {
        panicLocked = locked;
        emit PanicLockSet(locked);
    }

    function setDeadboltMode(uint8 mode) external onlyVault {
        if (mode > MODE_ALL) revert BadMode();
        deadboltMode = mode;
        emit DeadboltModeSet(mode);
    }

    /// Approve one exact Safe tx hash (Safe.getTransactionHash at the nonce it will run at)
    /// or one module tx hash (moduleTxHash). Single use.
    function approveSafeTx(bytes32 txHash) external onlyVault {
        approved[txHash] = true;
        emit TxApproved(txHash);
    }

    function revokeSafeTx(bytes32 txHash) external onlyVault {
        delete approved[txHash];
        emit TxRevoked(txHash);
    }

    // ------------------------------------------------------------ views

    function deadboltEnabled() external view returns (bool) {
        return deadboltMode != MODE_OFF;
    }

    /// Calls that could disarm or bypass the guard. Gated in every mode.
    function isConfigChange(address to, uint8 operation) public view returns (bool) {
        return operation != 0 || to == SAFE || to == address(this);
    }

    function needsApproval(address to, uint256 value, uint8 operation, uint256 gasPrice) public view returns (bool) {
        uint8 mode = deadboltMode;
        if (mode == MODE_ALL || isConfigChange(to, operation)) return true;
        return mode == MODE_HIGH_RISK && (value != 0 || gasPrice != 0);
    }

    /// Module txs have no Safe nonce: identical module calls each need their own approval.
    function moduleTxHash(address to, uint256 value, bytes memory data, uint8 operation, address module)
        public
        view
        returns (bytes32)
    {
        return keccak256(
            abi.encode(MODULE_TX_TYPEHASH, block.chainid, SAFE, to, value, keccak256(data), operation, module)
        );
    }

    // ------------------------------------------------------------ Safe hooks

    function checkTransaction(
        address to,
        uint256 value,
        bytes memory data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address payable refundReceiver,
        bytes memory,
        address
    ) external override {
        if (msg.sender != SAFE) revert OnlySafe();
        if (panicLocked) revert PanicLockActive();
        if (!needsApproval(to, value, operation, gasPrice)) return;
        // Safe increments its nonce before calling the guard: the tx being run used nonce - 1
        bytes32 h = ISafeTxHash(SAFE).getTransactionHash(
            to, value, data, operation, safeTxGas, baseGas, gasPrice, gasToken, refundReceiver, ISafeTxHash(SAFE).nonce() - 1
        );
        _consume(h);
    }

    /// Clears the hash again in case the vault re-approved it while the tx was in flight.
    function checkAfterExecution(bytes32 hash, bool) external override {
        if (msg.sender != SAFE) revert OnlySafe();
        delete approved[hash];
    }

    function checkModuleTransaction(address to, uint256 value, bytes memory data, uint8 operation, address module)
        external
        override
        returns (bytes32 h)
    {
        if (msg.sender != SAFE) revert OnlySafe();
        if (panicLocked) revert PanicLockActive();
        h = moduleTxHash(to, value, data, operation, module);
        if (needsApproval(to, value, operation, 0)) _consume(h);
    }

    function checkAfterModuleExecution(bytes32 txHash, bool) external override {
        if (msg.sender != SAFE) revert OnlySafe();
        delete approved[txHash];
    }

    function _consume(bytes32 h) internal {
        if (!approved[h]) revert NotApproved(h);
        delete approved[h];
        emit TxConsumed(h);
    }

    function supportsInterface(bytes4 id) external pure override returns (bool) {
        return id == type(ITransactionGuard).interfaceId || id == type(IModuleGuard).interfaceId
            || id == type(IERC165).interfaceId;
    }
}
