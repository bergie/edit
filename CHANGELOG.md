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
- normal.tal: the Normal-mode key machine, split out of modal.tal for the module size cap — motions, enter-insert keys, and now the delete commands: d arms the operator (any other key clears it), dd deletes the count lines starting at the cursor (newline included, cursor steps back onto the previous line at buffer end), D deletes from the cursor to the line end (newline excluded, no-op resting on the newline), X deletes the codepoint before the cursor (48 TAP assertions).
- gap.tal: gap-log-del-at deletes an arbitrary range as one DEL undo record (the gap moves to the range start so the payload is contiguous at gap-e, the record pushes before the gap extends). Also fixes two latent boundary bugs the deletes exposed: gap-peek now routes the byte at the cursor (p == cur) to the right region instead of reading the stale byte inside the gap, and lines-rebuild stops at p >= len instead of scanning one byte past the buffer end.
- modal.tal: content edits mark ed/dirty 0x03 (screen redraw plus the spec's unsaved flag).
- Line-number gutter: gutter-w sizes the gutter from the last line number's digit count (two cells minimum); render-body draws each visible row's number — absolute in Insert mode, relative to line/cur in command modes with the cursor row showing its absolute line — and shifts body text and the cursor cell right by the gutter width (11 render TAP assertions).
- Render/gap leaf-routine stack discipline: gap-peek is pure-stack and gfx-glyph/gfx-cell/gfx-caret stash only what no caller loop holds live — fixes the render-body char loop clobbering the line end and row y, which hung the redraw in an infinite scan.
