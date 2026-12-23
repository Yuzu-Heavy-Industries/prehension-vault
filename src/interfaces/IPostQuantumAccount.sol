// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IERC165 {
    function supportsInterface(bytes4 interfaceId) external view returns (bool);
}

/// @title ERC-8549 Post-Quantum Account Facts (draft, ethereum/ERCs PR 2327)
/// @dev ERC-165 id 0xe8c2c2bc: the XOR of the six selectors below. IERC165 is deliberately not inherited.
interface IPostQuantumAccount /* is IERC165 */ {
    /// Emitted every time the account moves to a new post-quantum key.
    event PQKeyRotated(uint256 indexed keyIndex, bytes32 nextCommitment);

    /// Identifier of the scheme that authorizes the next operation.
    function pqScheme() external view returns (string memory);

    /// Commitment to the key that must sign the next operation.
    function pqKeyCommitment() external view returns (bytes32);

    /// Index of the one-time key that signs next.
    function pqKeyIndex() external view returns (uint256);

    /// Every address that can act WITHOUT a post-quantum signature, alone or in a classical quorum.
    function classicalAuthorities() external view returns (address[] memory);

    /// Every address whose ECDSA signature or msg.sender is required IN ADDITION to the post-quantum signature.
    function classicalCosigners() external view returns (address[] memory);

    /// Every address that can change the account's code, implementation, validator, modules or fallback handler.
    function upgradeAuthorities() external view returns (address[] memory);
}
