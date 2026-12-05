# edit.rom — Volvelle text editor (SPEC.md, version 100K)
#
# Assembles rom/main.tal into rom/edit.rom with the vendored Drifblim
# assembler ROM (app.md §276: assemble with Drifblim, vendored as data —
# the same ROM runs identically on every host, nothing but a VM needed).
# The forked assembler resolves the ~include tree in-stream (Drifblim
# include paths are working-directory-relative; the assembly runs from
# rom/). The pi-uxn JS assembler cross-checks the bytes in make check
# (through the flattened tree — its label pool cannot hold the real
# one); it also drives the test/lint harness targets.

UXN2   ?= $(HOME)/Projects/uxn2/bin/uxn2
DRIF   := toolchain/drifblim.rom
FLAT   := rom/build/edit-flat.tal
PIUXN  ?= $(HOME)/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn/src/runner.js
PIUXNASM ?= $(HOME)/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn/src/assembler.js
PIUXNROOT ?= $(HOME)/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn
export PIUXN PIUXNASM

TALS := $(wildcard rom/*.tal) $(wildcard rom/lib/*.tal) scripts/drifblim/core.tal
ROM  := rom/edit.rom

all: rom

rom: $(ROM)

# The 8x16 mono glyph atlas is generated from the vendored binary -
# committed, but rebuilt whenever the vendored source changes. The tag
# line uses the same mono atlas (docs/hig.md section 4.1: Atkinson
# Hyperlegible Mono for Acme command bars and editors).
rom/lib/font-atlas.tal: vendor/volvelle-lib/atkinson-mono-8x16.tal
	@{ echo '( generated from vendor/volvelle-lib - do not edit )'; \
	   echo '|3100'; \
	   echo '@font-atlas-mono'; \
	   echo '@FONT-BODY'; \
	   python3 -c "import re; lines=[l for l in open('vendor/volvelle-lib/atkinson-mono-8x16.tal') if re.match(r'^[0-9a-f ]+$$', l)]; b=[int(x,16) for l in lines for x in re.findall(r'[0-9a-f]{2}', l)]; print(' '.join(f'{v:02x}' for v in b))"; \
	   } > $@

# The 8x8 zoom atlas: the vendored cut is 1bpp (8 bytes per glyph, the
# host-compositing format); the Screen wants 2bpp tiles — each row byte
# is duplicated into the two blend planes, 16 bytes per glyph. Alt+T
# cycles the body between this and the 8x16 atlas (docs/hig.md section
# 4.3; the Large 16x24 cut needs ~5kb the memory map does not have and
# stays unavailable per the zoom-must-not-break rule).
rom/lib/font-atlas-large.tal: vendor/volvelle-lib/atkinson-mono-16x24.tal
	@{ echo '( generated from vendor/volvelle-lib - do not edit )'; \
	   echo '|4c00'; \
	   echo '@font-atlas-large'; \
	   echo '@font-atlas-mono-16'; \
	   echo '@FONT-LARGE'; \
	   python3 -c "import re; lines=[l for l in open('vendor/volvelle-lib/atkinson-mono-16x24.tal') if re.match(r'^[0-9a-f ]+$$', l)]; b=[int(x,16) for l in lines for x in re.findall(r'[0-9a-f]{2}', l)]; print(' '.join(f'{v:02x}' for v in b))"; } > $@

rom/lib/font-atlas-zoom.tal: vendor/volvelle-lib/atkinson-mono-8x8.tal
	@{ echo '( generated from vendor/volvelle-lib - do not edit )'; \
	python3 -c "import re; lines=[l for l in open('vendor/volvelle-lib/atkinson-mono-8x8.tal') if re.match(r'^[0-9a-f ]+$$', l)]; b=[int(x,16) for l in lines for x in re.findall(r'[0-9a-f]{2}', l)]; out=[]; [out.extend(b[g*8:(g+1)*8]) for g in range(len(b)//8)]; print('|3850'); print('@font-atlas-mono-8'); print(' '.join(f'{v:02x}' for v in out))"; } > $@

# The forked assembler is bootstrapped by the vendored stock drifblim ROM,
# then re-assembles itself until the fixpoint is stable (drifblim building
# drifblim — nothing but a VM needed). Its include paths resolve against
# the working directory, so the rule runs from the project root.
VENDOR_DRIF := vendor/drifblim.rom

$(DRIF): scripts/drifblim/drifblim.tal scripts/drifblim/core.tal $(VENDOR_DRIF)
	@mkdir -p toolchain
	@$(UXN2) $(VENDOR_DRIF) scripts/drifblim/drifblim.tal toolchain/drifblim.rom.boot
	@$(UXN2) toolchain/drifblim.rom.boot scripts/drifblim/drifblim.tal toolchain/drifblim.rom.self
	@$(UXN2) toolchain/drifblim.rom.self scripts/drifblim/drifblim.tal toolchain/drifblim.rom
	@cmp -s toolchain/drifblim.rom.self toolchain/drifblim.rom || { echo "drifblim fixpoint unstable"; exit 1; }

$(ROM): $(TALS) rom/lib/font-atlas.tal rom/lib/font-atlas-zoom.tal rom/lib/font-atlas-large.tal $(DRIF)
	@PIUXNPKG=$(PIUXNROOT) node scripts/assemble.mjs $(ROM)

# The flattened tree exists only for the JS-engine cross-check (the JS
# assembler's label pool cannot hold the full tree). Drifblim assembles
# the real tree in-stream.
$(FLAT): $(TALS) rom/lib/font-atlas.tal rom/lib/font-atlas-zoom.tal rom/lib/font-atlas-large.tal
	@mkdir -p rom/build
	@node scripts/drif-flatten.mjs

# Re-assemble and compare against the committed ROM (utility.md §6.3:
# both .tal source and assembled .rom are committed, verified here).
# The JS engine cross-checks the Drifblim bytes (app.md §276).
check: $(ROM) $(FLAT) $(DRIF)
	@PIUXNPKG=$(PIUXNROOT) node scripts/assemble.mjs build/edit.check.rom
	@cmp -s build/edit.check.rom $(ROM) && echo "Drifblim build up to date" || { echo "$(ROM) out of date — run make rom and commit"; exit 1; }
	@PIUXNPKG=$(PIUXNROOT) node scripts/assemble.mjs --js build/edit.js.rom
	@bytes=$$(wc -c < build/edit.js.rom); \
		head -c $$bytes $(ROM) > build/edit.js.ref.rom; \
		cmp -s build/edit.js.rom build/edit.js.ref.rom && echo "JS cross-check identical" || { echo "JS engine disagrees with Drifblim — investigate before committing"; exit 1; }
	@node scripts/probe-include.mjs

probe-include: $(DRIF)
	@node scripts/probe-include.mjs

run: $(ROM)
	@$(UXN2) $(ROM)

test:
	@node --input-type=module -e 'const {runTests} = await import(process.env.PIUXN); for (const f of process.argv.slice(1)) { const r = await runTests(f, {maxCycles: 4_000_000}); if (!r.ok) { console.error("FAIL " + f); if (r.lintBlock) console.error(r.lintBlock); if (r.failure) console.error(r.failure); if (r.output) console.error(r.output); process.exitCode = 1; } else { console.log("PASS " + f + " (" + r.assertions + " ok, " + r.cycles + " cycles)"); } }' $(wildcard test/*-test.tal)

lint:
	@node --input-type=module -e 'const {lintPass} = await import(process.env.PIUXN); for (const f of process.argv.slice(1)) { const r = await lintPass(f); if (r.fatal) { console.error(r.report); process.exitCode = 1; } }' $(TALS)

clean:
	rm -rf build

.PHONY: all rom check test lint probe-include clean
