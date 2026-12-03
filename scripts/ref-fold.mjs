// SPDX-License-Identifier: EUPL-1.2
// ref-fold.mjs — replace absolute-address references with literal addresses.
//
// drifblim's pending-reference table holds ~1150 entries (10 bytes each in
// $3800). The ROM's absolute refs (the ;label register reads, the .device
// field writes, the =label data pointers) total ~2300, which overflows the
// table before the assembly completes. Calls (JSI, the bare names) do not
// need folding — they resolve fine and are the semantic content.
//
// This script rewrites the absolute refs into LIT2/LIT literals with the
// addresses taken from the assembled symbol table. The emitted bytes are
// identical, which the byte-compare in the Makefile verifies.
//
// Not folded:
//   - bare calls and backward/conditional jumps (JSI/JCI/JMI) — relative
//     refs that the table handles fine;
//   - `,` relative refs (local labels and lambdas);
//   - anything inside comments or string literals.
//
// Usage: node scripts/ref-fold.mjs [--dry]
import { readFileSync, writeFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const dry = process.argv.includes("--dry");

// 1. The symbol table: name -> ROM address. Built from the JS assembler's
//    sym (the format both assemblers share).
const symPath = join(root, "rom/edit.rom.sym");
const syms = new Map();
{
	const d = readFileSync(symPath);
	let i = 0;
	while (i + 2 < d.length) {
		const a = (d[i] << 8) | d[i + 1];
		i += 2;
		const j = d.indexOf(0, i);
		if (j < 0) break;
		syms.set(d.slice(i, j).toString("utf8"), a);
		i = j + 1;
	}
}

// 2. Per file: rewrite every absolute ref token whose target is in the
//    symbol table. The device fields are zero-page (1-byte literals); the
//    RAM/ROM addresses are 2-byte literals.
const dirs = ["rom/lib", "rom"];
const files = dirs.flatMap((d) => readdirSync(join(root, d))
	.filter((f) => f.endsWith(".tal") && f !== "all.tal" && f !== "boot.tal")
	.map((f) => join(root, d, f)));

let folded = 0;
for (const path of files) {
	const src = readFileSync(path, "utf8");
	const out = [];
	// tokenizer: strip comments, keep strings intact for emission but not
	// for folding
	let i = 0;
	let inComment = false;
	while (i < src.length) {
		if (inComment) {
			const c = src.indexOf(")", i);
			if (c < 0) { out.push(src.slice(i)); break; }
			out.push(src.slice(i, c + 1));
			i = c + 1;
			inComment = false;
			continue;
		}
		const c = src[i];
		if (c === "(") {
			// comments nest; walk to the matching close
			let depth = 0, j = i;
			while (j < src.length) {
				if (src[j] === "(") depth++;
				else if (src[j] === ")") {
					depth--;
					if (depth === 0) { j++; break; }
				}
				j++;
			}
			out.push(src.slice(i, j));
			i = j;
			continue;
		}
		if (c === '"') {
			let j = i + 1;
			while (j < src.length && src[j] !== " " && src[j] !== "\n") j++;
			out.push(src.slice(i, j));
			i = j;
			continue;
		}
		const ws = src.indexOf("\n", i);
		const end = ws < 0 ? src.length : ws;
		const chunk = src.slice(i, end + (ws < 0 ? 0 : 1));
		const line = chunk;
		out.push(chunk.replace(/[;.=][?]?([a-zA-Z][a-zA-Z0-9/-]*)/g, (tok, name) => {
			// keep local sub-labels (the & forms are file-local) untouched
			const addr = syms.get(name);
			if (addr === undefined) return tok;
			const pre = tok[0];
			if (pre === "=") {
				// the = rune writes the address as raw data, no LIT2
				folded++;
				return addr.toString(16).padStart(4, "0");
			}
			if (pre === ".") {
				// the device fields are zero-page: 1-byte literal
				if (addr >= 0x100) return tok;
				folded++;
				return "#" + addr.toString(16).padStart(2, "0");
			}
			// the ; form: a 2-byte literal of the address
			folded++;
			return "#" + addr.toString(16).padStart(4, "0");
		}));
		i = end + 1;
	}
	if (!dry) writeFileSync(path, out.join(""));
}
console.log("ref-fold: " + folded + " refs folded" + (dry ? " (dry)" : ""));
