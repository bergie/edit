// @ts-check
// @ts-check
// scripts/assemble.mjs — the bundle build (utility.md §6.3): resolves the
// ~include tree through the deterministic flatten step (drif-flatten.mjs,
// the app.md §276 reference pattern), assembles the flat with the pi-uxn
// JS assembler (allowRewind: the multi-region layout pads to lower
// addresses), then enforces the register-page and gap-arena invariants
// (prevars-check.mjs). Produces rom/edit.rom + .sym from rom/main.tal;
// a single optional argument overrides the output path (the make check
// reproducibility comparison assembles to build/edit.check.rom).
//
// The drifblim ROM path (toolchain/, scripts/drifblim/) remains for the
// self-hosting goal but is not on the build path today — a documented
// deviation from app.md §276's "assemble with Drifblim".
import { spawnSync } from "node:child_process";
import { pathToFileURL } from "node:url";

const flatten = spawnSync("node", ["scripts/drif-flatten.mjs"], { stdio: "inherit" });
if (flatten.status !== 0) process.exit(flatten.status ?? 1);

const outPath = process.argv[2] ?? "rom/edit.rom";
const pkgRoot = process.env.PIUXNPKG ?? "/Users/bergie/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn";
const { assembleTal } = await import(pathToFileURL(`${pkgRoot}/src/uxntal.js`).href);
const r = assembleTal("rom/build/edit-flat.tal", {
	romPath: outPath,
	symPath: outPath + ".sym",
	allowRewind: true,
});
if (!r.ok) {
	for (const e of r.errors) console.error(`${e.file}:${e.line} ${e.message}`);
	process.exit(1);
}
console.log(`Assembled ${outPath} in ${r.romBytes} bytes.`);

const prevars = spawnSync("node", ["scripts/prevars-check.mjs", outPath + ".sym"], { stdio: "inherit" });
if (prevars.status !== 0) process.exit(prevars.status ?? 1);
