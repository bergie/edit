# Volvelle Text Editor Specification (`edit.rom`)
* **Version:** `128K` (Kelvin Versioning — the utility bundle degree, metadata field `58`; strictly warmer than the Volvelle platform's `100K`, field `57`, per the utility.md Kelvin ladder, counting down as revisions are accepted)
* **Version history:** the current revision brings the specification in sync with the reference ROM's current architecture and the Volvelle platform docs — register-file placement (§2.1), the three-atlas memory map (§2.2, §4), display tiers and row layout, soft wrap, viewport-follow and the line-number gutter (§6.1), manifest chords (§6.3), the `.snarf` mechanism as implemented (§7.2), the recovery journal (§7.5) — and re-bases the host protocols on the platform contracts: relative `sys/` paths (no leading slashes), `sys/plumb` as `key: value` messages (§7.3), and the `open` request file replacing the former control file (§7.4). The degree itself re-bases to `128K`, the utility start (utility.md): a bundle is always strictly warmer than the platform it depends on until both reach `0K` together, so the earlier count-down from the `100K` baseline to `90K` violated the ladder and is reset in place — nothing is released, degrees are provisional, and the count-down resumes from `128K`.
* **License:** Specification CC0-1.0; Reference ROM EUPL-1.2
* **Target VM:** Uxn / Varvara (64 KB RAM, 2-bit 4-color display, `Console`, `Screen`, `Controller`, `Mouse`, `File` devices)
* **Target Hardware:** LilyGO T-Deck Max (320×240 e-ink, `TCA8418` matrix keyboard, capacitive touchscreen), Mobile Touchscreen (Android/Termux, Web PWA), Desktop (macOS/Linux with hardware keyboard and 3-button pointer), Terminal session (`uxncli` over SSH or serial, §9)

---

## 1. Overview & Design Principles

`edit.rom` is a self-contained Uxn/Varvara text editor designed for the Volvelle permacomputing environment. It unifies three interaction paradigms inside a 64 KB address space without external VM dependencies:

1. **Modal Keyboard Editing (Vim-compatible):** Fast `Normal`, `Insert`, `Visual`, and `Visual-Line` editing when a physical keyboard is attached (T-Deck Max, laptop, desktop).
2. **Editable Command Tag Bar (Plan 9 Acme-inspired):** A top editable command bar populated with actionable verbs (`Put`, `Undo`, `Search`, `Plumb`, `Exit`) and arbitrary `:ex` commands, executable via desktop middle-click, touch long-press (400 ms), or `Enter`.
3. **Hypertext Plumbing & `$VISUAL` Contract:** Link-following (`[[wikilinks]]`, `[md](links)`, URLs, `file:line`) delegates path resolution, note creation, and live collaboration (`y-reticulum` / RRCP) to the host via `sys/plumb`, while honoring standard Unix `$VISUAL` blocking and exit-code semantics. Host → ROM requests follow the platform's one open-request contract (stock-emulator argv, the host-written `open` file consumed at boot and on file-change wake — `app.md` §7.6, `launcher.md` §2.8; §7.4). All Volvelle paths are relative to the ROM's working directory (`launcher.md` §1): `sys/plumb`, `sys/ui/font-scale`, `.snarf` — no leading slashes, no absolute paths constructed by the ROM.
4. **Terminal Console Front-End:** the same core — gap buffer, undo ring, line index, tag bar, modal machines, host protocols — presented over the `Console` device as an ANSI/VT100 text UI when the host provides no `Screen`. One binary, two front-ends, selected at reset; never a per-device build (§9).

---

## 2. Memory Architecture (`0x0000–0xffff`)

All multi-byte values in zero-page and main memory are stored in **big-endian** byte order, matching Uxn's `DEI2`/`DEO2`/`LDA2`/`STA2` instructions.

### 2.1 Register File (`0x2f00–0x2fff`, 256 Bytes)

Varvara memory-maps every device register over `0x0000–0x00ff`, so that region is the device page and cannot hold variables. The register file therefore lives at fixed RAM `0x2f00`. Offsets below are file-relative; group labels are the global symbols in `rom/vars.tal` (the register-file group is spelled `edit` because `ed` parses as a hex token — prose keeps the `ed/` shorthand). Multi-byte values are big-endian, matching Uxn's `DEI2`/`DEO2`/`LDA2`/`STA2`.

| Offset | Size | Symbol | Description |
| :--- | :--- | :--- | :--- |
| `0x00–0x07` | 8 B | `buf/` | Gap buffer: `base` (arena start, `0xc920`), `gap-s`, `gap-e`, `end` (`0xfffe` sentinel avoids 16-bit wrap) — each 2 B (§3.1). |
| `0x08–0x09` | 2 B | `sel/anchor` | Logical byte offset of selection start (`0xffff` = no active selection). |
| `0x0a–0x0d` | 4 B | `view/` | `top` (2 B, logical byte offset of the first visible cell), `row`, `col` (1 B each, cursor cell). |
| `0x0e–0x16` | 9 B | `edit/` | `mode` (`0x00` Normal, `0x01` Insert, `0x02` Visual, `0x03` Visual-Line), `focus` (`0x00` Body, `0x01` Tag), `dirty` (`0x01` unsaved edits, `0x02` screen dirty, `0x04` full layout reflow), `flags` (`0x01` `$VISUAL` temp mode, `0x02` collab active, `0x04` read-only), `count` (2 B, motion multiplier prefix), `op` (pending operator), `reg` (active register), `saved-mode` (body mode preserved while Tag focused). |
| `0x17–0x1d` | 7 B | `ptr/` | `down-x`, `down-y` (2 B each, pointer-down coordinates), `prev` (previous `Mouse/state` bitmask), `hold` (frame counter at 60 Hz; fires synthetic Middle-Click at `24`), `gesture` (`0x00` IDLE, `0x01` DOWN_PENDING, `0x02` DRAG_SELECT, `0x03` LONG_FIRED, `0x04` CHORD_LOCK). |
| `0x1e–0x21` | 4 B | `tag/` | `len` (2 B, byte length of the Acme tag bar text), `cur` (2 B, caret byte offset). |
| `0x22–0x25` | 4 B | `line/` | `cnt` (2 B, valid `line-idx` entries, `0..1024`), `cur` (2 B, 1-based line number of the body cursor). |
| `0x26–0x29` | 4 B | `undo/` | `head` (2 B, ring write offset), `tail` (2 B, oldest valid record offset), both into `0x6200–0x6a00`. |
| `0x2a–0x30` | 7 B | `sys/` | `w`, `h` (2 B each, cached read-back `Screen/width`/`height`), `tier` (display breakpoint), `poll` (reserved — the frame countdown register for post-plumb reply handling when that slice ships), `zoom` (active atlas step: `0` Standard, `1` Compact, `2` Large — the `Alt+T` cycle, §4). |
| `0x31–0x39` | 9 B | `rec/` | Undo/expansion record staging: `type`, `start`, `off`, `len`, `src`. |
| `0x3a–0x57` | 30 B | `tmp/` | Leaf-routine scratch (`a`–`g`, `j`, `l`–`p` 2 B; `h`, `i`, `k`, `q` 1 B) — not preserved across `JSR2`; `n`–`q` are the per-cell render pocket, `l` the Large band counter. |
| `0x58–0x59` | 2 B | `path-len` | Byte length of the path in the Path Buffer. |
| `0x5a–0x79` | 32 B | `status` | Right-aligned tag-bar status text (NUL-terminated). |
| `0x7a–0x84` | 11 B | `xrec/` | `System/expansion` operation record staging (`op` 1 B; `len`, `sbank`, `saddr`, `dbank`, `daddr` 2 B each). |
| `0x85` | 1 B | `mb-h` | Menubar height in pixels (`0` = no menubar row, the Compact tier). |
| `0x86–0x87` | 2 B | `font-ptr` | Active atlas base (`FONT-BODY` at `0x3100`, the Compact cut at `0x3850`, or `FONT-LARGE` at `0x4c00`). |
| `0x88–0x8d` | 6 B | `lnk/` | The parsed deep-link request (§7.4): `cur`, `line`, `col` (2 B each; `lnk/cur = 0xffff` = no request pending). |
| `0x8e–0xa6` | 25 B | `con/` | Console front-end (§9): `mode` (`0x00` Screen, `0x01` Console), `esc` (decoder state: `0x00` ground, `0x01` after-ESC, `0x02` CSI/SS3 accumulation), `rows`, `cols` (2 B each, probed terminal size), `flags` (bit 0: SGR mouse tracking), `seq` (16 B escape-sequence accumulation), `cr`, `cc`, `gc` (the repaint's caret cell, column and glyph state). |
| `0xa7–0xb2` | 12 B | `con-fn/` | The console's entry points into the shared render walk — `cell`, `open`, `row`, `blank`, `num`, `resize`, 2 B fn pointers each; zero on the Screen front-end, so the shared modules carry no console references. |
| `0xb3–0xb7` | 5 B | `dir/` | Directory-listing mode (§7.5): `is` (1 = the loaded path is a read-only listing), `stat` (4 B, the load-time `File/stat` staging). |
| `0xb9–0xca` | 18 B | constants | Region-base cells, 2 B each: `GAP-BASE` (`0xc920`), `FONT-ALT` (`0x3850`), `GAP-END` (`0xfffe`), `UNDO-RING`/`UNDO-RING-END` (`0x6200`/`0x6a00`), `LINE-IDX` (`0x6a00`), `TAG-BUF` (`0x7200`), `PATH-BUF` (`0x7300`), `IO-BUF` (`0x7400`). |
| `0xcb–0xd2` | 8 B | `theme/` | Theme state (§5): `polar`, `user-pol` (polarity flags), `user` (6 B, the user `.theme` palette). |
| `0xd3–0xd4` | 2 B | `JNL-BUF` | Recovery-journal buffer base (`0x7500`). |

### 2.2 Main Memory Map (`0x0100–0xffff`)

The map packs one binary, three font atlases (the HIG §4.3 three-step zoom) and the working set into 64 KB; the document arena gives up size to carry the atlas set. Addresses mirror `rom/vars.tal` and the generator pads in the Makefile.

| Address Range | Size | Region Name | Contents & Purpose |
| :--- | :--- | :--- | :--- |
| `0x0100–0x2eff` | 11,776 B | **ROM Code (core)** | Reset vector, device handlers, input router, gap buffer, undo, line index, tag bar, modal machines, host protocols. Code must stay below the register file. |
| `0x2f00–0x2fd4` | 213 B | **Register File** | The §2.1 register map and region-base constants (Varvara's `0x0000–0x00ff` is the device page). |
| `0x2fd5–0x30ff` | 299 B | **App Icon** | The 24×24 2-bpp metadata icon (144 bytes, field `83`) and pad to the atlas. |
| `0x3100–0x3850` | 1,872 B | **Standard Atlas** | The generated 8×16 mono atlas, 117 glyphs × 16 B (§4). |
| `0x3850–0x3c18` | 984 B | **Compact Atlas** | The flat 1-bpp 8×8 cut, 123 glyphs × 8 B (§4). |
| `0x3c18–0x4c00` | 4,072 B | **ROM Code (late)** | Modules parked between the compact atlas and the Large atlas pad: pointer/wrapmove, journal, deep links, per-cell renderer, caret, open, modal. |
| `0x4c00–0x6130` | 5,424 B | **Large Atlas** | The 16×24 mono atlas, 113 glyphs × 48 B: three 8-row bands × two 8-px columns (§4). |
| `0x6200–0x6a00` | 2,048 B | **Undo Ring** | Circular buffer of variable-length reversible edit records. |
| `0x6a00–0x7200` | 2,048 B | **Line Index** | Big-endian 16-bit logical offsets of `\n` characters for the first 1,024 lines. |
| `0x7200–0x7300` | 256 B | **Tag Buffer** | Editable UTF-8 text of the Acme tag bar. |
| `0x7300–0x7400` | 256 B | **Path Buffer** | Null-terminated UTF-8 path of the currently open file. |
| `0x7400–0x7500` | 256 B | **I/O Staging** | Staging for `sys/plumb` messages, `open` requests, `.snarf` chunks. |
| `0x7500–0x7600` | 256 B | **Journal Buffer** | The recovery journal's staged write (persisted on the mutation cadence, app.md §7.4). |
| `0x7600–0xc920` | 21,280 B | **ROM Code (band)** | The modules that outgrew the early regions: plumb (outbound §7.3), gfx, render, markdown, the console front-end (§9), the vendored regex engine, theme, menubar. |
| `0xc920–0xfffe` | 14,046 B | **Gap Buffer** | Active document text arena (`buf/base` to `buf/end`) — the atlas set trades document size. |

---

## 3. UTF-8 Gap Buffer & Undo Ring

### 3.1 Gap Buffer Invariants
Let $B = \text{buf/base}$ (`0xc920`), $G_s = \text{buf/gap-s}$, $G_e = \text{buf/gap-e}$, and $E = \text{buf/end}$ (`0xfffe`):

1. **Bounds Ordering:** $B \le G_s \le G_e \le E$.
2. **Logical Byte Length:** $L = (G_s - B) + (E - G_e)$.
3. **Free Capacity:** $C = G_e - G_s$. When $C = 0$, insertions are rejected and `Buffer Full` is written to the tag status.
4. **Cursor Invariant:** The active body cursor is always positioned at logical byte offset $P = G_s - B$.
5. **Logical-to-Physical Address (`log->phys(p)`):**
   $$\text{phys}(p) = \begin{cases} B + p & \text{if } p < (G_s - B) \\ G_e + (p - (G_s - B)) & \text{if } p \ge (G_s - B) \end{cases}$$

6. **Long Jumps (`gap-goto`):** cursor jumps slide whole spans across the gap with `System/expansion` copy records, so a jump costs O(1) VM operations rather than one per byte; the operation record stages through `xrec/` (§2.1).

### 3.2 UTF-8 Codepoint Boundary Rules
The buffer stores raw UTF-8 bytes without transcoding. All cursor movement and deletion routines must enforce codepoint atomicity so $G_s$ and $G_e$ never split a multi-byte UTF-8 sequence:

* **Sequence Length (`utf8-len(b)`):**
  * `(b & 0x80) == 0x00` $\rightarrow 1$ byte
  * `(b & 0xe0) == 0xc0` $\rightarrow 2$ bytes
  * `(b & 0xf0) == 0xe0` $\rightarrow 3$ bytes
  * `(b & 0xf8) == 0xf0` $\rightarrow 4$ bytes
  * `(b & 0xc0) == 0x80` $\rightarrow$ continuation byte (invalid as start; treat as $1$ byte during error recovery)
* **Step Left (`cur-left`):** While $G_s > B$, decrement $G_s \leftarrow G_s - 1$, decrement $G_e \leftarrow G_e - 1$, and copy `[Gs]` to `[Ge]`. Repeat while $G_s > B$ and `([Gs] & 0xc0) == 0x80`.
* **Step Right (`cur-right`):** If $G_e < E$, compute $n = \min(\text{utf8-len}([G_e]), E - G_e)$ and copy $n$ bytes from $G_e$ to $G_s$, advancing both pointers by $n$.
* **Backspace (`gap-bs`) / Delete (`gap-del`):** Delete the entire 1–4 byte codepoint as a single atomic unit and log one record to the undo ring.

Insertion is byte-granular: Controller and Console deliver UTF-8 one byte per event, so a multi-byte character enters the buffer as consecutive single-byte inserts; atomicity is enforced where the invariants demand it — cursor motion and deletion, per the rules above.

### 3.3 Undo Ring Record Format (`0x6200–0x6a00`)
Each undo entry is doubly length-framed to allow backward scanning from `undo/head`:

```text
[type: 1B] [logical_offset: 2B] [payload_len: 2B] [bytes: payload_len B] [payload_len: 2B]

```

* `type = 0x01` (`INS`): Bytes were inserted at `logical_offset`; undo deletes `payload_len` bytes at `logical_offset`.
* `type = 0x02` (`DEL`): Bytes were deleted at `logical_offset`; undo inserts `bytes` at `logical_offset`.
* Contiguous single-character ASCII typing within the same `Insert` session may coalesce into a single `INS` record up to `64` bytes.
* Payload lengths are capped below `256` bytes so the trailing frame's low byte is never `0x00` — this is what keeps backward scans past the `0x00` wrap filler unambiguous. A push onto a full ring evicts the oldest records; a corrupt frame resets the ring.

---

## 4. Typography & Glyph Atlas (HIG §4)

`edit.rom` embeds three pre-rasterized atlases of the vendored **Atkinson Hyperlegible Mono** face — the HIG §4.3 three-step zoom (`Alt+T` cycles Standard → Compact → Large globally). Each is generated by the build from the vendored font binary and never hand-authored inline:

| Address | Size | Contents |
| --- | --- | --- |
| `0x3100` | 1,872 B | **Standard (8×16):** 117 glyphs (`0x20–0x7e` ASCII plus the Volvelle Nordic set) × 16 B, emitted as hex literals into `rom/lib/font-atlas.tal` by `make` from the canonical `fonts/atkinson-mono-8x16.tal`. The default atlas — zoom step 0. |
| `0x3850` | 984 B | **Compact (8×8, zoom step 1):** the flat 1-bpp 8×8 cut — 123 glyphs × 8 B, addressed with stride 8 and drawn as 1-bpp sprites. |
| `0x4c00` | 5,424 B | **Large (16×24, zoom step 2):** the 16×24 mono atlas, 113 glyphs × 48 B — three 8-row bands × two 8-px sprite columns; the left column occupies bytes `+0..23`, the right `+24..47`. |

The active atlas serves the body, the tag bar, the gutter digits, and the status text; glyph addressing follows the zoom step's stride (16 at Standard, 8 at Compact, 48 at Large). The earlier dual-face table (proportional tag face, Extended Latin pack, Unicode lookup table) is dropped, and the Ceva display-face splash is deferred.

* **Cell rules:** each UTF-8 leading byte advances the column by one `8 px` cell and draws the atlas glyph for its byte value; continuation bytes draw nothing and advance nothing; bytes outside `0x20–0x7e` (control codes, unmapped codepoints) render the blank (space) glyph but still advance one cell.
* **Cursor shapes:** Normal mode draws a solid cell-sized ink block with the glyph under it re-drawn in paper color; Insert mode draws a `2 px` accent bar spanning the cell height with a transparent-background blend and the cell's glyph re-drawn over it, so the character stays readable inside the caret. Cell size follows the active zoom step (§6.1.2).

---

## 5. Varvara 4-Color Palette & Markdown Styling

`edit.rom` renders strictly with Varvara's 4 color indices (`0..3`) configured via `System` (`0x08–0x0d`), ensuring crisp readability on both 4-level e-ink (T-Deck Max) and color screens without anti-aliasing.

| Color Index | Semantic Role (HIG §3) | Day Polarity (E-Ink Default) | Night Polarity (Low-Light) | UI & Syntax Element Assignment |
| --- | --- | --- | --- | --- |
| **`0` (BG)** | Canvas Background | `#ffffff` Paper White | `#000000` Pitch Black | Main document background; unselected tag-bar fill. |
| **`1` (FG)** | Primary Ink | `#000000` Deep Ink | `#ffffff` Crisp White | Body text; Normal-mode inverted cursor block; tag bar text; `1 px` tag divider. |
| **`2` (MUTED)** | Muted / Hairline | `#aaaaaa` Mid Grey | `#555555` Dim Grey | `1 px` tag divider; `~` empty-line markers. |
| **`3` (ACCENT)** | Accent / Alert | `#444444` Charcoal | `#cccccc` Pale Grey | `[[wikilinks]]`, `[md](links)`, `http(s)://` URLs; Markdown `#` heading text; Insert-mode `2 px` vertical caret. |

**Theme loading (app.md §5.2):** at reset the ROM runs the shared `lib/theme.tal` (`theme/load`): the literal name `.theme` in the File device root — 6 raw bytes, the upstream theme format (`r`/`g`/`b` shorts, colors `0`/`1` high and `2`/`3` low). The user theme owns **one polarity side**: `theme/load` classifies its canvas color (index `0`, weighted `5r+9g+2b`; below half scale is Night) and that side serves the user palette; the other side falls back to the HIG §3 built-ins (Day `#f0a4`, Night `#0f5c`). An absent, short, or malformed `.theme` owns neither side and the Day built-in is the identity — degrade, don't break. `Alt+I` runs `theme/flip` — wired before printable-key handling (the manifest scan answers it, so it works in every mode) — and palette writes recolor in place, so no redraw is needed. Daylight-first: Day is the default identity.

**Two-tone legibility (MUST, HIG §3):** text and interactive targets stay fully legible using only indices `0` and `1`; the selection and the Normal-mode caret use **video inversion**, never color alone.

### 5.1 Single-Pass Line Scanner

Each visible line is styled in a single left-to-right pass at render time (zero persistent AST memory); colors follow the HIG §3 semantic roles of §5 — `2` = Muted (punctuation, hairlines), `3` = Accent (links, headings):

* Lines starting with `#` render leading `#` markers in `Color 2` and heading text in `Color 3` (to end of line).
* Inline `[[...]]`, `[...](...)`, and `http://` / `https://` spans render brackets/delimiters in `Color 2` and target text in `Color 3`.
* Inline `*...*`, `_..._`, and ``...`` delimiters render in `Color 2` with enclosed text in `Color 1`.
* Lines beginning with ```` ``` ```` toggle a viewport-local fenced-code flag; fence markers render in `Color 2` and fenced lines' text stays `Color 1`.
* Empty buffer lines render a `~` marker in `Color 2` (the cursor row keeps its caret).

---

## 6. Input State Machine & Precedence Table

### 6.1 Hardware & Display Normalization

1. **Display Tier (`sys/tier`):** Determined on startup and `Screen` resize (`#22 DEI2` / `#24 DEI2`):
* `sys/w <= 256` → `sys/tier = 0` (Compact).
* `256 < sys/w <= 360` → `sys/tier = 1` (Mobile / T-Deck Max: 320×240).
* `sys/w > 360` → `sys/tier = 2` (Desktop / tablet landscape).

2. **Row Layout:** the editor owns the full canvas; the Volvelle host composites its status strip as a separate window above this one (HIG §2.2), so no row is reserved for it. The Acme tag bar renders on Row 0 at `y = 0`, `12 px` tall on `sys/tier = 0` and `16 px` otherwise; at the Large zoom step (§4) the tag row is one Large cell (`24 px`). `TAG-H` is the total space reserved above the body; body rows are `16 px` tall at the Standard zoom, `10 px` at Compact (2 px leading between the 8 px glyphs), and `24 px` at Large — the viewport shows $(sys/h − TAG\text{-}H − \text{menubar row}) / \text{cell-h}$ rows — `13` at 320×240 Standard.

3. **Line-Number Gutter:** the gutter is one `8 px` cell per decimal digit of the last line number plus one padding cell (two cells minimum). Each body row that begins a line draws its number — absolute in Insert mode, relative to `line/cur` in Normal and Visual modes, and always absolute on the cursor's own row. Body text and the caret shift right by the gutter width.

4. **Soft Wrap:** `view/top` is a logical byte offset that may sit mid-line or mid-wrapped-row. `view-cols = (sys/w − gutter) / 8`; a line occupies $\lceil(\text{codepoints} + 1) / view\text{-}cols\rceil$ wrapped rows, the `+1` reserving the end-of-line caret position. A wrapped sub-row maps to its byte offset by walking codepoints to column `sub × view-cols`, clamped to the line end. After every motion and edit, viewport-follow scrolls so the caret's wrapped row stays inside the viewport (parked at the top or bottom edge when it leaves); the mouse wheel scrolls ±3 wrapped rows without moving the cursor (§6.2 rule 10).


5. **T-Deck Max Key Normalization (HIG §5.1, HAL):** the host firmware delivers standard Varvara events:
* `Alt+Q` → `Controller/key #1b` (Esc); bare `Esc` delivers verbatim — back / cancel everywhere, exiting INSERT to NORMAL first.
* `Alt+Enter` → `Controller/button #02` (the Plumb chord; secondary click / `Alt+Enter` elsewhere).
* `Alt+K/J/H/L` → arrow buttons (`Controller/button` `#10` Up, `#20` Down, `#40` Left, `#80` Right).
* `Alt+Backspace` → `Controller/key #7f` (Delete).
* The Max keyboard has no `Ctrl` — every `Ctrl`-chord action must also be reachable through the menu (`Alt+<letter>`) or a tag verb (§6.3 rule 0's manifest covers both).



### 6.2 Pointer & Touch Precedence (`Mouse` `0x90` & `Screen` `0x20`)

Evaluated top-to-bottom; the first matching rule consumes the event:

| Priority | Trigger | Target | Action & State Transition |
| --- | --- | --- | --- |
| **1** | `Mouse/state` `0x01 -> 0x03` (Left held + Middle tap) | Body / Tag | **Acme Cut Chord:** Set `ptr/gesture = CHORD_LOCK`; copy selection to `.snarf` and delete. |
| **2** | `Mouse/state` `0x01 -> 0x05` (Left held + Right tap) | Body / Tag | **Acme Paste Chord:** Set `ptr/gesture = CHORD_LOCK`; replace selection or insert from `.snarf`. |
| **3** | `Mouse/state` `0x00 -> 0x02` (Middle-Click) | Tag / Body | **Acme Execute:** Execute token under `(x, y)` (or active selection) via command parser. |
| **4** | `Mouse/state` `0x00 -> 0x04` (Right-Click) | Body / Tag | **Acme Plumb:** Emit link/token under `(x, y)` to `sys/plumb` (§7.3). |
| **5** | `Mouse/state` `0x00 -> 0x01` (Down) | Tag / Body | Store `ptr/down-x`, `ptr/down-y`; `ptr/hold = 0`; `ptr/gesture = DOWN_PENDING`; move caret to `(x, y)`. |
| **6** | `DOWN_PENDING` and `max(abs(dx), abs(dy)) >= 6` | Body / Tag | Set `ptr/gesture = DRAG_SELECT`; set `sel/anchor` to down offset; enter `Visual` (`0x02`) and extend selection. |
| **7** | `DOWN_PENDING` and `ptr/hold == 24` (`400 ms`) | Tag / Body | Set `ptr/gesture = LONG_FIRED`; invert token box; run **Acme Execute** (Priority 3). |
| **8** | `Mouse/state == 0x00` from `DOWN_PENDING` (Tap) | **Tag Bar** | Set `ed/focus = Tag` (`0x01`), `ed/mode = Insert` (`0x01`) for immediate typing / OSK focus. |
| **9** | `Mouse/state == 0x00` from `DOWN_PENDING` (Tap) | **Body** | If `ed/mode == Normal` and caret is inside `[[...]]`, `[...](...)`, or URL, run **Acme Plumb**; else place cursor. |
| **10** | `Mouse/scrolly != 0` | Body | Scroll `view/top` by `scrolly * 3` lines without moving `buf/gap-s`. |

Rules 1, 2, 6, and 7 are pointer chords and gestures of the `Screen` front-end; the Console front-end maps the remaining rules over SGR mouse events (§9.4).

### 6.3 Keyboard Precedence (`Controller` `0x80`)

| Priority | Focus / Mode | Key | Action & State Transition |
| --- | --- | --- | --- |
| **0** | Any | Manifest chord | Global chords answer before the modal machine: `Ctrl+S` / `Alt+S` `Put`, `Alt+E` `Exit`, `Alt+A` `Abort`, `Ctrl+Z` `Undo`, `Ctrl+C` / `Ctrl+X` / `Ctrl+V` snarf copy / cut / paste (line-based, §7.2). A matched chord consumes the key; hosts delivering `Ctrl+S` as the raw `0x13` control code match identically. |
| **1** | Any | `KEY_ESC` (`0x1b`) | Clear `ed/count`, `ed/op`, and `sel/anchor = 0xffff`; set `ed/focus = Body` (`0x00`), `ed/mode = Normal` (`0x00`). |
| **2** | `Tag` (`Insert`) | `Enter` (`0x0d`) | Execute command segment containing `tag/cur` (bounded by `|` or line ends); return `ed/focus = Body`, `ed/mode = Normal`. |
| **3** | `Tag` (`Insert`) | Plumb chord (`Controller/button #02`) | Plumb token under `tag/cur` to `sys/plumb` (§7.3). |
| **4** | `Body` (`Insert`) | UTF-8 char / `Enter` / `Tab` | `gap-ins` at `buf/gap-s` (Enter normalizes `0x0d` to `\n` so the line index stays consistent); set `ed/dirty |= 0x03`. |
| **5** | `Body` (`Insert`) | `Backspace` (`0x08`) / `Delete` (`0x7f`) | Atomic UTF-8 `gap-bs` / `gap-del`; set `ed/dirty |= 0x03`. |
| **6** | `Body` (`Normal`/`Visual`) | `1`–`9` (or `0` if `ed/count > 0`) | `ed/count = ed/count * 10 + digit`. |
| **7** | `Body` (`Normal`) | `:` | Set `ed/focus = Tag`, `ed/mode = Insert`; append ` :` to tag bar if absent and place `tag/cur` at end. |
| **8** | `Body` (`Normal`) | `i`, `a`, `I`, `A`, `o`, `O` | Position gap buffer (`a` steps 1 UTF-8 char right, `o`/`O` inserts `\n`) and enter `Insert` (`0x01`). |
| **9** | `Body` (`Normal`) | `v`, `V` | Set `sel/anchor = buf/gap-s - buf/base`; enter `Visual` (`0x02`) or `Visual-Line` (`0x03`). |
| **10** | `Body` (`Normal`) | `d`, `c`, `y`, `g` | If `ed/op == 0`, set `ed/op = key`. If `ed/op == key` (`dd`, `cc`, `yy`, `gg`), execute linewise op or jump to offset `0`. |
| **11** | `Body` (`Normal`) | `Enter` or the Plumb chord | If cursor is inside `[[...]]`, `[...](...)`, or URL, emit to `sys/plumb` (§7.3); else move down 1 line. The Plumb chord is `Controller/button #02` (§6.1.5). |
| **12** | `Body` (`Normal`/`Visual`) | `h`, `j`, `k`, `l`, `w`, `b`, `e`, `0`, `$`, `G`, `/` | Execute motion `max(1, ed/count)` times; if `ed/op != 0`, apply operator across `[start, end)` and reset `ed/op = 0`, `ed/count = 0`. |
| **13** | `Body` (`Visual`/`Visual-Line`) | `d`, `x`, `c`, `y`, `p`, Plumb chord | Execute action over `[min(anchor, cur), max(anchor, cur))`, clear selection, and return to `Normal`. |
| **14** | `Body` (`Normal`) | `u`, `p`, `P`, `x`, `X` | `u`: pop the undo ring (§3.3); `p`/`P`: paste `.snarf`; `x`/`X`: delete UTF-8 char under/before cursor. |

---

## 7. Host Protocols, Clipboard & `$VISUAL` Contract

### 7.1 Startup & `$VISUAL` Exit Codes

1. **File Argument (`Console` type `0x2`, app.md §7.6):** stock emulators deliver command-line arguments through the `Console` vector as newline-terminated type-`0x2` windows. The first argument is the path — loaded into the Path Buffer and loaded via `File` (`0xa0`); the following tokens carry the deep-link grammar: `+<N>` cursor byte offset, `+<L>:<C>` line/column pair, `p<N>` page, `key=value` tokens for ROM-declared keys (the editor: `cursor`, `line`/`col`, §7.4). Paths are relative to the working root; the one exception is a host-OS front-end (a `$VISUAL` session), where the host may hand over an absolute host path as host data.
2. **`$VISUAL` Temp Detection:** If the path in the Path Buffer contains `/tmp/`, `/var/tmp/`, `/dev/shm/`, or ends with `COMMIT_EDITMSG`, `ed/flags |= 0x01` is set (absolute host paths reach the ROM only as host data from a `$VISUAL` front-end, `app.md` §7.6). The tag bar carries the file path — context only; the Acme verbs (`Put` `Undo` `Search` `Plumb`) live in the bottom command bar (`app.md` §4.2), where the `:` ex line is summoned (§6.3 rule 7). A later slice uses the flag to tailor the visible verbs for the blocking-session contract.


3. **Termination (`System/state` `0x0f`):**
* `Exit` (when clean), `Put Exit`, `:wq`, or `:q` (when clean) writes `#80` to `0x0f` (POSIX exit status `0`).
* `Abort` or `:q!` writes `#01` to `0x0f` (POSIX exit status `1`, signaling `git` / `pass` / `crontab` to abort).
* `Exit` or `:q` when `ed/dirty & 0x01` is set writes `Unsaved! Use Abort or Put` to the tag bar and refuses to exit.



### 7.2 Clipboard (`.snarf`)

Copy, cut, and paste read and write UTF-8 plaintext to `.snarf` in the current working directory, capped at `4096` bytes (`app.md` §4.3: `.snarf` is the clipboard's only name — the Volvelle host bridges it to the shared system clipboard; on bare `uxnemu` it is an ordinary file). Writes go straight from RAM — the File device reads memory directly, so no staging buffer is required. Paste reads `.snarf` into the gap's free space at `buf/gap-s` (the insert position already is `gap-s`), adopts the bytes with `gs += n`, and logs one `INS` undo record per `≤ 512`-byte slice. The baseline copy/cut/paste commands operate on the caret's line (newline excluded; cut takes the trailing newline); the §6.3 rule 13 selection-based behavior applies over an active Visual selection. Success and failure surface as tag-bar status text (`[ SNARFED ]`, `[ SNARF FAIL ]`).

### 7.3 Outbound Plumbing (`sys/plumb`)

**Purpose.** Plumbing is how `edit.rom` hands content to the rest of the system without knowing what lives there. The ROM never resolves a link target itself: a `[[wikilink]]`, a markdown link, a URL, a `path:line` pair, or a bare selection is packaged as a message and handed to the platform, whose host resolves the `to:` destination, writes the message (minus `to:`) into the target ROM's working root as its `open` request, and execs or wakes that ROM (`launcher.md` §2.8) — so following a wikilink opens the note, a `path:line` opens the file at the spot, and a selection can be handed to whatever ROM claims its kind. This is the Acme tradition (HIG §1.3): the middle button executes a command, the right button plumbs the token under it — text is the interface. It is also the platform's three-rung exchange pattern (`app.md` §4.3): `.snarf` is the explicit, user-driven rung; `sys/plumb` is the dispatch rung — a token handed to the platform and routed to whichever ROM handles its type — so the editor stays decoupled from path resolution, note creation, and live collaboration, which all remain host-side (§1.3).

When a link, selection, or token is plumbed, `edit.rom` writes a plumb message to `sys/plumb` in the working directory — flat UTF-8 `key: value` lines, optional blank line, optional free-form body, no NUL terminator (`launcher.md` §2.8). Messages stage through the I/O buffer (max `511` bytes) and write in one `File` write:

```text
to: <destination>
path: <current-path>
line: <N>
col: <N>

<target>
```

* `to:` — the destination slug (`edit`, `reader`) or a scheme (`comms.md` §6.1); the host resolves it. Slug matches are always accepted; scheme matches route through the host's routing table. An unresolvable destination is dropped host-side with a log line — never surfaced as an error to the ROM.
* `path:` — the open file's path from the Path Buffer (`-` if unnamed), clamped to `200` bytes.
* `line:` / `col:` — the 1-based caret position at plumb time.
* The free-form body carries the plumbed token, clamped to what the `511`-byte stage holds after the header. Its `to:`/body mapping depends on the token form (below).

**Token detection** scans the line around the probe position (bounded to `512` bytes each way) and matches, in order — the first hit wins:

1. **`[[wikilink]]`** containing the probe: the body is the inner text, `to: edit`.
2. **Markdown link** `[text](target)` containing the probe: the body is the target, `to:` the target's URL scheme when it has one (leading letters before a colon), else `edit`.
3. **The word run** around the probe (the probe byte must be in the URL/word class; a caret on a separator is tokenless):
   * a **scheme URL** (`scheme:` with 1–10 leading letters): `to:` the scheme, the body the whole run;
   * a **`path:line`** pair (a `/` or `.` in the head, a digit tail after the last colon): `to: edit`;
   * the **plain cursor word**: `to: edit`.

An active Visual selection overrides detection: the selection bytes are the body verbatim, `to: edit`. The rest position is two-probed — the scan tries the caret itself, then one byte left, so a caret resting right after a token still plumbs it.

**Scope gating** separates the two trigger classes: the `Plumb` verb (`Alt+P`, the Button-B chord, the tag verb, tag-focus dispatch — which plumbs the token under `tag/cur`) and the pointer right-click (§6.2 rule 4) plumb **every** token form; `Enter` (§6.3 rule 11) and a Normal-mode tap over a link token (§6.2 rule 9) plumb **only the link forms** — over a plain word or `path:line` they stay a motion.

**Sink presence:** the ROM stats `sys/plumb` once at reset and caches the verdict; a failed write re-checks and marks it absent. When the sink is absent (bare Varvara, `app.md` §7.5), the verb toasts `[ NO PLUMB ]` in the tag status and the ROM continues standalone — nothing queues, since delivery needs a live host. A delivered message toasts `[ PLUMBED ]`.

### 7.4 Inbound Open Requests (the `open` file)

Hosts, other ROMs, and plain command lines open the editor straight to content through the platform's one open-request contract (`app.md` §7.6, `launcher.md` §2.8), delivered by two transports:

* **argv** (stock emulators, always available): the first argument is the path; `+<N>` is a cursor byte offset, `+<L>:<C>` a line/column pair, `p<N>` a page; `key=value` tokens carry ROM-declared keys (§7.1.1). The ROM parses these at the load finalize (§7.1.1).
* **`open` file** (Volvelle hosts): the host writes the same request — flat UTF-8 `key: value` lines — into the ROM's working root, atomically (staged sibling + `sys/fs/mv`, `launcher.md` §2.9), and delivers it at boot or on a file-change wake (`launcher.md` §3.3). Hosts without the wake support boot-time open only.

Handling is identical for both transports: consume at reset (and on wake for the file form), apply the keys the editor understands, and **delete the `open` file**; ignore unknown keys:

| Key | Behavior |
| --- | --- |
| `path` | Load the file into the gap buffer only when `ed/dirty & 0x01` is clear; otherwise display `Unsaved! Put before open` in the tag status and consume without loading. |
| `cursor` | Caret byte offset; `end` = the append position. |
| `line` / `col` | 1-based caret placement; the viewport centers the target line. |
| `page` | Reserved for paginated views (ignored by the editor). |
| `mode` | Context hint; the editor uses it to mark temp-session semantics like `$VISUAL`. |

The request wins over state restoration (`edit.state`, §7.4 recovery journal) for the opened content; afterwards state persists normally. A missing or malformed request is silently skipped — normal launch.

### 7.5 Directory Listing Mode

When the loaded path is a directory, the File device delivers a Varvara directory listing (one `<size detail chars>` `TAB` `<name>` line per entry, `/` suffix on subdirectories) and the editor switches to **directory mode**, flagged in the `dir/is` register (`rom/vars.tal`, an addition over the §2.1 map like `lnk/` and `con/`):

* **Detection** happens at the load: a 4-byte `File/stat` on the path; four dash bytes (`0x2d`, the wiki detail-char table's directory marker) set `dir/is`. A missing path stats as `!` padding, which the compare rejects — a failed load stays a normal empty buffer. Hosts that do not implement the detail-char table degrade to the pre-§7.5 behavior (an editable buffer holding the listing text).
* **No edit mode:** the listing is read-only. Every mutation wrapper (`gap-log-ins`/`bs`/`del`/`del-at`, `snarf-paste`, `gap-undo-apply`) refuses, so no key path, pointer chord, Visual verb or manifest action can change the buffer. The keyboard funnel refuses the enter-insert keys (`i a I A o O`), the deletes (`x X D d`) and `u` with a `[ READ ONLY ]` toast and stays in Normal mode; motions, `Enter`, `G`, counts and the `:` command line keep working. `Put` (and ex `w`) refuses with the same toast — a listing cannot be saved back to a directory. A refused mutation must not set the unsaved flag: the touch helpers mark the screen dirty bit only, so `Exit` still works.
* **Plumb opens the entry:** the caret's listing row names the entry as a whole — the probe anywhere in the row (detail chars, `TAB`, name) plumbs it. The message is `to: edit` and `path: <dir>/<entry>` — no `line:`/`col:` (they name the listing's caret, not the opened file) and an empty body. A trailing `/` on the directory path skips the separator; a subdirectory row keeps its trailing `/`, so opening it descends into another listing. The same plumb serves `Alt+P`, the Button B chord, the right-click, middle-click (Acme execute has no command vocabulary here) and `Enter`; a row without a `TAB` is not an entry and stays unplumbed.

---

## 8. Conformance & TAP Verification

A conformant `128K` implementation must pass headless TAP tests (`uxncli`) verifying:

1. **Gap Buffer & UTF-8 Invariants:** Inserting, moving across, backspacing, and forward-deleting 1-, 2-, 3-, and 4-byte UTF-8 sequences (`ä`, `—`, `🚀`) leaves valid UTF-8 boundaries and exact byte lengths.
2. **Undo Ring Round-Trip:** Performing mixed `INS` and `DEL` edits followed by `u` restores exact buffer bytes and cursor offset.
2a. **Deep Links (§7.4):** argv (`+offset`, `+L:C`, `p<N>`, `key=value`) and the host-written `open` file take effect through one handler; a consumed request is deleted, state restoration is overridden once, unknown keys are ignored, and a missing or malformed request boots normally.
2b. **Directory Mode (§7.5):** a path that stats as `----` loads the listing read-only — the mutation wrappers refuse, blocked keys toast `[ READ ONLY ]` without setting the unsaved flag, `Put` refuses, and plumbing anywhere in a listing row sends `to: edit` with the dir-prefixed `path:` and no `line:`/`col:`.
3. **Plumb Wire Formatting:** Plumbing a token writes a `key: value` message to `sys/plumb` — `to:` first, `path:`/`line:`/`col:` following, the token as the body — and toasts `[ NO PLUMB ]` when `sys/plumb` is absent (§7.3).
4. **`$VISUAL` Exit Semantics:** Invoking `:q!` writes `#01` to `System/state` (`0x0f`); invoking `:wq` writes the file and writes `#80` to `0x0f`.
5. **Viewport Geometry:** soft-wrap row counts, sub-row → byte-offset mapping, and viewport-follow keep the caret's wrapped row visible across `j` past the bottom, `k` above the top, and `G`.
6. **Console Decoder (§9.3):** fed CSI/SS3 sequences and control bytes, the decoder emits the specified Controller-shaped events; a lone `ESC` followed by a non-intro byte yields `KEY_ESC` plus the reprocessed byte; unrecognized sequences are discarded.
7. **Console Row Builder (§9.5/§9.7):** the console renderer emits the same cell stream the `Screen` front-end draws at equal column counts — gutter numbers, tag bar with right-aligned status, and the cursor shape by mode.

---

## 9. Terminal Console Front-End

`edit.rom` ships one binary with two presentation front-ends over one shared core — the gap buffer, undo ring, line index, tag bar, modal machines, and host protocols. The `Screen` front-end (§4–§6) is primary; the `Console` front-end presents the same core as an ANSI/VT100 text UI for hosts that provide no `Screen` device: `uxncli` over SSH, serial consoles, pipes. Which front-end runs is a boot-time property of the host, never a build variant.

### 9.1 Mode Detection

On reset, before any vector registration, the ROM reads `Screen/width` (`0x22`). If it reads `0x0000`, the ROM sets `con/mode = 0x01`, registers only the `Console` vector, and never writes to the `Screen`, `Controller`, or `Mouse` devices; the pointer rules of §6.2 and the frame-driven redraw loop are inert. Otherwise the ROM behaves exactly as specified in §4–§8.

### 9.2 Terminal Setup & Sizing

Console mode requires raw-mode input; the ROM never assumes canonical-mode line delivery. Host note (non-normative): stock `uxncli` leaves stdin canonical, so a `$VISUAL` wrapper must put the terminal in raw mode (`stty raw -echo`) and restore it on every exit path; keeping output post-processing (`opost`) is permitted, but the ROM does not rely on it (§9.7).

1. At boot the ROM enables the alternate screen (`ESC[?1049h`), hides the cursor (`ESC[?25l`), enables SGR mouse tracking (`ESC[?1000h`, `ESC[?1006h`; `con/flags` bit 0), then emits a cursor-position Device Status Report query (`ESC[6n`).
2. The reply `ESC[rows;colsR` arrives as console input; the decoder routes it to `con/rows` and `con/cols`. If no reply has arrived by the first non-reply input event, the defaults are `24` rows and `80` columns.
3. Layout mirrors the `Screen` front-end at cell granularity: terminal row `1` is the tag bar (with right-aligned status); rows `2..con/rows` are the soft-wrapped body viewport with gutter — `con/rows − 1` body rows, `con/cols` columns, the same geometry functions with `con/cols` in place of `sys/w`. There is no host status strip row in console mode.
4. Terminals do not report resizes: `Ctrl+L` (a manifest chord) re-emits the `ESC[6n` probe and re-applies mouse tracking, and is the only resize path. The full repaint it triggers also corrects any wide-character column drift (§9.7).
5. On every exit path (`System/state`, §7.1.3) the ROM first disables mouse tracking (`ESC[?1000l`, `ESC[?1006l`), restores the cursor (`ESC[?25h`), and leaves the alternate screen (`ESC[?1049l`).

### 9.3 Console Input Decoder

Console input arrives as one byte per `Console/vector` call with `Console/type = 0x01`; argument windows (`type 2–4`) follow §7.1.1 unchanged. The decoder is a small state machine (`con/esc`; sequences accumulate in `con/seq`) that emits the same events the hardware devices produce, so dispatch below is shared with the `Screen` front-end.

Ground state:

| Byte | Event |
| :--- | :--- |
| `0x1b` | → after-ESC state |
| `0x08`, `0x7f` | Backspace (§6.3 rule 5) |
| `0x0a` | Enter, normalized to `0x0d` |
| `0x09` | Tab (§6.3 rule 4) |
| `0x1d` | The Plumb chord (`Controller/button #02`, §6.1.5) |
| `0x00` | Wake: run the consume-on-wake pass (§7.4) and repaint if dirty; no key event |
| `0x01–0x1a`, `0x1c`, `0x1e`, `0x1f` | Ctrl chord: Controller `button = 0x01`, `key = byte + 0x60`, routed through the manifest and §6.3 like a hardware chord |
| `0x20–0xff` | Key byte with `button = 0x00`; multi-byte UTF-8 arrives as consecutive key bytes, exactly as the Controller delivers it |

After-ESC state (`0x1b` received):

| Next byte | Event |
| :--- | :--- |
| `[` or `O` | → CSI/SS3 accumulation |
| anything else | Emit `KEY_ESC` (§6.3 rule 1), then reprocess the byte from ground |

A lone `ESC` cannot be distinguished from the `ESC`-prefix of a Meta chord without a timer, so Alt chords are not generated in console mode; their manifest actions remain reachable through the tag bar and the Ctrl variants. A second `ESC` emits another `KEY_ESC`, which is harmless — §6.3 rule 1 is idempotent.

CSI/SS3 accumulation (until a final byte in `0x40–0x7e`):

| Sequence | Event |
| :--- | :--- |
| `ESC[A` `ESC[B` `ESC[C` `ESC[D`, and SS3 `ESC O A..D` | Arrow: Controller button bits `0x10` / `0x20` / `0x80` / `0x40` with `key = 0x00` |
| `ESC[H`, `ESC[1~` | Home: Controller `button = 0x08` |
| `ESC[F`, `ESC[4~` | End: caret to line end (`$`) |
| `ESC[5~` / `ESC[6~` | PageUp / PageDown: cursor moves one viewport minus one line up / down |
| `ESC[3~` | Forward delete (`0x7f`) |
| `ESC[2~` | Ignored |
| `ESC[rows;colsR` | DSR reply: store `con/rows` and `con/cols`; repaint |
| `ESC[<b;x;yM` / `ESC[<b;x;ym` | SGR mouse press / release (§9.4) |
| anything else | Discarded silently |

In body Insert mode, arrows move the cursor one codepoint or line without leaving Insert; in Normal mode they behave as `h` / `j` / `k` / `l`. Home behaves as `gg`, End as `$`.

### 9.4 Pointer (SGR Mouse)

Mouse tracking is enabled at boot (§9.2). SGR events map onto the §6.2 rules at cell coordinates (`x = col`, `y = row`):

| SGR button | §6.2 rule |
| :--- | :--- |
| `0` press / release | Rules 5, 8, 9 (tap semantics) |
| `1` (middle) | Rule 3: Acme Execute on the token under the cell |
| `2` (right) | Rule 4: Acme Plumb |
| `64` / `65` (wheel) | Rule 10: scroll ±3 wrapped rows |

Rules 1–2 (chords), 6 (drag-select), and 7 (long-press) are unavailable in console mode — there is no motion stream and no frame timer. Every §6.2 target stays reachable by keyboard (§6.3) and the tag bar; the mouse remains an enhancement, per the keyboard-first rule.

### 9.5 Redraw

The dirty bit repaints synchronously at the end of the vector that set it — there is no 60 Hz `Screen` vector. The baseline repaint is full-viewport: clear, tag bar, gutter, body rows, cursor; the console renderer emits the same cell stream the `Screen` front-end draws at equal column counts. Per-row dirty tracking is permitted but not required.

### 9.6 Event-Driven Timing

Without frames, the frame-countdown behaviors become event-driven:

* The `open` file (§7.4) is consumed immediately after every wake event — a host pushing a deep link through the file-change extension applies it without user input (`launcher.md` §3.3). The 15-frame countdown has no console equivalent.
* The NUL wake byte (the utility profile's optional wake signal) triggers the same consume-on-wake pass and a repaint when dirty; no key event is dispatched.
* `ptr/hold` does not advance; the 400 ms long-press (§6.2 rule 7) never fires.

### 9.7 Text Rendering & Styling

* Rows are emitted as UTF-8 through `Console/write`, one byte per `DEO`; each codepoint occupies one cell of column accounting, matching §4. Every emitted row ends `CR LF`; the ROM never relies on host output post-processing.
* Control bytes and unmapped codepoints render as a single blank cell. Non-control codepoints are emitted as raw UTF-8 — the terminal's own font covers far more than the atlas. Codepoints a terminal renders double-width cause column drift until the next full repaint (§9.2.4); the ROM's cell accounting stays 1 cell per codepoint.
* SGR styling maps the §5 palette: ink (color 1) = default foreground; muted (color 3) = faint (`ESC[2m`); accent (color 2) = bold (`ESC[1m`); the Normal-mode cursor and Visual selection = reverse video (`ESC[7m`); the Insert-mode caret parks the terminal's hardware cursor on the cell, so the terminal's own block/beam style shows it. Every styled span resets with `ESC[0m`.

