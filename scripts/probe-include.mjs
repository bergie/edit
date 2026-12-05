// @ts-check
// scripts/probe-include.mjs — the vendored Drifblim snapshot's behavior
// probe (vendor/drifblim/tests/): assembles the multi-include fixture
// with the built toolchain ROM and asserts the included modules' labels
// resolved to real addresses — the regression that started the fork's
// include-resume work (upstream drops every include after the first, so
// the labels resolve to 0xffff and the ROM silently overwrites code).
import { spawnSync } from "node:child_process";
import { readFileSync, existsSync, rmSync } from "node:fs";

const drif = "toolchain/drifblim.rom";
if (!existsSync(drif)) {
	console.error("probe-include: toolchain/drifblim.rom missing — run make rom first");
	process.exit(1);
}
rmSync("vendor/drifblim/tests/m.probe.rom", { force: true });
rmSync("vendor/drifblim/tests/m.probe.rom.sym", { force: true });
const asm = spawnSync(vm(), [abs(drif), "m.tal", "m.probe.rom"], {
	stdio: "inherit",
	cwd: "vendor/drifblim/tests",
});
if (asm.status !== 0) process.exit(asm.status ?? 1);

const sym = readFileSync("vendor/drifblim/tests/m.probe.rom.sym");
let ok = true;
for (const label of ["taa", "tbb", "tcc", "tdd"]) {
	const i = sym.indexOf(Buffer.from(`${label}\0`));
	if (i < 0) {
		console.error(`probe-include: ${label} missing from the symbol table`);
		ok = false;
		continue;
	}
	const addr = sym.readUInt16BE(i - 2); // sym record: [addr $2][name\0]
	if (addr === 0 || addr === 0xffff) {
		console.error(`probe-include: ${label} unresolved (0x${addr.toString(16)})`);
		ok = false;
	}
}
rmSync("vendor/drifblim/tests/m.probe.rom", { force: true });
rmSync("vendor/drifblim/tests/m.probe.rom.sym", { force: true });
if (!ok) process.exit(1);
console.log("probe-include: taa/tbb/tcc/tdd resolved — include resume verified");

function abs(p) {
	return `${process.cwd()}/${p}`;
}

/** Resolve a Varvara VM binary: $UXN, then uxncli on PATH, then fallbacks. */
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
	console.error("probe-include: no Varvara VM found (set UXN=/path/to/uxncli)");
	process.exit(1);
}
