# edit.rom — Volvelle text editor (SPEC.md, version 100K)
#
# Assembles rom/main.tal into rom/edit.rom. Prefers the reference `uxnasm`
# binary when installed; falls back to the JS assembler from the pi-uxn dev
# tooling (dev machine only — the committed .rom is the shipped artifact).

UXNASM ?= $(shell command -v uxnasm 2>/dev/null)
PIUXN  ?= $(HOME)/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn/src/runner.js
PIUXNASM ?= $(HOME)/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn/src/assembler.js
export PIUXN PIUXNASM

TALS := $(wildcard rom/*.tal) $(wildcard rom/lib/*.tal)
ROM  := rom/edit.rom

ifeq ($(UXNASM),)
ASSEMBLE_TO = node --input-type=module -e 'const {assemble} = await import(process.env.PIUXNASM); const r = await assemble("rom/main.tal", {outPath: process.argv[1]}); if (!r.ok) { for (const e of r.errors) console.error(e.file + ":" + e.line + " " + e.message); process.exit(1); }' $(1)
else
ASSEMBLE_TO = $(UXNASM) rom/main.tal $(1)
endif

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

$(ROM): $(TALS) rom/lib/font-atlas.tal rom/lib/font-atlas-zoom.tal rom/lib/font-atlas-large.tal
	$(call ASSEMBLE_TO,$@)

# Re-assemble and compare against the committed ROM.
check:
	@mkdir -p build
	@$(call ASSEMBLE_TO,build/edit.check.rom)
	@cmp -s build/edit.check.rom $(ROM) && echo "ROM up to date" || { echo "$(ROM) out of date — run make rom and commit"; exit 1; }
	@node scripts/prevars-check.mjs rom/edit.rom.sym

# Assemble and run every TAP test rom via the pi-uxn dev tooling.
test:
	@node --input-type=module -e 'const {runTests} = await import(process.env.PIUXN); for (const f of process.argv.slice(1)) { const r = await runTests(f, {maxCycles: 4_000_000}); if (!r.ok) { console.error("FAIL " + f); if (r.lintBlock) console.error(r.lintBlock); if (r.failure) console.error(r.failure); if (r.output) console.error(r.output); process.exitCode = 1; } else { console.log("PASS " + f + " (" + r.assertions + " ok, " + r.cycles + " cycles)"); } }' $(wildcard test/*-test.tal)

lint:
	@node --input-type=module -e 'const {lintPass} = await import(process.env.PIUXN); for (const f of process.argv.slice(1)) { const r = await lintPass(f); if (r.fatal) { console.error(r.report); process.exitCode = 1; } }' $(TALS)

clean:
	rm -rf build

.PHONY: all rom check test lint clean
