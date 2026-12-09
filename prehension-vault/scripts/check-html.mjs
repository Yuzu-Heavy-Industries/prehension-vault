// Runs the exact <script id="core"> block of signer/prehension-signer.html in Node and checks that
// every output matches scripts/wots.mjs (which the Solidity tests check against the contract).
//   node scripts/check-html.mjs
import { readFileSync } from "fs";
import { keccak256, toHex } from "viem";
import * as W from "./wots.mjs";

const html = readFileSync(new URL("../signer/prehension-signer.html", import.meta.url), "utf8");
const m = html.match(/<script id="core">([\s\S]*?)<\/script>/);
if (!m) throw new Error("core script not found");
const PV = new Function(m[1] + "\nreturn PV;")();

let n = 0;
const eq = (a, b, what) => {
  const x = JSON.stringify(a).toLowerCase(), y = JSON.stringify(b).toLowerCase();
  if (x !== y) throw new Error(`MISMATCH ${what}\n html: ${x}\n node: ${y}`);
  n++;
};

// keccak against viem across padding boundaries (0, 1, 135, 136, 137, 272, ...)
for (const len of [0, 1, 31, 32, 33, 64, 96, 135, 136, 137, 200, 271, 272, 273, 1000]) {
  const b = new Uint8Array(len).map((_, i) => (i * 131 + len) & 255);
  eq(PV.hex(PV.keccak(b)), keccak256(b), `keccak len ${len}`);
}
eq(PV.k256(PV.utf8("")), "0xc5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470", "keccak empty");
eq(PV.DOMAIN, W.DOMAIN, "DOMAIN");

// the committed vectors the Solidity tests read
const { seed, pkSeed, chainId, vault } = W.TEST;
const v = W.vectorSet();
eq(readFileSync(new URL("../vectors/commit0.txt", import.meta.url), "utf8").trim(), v.commit0, "vectors/commit0.txt is current");
eq(PV.commitment(seed, pkSeed, chainId, 1, 0), v.commit0, "commit0");
eq(PV.commitment(seed, pkSeed, chainId, 1, 1), v.commit1, "commit1");
eq(PV.sign(seed, pkSeed, chainId, 1, 0, keccak256(toHex("vector digest"))), v.sig, "vector sig");
const calls = [
  { to: "0x0000000000000000000000000000000000000b0b", value: "1000000000000000000", data: "0x" },
  { to: "0x00000000000000000000000000000000000000aa", value: "0", data: "0xdeadbeef0102" },
];
eq(PV.executeDigest({ chainId, vault, nonce: 3, calls, callGas: 250000, next: v.commit1 }), v.execute, "execute digest");
eq(PV.executeDigest({ chainId, vault, nonce: 3, calls: [], callGas: 0, next: v.commit1 }), v.rotate, "rotate digest");
eq(PV.recoveryDigest({ chainId, vault, nonce: 2, newPrimary: keccak256(toHex("new primary")), next: v.commit1 }), v.recovery, "recovery digest");

// randomised cross-checks: keys, signatures, roots, digests, journal fields
const rnd = () => toHex(crypto.getRandomValues(new Uint8Array(32)));
for (let t = 0; t < 6; t++) {
  const s = rnd(), pk = rnd(), c = [1, 8453, 31337, 2n ** 64n - 1n][t % 4], r = 1 + (t % 2), k = BigInt(t * 7919);
  const d = rnd();
  eq(PV.commitment(s, pk, c, r, k), W.commitment(s, pk, c, r, k), `commit #${t}`);
  const sig = PV.sign(s, pk, c, r, k, d);
  eq(sig, W.sign(s, pk, c, r, k, d), `sign #${t}`);
  eq(PV.root(pk, c, r, k, d, sig), W.commitment(s, pk, c, r, k), `root #${t}`);
  eq(PV.adrs(c, r, k, 66, 14, 2), W.adrs(c, r, k, 66, 14, 2), `adrs #${t}`);
  eq(PV.seedTag(s), W.seedTag(s), `seedTag #${t}`);
  eq(PV.journalKey(c, pk, r, k), W.journalKey(c, pk, r, k), `journalKey #${t}`);
  const cs = Array.from({ length: t }, (_, i) => ({ to: "0x" + rnd().slice(26), value: String(BigInt(rnd()) >> BigInt(i * 40)), data: rnd().slice(0, 2 + 2 * ((i * 37) % 33)) }));
  const a = { chainId: c, vault: "0x" + rnd().slice(26), nonce: k, calls: cs, callGas: 123456 + t, next: rnd() };
  eq(PV.executeDigest(a), W.executeDigest(a), `execute digest #${t}`);
  eq(PV.recoveryDigest({ ...a, newPrimary: d }), W.recoveryDigest({ ...a, newPrimary: d }), `recovery digest #${t}`);
}
console.log(`HTML core matches wots.mjs: ${n} checks passed`);
