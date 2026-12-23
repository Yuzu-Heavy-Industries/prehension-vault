# PrehensionVault

> **EXPERIMENTAL, UNAUDITED R&D PRIMITIVE — DO NOT USE WITH REAL FUNDS**

A zero-dependency, MIT-licensed post-quantum smart account and Safe deadbolt for any EVM chain.

- **PrehensionVault**: an account with no ECDSA anywhere. Authority is a chain of one-time WOTS+ keys (w = 16) built only on keccak256, with FIPS 205-style `PK_SEED || ADRS` tweakable hashing. The vault stores only the hash of the live public key; each key signs once, perishes, and commits to the next.
- **PrehensionSafeGuard**: a Safe (v1.3 to v1.5) transaction guard bound to one vault. The vault can panic-lock the Safe and must approve config changes (or every tx), so no Safe transaction gets past it even if a quantum attacker holds every owner key. Owner signatures checked off the transaction path (ERC-1271) are a separate matter: see [ERC-8549](#erc-8549-post-quantum-account-facts).
- **Signers**: `scripts/wots.mjs` (Node CLI) and `signer/prehension-signer.html` (single offline page, embedded Keccak-256, no network).

Pure Solidity 0.8.24, no external dependencies, no verifier contracts, no precompiles beyond keccak. See [THREAT_MODEL.md](THREAT_MODEL.md) for what this does and does not protect.

## The idea

Most signatures are a standing privilege: one key, valid forever. Here authority is a sequence of occasions. Each signature uses up the current key and names its successor, so the account only ever "takes up" one thing per key. Security rests on keccak256 preimage resistance, where a quantum computer gets at most Grover's square-root speedup, not on secp256k1, which Shor breaks.

## How it works

**Keys.** A key is 67 hash chains of 15 steps. Each step is `keccak256(PK_SEED ++ ADRS ++ x)` where `ADRS` packs `uint64 chainId | uint8 role | uint64 nonce | uint16 chain | uint8 position | uint8 type`. `PK_SEED` is public and random per vault. Every hash anywhere is a different function, which removes the multi-target advantage of the older untweaked scheme.

**Execute.** `execute(calls, callGas, next, sig)` checks the WOTS+ signature over a digest binding chain id, vault, nonce, the whole batch, `callGas` and `next`. Then it burns the key (`primary = next; primaryNonce++`) and runs the batch atomically with exactly `callGas`. A failed batch still burns the key. `execute` is not payable. An empty batch is a pure rotation.

**Recovery.** Optional second chain (role 2) with a delay of at least 1 day. Any primary action cancels a pending recovery. `setRecovery(bytes32)` (self-call only, reachable through a primary-signed `execute` batch) replaces a compromised recovery key or, with `bytes32(0)`, disables recovery, with no migration. A non-zero commitment must be derived for role 2 at `recoveryNonce + 1`; see THREAT_MODEL.md section 6.1.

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
| `wotsRoot` (signature verification only) | 124,321 |
| `execute`: one ETH transfer | 193,789 |
| `execute`: empty rotation | 130,986 |
| `execute` → `guard.approveSafeTx` | 164,551 |
| Safe tx through the guard (mock Safe, approved, `MODE_ALL`) | 64,137 |
| Safe tx through the guard (real Safe v1.5.0 on a Base fork) | 55,697 |

Verification cost depends on the digits of the signed digest, so `execute` figures move by several thousand gas between runs with different inputs.

Signature calldata is 67 × 32 = 2,144 bytes, about 34k gas of calldata at 16 gas per byte before L2 data fees. Runtime sizes (`forge build --sizes`): vault 5,688 B, factory 6,733 B, guard 3,375 B, ERC-8549 Safe handler 3,856 B.

## ERC-8549 (Post-Quantum Account Facts)

Implements the draft [ERC-8549](https://github.com/ethereum/ERCs/pull/2327), interface ID `0xe8c2c2bc`. The draft can still change.

- **PrehensionVault** reports scheme `wots+-keccak256-w16`, its live commitment and key index, and three empty authority lists. It emits `PQKeyRotated` on every `execute` (also when the batch fails) and on `finalizeRecovery`.
- **PrehensionSafe8549Handler** is an optional fallback handler that reports live facts for a deadbolted Safe. Deploy it with the guard's address, then call `setFallbackHandler(handler)` before `setGuard` (afterwards it needs a vault approval). It replaces Safe's `CompatibilityFallbackHandler`: ERC-721 and ERC-1155 receiving still works, but **ERC-1271 is deliberately omitted**, so the Safe cannot sign off-chain messages.

| Safe state (handler installed) | tracker label |
|---|---|
| v1.5.0, mode 2, module guard set | hybrid |
| v1.4.1, mode 2, no modules | hybrid |
| mode 0 or 1, not panic-locked | classical |
| any module without an enforced module guard (all modules on v1.4.1) | classical |
| guard removed | classical |

| contract | runtime before | after |
|---|---|---|
| PrehensionVault | 5,257 B | 5,688 B (+431) |
| PrehensionVaultFactory | 6,300 B | 6,733 B (+433) |
| PrehensionSafeGuard | 3,375 B | 3,375 B (unchanged) |
| PrehensionSafe8549Handler | new | 3,856 B |

| execution gas, identical inputs before and after | delta |
|---|---|
| signature verification | 0 |
| `execute` (ETH transfer or empty) | +1,571 |
| `finalizeRecovery` | +1,661 |
| Safe tx through the guard | no change to guard code; the handler is not called |

Base fork results against canonical Safe contracts: v1.4.1 and v1.5.0 both pass for the hybrid label, guard removal and NFT receiver callbacks. v1.4.1 also passes the module bypass (label flips to classical) and the ERC-1271 comparison with the stock handler. v1.5.0 also passes modes 0 and 1, and guarded and unguarded modules.

## Reproduce

```sh
# Foundry 1.7.1 (or newer), Node 18+ with viem 2.21
forge test -vvv                          # 85 tests: 63 local + 22 fork (fork tests skip without an RPC URL)
FORK_RPC_URL=<base_rpc_url> forge test   # also runs the 22 fork tests against canonical Safe v1.4.1 and v1.5.0 on Base
node scripts/wots.mjs vectors vectors    # regenerate the vectors the Solidity tests read
node scripts/check-html.mjs              # HTML signer core vs wots.mjs (72 checks)
cd signer && sha256sum -c SHA256SUMS     # verify the offline page
```

## Testing scope

- 85 tests: 63 local (vault, hardening incl. `setRecovery`, Safe guard with a mock Safe, ERC-8549) plus 22 fork tests against the canonical Safe v1.4.1 and v1.5.0 contracts on Base (chain 8453).
- Fork tests skip when no RPC URL is set, so a plain `forge test` stays offline. `FORK_RPC_URL` runs all 22; `BASE_RPC_URL` alone runs only the 14 in `test/ERC8549.t.sol`.
- Safe v1.5's `setModuleGuard` path is tested on real bytecode in `test/ERC8549.t.sol`.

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

- Unaudited and not deployed on any live chain. The guard is tested against real Safe v1.4.1 and v1.5.0 bytecode only on a Base fork.
- It doesn't make the chain post-quantum: sequencers, bridges, tokens and EOAs still use ECDSA.
- Stateful one-time keys: losing a journal or signing twice with one key can lose the vault.
- Losing both seeds freezes the vault, and any Safe it deadbolts, for good.
- Not FIPS 205 itself: it borrows its tweakable-hash construction for one-time WOTS+ keys.

## License

MIT
