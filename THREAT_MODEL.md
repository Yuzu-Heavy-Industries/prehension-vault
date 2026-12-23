# PrehensionVault threat model

**EXPERIMENTAL, UNAUDITED R&D PRIMITIVE — DO NOT USE WITH REAL FUNDS.**

Scope: `src/PrehensionVault.sol`, `src/PrehensionVaultFactory.sol`, `src/PrehensionSafeGuard.sol`, `src/PrehensionSafe8549Handler.sol`, `src/interfaces/IPostQuantumAccount.sol`, `scripts/wots.mjs`, `signer/prehension-signer.html`.

## 1. Adversary

- Has a large quantum computer. It can run Shor, so it can recover any secp256k1 private key from a public key it has seen. Every ECDSA key that ever signed on chain is assumed known to it, including every owner key of a Safe.
- Can run Grover against keccak256. That gives at most a square-root speedup on preimage search (2^256 down to about 2^128 work for one target). We assume that stays out of reach.
- Sees the mempool, can front-run, reorder, censor for a while, and relay transactions with any gas limit it likes.
- Does not have the user's secret seeds or the offline machine they live on.

Out of scope, stated plainly: the chain itself. Sequencers, validators, bridges, token contracts, oracles and every EOA still rely on ECDSA or BLS. If the attacker can forge the chain's own consensus or a token's admin key, no account contract helps. This vault makes the *account* post-quantum, not the network.

## 2. Signature scheme: WOTS+ with FIPS 205-style tweaks

- w = 16, 64 message digits plus 3 checksum digits = 67 chains of 15 steps. A signature is 67 words (2,144 bytes).
- Every hash is a tweakable hash in the FIPS 205 (SLH-DSA) "simple" style: `keccak256(PK_SEED ++ ADRS ++ input)`.
  - `PK_SEED` is a public 32-byte value, random per vault, stored as an immutable.
  - `ADRS` is one 32-byte word: uint64 chain id, uint8 role, uint64 key nonce, uint16 chain index, uint8 position, uint8 type (0 chain step, 1 public-key compression, 2 secret PRF), 88 zero bits.
- Secret chain starts: `keccak256(SEED ++ PK_SEED ++ ADRS(type 2))`. Commitment: `keccak256(PK_SEED ++ ADRS(type 1) ++ pk[0..66])`.

Multi-target resistance. In the previous version every chain step anywhere used the same function up to (chain, position). An attacker who collected many public chain values across many keys could attack all of them at once: a hit on any one of N targets costs about 2^256 / N. With PK_SEED and the full ADRS, each step of each chain of each key of each vault on each chain is a different function. A preimage found for one target is useless against any other, so the work per target stays at the single-target bound. This is the property FIPS 205 gets from its tweakable hashes.

What it does not do: it is not FIPS 205 itself. SLH-DSA is a many-time scheme built on a hypertree; this is one-time WOTS+ keys chained by commitments. Security still rests on keccak256 behaving like a random function on these inputs. The `PRF` uses the same keccak construction, not a separate keyed PRF.

Truncation: ADRS holds the low 64 bits of the chain id and nonce. The signed digest binds the full `block.chainid` and the vault address separately, so a chain id above 2^64 does not weaken replay protection, only the tweak separation between two such chains.

## 3. Statefulness and the double-sign hazard

A WOTS key that signs two different digests leaks enough chain values for anyone to forge a third. Everything below exists to keep each key to one digest.

