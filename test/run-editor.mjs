// Integration runner for edit.rom: loads a file through console args,
// replays screen frames, and dumps the composed screen as a text grid.
// Usage: node test/run-editor.mjs [file] [typed-keys]
import { createMachine } from "/Users/bergie/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn/src/devices.js";
import { assemble } from "/Users/bergie/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn/src/assembler.js";
import { readFileSync } from "node:fs";

const fileArg = process.argv[2];
const keys = process.argv[3] ?? "";
const r = await assemble("rom/main.tal", { outPath: "/tmp/edit-int.rom" });
if (!r.ok) { console.error(r.errors); process.exit(1); }
const m = createMachine({ workDir: process.cwd(), strict: true });
m.uxn.setSymbols(new Map([...r.symbols].map(([n, a]) => [n, a])));
m.loadRom(new Uint8Array(readFileSync("/tmp/edit-int.rom")));

const rd = (a) => (m.uxn.ram[a] << 8) | m.uxn.ram[a + 1];

const res = m.uxn.evalVector(0x0100, 1_000_000);
if (!res.ok) { console.error("reset fault:", res); process.exit(1); }

if (fileArg) {
  m.console.sendInput(fileArg, 2);
  m.console.sendInput([0x20], 3);
  console.log("base:", rd(0x2f02).toString(16), "gs:", rd(0x2f04).toString(16),
    "ge:", rd(0x2f06).toString(16), "gap-cur:", rd(0x2f04) - rd(0x2f02),
    "line/cnt:", rd(0x2f2f), "line/cur:", rd(0x2f2d));
}

for (const ch of keys) {
  m.controller.pressKey(ch);
}

m.uxn.evalVector((m.uxn.dev[0x20] << 8) | m.uxn.dev[0x21], 1_000_000);
const rows = m.screen.dumpCellGrid();
console.log("== screen ==");
for (const row of rows) console.log("|" + row + "|");
