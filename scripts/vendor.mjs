// @ts-check
// scripts/vendor.mjs — vendoring audit (utility.md §6.6): recomputes
// SHA-256 over each vendored copy (and, where a local upstream source
// exists, over that too) and compares against vendor/vendor.json.
// Entries may carry "vendored-sha256" for deliberately patched copies
// (the recorded sha256 then pins the upstream source), e.g. regex.tal.
import { createHash } from "node:crypto";
import { readFileSync, existsSync } from "node:fs";
import path from "node:path";

const manifest = JSON.parse(readFileSync("vendor/vendor.json", "utf8"));
const sha = (/** @type {string} */ p) =>
	createHash("sha256").update(readFileSync(p)).digest("hex");

/** name -> path of the vendored copy inside vendor/ */
/** @type {Record<string, string>} */
const vendoredPaths = {
	"tap": "vendor/tap/tap.tal",
	"manifest": "vendor/volvelle-lib/manifest.tal",
	"menubar": "vendor/volvelle-lib/menubar.tal",
	"theme": "vendor/volvelle-lib/theme.tal",
	"atkinson-mono-8x16": "vendor/volvelle-lib/atkinson-mono-8x16.tal",
	"regex": "vendor/regex/regex.tal",
	"drifblim-seed": "vendor/drifblim.rom",
	"drifblim-fork": "scripts/drifblim/drifblim.tal",
	"drifblim-fork-core": "scripts/drifblim/core.tal",
};

let failures = 0;
for (const entry of manifest) {
	const name = /** @type {string} */ (entry.name);
	const vp = vendoredPaths[name];
	if (vp && existsSync(vp)) {
		const want = /** @type {string | undefined} */ (entry["vendored-sha256"] ?? entry.sha256);
		const got = sha(vp);
		if (want && got !== want) {
			console.error(`vendor: ${name} vendored copy ${vp} hash ${got.slice(0, 12)} != recorded ${want.slice(0, 12)}`);
			failures++;
		} else {
			console.log(`vendor: ${name} vendored copy verified (${got.slice(0, 12)})`);
		}
	}
	// upstream drift: where the source is a local path, hash it against
	// the recorded sha256 so re-vendoring picks up intentional updates
	const src = /** @type {string} */ (entry.source);
	if (src.startsWith("..") || src.startsWith("/")) {
		if (!existsSync(src)) {
			console.error(`vendor: ${name} upstream source ${src} missing`);
			failures++;
			continue;
		}
		const got = sha(src);
		const want = /** @type {string} */ (entry.sha256);
		if (got !== want) {
			console.log(`vendor: ${name} upstream ${src} drifted from recorded ${want.slice(0, 12)} (now ${got.slice(0, 12)}) — re-vendor intentionally`);
		} else {
			console.log(`vendor: ${name} upstream source verified (${got.slice(0, 12)})`);
		}
	}
}
if (failures > 0) {
	console.error(`vendor: ${failures} verification failure(s)`);
	process.exit(1);
}
