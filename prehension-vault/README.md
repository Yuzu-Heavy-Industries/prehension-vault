# PrehensionVault

> **EXPERIMENTAL, UNAUDITED R&D PRIMITIVE — DO NOT USE WITH REAL FUNDS**

A zero-dependency, MIT-licensed post-quantum smart account and Safe deadbolt for any EVM chain.

- **PrehensionVault**: an account with no ECDSA anywhere. Authority is a chain of one-time WOTS+ keys (w = 16) built only on keccak256, with FIPS 205-style `PK_SEED || ADRS` tweakable hashing. The vault stores only the hash of the live public key; each key signs once, perishes, and commits to the next.
- **PrehensionSafeGuard**: a Safe (v1.3 to v1.5) transaction guard bound to one vault. The vault can panic-lock the Safe and must approve config changes (or every tx), so a Safe stays shut even if a quantum attacker holds every owner key.
- **Signers**: `scripts/wots.mjs` (Node CLI) and `signer/prehension-signer.html` (single offline page, embedded Keccak-256, no network).

Pure Solidity 0.8.24, no imports, no verifier contracts, no precompiles beyond keccak. See [THREAT_MODEL.md](THREAT_MODEL.md) for what this does and does not protect.

## The idea

Most signatures are a standing privilege: one key, valid forever. Here authority is a sequence of occasions. Each signature uses up the current key and names its successor, so the account only ever "takes up" one thing per key. Security rests on keccak256 preimage resistance, where a quantum computer gets at most Grover's square-root speedup, not on secp256k1, which Shor breaks.

## How it works

**Keys.** A key is 67 hash chains of 15 steps. Each step is `keccak256(PK_SEED ++ ADRS ++ x)` where `ADRS` packs `uint64 chainId | uint8 role | uint64 nonce | uint16 chain | uint8 position | uint8 type`. `PK_SEED` is public and random per vault. Every hash anywhere is a different function, which removes the multi-target advantage of the older untweaked scheme.

**Execute.** `execute(calls, callGas, next, sig)` checks the WOTS+ signature over a digest binding chain id, vault, nonce, the whole batch, `callGas` and `next`. Then it burns the key (`primary = next; primaryNonce++`) and runs the batch atomically with exactly `callGas`. A failed batch still burns the key. `execute` is not payable. An empty batch is a pure rotation.

**Recovery.** Optional second chain (role 2) with a delay of at least 1 day. Any primary action cancels a pending recovery.

**Deploy.** `PrehensionVaultFactory.create(pkSeed, primary, recovery, delay, salt)` is CREATE2 with all five bound into the salt. Commitments depend on the chain id but not the vault address, so there's no circular dependency: make keys, `predict`, fund, deploy later.

**Safe deadbolt.** Deploy `PrehensionSafeGuard(vault, safe, mode)` and have the Safe call `setGuard(guard)` (on v1.5 also `setModuleGuard(guard)`). Then:

| | needs a vault approval |
|---|---|
| every mode | delegatecall, calls to the Safe itself (guard, modules, owners, threshold, handlers), calls to the guard |
| mode 1 `HIGH_RISK` | also native value and gas refunds |
| mode 2 `ALL` | every Safe tx |
| `setPanicLock(true)` | nothing runs at all |

The vault approves by calling `guard.approveSafeTx(safeTxHash)` inside its own batch. Approvals are single use. On Safe v1.3 and v1.4 module transactions skip all guards, so enable no modules there.

## Gas (Foundry, solc 0.8.24, via-IR, 200 runs; execution gas, excluding the 21k base and calldata)

| action | gas |
|---|---|
| `wotsRoot` (signature verification only) | 124,299 |
| `execute`: one ETH transfer | 196,359 |
| `execute`: empty rotation | 139,775 |
| `execute` → `guard.approveSafeTx` | 167,155 |
| Safe tx through the guard (mock Safe, approved, `MODE_ALL`) | 64,090 |

Signature calldata is 67 × 32 = 2,144 bytes, about 34k gas of calldata at 16 gas per byte before L2 data fees. Runtime sizes: vault 4,958 B, factory 5,994 B, guard 3,375 B.

## Reproduce

```sh
# Foundry 1.7.1 (or newer), Node 18+ with viem 2.21
forge test -vvv                          # 52 tests: 44 local + 8 fork (fork tests skip when FORK_RPC_URL is unset)
FORK_RPC_URL=<base_rpc_url> forge test   # also runs the 8 fork tests against canonical Safe v1.4.1 and v1.5.0 on Base
node scripts/wots.mjs vectors vectors    # regenerate the vectors the Solidity tests read
node scripts/check-html.mjs              # HTML signer core vs wots.mjs (72 checks)
cd signer && sha256sum -c SHA256SUMS     # verify the offline page
```

## Testing scope

- 52 tests: 44 local (vault, hardening, Safe guard with a mock Safe) plus 8 fork tests against the canonical Safe v1.4.1 and v1.5.0 contracts on Base (chain 8453).
- The 8 fork tests skip automatically when `FORK_RPC_URL` is unset, so a plain `forge test` stays offline.
- Safe v1.5's `setModuleGuard` hook is implemented and unit-tested locally; the live fork suite covers `setGuard` transaction execution.

## Using the signer (CLI)

```sh
node scripts/wots.mjs seed            # secret seed, once per role; keep it OFFLINE
node scripts/wots.mjs pkseed          # public PK_SEED, once per vault
PV_SEED=0x.. node scripts/wots.mjs commit <pkSeed> <chainId> 1 0       # primary commitment
PV_SEED=0x.. node scripts/wots.mjs commit <pkSeed> <chainId> 2 0       # recovery commitment (other seed)
node scripts/wots.mjs digest execute <chainId> <vault> <nonce> '<callsJson>' <callGas> <next>
PV_SEED=0x.. node scripts/wots.mjs sign <pkSeed> <chainId> 1 <n> <digest> journal.json
```

Always compare the digest with the vault's `executeDigest` / `recoveryDigest` via eth_call before signing. Sign key `n` only where `n` equals the vault's current nonce. If a tx never lands, rebroadcast the same signature; never sign a new digest with the same key. For recovery, `newPrimary` must be a role 1 commitment at `n = primaryNonce`.

The HTML signer does the same in one offline page. Browsers can't write files in place, so it downloads the updated `journal.json` before showing a signature. It protects you only if you always load the latest journal.

## Limits

- Unaudited and not deployed on any live chain. The guard is tested against real Safe v1.4.1 and v1.5.0 bytecode only on a Base fork, and only through `setGuard`.
- It doesn't make the chain post-quantum: sequencers, bridges, tokens and EOAs still use ECDSA.
- Stateful one-time keys: losing a journal or signing twice with one key can lose the vault.
- Losing both seeds freezes the vault, and any Safe it deadbolts, for good.
- Not FIPS 205 itself: it borrows its tweakable-hash construction for one-time WOTS+ keys.

## License

MIT
