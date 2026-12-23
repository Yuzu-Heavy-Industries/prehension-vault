// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

// aliased: PrehensionSafeGuard.sol declares its own IERC165 and tests import both files
import {IPostQuantumAccount, IERC165 as IERC165Std} from "./interfaces/IPostQuantumAccount.sol";

/// @title PrehensionVault
/// @notice A smart account with no ECDSA anywhere. Authority is a chain of one-time WOTS+ keys
///         (w = 16, 67 chains) built only on keccak256, with FIPS 205-style tweakable hashing:
///         every hash is keccak256(PK_SEED ++ ADRS ++ input). PK_SEED is public and unique per
///         vault; ADRS pins chain id, role, nonce, chain index, position and hash type, so no two
///         hashes anywhere (any vault, any chain, any key, any position) share a hash function.
///         The vault stores only the hash of the live public key. Each key signs once, then
///         perishes, and every signature commits to the hash of the key that comes next.
/// @dev    EXPERIMENTAL, UNAUDITED. Account-level security rests on keccak256 (Grover only),
///         not on secp256k1 (Shor). It does not make the chain it runs on post-quantum.
contract PrehensionVault is IPostQuantumAccount, IERC165Std {
    struct Call {
        address to;
        uint256 value;
        bytes data;
    }

    bytes32 public constant DOMAIN = keccak256("PrehensionVault.v2");
    uint8 public constant ROLE_PRIMARY = 1;
    uint8 public constant ROLE_RECOVERY = 2;
    uint8 public constant ADRS_TYPE_CHAIN = 0; // F: one step along a chain
    uint8 public constant ADRS_TYPE_PK = 1; // T: compresses the 67 chain ends into the commitment
    uint8 public constant ADRS_TYPE_PRF = 2; // PRF: secret chain starts (off-chain only)
    uint256 public constant CHAINS = 67; // 64 message digits + 3 checksum digits
    uint256 public constant MIN_RECOVERY_DELAY = 1 days;

    /// Public per-vault seed of the tweakable hash (FIPS 205 PK.seed). Not secret.
    bytes32 public immutable PK_SEED;
    uint256 public immutable recoveryDelay;

    bytes32 public primary; // hash of the live primary public key
    bytes32 public recovery; // hash of the live recovery public key; 0 = no recovery
    uint256 public primaryNonce; // primary occasions spent
    uint256 public recoveryNonce; // recovery occasions spent
    bytes32 public pendingPrimary;
    uint256 public pendingReadyAt;

    event Executed(uint256 indexed nonce, bytes32 indexed spent, bytes32 indexed next, bytes32 digest, bool success);
    event RecoveryInitiated(uint256 indexed nonce, bytes32 indexed newPrimary, uint256 readyAt);
    event RecoveryCancelled(bytes32 indexed newPrimary);
    event RecoveryFinalized(bytes32 indexed newPrimary);
    event RecoveryUpdated(bytes32 indexed previousRecovery, bytes32 indexed newRecovery, uint256 recoveryNonce);

    error BadSeed();
    error BadCommitment();
    error BadSignature();
    error InsufficientGas();
    error OnlySelf();
    error NoRecovery();
    error NoPendingRecovery();
    error RecoveryNotReady();
    error DelayTooShort();
    error RecoveryDisabled();

    constructor(bytes32 pkSeed_, bytes32 primary_, bytes32 recovery_, uint256 recoveryDelay_) {
        if (pkSeed_ == 0) revert BadSeed();
        if (primary_ == 0 || primary_ == recovery_) revert BadCommitment();
        if (recovery_ != 0 && recoveryDelay_ < MIN_RECOVERY_DELAY) revert DelayTooShort();
        PK_SEED = pkSeed_;
        primary = primary_;
        recovery = recovery_;
        recoveryDelay = recoveryDelay_;
    }

    receive() external payable {}

    // ------------------------------------------------------------ digests

    /// What the live primary key signs. Binds chain, vault, nonce, the whole batch, its gas and the successor.
    /// There is deliberately no deadline: if a tx never lands, rebroadcast the SAME signature, never sign anew.
    function executeDigest(Call[] calldata calls, uint256 callGas, bytes32 next) public view returns (bytes32) {
        return keccak256(
            abi.encode(
                DOMAIN, block.chainid, address(this), ROLE_PRIMARY, primaryNonce, keccak256(abi.encode(calls)), callGas, next
            )
        );
    }

    /// What the live recovery key signs. newPrimary must be a commitment made for
    /// role 1 at nonce = primaryNonce (the nonce it will be used at; see README).
    function recoveryDigest(bytes32 newPrimary, bytes32 next) public view returns (bytes32) {
        return keccak256(abi.encode(DOMAIN, block.chainid, address(this), ROLE_RECOVERY, recoveryNonce, newPrimary, next));
    }

    // ------------------------------------------------------------ primary

    /// @notice Spend the live primary key on an all-or-nothing batch. Anyone may relay.
    ///         The key is spent even if the batch fails, so no key ever signs twice.
    ///         An empty batch is a pure rotation and also cancels a pending recovery.
    /// @param callGas Gas forwarded to the batch as a whole. It must cover runBatch's own
    ///        overhead (about 5k, plus about 1k per call and the cost of copying call data)
    ///        on top of what the inner calls need. The vault guarantees the batch receives
    ///        the full callGas or the whole transaction reverts without spending the key.
    /// @dev Deliberately NOT payable. Fund the vault beforehand and move ETH with Call.value:
    ///      ETH attached to a key-spending tx could not be refunded when the batch fails.
    function execute(Call[] calldata calls, uint256 callGas, bytes32 next, bytes32[67] calldata sig)
        external
        returns (bool success, bytes memory result)
    {
        bytes32 current = primary;
        if (next == 0 || next == current) revert BadCommitment();
        uint256 n = primaryNonce;
        bytes32 d = executeDigest(calls, callGas, next);
        if (wotsRoot(ROLE_PRIMARY, n, d, sig) != current) revert BadSignature();

        // burn the key BEFORE anything external runs
        primary = next;
        primaryNonce = n + 1;
        emit PQKeyRotated(n, next); // before the batch, so it stands even if the batch fails

        if (pendingReadyAt != 0) {
            emit RecoveryCancelled(pendingPrimary);
            delete pendingPrimary;
            delete pendingReadyAt;
        }

        if (calls.length == 0) {
            success = true;
        } else {
            // encode first: copying a large batch into memory costs gas, and that must not
            // happen between the gas check and the call (EIP-150 starvation window)
            bytes memory payload = abi.encodeCall(this.runBatch, (calls));
            if (gasleft() < callGas + callGas / 63 + 20_000) revert InsufficientGas();
            (success, result) = address(this).call{gas: callGas}(payload);
        }
        emit Executed(n, current, next, d, success);
    }

    /// All-or-nothing batch. Only callable by the vault itself from execute().
    function runBatch(Call[] calldata calls) external {
        if (msg.sender != address(this)) revert OnlySelf();
        for (uint256 i; i < calls.length; ++i) {
            (bool ok, bytes memory r) = calls[i].to.call{value: calls[i].value}(calls[i].data);
            if (!ok) {
                assembly {
                    revert(add(r, 32), mload(r))
                }
            }
        }
    }

    // ------------------------------------------------------------ recovery (for a LOST primary seed)

    /// Spends one recovery key. The new primary takes over after recoveryDelay unless the
    /// live primary acts first (any execute, even an empty one, cancels it). A new initiation
    /// replaces any pending one and restarts the delay; the replaced one is reported as cancelled.
    function initiateRecovery(bytes32 newPrimary, bytes32 next, bytes32[67] calldata sig) external {
        bytes32 current = recovery;
        if (current == 0) {
            // recoveryNonce only moves off zero through setRecovery or a used recovery key, so a zero
            // commitment with a non-zero nonce means recovery was switched off by the primary.
            if (recoveryNonce != 0) revert RecoveryDisabled();
            revert NoRecovery();
        }
        if (newPrimary == 0 || next == 0 || next == current) revert BadCommitment();
        uint256 n = recoveryNonce;
        bytes32 d = recoveryDigest(newPrimary, next);
        if (wotsRoot(ROLE_RECOVERY, n, d, sig) != current) revert BadSignature();

        recovery = next;
        recoveryNonce = n + 1;
        if (pendingReadyAt != 0) emit RecoveryCancelled(pendingPrimary);
        pendingPrimary = newPrimary;
        pendingReadyAt = block.timestamp + recoveryDelay;
        emit RecoveryInitiated(n, newPrimary, pendingReadyAt);
    }

    function finalizeRecovery() external {
        uint256 readyAt = pendingReadyAt;
        if (readyAt == 0) revert NoPendingRecovery();
        if (block.timestamp < readyAt) revert RecoveryNotReady();
        bytes32 p = pendingPrimary;
        primary = p;
        delete pendingPrimary;
        delete pendingReadyAt;
        emit RecoveryFinalized(p);
        // recovery installs the new key at the current nonce: the commitment moves, the index does not
        emit PQKeyRotated(primaryNonce, p);
    }

    /// @notice Replace or disable the recovery key. Not callable from outside: the only way in is a
    ///         self-call inside a batch signed by the live primary key (execute), so a stolen recovery
    ///         seed cannot use it and the owner needs no migration to evict that seed.
    /// @dev    recoveryNonce is incremented here, so it stays strictly increasing. Any non-zero
    ///         `newRecovery` MUST be a ROLE_RECOVERY commitment derived offline for nonce
    ///         (recoveryNonce + 1), i.e. the value recoveryNonce will have AFTER this call, because
    ///         that is the nonce initiateRecovery will verify it at. The old key is dead at once and
    ///         any recovery signature already in flight (its digest binds the old nonce) stops
    ///         verifying. `newRecovery == 0` disables recovery (initiateRecovery then reverts
    ///         RecoveryDisabled) until a later setRecovery installs a fresh commitment.
    ///         A vault built without recovery has no checked delay, so a non-zero commitment is
    ///         refused unless recoveryDelay >= MIN_RECOVERY_DELAY (else recovery could finalize
    ///         with no veto window). A pending recovery is cleared; execute() normally has done so
    ///         already, this is defence in depth.
    function setRecovery(bytes32 newRecovery) external {
        if (msg.sender != address(this)) revert OnlySelf();
        if (newRecovery != 0 && recoveryDelay < MIN_RECOVERY_DELAY) revert DelayTooShort();
        bytes32 prev = recovery;
        recovery = newRecovery;
        uint256 n = ++recoveryNonce;
        if (pendingReadyAt != 0) {
            emit RecoveryCancelled(pendingPrimary);
            delete pendingPrimary;
            delete pendingReadyAt;
        }
        emit RecoveryUpdated(prev, newRecovery, n);
    }

    // ------------------------------------------------------------ WOTS+ verification

    /// ADRS, one 32-byte word (bit positions, big-endian):
    ///   [255..192] uint64 chain id   [191..184] uint8 role    [183..120] uint64 nonce
    ///   [119..104] uint16 chain i    [103..96]  uint8 pos j   [95..88]   uint8 type   [87..0] zero
    function adrs(uint8 role, uint256 nonce, uint256 i, uint256 j, uint8 typ) public view returns (bytes32) {
        return bytes32(
            _base(role, nonce) | (uint256(uint16(i)) << 104) | (uint256(uint8(j)) << 96) | (uint256(typ) << 88)
        );
    }

    function _base(uint8 role, uint256 nonce) internal view returns (uint256) {
        return (uint256(uint64(block.chainid)) << 192) | (uint256(role) << 184) | (uint256(uint64(nonce)) << 120);
    }

    /// Rebuilds the WOTS+ public key of key (role, nonce) from a signature over digest d and
    /// returns its commitment keccak256(PK_SEED ++ ADRS(type PK) ++ pk[0..66]).
    function wotsRoot(uint8 role, uint256 nonce, bytes32 d, bytes32[67] calldata sig) public view returns (bytes32) {
        bytes32 seed = PK_SEED;
        uint256 base = _base(role, nonce);
        bytes32[67] memory pk;
        uint256 bits = uint256(d);
        uint256 csum;
        for (uint256 i; i < 64; ++i) {
            uint256 m = (bits >> (252 - 4 * i)) & 15;
            csum += 15 - m;
            pk[i] = _chain(seed, base | (i << 104), sig[i], m);
        }
        pk[64] = _chain(seed, base | (uint256(64) << 104), sig[64], (csum >> 8) & 15);
        pk[65] = _chain(seed, base | (uint256(65) << 104), sig[65], (csum >> 4) & 15);
        pk[66] = _chain(seed, base | (uint256(66) << 104), sig[66], csum & 15);
        return keccak256(abi.encodePacked(seed, bytes32(base | (uint256(ADRS_TYPE_PK) << 88)), pk));
    }

    /// Advances x from position `start` to the chain end (15):
    ///   x = keccak256(seed ++ (adrsI | j << 96) ++ x)   for j = start .. 14
    /// adrsI carries chain id, role, nonce and chain index with j = 0 and type = 0 (F).
    /// Uses 96 bytes of scratch past the free memory pointer; equivalence with
    /// abi.encodePacked is checked by a differential test.
    function _chain(bytes32 seed, uint256 adrsI, bytes32 x, uint256 start) internal pure returns (bytes32 out) {
        assembly ("memory-safe") {
            let p := mload(0x40)
            mstore(p, seed)
            out := x
            for { let j := start } lt(j, 15) { j := add(j, 1) } {
                mstore(add(p, 0x20), or(adrsI, shl(96, j)))
                mstore(add(p, 0x40), out)
                out := keccak256(p, 0x60)
            }
        }
    }

    // ------------------------------------------------------------ ERC-8549 facts

    function pqScheme() external pure returns (string memory) {
        return "wots+-keccak256-w16";
    }

    function pqKeyCommitment() external view returns (bytes32) {
        return primary;
    }

    function pqKeyIndex() external view returns (uint256) {
        return primaryNonce;
    }

    /// Always empty: both roles verify WOTS+ only, there is no ecrecover and no privileged msg.sender.
    function classicalAuthorities() external pure returns (address[] memory) {
        return new address[](0);
    }

    /// Always empty: anyone may relay, no second signature is ever required.
    function classicalCosigners() external pure returns (address[] memory) {
        return new address[](0);
    }

    /// Always empty: no proxy, no delegatecall, no modules, no fallback handler.
    function upgradeAuthorities() external pure returns (address[] memory) {
        return new address[](0);
    }

    // ------------------------------------------------------------ receivers

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return 0x150b7a02;
    }

    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        return 0xf23a6e61;
    }

    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return 0xbc197c81;
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == 0x150b7a02 || id == 0x4e2312e0 || id == type(IPostQuantumAccount).interfaceId;
    }
}
