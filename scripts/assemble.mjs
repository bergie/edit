// @ts-check
// scripts/assemble.mjs — the bundle build (utility.md §6.3, app.md §276):
// assembles rom/main.tal with the vendored Drifblim assembler ROM
// (self-hosted: the same ROM runs identically on every host — uxncli,
// uxn2, uxnemu, the device), resolving the ~include tree in-stream.
// Include paths in the tree are project-root-relative; Drifblim resolves
// them against the working directory, so the assembly runs from the
// project root. Then the register-page and gap-arena invariants are
// enforced (prevars-check.mjs). Produces the output ROM + .sym; a single
// optional argument overrides the output path. Pass --js to assemble the
// flattened tree with the pi-uxn JS engine instead (the make check
// cross-check; the flatten step exists only for that path — the JS
// engine's label pool cannot hold the full tree).
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { pathToFileURL } from "node:url";

const js = process.argv.includes("--js");
const rest = process.argv.slice(2).filter((a) => a !== "--js");
const outPath = rest[0] ?? "rom/edit.rom";
mkdirSync(dirname(outPath), { recursive: true });

const pkgRoot = process.env.PIUXNPKG ?? "/Users/bergie/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn";

if (js) {
	const flatten = spawnSync("node", ["scripts/drif-flatten.mjs"], { stdio: "inherit" });
	if (flatten.status !== 0) process.exit(flatten.status ?? 1);
	const { assembleTal } = await import(pathToFileURL(`${pkgRoot}/src/uxntal.js`));
	const r = assembleTal("rom/build/edit-flat.tal", {
		romPath: outPath,
		symPath: outPath + ".sym",
		allowRewind: true,
	});
	if (!r.ok) {
		for (const e of r.errors) console.error(`${e.file}:${e.line} ${e.message}`);
		process.exit(1);
	}
	console.log(`Assembled ${outPath} in ${r.romBytes} bytes (pi-uxn JS engine).`);
} else {
	// the assembler ROM is bootstrapped by the vendored stock drifblim
	// (drifblim-assembling-drifblim — nothing but a VM needed, §276);
	// bootstrap runs from the project root (its ~include is root-relative),
	// the main assembly from rom/ (the tree's ~lib/... paths are cwd-relative)
	const drif = "toolchain/drifblim.rom";
	if (!existsSync(drif)) {
		mkdirSync("toolchain", { recursive: true });
		const boot = spawnSync(vm(), ["vendor/drifblim.rom", "scripts/drifblim/drifblim.tal", drif], { stdio: "inherit" });
		if (boot.status !== 0) {
			console.error(`assemble: bootstrapping ${drif} failed (set UXN to a Varvara VM binary)`);
			process.exit(boot.status ?? 1);
		}
	}
	const relOut = outPath;
	const asm = spawnSync(vm(), [drif, "rom/main.tal", relOut], { stdio: "inherit" });
	if (asm.status !== 0) process.exit(asm.status ?? 1);
}

const prevars = spawnSync("node", ["scripts/prevars-check.mjs", outPath + ".sym"], { stdio: "inherit" });
if (prevars.status !== 0) process.exit(prevars.status ?? 1);

/** Resolve a Varvara VM binary: $UXN, then uxncli on PATH (what CI
  uses — the composite action builds the vendored rns-fork uxncli), then
  the local dev fallbacks. */
function vm() {
	const candidates = [
		process.env.UXN,
		"uxncli",
		`${process.env.HOME}/.local/bin/uxncli`,
		`${process.env.HOME}/Projects/uxn2/bin/uxn2`,
	].filter((/** @type {string | undefined} */ c) => Boolean(c));
	for (const c of candidates) {
		if (c && (c.includes("/") ? existsSync(c) : spawnSync(c, ["-v"], { stdio: "ignore" }).status !== null)) return c;
	}
	console.error("assemble: no Varvara VM found (set UXN=/path/to/uxncli)");
	process.exit(1);
}
