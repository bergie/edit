// @ts-check
// SPDX-License-Identifier: EUPL-1.2
// drif-flatten.mjs — resolve the ~include tree of rom/main.tal into one
// source file for the pi-uxn JS assembler (the make check cross-check).
//
// The JS engine's label pool cannot hold the full tree, and it resolves
// ~includes relative to the including file's directory (Drifblim, the
// build path of record, resolves them against the working directory and
// assembles the real tree in-stream — the flatten step exists only for
// this cross-check).
//
// Emits rom/build/edit-flat.tal (gitignored, generated). No source changes.
import { readFileSync, mkdirSync, writeFileSync, rmSync, existsSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

// The reference table's addresses come from the last assembled ROM's symbol
// table. Refs whose labels are unknown stay as references — the flattened
// stream has ~250 refs, far inside drifblim's table, so this stays correct
// across builds.
const loadSyms = () => {
	const syms = new Map();
	try {
		const d = readFileSync(join(root, "rom/edit.rom.sym"));
		let i = 0;
		while (i + 2 < d.length) {
			const a = (d[i] << 8) | d[i + 1];
			i += 2;
			const j = d.indexOf(0, i);
			if (j < 0) break;
			syms.set(d.slice(i, j).toString("utf8"), a);
			i = j + 1;
		}
	} catch { /* no sym yet: everything stays a reference */ }
	return syms;
};

/** @param {string} part @param {Map<string, number>} syms @returns {string} */
const foldPart = (part, syms) => part.replace(/(^|[\s;.=])([a-zA-Z][a-zA-Z0-9/-]*)/g, (tok, pre, name) => {
	const addr = syms.get(name);
	if (addr === undefined) return tok;
	if (pre === ";") {
		// the ; form: a 2-byte literal of the address
		return "#" + addr.toString(16).padStart(4, "0");
	}
	if (pre === ".") {
		// the device fields are zero-page: 1-byte literal
		if (addr >= 0x100) return tok;
		return "#" + addr.toString(16).padStart(2, "0");
	}
	if (pre === "=") {
		// the = rune writes the address as raw data, no LIT2
		return addr.toString(16).padStart(4, "0");
	}
	// a bare label is a JSI call: emit the opcode byte and the address
	// as raw hex — the same three bytes the assembler would produce
	return pre + "60 " + addr.toString(16).padStart(4, "0");
});

// strings and comments are untouched: only code tokens get folded.
// Text folded inside comments is harmless — the assembler skips "( ... )"
// contents — but comment depth cannot be tracked here because comment
// prose contains unbalanced brackets (e.g. "[tmp/l, tmp/m)" ranges),
// which would stick the depth > 0 and silently disable all folding.
// The JS assembler resolves all references itself (two-pass), so the
// flattener emits the includes verbatim. Inlining literal addresses here
// was only needed for the drifblim path and was the source of the stale
// fold and comment/string corruption bugs.
/** @param {string} line @param {Map<string, number>} syms @returns {string} */
const foldLine = (line, syms) => line;

/** @param {string} file @param {Set<string>} [seen] @param {Map<string, number>} [syms] @returns {string} */
const flatten = (file, seen = new Set(), syms = loadSyms()) => {
	const path = resolve(file);
	if (seen.has(path)) return "";
	seen.add(path);
	const dir = dirname(path);
	const out = [];
	for (const line of readFileSync(path, "utf8").split("\n")) {
		const m = /^\s*~\s*([^\s]+)\s*$/.exec(line);
		if (m) {
			// Include paths are project-root-relative (Drifblim resolves them
			// against its working directory = the project root). The JS
			// convention is including-file-relative — try that first, then
			// fall back to process-CWD-relative so root-style paths resolve
			// (mirrors the pi-uxn include fallback).
			const p = m[1];
			const byDir = join(dir, p);
			const byRoot = resolve(p);
			let target = byDir;
			if (!existsSync(byDir) && existsSync(byRoot)) target = byRoot;
			out.push(flatten(target, seen, syms));
		} else {
			out.push(foldLine(line, syms));
		}
	}
	return out.join("\n") + "\n";
};

const entry = join(root, "rom/main.tal");
if (!existsSync(entry)) {
	console.error("drif-flatten: rom/main.tal not found");
	process.exit(1);
}
const build = join(root, "rom/build");
rmSync(build, { recursive: true, force: true });
mkdirSync(build, { recursive: true });
const flat = flatten(entry);
writeFileSync(join(build, "edit-flat.tal"), flat);
console.log(`drif-flatten: ${flat.length} bytes, ${flat.split("\n").length} lines, ${0} symbols`);
