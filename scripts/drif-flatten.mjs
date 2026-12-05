// SPDX-License-Identifier: EUPL-1.2
// drif-flatten.mjs — resolve the ~include tree of rom/main.tal into one
// source file for the drifblim assembler.
//
// The vendored drifblim ROM (drifloon lineage) processes the `~` rune as a
// terminal descent: when it reaches the include line it reads that file and
// never returns to the including file, so a multi-file tree assembles only
// the first include. Flattening the tree into a single file sidesteps that.
// References are still resolved at the end of the assembly, so forward
// references inside the flat file are fine.
//
// Include paths resolve relative to the including file's directory, matching
// the JS assembler's convention. Included files may carry their own includes;
// a file included twice is re-emitted with its content in place, which the
// label table treats as an error — our tree includes each module exactly
// once (gaplog's undo link is the one nested case, handled by the recursion).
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


// References stay symbolic: drifblim resolves labels itself at assembly
// time, so no stale addresses from a previous build's sym table can leak
// into the flat. The old inline-folding rewrote refs to literals from the
// last assembled ROM's symbols — after any layout shift those literals
// pointed into the void, and the three-pass fixpoint loop could not self
// correct because inlined literals look like plain hex.
const foldLine = (line) => line;

const flatten = (file, seen = new Set()) => {
	const path = resolve(file);
	if (seen.has(path)) return "";
	seen.add(path);
	const dir = dirname(path);
	const out = [];
	for (const line of readFileSync(path, "utf8").split("\n")) {
		const m = /^\s*~\s*([^\s]+)\s*$/.exec(line);
		if (m) {
			out.push(flatten(join(dir, m[1]), seen));
		} else {
			out.push(foldLine(line));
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
