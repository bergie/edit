// @ts-check
// SPDX-License-Identifier: EUPL-1.2
// prevars-check.mjs — guard against the register-page collision: the code
// included before rom/vars.tal must end below the |2f00 register page, or the
// register file (RAM 0x2f00..) is initialized from spilled opcode bytes and
// the app breaks in ways the test suites cannot see (tests include their own
// subset and never spill). Rule: for any label parent with at least one
// sub-label below 0x2f00, all of its labels must be below 0x2f00.
import { readFileSync, statSync } from "node:fs";

const symPath = process.argv[2];
if (!symPath) {
	console.error("usage: prevars-check.mjs <rom.sym>");
	process.exit(1);
}
// the gap-arena guard: the ROM's last address (0x0100 + size) must stay
// below GAP-BASE, or the file load writes document bytes over the last
// assembled routines and the app breaks in ways the suites cannot see.
// GAP-BASE reads from vars.tal so the two move together.
const GAP_BASE = parseInt(
	/** @type {RegExpMatchArray} */ (readFileSync("rom/vars.tal", "utf8").match(/@GAP-BASE ([0-9a-f]{2}) ([0-9a-f]{2})/)).splice(1).join(""), 16,
);
const romPath = symPath.replace(/\.sym$/, "");
const romEnd = 0x0100 + statSync(romPath).size;
if (Number.isNaN(GAP_BASE) || romEnd > GAP_BASE) {
	console.error(`prevars-check: the ROM ends at 0x${romEnd.toString(16)}, past the gap arena at 0x${GAP_BASE.toString(16)} — the file load would overwrite code; shrink the ROM or raise GAP-BASE (documented deviation)`);
	process.exit(1);
}
const d = readFileSync(symPath);
/** @type {Array<[number, string]>} */
const syms = [];
let i = 0;
while (i + 2 < d.length) {
	const a = (d[i] << 8) | d[i + 1];
	i += 2;
	const j = d.indexOf(0, i);
	if (j < 0) break;
	syms.push([a, d.slice(i, j).toString("utf8")]);
	i = j + 1;
}
/** @type {Map<string, Array<[number, string]>>} */
const byParent = new Map();
for (const [a, n] of syms) {
	const s = n.indexOf("/");
	if (s < 0) continue;
	const p = n.slice(0, s);
	if (!byParent.has(p)) byParent.set(p, []);
	/** @type {Array<[number, string]>} */ (byParent.get(p)).push([a, n]);
}
let bad = 0;
for (const [p, list] of byParent) {
	const below = list.filter(([a]) => a < 0x2f00);
	if (below.length === 0) continue;
	for (const [a, n] of list) {
		if (a >= 0x2f00) {
			console.error(`prevars-check: ${n} @0x${a.toString(16)} spills past the |2f00 register page (parent ${p} starts below it)`);
			bad++;
		}
	}
}
process.exit(bad ? 1 : 0);
