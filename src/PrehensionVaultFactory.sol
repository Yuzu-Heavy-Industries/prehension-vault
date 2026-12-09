// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./PrehensionVault.sol";

/// @notice CREATE2 factory. The salt binds PK_SEED, both commitments and the delay, so nobody can
///         front-run a deployment and put different keys or a different hash seed at the address
///         you funded. Commitments depend on chain id but not on the vault address, so there is no
///         circular dependency: generate keys, predict the address, fund it, deploy whenever.
contract PrehensionVaultFactory {
    event VaultCreated(
        address indexed vault, bytes32 indexed pkSeed, bytes32 indexed primary, bytes32 recovery, uint256 delay, bytes32 salt
    );

    function create(bytes32 pkSeed, bytes32 primary, bytes32 recovery, uint256 delay, bytes32 salt)
        external
        returns (PrehensionVault v)
    {
        v = new PrehensionVault{salt: _salt(pkSeed, primary, recovery, delay, salt)}(pkSeed, primary, recovery, delay);
        emit VaultCreated(address(v), pkSeed, primary, recovery, delay, salt);
    }

    function predict(bytes32 pkSeed, bytes32 primary, bytes32 recovery, uint256 delay, bytes32 salt)
        external
        view
        returns (address)
    {
        bytes32 initHash = keccak256(
            abi.encodePacked(type(PrehensionVault).creationCode, abi.encode(pkSeed, primary, recovery, delay))
        );
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff), address(this), _salt(pkSeed, primary, recovery, delay, salt), initHash
                        )
                    )
                )
            )
        );
    }

    function _salt(bytes32 k, bytes32 p, bytes32 r, uint256 d, bytes32 s) private pure returns (bytes32) {
        return keccak256(abi.encode(k, p, r, d, s));
    }
}
