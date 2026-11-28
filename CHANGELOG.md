# Changelog

## [Unreleased]
- Project skeleton: Makefile build, ROM metadata header, register file at 0x2f00 (SPEC §2.1 deviation: Varvara device page occupies 0x0000-0x00ff).
- utf8.tal: sequence-length helpers (leading-byte classes, bounded back-scan, end-clamped forward length) with TAP tests.
- undo.tal: doubly-framed LIFO undo ring with wrap fillers, capacity eviction, INS/DEL records, undo-peek, and INS coalescing for contiguous single-byte inserts (spec §3.3).
- tag.tal: editable Acme tag bar — default text per $VISUAL temp mode, UTF-8-atomic editing, pipe-bounded segment and token extraction, status text (26 TAP assertions).
- lines.tal: line index over the gap buffer — rebuild, per-line start/end/length, clamped lines-goto, line/col lookups (18 TAP assertions).
- gfx.tal: codepoint-atomic UTF-8 text drawing over the vendored Atkinson 8x16 atlases (mono for the body, sans for the tag), foreground-layer sprites, and 4-op background rectangle fills (5 TAP assertions). Fonts vendored unmodified from ../volvelle/lib; the harness's ~include is source-only, so make generates rom/lib/font-atlas.tal as hex literals from the .uf2 binaries.
- gap.tal: UTF-8 gap buffer — invariants, gap moves, UTF-8-atomic insert/backspace/delete, goto, peek, bulk load, and undo-apply round-trips (spec §3.1-3.3). 30 gap + 21 utf8 TAP assertions green, no stack leaks.
- layout.tal + render.tal: dirty-gated full redraw — display tier, row geometry, tag bar, body viewport with per-line scanning, and the mode-dependent cursor cell (106 TAP assertions across all suites).
- main.tal: reset/theme/file-load/console-args/screen/controller/mouse wiring; the ROM loads a file from uxncli-style console arguments and paints the buffer.
- modal.tal: §6.3 keyboard dispatch — ESC to Normal from anywhere, tag-bar insert keys, insert-mode typing with CR→LF normalization, and the Normal-mode core: count digits, h/j/k/l/0/$/G/Enter motions (count-aware, UTF-8-atomic steps), i/a/I/A/o/O enter-insert, x delete, u undo (31 TAP assertions).
- Line-number gutter: gutter-w sizes the gutter from the last line number's digit count (two cells minimum); render-body draws each visible row's number — absolute in Insert mode, relative to line/cur in command modes with the cursor row showing its absolute line — and shifts body text and the cursor cell right by the gutter width (11 render TAP assertions).
- Render/gap leaf-routine stack discipline: gap-peek is pure-stack and gfx-glyph/gfx-cell/gfx-caret stash only what no caller loop holds live — fixes the render-body char loop clobbering the line end and row y, which hung the redraw in an infinite scan.