- The vault burns the key on chain: `primary = next; primaryNonce++` happens after verification and before any external call, so a key can never be accepted twice. A failed batch still burns it.
- Off chain, both signers keep a journal keyed by `(chainId, pkSeed, role, n)` and refuse a second, different digest for the same key. The same digest can be re-signed (it gives the same signature), which is how you rebroadcast a stuck transaction.
- `scripts/wots.mjs`: exclusive lock file, atomic write (temp file, fsync, rename), and the signature is printed only after the journal entry is on disk. A corrupt journal is an error, not an empty journal. The journal carries a `seedTag` (a keccak of the seed under a domain tag) and refuses a different seed.
- `signer/prehension-signer.html`: a browser cannot write files in place. It downloads the updated `journal.json` and only then reveals the signature. **The protection holds only if you always load the latest journal.** Loading an old copy, or two browser tabs, defeats it. The CLI is the safer signer.
- No deadlines on digests, on purpose. A deadline would tempt you to sign a fresh digest for the same key when a transaction expires, which is exactly the double-sign case.
- Restoring a seed from backup without its journal is dangerous: check `primaryNonce` on chain and never sign below it.

## 4. Key burn before execution

`execute` verifies, burns, clears any pending recovery, then calls `runBatch` on itself with a fixed `callGas`. Consequences:

- Re-entering `execute` from inside the batch needs a signature for the *next* key, which nobody has yet.
- A replayed signature fails `BadCommitment` or `BadSignature`.
- The batch is all-or-nothing (`runBatch` reverts as a whole). The key stays spent either way.
- `execute` is not payable, so ETH can never be stranded on a key-spending call whose batch fails.

## 5. EIP-150 relayer griefing

Anyone may relay. A hostile relayer could pick a gas limit that lets verification and the key burn succeed but leaves the batch too little gas, burning the user's key for nothing. Guards:

- The batch calldata is copied into memory *before* the gas check, so that copy cannot open a gap.
- `gasleft() >= callGas + callGas/63 + 20,000` is checked right before the call; otherwise the whole transaction reverts and the key is untouched.
- `callGas` is part of the signed digest, so the relayer cannot change it.
- Fuzz test `testFuzz_relayerGasBoundary` sweeps outer gas limits: in every run either the batch received its full budget and succeeded, or nothing changed.

The signer must still budget `callGas` honestly. Too small a signed budget fails the batch and burns the key (tested in `test_underBudgetedCallGasFailsButSpendsKey`).

## 6. Recovery

- Optional second key chain (role 2), separate seed, stored elsewhere. Delay at least `MIN_RECOVERY_DELAY = 1 days`.
- `initiateRecovery` spends one recovery key and schedules `newPrimary`. Any primary `execute` (an empty rotation is enough) cancels it instantly. So a stolen recovery seed cannot take a vault whose owner is watching.
- A new initiation replaces a pending one and emits `RecoveryCancelled` for the old one.
- `newPrimary` must be a role 1 commitment for nonce = the vault's current `primaryNonce`, because that is the nonce it will be verified at. Tested in `test_recoveryAtNonzeroPrimaryNonce`.
- Residual risk: if the primary seed is lost and the recovery seed is stolen, the thief wins after the delay. If both are lost, the vault is frozen forever. A watchtower that alerts on `RecoveryInitiated` is strongly recommended.

### 6.1 Compromised recovery key: repeat-initiation griefing and its fix

A thief holding the recovery seed (and not the primary) cannot take a vault whose owner is watching, because any primary `execute` cancels a pending recovery. But the thief can call `initiateRecovery` again and again: each call spends one recovery key, names a fresh `next` only the thief controls, replaces any pending recovery and restarts the delay. Before `setRecovery` existed, the owner had no way to touch the `recovery` commitment, so the only exit was to move everything to a new vault (and, for a deadbolted Safe, deploy a new guard and have the old vault approve `setGuard`). Each cancel also cost the owner a primary key and gas.

Fix: `setRecovery(bytes32 newRecovery)` in `PrehensionVault`.

