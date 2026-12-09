// WOTS+ (w = 16, 67 chains) one-time keys for PrehensionVault, FIPS 205-style tweakable hash:
//   F(x) = keccak256(PK_SEED ++ ADRS ++ x),   PRF = keccak256(SEED ++ PK_SEED ++ ADRS(type 2))
//   commitment = keccak256(PK_SEED ++ ADRS(type 1) ++ pk[0] ++ .. ++ pk[66])
// ADRS = uint64 chainId | uint8 role | uint64 nonce | uint16 chain | uint8 pos | uint8 type | 88 zero bits.
//
// Run OFFLINE on your own machine. The secret seed is read from PV_SEED so it never lands in shell
// history or chat. PK_SEED is public (it is stored in the vault); generate one per vault.
//
//   node wots.mjs seed                                              -> new random 32-byte secret seed
//   node wots.mjs pkseed                                            -> new random 32-byte public PK_SEED
//   PV_SEED=0x.. node wots.mjs commit <pkSeed> <chainId> <role> <n> -> commitment for key n (role 1 primary, 2 recovery)
//   node wots.mjs digest execute  <chainId> <vault> <nonce> <callsJson> <callGas> <next>
//   node wots.mjs digest rotate   <chainId> <vault> <nonce> <callGas> <next>
//   node wots.mjs digest recovery <chainId> <vault> <recoveryNonce> <newPrimary> <next>
//   PV_SEED=0x.. node wots.mjs sign <pkSeed> <chainId> <role> <n> <digest> <journal.json>
//   node wots.mjs vectors <dir>                                     -> test vectors (test seeds only)
//
// callsJson: [{"to":"0x..","value":"0","data":"0x"}]. Compare every digest with the vault's own
// executeDigest / recoveryDigest (eth_call) before signing.
//
// The journal makes it impossible to sign two different digests with the same key: signing twice
// with one WOTS key lets anyone forge. If a tx never lands, rebroadcast the same signature. Entries
// are keyed by (chainId, pkSeed, role, n) and the journal is bound to its seed by seedTag. It is
// written atomically (temp file, fsync, rename) under an exclusive lock BEFORE the signature is
// printed. Keep ONE journal per seed, back it up with the seed. Use different seeds for primary and recovery.
import { keccak256, encodeAbiParameters, concat, toHex } from "viem";
import { randomBytes } from "crypto";
import { readFileSync, existsSync, openSync, writeSync, fsyncSync, closeSync, renameSync, unlinkSync, mkdirSync, writeFileSync } from "fs";
import { pathToFileURL } from "url";

export const DOMAIN = keccak256(toHex("PrehensionVault.v2"));
export const JOURNAL_FORMAT = "prehension-journal/2";
const JOURNAL_TAG = keccak256(toHex("PrehensionVault.journal.v2"));
const U64 = (1n << 64n) - 1n;
const HEX32 = /^0x[0-9a-fA-F]{64}$/;
const ADDR = /^0x[0-9a-fA-F]{40}$/;

function u64(v, name) {
  const b = BigInt(v);
  if (b < 0n || b > U64) throw new Error(`${name} must fit in uint64`);
  return b;
}
function h32(v, name) {
  if (!HEX32.test(v ?? "")) throw new Error(`${name} must be 0x-prefixed 32-byte hex`);
  return v.toLowerCase();
}
function role8(r) {
  const n = Number(r);
  if (n !== 1 && n !== 2) throw new Error("role must be 1 (primary) or 2 (recovery)");
  return n;
}

export function adrs(chainId, role, n, i, j, type) {
  const w =
    (u64(chainId, "chainId") << 192n) |
    (BigInt(role) << 184n) |
    (u64(n, "nonce") << 120n) |
    (BigInt(i) << 104n) |
    (BigInt(j) << 96n) |
    (BigInt(type) << 88n);
  return toHex(w, { size: 32 });
}

const F = (pkSeed, a, x) => keccak256(concat([pkSeed, a, x]));
const prf = (seed, pkSeed, chainId, role, n, i) => keccak256(concat([seed, pkSeed, adrs(chainId, role, n, i, 0, 2)]));

export function digits(d) {
  const b = BigInt(d);
  const m = [];
  let cs = 0;
  for (let i = 0; i < 64; i++) {
    const v = Number((b >> BigInt(252 - 4 * i)) & 15n);
    m.push(v);
    cs += 15 - v;
  }
  m.push((cs >> 8) & 15, (cs >> 4) & 15, cs & 15);
  return m;
}

