# edit.rom — Volvelle text editor (SPEC.md, version 128K)
#
# Make + POSIX tools + a Varvara VM, nothing else (utility.md §6.3): no
# Node, no npm, no package manager on the build path. Assembles rom/main.tal
# into rom/edit.rom with the vendored Drifblim assembler ROM (app.md §8:
# assemble with Drifblim, vendored as data — the same ROM runs identically
# on every host). The forked assembler resolves the ~include tree in-stream;
# include paths are project-root-relative and the assembly runs from the
# repository root (Drifblim resolves ~includes against the working
# directory). The toolchain ROM is bootstrapped by the vendored stock
# drifblim and re-assembled to a verified fixpoint — drifblim building
# drifblim, self-hosting as the integrity check.

# The build VM: uxncli (the Volvelle console VM — what CI's composite
# action builds and puts on PATH), falling back to the dev checkout.
UXNCLI ?= $(shell command -v uxncli 2>/dev/null || echo $(HOME)/.local/bin/uxncli)
# Screen emulator for `make run` (dev convenience; CI never calls run).
UXN2   ?= $(shell command -v uxn2 2>/dev/null || echo $(HOME)/Projects/uxn2/bin/uxn2)

DRIF   := toolchain/drifblim.rom
ROM    := rom/edit.rom
SYM    := rom/edit.rom.sym
TALS   := $(wildcard rom/*.tal) $(wildcard rom/lib/*.tal) scripts/drifblim/core.tal
TESTS  := $(wildcard test/*-test.tal)

all: rom

rom: $(ROM)

# The 8x16 mono glyph atlas is generated from the vendored binary -
# committed, but rebuilt whenever the vendored source changes. The tag
# line uses the same mono atlas (docs/hig.md section 4.1: Atkinson
# Hyperlegible Mono for Acme command bars and editors).
rom/lib/font-atlas.tal: vendor/volvelle-lib/atkinson-mono-8x16.tal scripts/atlas-bytes.awk
	@{ echo '( generated from vendor/volvelle-lib - do not edit )'; \
	   echo '|3100'; \
	   echo '@font-atlas-mono'; \
	   echo '@FONT-BODY'; \
	   awk -f scripts/atlas-bytes.awk vendor/volvelle-lib/atkinson-mono-8x16.tal; \
	   echo; \
	   } > $@

# The 8x8 zoom atlas: the vendored cut is 1bpp, 8 bytes per glyph —
# the ROM draws it as 1bpp sprites with stride 8 (the Standard and
# Large atlases stride 16 and 48). Alt+T cycles the body across all
# three atlases (docs/hig.md section 4.3, spec section 4).
rom/lib/font-atlas-large.tal: vendor/volvelle-lib/atkinson-mono-16x24.tal scripts/atlas-bytes.awk
	@{ echo '( generated from vendor/volvelle-lib - do not edit )'; \
	   echo '|4c00'; \
	   echo '@font-atlas-large'; \
	   echo '@font-atlas-mono-16'; \
	   echo '@FONT-LARGE'; \
	   awk -f scripts/atlas-bytes.awk vendor/volvelle-lib/atkinson-mono-16x24.tal; \
	   echo; \
	   } > $@

# The zoom atlas header differs from the 8x16 one; the byte stream is
# the flat 8x8 1bpp cut (see the zoom tests).
rom/lib/font-atlas-zoom.tal: vendor/volvelle-lib/atkinson-mono-8x8.tal scripts/atlas-bytes.awk
	@{ echo '|3850'; \
	   echo '@font-atlas-mono-8'; \
	   awk -f scripts/atlas-bytes.awk vendor/volvelle-lib/atkinson-mono-8x8.tal; \
	   echo; \
	   } > $@

# The forked assembler is bootstrapped by the vendored stock drifblim ROM,
# then re-assembles itself until the fixpoint is stable (drifblim building
# drifblim — nothing but a VM needed). Include paths resolve against the
# working directory, so the rule runs from the project root.
$(DRIF): scripts/drifblim/drifblim.tal scripts/drifblim/core.tal vendor/drifblim.rom
	@mkdir -p toolchain
	@$(UXNCLI) vendor/drifblim.rom scripts/drifblim/drifblim.tal toolchain/drifblim.rom.boot
	@$(UXNCLI) toolchain/drifblim.rom.boot scripts/drifblim/drifblim.tal toolchain/drifblim.rom.self
	@$(UXNCLI) toolchain/drifblim.rom.self scripts/drifblim/drifblim.tal toolchain/drifblim.rom
	@cmp -s toolchain/drifblim.rom.self toolchain/drifblim.rom || { echo "drifblim fixpoint unstable"; exit 1; }

$(ROM): $(TALS) rom/lib/font-atlas.tal rom/lib/font-atlas-zoom.tal rom/lib/font-atlas-large.tal $(DRIF)
	@mkdir -p rom/build
	@$(UXNCLI) $(DRIF) rom/main.tal $(ROM)
	@od -An -v -tu1 $(SYM) | awk -f scripts/prevars-check.awk -v prog=prevars-check -v romsize=`wc -c < $(ROM) | tr -d ' '` -v gapbase=`awk -f scripts/gapbase.awk rom/vars.tal`

# Re-assemble and compare against the committed ROM (utility.md §6.3:
# both .tal source and assembled .rom are committed, verified here), then
# probe the vendored assembler snapshot's include behavior.
check: $(ROM)
	@mkdir -p build
	@$(UXNCLI) $(DRIF) rom/main.tal build/edit.check.rom
	@cmp -s build/edit.check.rom $(ROM) && echo "Drifblim build up to date" || { echo "$(ROM) out of date — run make rom and commit"; exit 1; }
	@$(MAKE) probe-include

# Include-resume probe: assemble the vendored multi-include fixture
# (vendor/drifblim/tests/) with the built toolchain ROM and assert the
# included modules' labels resolve — upstream drops every include after
# the first, so a stale snapshot fails loudly here instead of shipping a
# silently overwritten ROM (the assembler exits 0 on unresolved refs).
probe-include: $(DRIF)
	@mkdir -p build
	@out=`cd vendor/drifblim/tests && $(UXNCLI) $(CURDIR)/$(DRIF) m.tal m.probe.rom 2>&1`; \
	case "$$out" in *"Reference invalid"*|*"Symbol duplicate"*|*"Path invalid"*) echo "probe-include: $$out"; exit 1;; esac; \
	for l in taa tbb tcc tdd; do \
		grep -aq "$$l" vendor/drifblim/tests/m.probe.rom.sym || { echo "probe-include: $$l unresolved"; exit 1; }; \
	done; \
	echo "probe-include: taa/tbb/tcc/tdd resolved — include resume verified"; \
	rm -f vendor/drifblim/tests/m.probe.rom vendor/drifblim/tests/m.probe.rom.sym

run: $(ROM)
	@$(UXN2) $(ROM)

# TAP suites assemble with the same toolchain ROM and run under uxncli:
# the vendored tap.tal falls back to TAP lines on Console 0x18 on a
# vanilla emulator and halts through System/state (0x80 ok / 0x81 fail),
# so the exit code is the verdict. timeout bounds a runaway suite.
test:
	@mkdir -p build; rc=0; \
	for t in $(TESTS); do \
		n=$$(basename $$t .tal); \
		if ! $(UXNCLI) $(DRIF) $$t build/$$n.rom 2> build/$$n.asm.log; then \
			echo "FAIL $$n (assembly)"; cat build/$$n.asm.log; rc=1; continue; \
		fi; \
		out=$$(timeout 120 $(UXNCLI) build/$$n.rom 2>&1); st=$$?; \
		if [ $$st -ne 0 ]; then \
			echo "FAIL $$n (exit $$st)"; printf '%s\n' "$$out" | grep -v '^ok ' | tail -5; rc=1; \
		else \
			printf 'PASS %s (%s ok)\n' "$$n" "$$(printf '%s\n' "$$out" | grep -c '^ok ')"; \
		fi; \
	done; exit $$rc

# Module discipline (app.md §8): every .tal module should stay under 200
# non-blank lines (comments count). rom/lib/ modules fail the build over
# the cap — they are the splittable units; the entry point and the test
# suites are warned only (their historical sizes exceed the cap and the
# prior linter tolerated them as warnings too).
# Dev-time static analysis (advisory, not on the build path): the
# pi-uxn linters over the whole include tree — source rules plus
# whole-program stack inference over the assembled bytes. Needs Node and
# a pi-uxn install; skips silently when either is absent, so the
# zero-install build path never sees it. Accepted findings live in
# analyze-baseline.txt (see its header for the triage notes).
PIUXN ?= $(HOME)/.pi/agent/npm/node_modules/@meri-imperiumi/pi-uxn

# Dev-time performance budgets (advisory, not on the build path): the
# pi-uxn harness drives the console front-end through a real scenario
# (a 44 KB document load, 40 wrapped motions) on the built-in VM and
# fails when a phase exceeds its budget — the T-Deck class of hosts
# cannot afford silent regressions. Needs Node and a pi-uxn install;
# skips silently when either is absent.
perf:
	@if ! command -v node >/dev/null 2>&1 || [ ! -f "$(PIUXN)/scripts/perf.mjs" ]; then \
		echo "perf: skipped (node or pi-uxn not found; set PIUXN)"; \
	else \
		mkdir -p build/perf && \
		awk 'BEGIN { for (i = 1; i <= 400; i++) printf "line %d of the performance fixture, padded with some words to make the wrapped rows work for a living editor.\n", i }' \
			> build/perf/big.txt && \
		node $(PIUXN)/scripts/perf.mjs rom/edit.rom build/perf edit-load \
			load=2000000 nav40=1500000; \
	fi

analyze:
	@if ! command -v node >/dev/null 2>&1 || [ ! -f "$(PIUXN)/scripts/lint.mjs" ]; then \
		echo "analyze: skipped (node or pi-uxn not found; set PIUXN)"; \
	else \
		node $(PIUXN)/scripts/lint.mjs rom/main.tal app --baseline analyze-baseline.txt; \
	fi

lint:
	@rc=0; \
	for f in $(TALS) $(TESTS); do \
		n=$$(awk 'NF { n++ } END { print n + 0 }' $$f); \
		if [ $$n -gt 200 ]; then \
			case $$f in \
				rom/lib/*) echo "lint: $$f exceeds 200 non-blank lines ($$n)"; rc=1;; \
				*) echo "lint: $$f exceeds 200 non-blank lines ($$n) — warning";; \
			esac; \
		fi; \
	done; exit $$rc

# Vendoring audit (utility.md §6.6): sha256 over each vendored copy and
# local upstream source against vendor/vendor.json.
vendor:
	@sh scripts/vendor-check.sh

clean:
	rm -rf build toolchain rom/build

.PHONY: all rom check probe-include run test lint analyze perf vendor clean