- It is `msg.sender == address(this)` only (`OnlySelf`, the same guard as `runBatch`). The sole way in is a self-call inside a batch signed by the live primary key, so a stolen recovery seed cannot call it.
- One `execute` with a self-call to `setRecovery(newCommitment)` evicts the old recovery key; no migration, no new vault, no new `PrehensionSafeGuard`.
- `recoveryNonce` is incremented, so it stays strictly increasing. A non-zero `newCommitment` MUST be derived offline as a ROLE_RECOVERY commitment for nonce `recoveryNonce + 1` (the value `recoveryNonce` will have after the call). The old key and any in-flight recovery signature (the digest binds the old nonce) stop verifying immediately.
- `setRecovery(bytes32(0))` disables recovery. `initiateRecovery` then reverts `RecoveryDisabled`. A later `setRecovery(freshCommitment)` (for the then-current `recoveryNonce + 1`) re-enables it.
- A non-zero commitment is refused (`DelayTooShort`) if the vault was built with `recoveryDelay < MIN_RECOVERY_DELAY`. A vault created without recovery skips the delay check in its constructor, so without this check recovery could be switched on later with a veto window under a day.
- The batch is all-or-nothing and the primary key is spent either way. If the batch fails (for example the call reverts), the primary key is still burnt but the recovery key is unchanged.
- A pending recovery is cleared (and reported as cancelled) in `setRecovery` as defence in depth; `execute` has normally done it already.
- Not solved: a thief who also holds the primary seed owns the vault regardless. A new commitment is not checked on chain, so a commitment derived for the wrong nonce silently bricks recovery until the next `setRecovery`. Derive it with `scripts/wots.mjs commit <pkSeed> <chainId> 2 <recoveryNonce+1>` and sanity-check the nonce against the vault first.

## 7. Safe deadbolt (`PrehensionSafeGuard`)

Bound at deploy to one Safe and one PrehensionVault. Only the vault can call `setPanicLock`, `setDeadboltMode`, `approveSafeTx`, `revokeSafeTx`. Only the Safe can call the hooks.

| Mode | Needs a vault approval |
|---|---|
| any mode (config lock) | delegatecall, any call to the Safe itself (setGuard, enableModule, owners, threshold, fallback handler, module guard), any call to the guard |
| `MODE_HIGH_RISK` (1) | the above plus native value transfers and gas refunds (gasPrice != 0) |
| `MODE_ALL` (2) | every Safe transaction |
| panic lock | everything reverts, approved or not, module transactions included |

- Approvals name an exact Safe tx hash (`getTransactionHash` at the nonce it will run at, so it binds to, value, data, operation, gas fields, refund fields and nonce). Consumed in `checkTransaction`, cleared again in `checkAfterExecution`. Since Safe nonces only go up, an approval cannot be reused. Tested: single use, wrong nonce, valid owner signatures without approval.
- With every owner key in the attacker's hands, the attacker cannot remove the guard, change owners or threshold, add a module or delegatecall into storage-rewriting code without a vault signature. Tested on a mock Safe.

Limits:
- **Safe v1.3 and v1.4 call no guard for module transactions.** On those versions, enable no modules. On v1.5 install the same contract with `setModuleGuard` as well.
- Two layers of tests. `test/PrehensionSafeGuard.t.sol:MockSafe` follows Safe's guard call order (signatures checked, nonce incremented, `checkTransaction`, execute, `checkAfterExecution`) but uses a plain keccak instead of Safe's EIP-712 hash. `test/PrehensionSafeFork.t.sol` runs the guard against the canonical Safe v1.4.1 and v1.5.0 contracts on a Base fork (8 tests: `setGuard` install, unauthorized transaction reverts, an approved transaction runs once, panic lock blocks). Those tests skip when `FORK_RPC_URL` is unset. Those 8 cover `setGuard` transactions only; the Safe v1.5 module-guard path is exercised on real Safe bytecode by the fork tests in `test/ERC8549.t.sol`.
- Module-transaction approvals carry no nonce and no expiry. `moduleTxHash` is built from chain id, Safe, `to`, `value`, `keccak256(data)`, operation and module, so an approval stays valid until it is consumed or the vault calls `revokeSafeTx` on it. Approve a module call only when you expect it to run soon, and revoke stale ones. Safe transaction approvals, by contrast, are tied to a Safe nonce and go stale when the nonce moves on.
- The guard reads `nonce() - 1` from the Safe because Safe increments its nonce before calling the guard. A Safe variant that does otherwise would break approvals (fail closed, not open).
- Liveness: with the panic lock on or `MODE_ALL`, losing the vault's seeds freezes the Safe for good. That is the price of a deadbolt.
- Approvals are visible on chain before the Safe tx runs. They give nobody new power (the Safe tx still needs owner signatures), but they reveal intent.
- Install order: owners call `setGuard(guard)` before the threat arrives. Once a quantum attacker holds the owner keys, it is too late to install anything.