function walk(pkSeed, chainId, role, n, i, x, from, to) {
  for (let j = from; j < to; j++) x = F(pkSeed, adrs(chainId, role, n, i, j, 0), x);
  return x;
}

export function commitment(seed, pkSeed, chainId, role, n) {
  seed = h32(seed, "seed");
  pkSeed = h32(pkSeed, "pkSeed");
  role = role8(role);
  const ends = [];
  for (let i = 0; i < 67; i++) ends.push(walk(pkSeed, chainId, role, n, i, prf(seed, pkSeed, chainId, role, n, i), 0, 15));
  return keccak256(concat([pkSeed, adrs(chainId, role, n, 0, 0, 1), ...ends]));
}

export function sign(seed, pkSeed, chainId, role, n, digest) {
  seed = h32(seed, "seed");
  pkSeed = h32(pkSeed, "pkSeed");
  role = role8(role);
  return digits(h32(digest, "digest")).map((steps, i) =>
    walk(pkSeed, chainId, role, n, i, prf(seed, pkSeed, chainId, role, n, i), 0, steps)
  );
}

/// Mirror of PrehensionVault.wotsRoot, for checking a signature before broadcasting it.
export function root(pkSeed, chainId, role, n, digest, sig) {
  const ends = digits(digest).map((m, i) => walk(pkSeed, chainId, role, n, i, sig[i], m, 15));
  return keccak256(concat([pkSeed, adrs(chainId, role, n, 0, 0, 1), ...ends]));
}

const CALLS = [{ type: "tuple[]", components: [{ name: "to", type: "address" }, { name: "value", type: "uint256" }, { name: "data", type: "bytes" }] }];
const EXEC = ["bytes32", "uint256", "address", "uint8", "uint256", "bytes32", "uint256", "bytes32"].map((type) => ({ type }));
const RECO = ["bytes32", "uint256", "address", "uint8", "uint256", "bytes32", "bytes32"].map((type) => ({ type }));

export function executeDigest({ chainId, vault, nonce, calls, callGas, next }) {
  const cs = calls.map((c) => ({ to: c.to, value: BigInt(c.value ?? 0), data: c.data ?? "0x" }));
  const callsHash = keccak256(encodeAbiParameters(CALLS, [cs]));
  return keccak256(encodeAbiParameters(EXEC, [DOMAIN, BigInt(chainId), vault, 1, BigInt(nonce), callsHash, BigInt(callGas), next]));
}

export function recoveryDigest({ chainId, vault, nonce, newPrimary, next }) {
  return keccak256(encodeAbiParameters(RECO, [DOMAIN, BigInt(chainId), vault, 2, BigInt(nonce), newPrimary, next]));
}

export const seedTag = (seed) => keccak256(concat([JOURNAL_TAG, h32(seed, "seed")]));
export const journalKey = (chainId, pkSeed, role, n) => `${BigInt(chainId)}:${h32(pkSeed, "pkSeed")}:${role8(role)}:${BigInt(n)}`;

// ------------------------------------------------------------------ CLI

function atomicWrite(path, data) {
  const tmp = `${path}.tmp-${process.pid}`;
  const fd = openSync(tmp, "w", 0o600);
  try {
    writeSync(fd, data);
    fsyncSync(fd);
  } finally {
    closeSync(fd);
  }
  renameSync(tmp, path);
}

function withLock(path, fn) {
  const lock = `${path}.lock`;
  let fd;
  try {
    fd = openSync(lock, "wx", 0o600);
  } catch {
    throw new Error(`REFUSED: ${lock} exists. Another signer is running, or a run crashed; check the journal, then delete the lock by hand.`);
  }
  try {
    return fn();
  } finally {
    closeSync(fd);
    unlinkSync(lock);
  }
}

function need(v, name) {
  if (v === undefined) throw new Error(`missing ${name}`);
  return v;
}

const secret = () => h32(process.env.PV_SEED, "PV_SEED");

export const TEST = {
  seed: keccak256(toHex("test seed - never use")),
  pkSeed: keccak256(toHex("test pk seed - never use")),
  chainId: 31337,
  vault: "0x00000000000000000000000000000000000c0ffe",
};

