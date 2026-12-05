// Assembles the flattened ROM with the pi-uxn JS assembler.
// The multi-region layout (code, atlases, libs, regex arena, registers)
// pads to lower addresses, so the rewind guard must be relaxed. The
// pi-uxn root comes in via PIUXNPKG (the test target uses the same
// convention for runner.js).
import { pathToFileURL } from "node:url";
const pkgRoot = process.env.PIUXNPKG ?? "/Users/bergie/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn";
const { assembleTal } = await import(pathToFileURL(`${pkgRoot}/src/uxntal.js`));
const [entry, outPath] = process.argv.slice(2);
const r = assembleTal(entry, {
	romPath: outPath,
	symPath: outPath + ".sym",
	allowRewind: true,
});
if (!r.ok) {
	for (const e of r.errors) console.error(`${e.file}:${e.line} ${e.message}`);
	process.exit(1);
}
console.log(`Assembled ${outPath} in ${r.romBytes} bytes.`);