## 7.1 ERC-1271, modules, modes and ERC-8549

**(a) Safe's stock fallback handler leaks ECDSA authority in mode 2.** A transaction guard only runs on Safe transactions. `CompatibilityFallbackHandler.isValidSignature` (ERC-1271) accepts owner ECDSA signatures without any transaction, so the guard never sees it and no vault approval is asked. Any contract that accepts ERC-1271 can then act on owner signatures alone: for example token `permit` or transfer-by-signature functions that support contract wallets, or Permit2 where an allowance to it already exists. The fork test shows the stock handler returning the ERC-1271 magic value in mode 2; a token withdrawal through it was not tested. **A deadbolted Safe that keeps the stock handler is exposed to this.** `PrehensionSafe8549Handler` has no `isValidSignature`, and switching back needs a vault approval. It keeps only the ERC-721 and ERC-1155 receiver callbacks. The cost: the Safe cannot sign logins, orders or other off-chain messages.

**(b) Modules.** Safe v1.4.1 calls no guard for module transactions, so any enabled module can move funds and reconfigure the Safe without the vault. The handler lists every module as a classical and upgrade authority. Safe v1.5.0 can route module calls through `setModuleGuard(guard)`; in mode 2 those modules then need a vault approval and are listed as co-signers. The module guard slot is ignored on v1.4.1, so the handler only trusts it when `VERSION()` is `1.5.0`. Other versions are reported as unguarded.

**(c) Mode 1 is labeled classical.** `MODE_HIGH_RISK` lets owners make zero-value calls without the vault, which includes ERC-20 `transfer` and `approve`. Owners are therefore classical authorities, the same as in mode 0. A panic lock counts as active protection in any mode.

**(d) Two nuances against the ERC-8549 draft.**

- `PQKeyRotated` is emitted by the vault, never by the Safe. An indexer watching a Safe must follow the vault (`guard.VAULT()`).
- `finalizeRecovery` installs a new key commitment and keeps `primaryNonce`. The event fires, but the commitment changes while the index does not, which **does not meet the draft's rule 2** (the two change only together). Clients must not treat the index alone as identifying a key. Changing this would change which nonce a recovery commitment is derived for.

ERC-8549 answers are claims made by code. A tracker should check the handler and vault bytecode against a reviewed build.

## 8. Signers and supply chain

- `wots.mjs` depends on `viem` for keccak and ABI encoding. `prehension-signer.html` has no dependencies: its Keccak-256 is embedded, and a strict CSP (`default-src 'none'`) blocks every network request.
- `scripts/check-html.mjs` runs the HTML page's exact core script in Node and compares 72 outputs with `wots.mjs` (keccak at padding boundaries, the committed vectors, random keys, signatures, roots, digests and journal fields). The Solidity tests compare `wots.mjs` vectors with the contract.
- Verify `signer/SHA256SUMS` before opening the page. Run signers offline. Never paste a seed into a browser that has extensions, or into chat.

## 9. Not covered

No audit, no formal verification, no invariant fuzzing campaign, no static analysis (slither / aderyn) yet, no test on a live chain. Fork tests against real Safe v1.4.1 and v1.5.0 bytecode cover `setGuard`, `setModuleGuard` and the ERC-8549 handler (sections 7 and 7.1). The ERC-8549 code is unaudited too.