export function vectorSet() {
  const { seed, pkSeed, chainId, vault } = TEST;
  const next = commitment(seed, pkSeed, chainId, 1, 1);
  const calls = [
    { to: "0x0000000000000000000000000000000000000b0b", value: "1000000000000000000", data: "0x" },
    { to: "0x00000000000000000000000000000000000000aa", value: "0", data: "0xdeadbeef0102" },
  ];
  return {
    commit0: commitment(seed, pkSeed, chainId, 1, 0),
    commit1: next,
    sig: sign(seed, pkSeed, chainId, 1, 0, keccak256(toHex("vector digest"))),
    execute: executeDigest({ chainId, vault, nonce: 3, calls, callGas: 250000, next }),
    rotate: executeDigest({ chainId, vault, nonce: 3, calls: [], callGas: 0, next }),
    recovery: recoveryDigest({ chainId, vault, nonce: 2, newPrimary: keccak256(toHex("new primary")), next }),
  };
}

function main(argv) {
  const [cmd, ...a] = argv;
  if (cmd === "seed" || cmd === "pkseed") return console.log(toHex(randomBytes(32)));
  if (cmd === "commit") {
    const [pk, c, r, n] = [need(a[0], "pkSeed"), need(a[1], "chainId"), need(a[2], "role"), need(a[3], "n")];
    return console.log(commitment(secret(), pk, c, r, n));
  }
  if (cmd === "digest") {
    const kind = a[0];
    if (kind === "execute")
      return console.log(executeDigest({ chainId: need(a[1], "chainId"), vault: need(a[2], "vault"), nonce: need(a[3], "nonce"), calls: JSON.parse(need(a[4], "callsJson")), callGas: need(a[5], "callGas"), next: h32(a[6], "next") }));
    if (kind === "rotate")
      return console.log(executeDigest({ chainId: need(a[1], "chainId"), vault: need(a[2], "vault"), nonce: need(a[3], "nonce"), calls: [], callGas: need(a[4], "callGas"), next: h32(a[5], "next") }));
    if (kind === "recovery")
      return console.log(recoveryDigest({ chainId: need(a[1], "chainId"), vault: need(a[2], "vault"), nonce: need(a[3], "nonce"), newPrimary: h32(a[4], "newPrimary"), next: h32(a[5], "next") }));
    throw new Error("digest execute | rotate | recovery");
  }
  if (cmd === "sign") {
    const [pk, c, r, n, digest, journalPath] = [need(a[0], "pkSeed"), need(a[1], "chainId"), need(a[2], "role"), need(a[3], "n"), h32(a[4], "digest"), need(a[5], "journal")];
    const s = secret();
    const key = journalKey(c, pk, r, n);
    const out = withLock(journalPath, () => {
      // a corrupt or foreign journal throws here rather than silently counting as empty
      const j = existsSync(journalPath) ? JSON.parse(readFileSync(journalPath, "utf8")) : { format: JOURNAL_FORMAT, seedTag: seedTag(s), entries: {} };
      if (j.format !== JOURNAL_FORMAT) throw new Error(`REFUSED: journal is not ${JOURNAL_FORMAT}`);
      if (j.seedTag !== seedTag(s)) throw new Error("REFUSED: this journal belongs to a different seed");
      const prev = j.entries[key];
      if (prev && prev.toLowerCase() !== digest) throw new Error(`REFUSED: key ${key} already signed ${prev}. Rebroadcast that signature instead.`);
      if (!prev) {
        j.entries[key] = digest;
        atomicWrite(journalPath, JSON.stringify(j, null, 2));
      }
      const sig = sign(s, pk, c, r, n, digest);
      if (root(pk, c, Number(r), n, digest, sig) !== commitment(s, pk, c, r, n)) throw new Error("self-check failed");
      return JSON.stringify({ chainId: String(BigInt(c)), pkSeed: pk, role: Number(r), n: String(BigInt(n)), digest, sig });
    });
    return console.log(out); // printed only after the journal entry is durable
  }
  if (cmd === "vectors") {
    const dir = need(a[0], "dir");
    mkdirSync(dir, { recursive: true });
    const v = vectorSet();
    writeFileSync(`${dir}/commit0.txt`, v.commit0);
    writeFileSync(`${dir}/sig.json`, JSON.stringify({ sig: v.sig }, null, 2));
    writeFileSync(`${dir}/digests.json`, JSON.stringify({ commit1: v.commit1, execute: v.execute, rotate: v.rotate, recovery: v.recovery }, null, 2));
    return console.log(JSON.stringify(v, null, 2));
  }
  console.log("usage: seed | pkseed | commit | digest execute|rotate|recovery | sign | vectors <dir>   (see header)");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    main(process.argv.slice(2));
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
}
