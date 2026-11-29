# Volvelle Text Editor Specification (`edit.rom`)
* **Version:** `90K` (Kelvin Versioning — each accepted revision decrements; `100K` was the initial implementation baseline)
* **Version history:** `90K` brings the specification in sync with the reference ROM's current architecture — register-file placement (§2.1), display tiers, row layout, soft wrap, viewport-follow and the line-number gutter (§6.1), the single generated mono atlas (§4), manifest chords (§6.3), the `.snarf` mechanism as implemented (§7.2) — and adds the terminal Console front-end (§9).
* **License:** Specification CC0-1.0; Reference ROM EUPL-1.2
* **Target VM:** Uxn / Varvara (64 KB RAM, 2-bit 4-color display, `Console`, `Screen`, `Controller`, `Mouse`, `File` devices)
* **Target Hardware:** LilyGO T-Deck Max (320×240 e-ink, `TCA8418` matrix keyboard, capacitive touchscreen), Mobile Touchscreen (Android/Termux, Web PWA), Desktop (macOS/Linux with hardware keyboard and 3-button pointer), Terminal session (`uxncli` over SSH or serial, §9)

---

## 1. Overview & Design Principles

`edit.rom` is a self-contained Uxn/Varvara text editor designed for the Volvelle permacomputing environment. It unifies three interaction paradigms inside a 64 KB address space without external VM dependencies:

1. **Modal Keyboard Editing (Vim-compatible):** Fast `Normal`, `Insert`, `Visual`, and `Visual-Line` editing when a physical keyboard is attached (T-Deck Max, laptop, desktop).
2. **Editable Command Tag Bar (Plan 9 Acme-inspired):** A top editable command bar populated with actionable verbs (`Put`, `Undo`, `Search`, `Plumb`, `Exit`) and arbitrary `:ex` commands, executable via desktop middle-click, touch long-press (400 ms), or `Enter`.
3. **Hypertext Plumbing & `$VISUAL` Contract:** Link-following (`[[wikilinks]]`, `[md](links)`, URLs, `file:line`) delegates path resolution, note creation, and live collaboration (`y-reticulum` / RRCP) to the host sidecar via `/sys/plumb` and `/sys/edit/ctl`, while honoring standard Unix `$VISUAL` blocking and exit-code semantics.
4. **Terminal Console Front-End:** the same core — gap buffer, undo ring, line index, tag bar, modal machines, host protocols — presented over the `Console` device as an ANSI/VT100 text UI when the host provides no `Screen`. One binary, two front-ends, selected at reset; never a per-device build (§9).

---

## 2. Memory Architecture (`0x0000–0xffff`)

All multi-byte values in zero-page and main memory are stored in **big-endian** byte order, matching Uxn's `DEI2`/`DEO2`/`LDA2`/`STA2` instructions.

### 2.1 Register File (`0x2f00–0x2fff`, 256 Bytes)

Varvara memory-maps every device register over `0x0000–0x00ff`, so that region is the device page and cannot hold variables. The register file therefore lives at fixed RAM `0x2f00`. Offsets below are file-relative; group labels are the global symbols in `rom/vars.tal` (the register-file group is spelled `edit` because `ed` parses as a hex token — prose keeps the `ed/` shorthand). Multi-byte values are big-endian, matching Uxn's `DEI2`/`DEO2`/`LDA2`/`STA2`.

| Offset | Size | Symbol | Description |
| :--- | :--- | :--- | :--- |
| `0x00–0x07` | 8 B | `buf/` | Gap buffer: `base` (arena start, `0x5400`), `gap-s`, `gap-e`, `end` (`0xfffe` sentinel avoids 16-bit wrap) — each 2 B (§3.1). |
| `0x08–0x09` | 2 B | `sel/anchor` | Logical byte offset of selection start (`0xffff` = no active selection). |
| `0x0a–0x0d` | 4 B | `view/` | `top` (2 B, logical byte offset of the first visible cell), `row`, `col` (1 B each, cursor cell). |
| `0x0e–0x15` | 8 B | `edit/` | `mode` (`0x00` Normal, `0x01` Insert, `0x02` Visual, `0x03` Visual-Line), `focus` (`0x00` Body, `0x01` Tag), `dirty` (`0x01` unsaved edits, `0x02` screen dirty, `0x04` full layout reflow), `flags` (`0x01` `$VISUAL` temp mode, `0x02` collab active, `0x04` read-only), `count` (2 B, motion multiplier prefix), `op` (pending operator), `reg` (active register), `saved-mode` (body mode preserved while Tag focused). |
| `0x16–0x1e` | 9 B | `ptr/` | `down-x`, `down-y` (2 B each, pointer-down coordinates), `prev` (previous `Mouse/state` bitmask), `hold` (frame counter at 60 Hz; fires synthetic Middle-Click at `24`), `gesture` (`0x00` IDLE, `0x01` DOWN_PENDING, `0x02` DRAG_SELECT, `0x03` LONG_FIRED, `0x04` CHORD_LOCK). |
| `0x1f–0x22` | 4 B | `tag/` | `len` (2 B, byte length of the Acme tag bar text), `cur` (2 B, caret byte offset). |
| `0x23–0x26` | 4 B | `line/` | `cnt` (2 B, valid `line-idx` entries, `0..1024`), `cur` (2 B, 1-based line number of the body cursor). |
| `0x27–0x2a` | 4 B | `undo/` | `head` (2 B, ring write offset), `tail` (2 B, oldest valid record offset), both into `0x4000–0x47ff`. |
| `0x2b–0x2f` | 5 B | `sys/` | `w`, `h` (2 B each, cached read-back `Screen/width`/`height`), `tier` (display breakpoint), `poll` (frame countdown for `/sys/edit/ctl`). |
| `0x30–0x38` | 9 B | `rec/` | Undo/expansion record staging: `type`, `start`, `off`, `len`, `src`. |
| `0x39–0x4e` | 22 B | `tmp/` | Leaf-routine scratch (`a`–`f`, `j`, `l`, `m` 2 B; `g`, `h`, `i`, `k` 1 B) — not preserved across `JSR2`. |
| `0x4f–0x50` | 2 B | `path-len` | Byte length of the path in the Path Buffer. |
| `0x51–0x70` | 32 B | `status` | Right-aligned tag-bar status text (NUL-terminated). |
| `0x71–0x79` | 9 B | `xrec/` | `System/expansion` operation record staging (`op`, `len`, `sbank`, `saddr`, `dbank`, `daddr`). |
| `0x7a` | 1 B | `con/mode` | Front-end: `0x00` Screen (§4–§8), `0x01` Console (§9). |
| `0x7b` | 1 B | `con/esc` | Console decoder state: `0x00` ground, `0x01` after-ESC, `0x02` CSI/SS3 accumulation. |
| `0x7c–0x7f` | 4 B | `con/rows`, `con/cols` | Probed terminal size, 2 B each (§9.2). |
| `0x80` | 1 B | `con/flags` | Bit 0: SGR mouse tracking enabled. |
| `0x81–0x90` | 16 B | `con/seq` | Console escape-sequence accumulation buffer. |
| `0x91–0xff` | 111 B | `reserved` | Reserved for search pattern buffer (`64 B`) and future peer cursor table (`32 B`). |

### 2.2 Main Memory Map (`0x0100–0xffff`)

| Address Range | Size | Region Name | Contents & Purpose |
| :--- | :--- | :--- | :--- |
| `0x0100–0x2eff` | 11,776 B | **ROM Code** | Reset vector, device handlers, input router, gap buffer, renderer, and plumbing I/O. Code must stay below the register file. |
| `0x2f00–0x2fff` | 256 B | **Register File** | The §2.1 register map (Varvara's `0x0000–0x00ff` is the device page). |
| `0x3000–0x3fff` | 4,096 B | **Glyph Atlas** | The generated 1-bit mono font atlas (see Section 4); the remainder is headroom. |
| `0x4000–0x47ff` | 2,048 B | **Undo Ring** | Circular buffer of variable-length reversible edit records. |
| `0x4800–0x4fff` | 2,048 B | **Line Index** | Big-endian 16-bit logical offsets of `\n` characters for the first 1,024 lines. |
| `0x5000–0x50ff` | 256 B | **Tag Buffer** | Editable UTF-8 text of the top Acme command bar. |
| `0x5100–0x51ff` | 256 B | **Path Buffer** | Null-terminated UTF-8 path of the currently open file. |
| `0x5200–0x53ff` | 512 B | **I/O Staging** | Staging area for `/sys/plumb`, `/sys/edit/ctl`, `.snarf` chunks, and startup splash glyphs. |
| `0x5400–0xfffe` | 44,030 B | **Gap Buffer** | Active document text arena (`buf/base` to `buf/end`). |

---

## 3. UTF-8 Gap Buffer & Undo Ring

### 3.1 Gap Buffer Invariants
Let $B = \text{buf/base}$ (`0x5400`), $G_s = \text{buf/gap-s}$, $G_e = \text{buf/gap-e}$, and $E = \text{buf/end}$ (`0xfffe`):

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

### 3.3 Undo Ring Record Format (`0x4000–0x47ff`)
Each undo entry is doubly length-framed to allow backward scanning from `undo/head`:

```text
[type: 1B] [logical_offset: 2B] [payload_len: 2B] [bytes: payload_len B] [payload_len: 2B]

```

* `type = 0x01` (`INS`): Bytes were inserted at `logical_offset`; undo deletes `payload_len` bytes at `logical_offset`.
* `type = 0x02` (`DEL`): Bytes were deleted at `logical_offset`; undo inserts `bytes` at `logical_offset`.
* Contiguous single-character ASCII typing within the same `Insert` session may coalesce into a single `INS` record up to `64` bytes.
* Payload lengths are capped below `256` bytes so the trailing frame's low byte is never `0x00` — this is what keeps backward scans past the `0x00` wrap filler unambiguous. A push onto a full ring evicts the oldest records; a corrupt frame resets the ring.

---

## 4. Typography & Glyph Atlas (`0x3000–0x3fff`)

`edit.rom` embeds one pre-rasterized 1-bit bitmap atlas, generated by the build from the vendored font binary and never hand-authored inline:

| Address | Size | Contents |
| --- | --- | --- |
| `0x3000` | 1,520 B | **Atkinson Hyperlegible Mono:** 95 ASCII glyphs (`0x20–0x7e`) × 16 B (`8×16` cells), emitted as hex literals into `rom/lib/font-atlas.tal` by `make` from the vendored `atkinson-mono-8x16.uf2`. |

The same atlas serves the body, the Acme tag bar, the gutter digits, and the status text. The earlier dual-face table (proportional tag face, Extended Latin pack, Unicode lookup table) is dropped, and the Ceva display-face splash is deferred; `0x3000` onward beyond the mono atlas stays headroom for future packs.

* **Cell rules:** each UTF-8 leading byte advances the column by one `8 px` cell and draws the atlas glyph for its byte value; continuation bytes draw nothing and advance nothing; bytes outside `0x20–0x7e` (control codes, unmapped codepoints) render the blank (space) glyph but still advance one cell.
* **Cursor shapes:** Normal mode draws a solid `8×16` ink block with the glyph under it re-drawn in paper color; Insert mode draws a `2 px` accent bar with a transparent-background blend and the cell's glyph re-drawn over it, so the character stays readable inside the caret.

---

## 5. Varvara 4-Color Palette & Markdown Styling

`edit.rom` renders strictly with Varvara's 4 color indices (`0..3`) configured via `System` (`0x08–0x0d`), ensuring crisp readability on both 4-level e-ink (T-Deck Max) and color screens without anti-aliasing.

| Color Index | Semantic Role | Default Light / E-Ink | Tactical Dark (Night Watch) | UI & Syntax Element Assignment |
| --- | --- | --- | --- | --- |
| **`0` (BG)** | Primary Canvas | `#f4f1ea` | `#0d0f12` | Main document background; unfocused tag bar background. |
| **`1` (FG)** | Primary Ink | `#111111` | `#e6e2d8` | Body text; Normal-mode inverted cursor block; tag bar text; `1 px` tag divider. |
| **`2` (ACCENT)** | Interactive & Structure | `#003399` | `#ffcc00` | `[[wikilinks]]`, `[md](links)`, `http(s)://` URLs; Markdown `#` heading text; `2 px` focused tag bar border; Insert-mode `2 px` vertical caret. |
| **`3` (MUTED)** | Chrome & Syntax Markers | `#8c8880` | `#4a5058` | Dimmed Markdown punctuation (`#`, `*`, `_`, ```, `[[`, `]]`); `~` empty-line markers; Visual selection background fill; tag action verb pill backgrounds. |

The ROM's built-in fallback theme encodes the Light/E-Ink column of this table at Varvara's 4-bit channel precision (`System/r|g|b` = `#f108 #f138 #e198`); a `.theme` file overrides it at startup.

### 5.1 Single-Pass Line Scanner

Each visible line is styled in a single left-to-right pass at render time (zero persistent AST memory):

* Lines starting with `#` render leading `#` markers in `Color 3` and heading text in `Color 2`.
* Inline `[[...]]`, `[...](...)`, and `http://` / `https://` spans render brackets/delimiters in `Color 3` and target text in `Color 2`.
* Inline `*...*`, `_..._`, and ``...`` delimiters render in `Color 3` with enclosed text in `Color 1`.
* Lines beginning with ````` toggle a line-local fenced-code flag for the visible viewport, rendering fence markers in `Color 3`.

---

## 6. Input State Machine & Precedence Table

### 6.1 Hardware & Display Normalization

1. **Display Tier (`sys/tier`):** Determined on startup and `Screen` resize (`#22 DEI2` / `#24 DEI2`):
* `sys/w <= 256` $\rightarrow$ `sys/tier = 0` (Compact / T-Deck Max: 320×240).
* `256 < sys/w <= 360` $\rightarrow$ `sys/tier = 1` (Mobile portrait).
* `sys/w > 360` $\rightarrow$ `sys/tier = 2` (Desktop / tablet landscape).

2. **Row Layout:** Row 0 (the top `16 px`) belongs to the host status strip (composited by the Volvelle host's status ROM in the dual-VM host); the editor leaves it blank. The Acme tag bar renders on Row 1 at `y = 16`, `12 px` tall on `sys/tier = 0` and `16 px` otherwise. `TAG-H` is the total space reserved above the body (`28 px` compact, `32 px` otherwise); body rows are `16 px` tall and the viewport shows $(sys/h − TAG\text{-}H) / 16$ rows — `13` at 320×240.

3. **Line-Number Gutter:** the gutter is one `8 px` cell per decimal digit of the last line number plus one padding cell (two cells minimum). Each body row that begins a line draws its number — absolute in Insert mode, relative to `line/cur` in Normal and Visual modes, and always absolute on the cursor's own row. Body text and the caret shift right by the gutter width.

4. **Soft Wrap:** `view/top` is a logical byte offset that may sit mid-line or mid-wrapped-row. `view-cols = (sys/w − gutter) / 8`; a line occupies $\lceil(\text{codepoints} + 1) / view\text{-}cols\rceil$ wrapped rows, the `+1` reserving the end-of-line caret position. A wrapped sub-row maps to its byte offset by walking codepoints to column `sub × view-cols`, clamped to the line end. After every motion and edit, viewport-follow scrolls so the caret's wrapped row stays inside the viewport (parked at the top or bottom edge when it leaves); the mouse wheel scrolls ±3 wrapped rows without moving the cursor (§6.2 rule 10).


5. **T-Deck Max Key Normalization (`Controller` `0x80`):**
* `Ctrl+[` (`0x1b`), physical `Esc` (`0x1b`), and `Sym+Q` normalize to `KEY_ESC` (`0x1b`).
* `Alt+Enter` and `Sym+Enter` normalize to `KEY_PLUMB` (`0x1d`).



### 6.2 Pointer & Touch Precedence (`Mouse` `0x90` & `Screen` `0x20`)

Evaluated top-to-bottom; the first matching rule consumes the event:

| Priority | Trigger | Target | Action & State Transition |
| --- | --- | --- | --- |
| **1** | `Mouse/state` `0x01 -> 0x03` (Left held + Middle tap) | Body / Tag | **Acme Cut Chord:** Set `ptr/gesture = CHORD_LOCK`; copy selection to `.snarf` and delete. |
| **2** | `Mouse/state` `0x01 -> 0x05` (Left held + Right tap) | Body / Tag | **Acme Paste Chord:** Set `ptr/gesture = CHORD_LOCK`; replace selection or insert from `.snarf`. |
| **3** | `Mouse/state` `0x00 -> 0x02` (Middle-Click) | Tag / Body | **Acme Execute:** Execute token under `(x, y)` (or active selection) via command parser. |
| **4** | `Mouse/state` `0x00 -> 0x04` (Right-Click) | Body / Tag | **Acme Plumb:** Emit link/token under `(x, y)` to `/sys/plumb`. |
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
| **3** | `Tag` (`Insert`) | `KEY_PLUMB` (`0x1d`) | Plumb token under `tag/cur` to `/sys/plumb`. |
| **4** | `Body` (`Insert`) | UTF-8 char / `Enter` / `Tab` | `gap-ins` at `buf/gap-s` (Enter normalizes `0x0d` to `\n` so the line index stays consistent); set `ed/dirty |= 0x03`. |
| **5** | `Body` (`Insert`) | `Backspace` (`0x08`) / `Delete` (`0x7f`) | Atomic UTF-8 `gap-bs` / `gap-del`; set `ed/dirty |= 0x03`. |
| **6** | `Body` (`Normal`/`Visual`) | `1`–`9` (or `0` if `ed/count > 0`) | `ed/count = ed/count * 10 + digit`. |
| **7** | `Body` (`Normal`) | `:` | Set `ed/focus = Tag`, `ed/mode = Insert`; append ` :` to tag bar if absent and place `tag/cur` at end. |
| **8** | `Body` (`Normal`) | `i`, `a`, `I`, `A`, `o`, `O` | Position gap buffer (`a` steps 1 UTF-8 char right, `o`/`O` inserts `\n`) and enter `Insert` (`0x01`). |
| **9** | `Body` (`Normal`) | `v`, `V` | Set `sel/anchor = buf/gap-s - buf/base`; enter `Visual` (`0x02`) or `Visual-Line` (`0x03`). |
| **10** | `Body` (`Normal`) | `d`, `c`, `y`, `g` | If `ed/op == 0`, set `ed/op = key`. If `ed/op == key` (`dd`, `cc`, `yy`, `gg`), execute linewise op or jump to offset `0`. |
| **11** | `Body` (`Normal`) | `Enter` or `KEY_PLUMB` | If cursor is inside `[[...]]`, `[...](...)`, or URL, emit to `/sys/plumb`; else move down 1 line. |
| **12** | `Body` (`Normal`/`Visual`) | `h`, `j`, `k`, `l`, `w`, `b`, `e`, `0`, `$`, `G`, `/` | Execute motion `max(1, ed/count)` times; if `ed/op != 0`, apply operator across `[start, end)` and reset `ed/op = 0`, `ed/count = 0`. |
| **13** | `Body` (`Visual`/`Visual-Line`) | `d`, `x`, `c`, `y`, `p`, `KEY_PLUMB` | Execute action over `[min(anchor, cur), max(anchor, cur))`, clear selection, and return to `Normal`. |
| **14** | `Body` (`Normal`) | `u`, `p`, `P`, `x`, `X` | `u`: pop `0x4000` undo ring; `p`/`P`: paste `.snarf`; `x`/`X`: delete UTF-8 char under/before cursor. |

---

## 7. Host Protocols, Clipboard & `$VISUAL` Contract

### 7.1 Startup & `$VISUAL` Exit Codes

1. **File Argument (`Console` `0x10`):** On startup, `edit.rom` reads command-line argument bytes from `Console/read` (`0x12`) into `0x5100` (Path Buffer) and loads the file via `File` (`0xa0`).
2. **`$VISUAL` Temp Detection:** If the path in `0x5100` contains `/tmp/`, `/var/tmp/`, `/dev/shm/`, or ends with `COMMIT_EDITMSG`, `ed/flags |= 0x01` is set and the default Acme tag bar initializes to:
```text
Put Exit | Abort | Undo

```


Otherwise, the standard tag bar initializes to:
```text
Put Undo Search Plumb Exit

```


3. **Termination (`System/state` `0x0f`):**
* `Exit` (when clean), `Put Exit`, `:wq`, or `:q` (when clean) writes `#80` to `0x0f` (POSIX exit status `0`).
* `Abort` or `:q!` writes `#01` to `0x0f` (POSIX exit status `1`, signaling `git` / `pass` / `crontab` to abort).
* `Exit` or `:q` when `ed/dirty & 0x01` is set writes `Unsaved! Use Abort or Put` to the tag bar and refuses to exit.



### 7.2 Clipboard (`.snarf`)

Copy, cut, and paste read and write UTF-8 plaintext to `.snarf` in the current working directory (or `/sys/snarf` when mounted by the Volvelle host), capped at `4096` bytes. Writes go straight from RAM — the File device reads memory directly, so no staging buffer is required. Paste reads `.snarf` into the gap's free space at `buf/gap-s` (the insert position already is `gap-s`), adopts the bytes with `gs += n`, and logs one `INS` undo record per `≤ 512`-byte slice. The baseline copy/cut/paste commands operate on the caret's line (newline excluded; cut takes the trailing newline); the §6.3 rule 13 selection-based behavior applies over an active Visual selection. Success and failure surface as tag-bar status text (`[ SNARFED ]`, `[ SNARF FAIL ]`).

### 7.3 Outbound Plumbing (`/sys/plumb`)

When a link or selection is plumbed, `edit.rom` formats a single newline-terminated UTF-8 line in `0x5200` (max `511` bytes + `\n`) and writes it to `/sys/plumb`:

```text
<verb> <src_path>:<line> <target>\n

```

* `<verb>`: `open` (when target is `[[wikilink]]`, `[md](link)`, URL, or `path:line`) or `search` (when target is a plain-text selection or cursor word).
* `<src_path>:<line>`: Path from `0x5100` (`-` if unnamed) and 1-based `line/cur + 1`.
* `<target>`: Extracted link target or selected query string.

After writing to `/sys/plumb`, `edit.rom` sets `sys/poll = 1` for the next `30` frames (`500 ms`) so any immediate host response on `/sys/edit/ctl` is applied without perceptible latency.

### 7.4 Inbound Control (`/sys/edit/ctl`)

During idle operation, `edit.rom` polls `/sys/edit/ctl` every `15` frames (`250 ms`; the Console front-end drains it on input events and wake bytes instead, §9.6). If non-empty, it reads up to `512` bytes into `0x5200`, executes the first `\n`-terminated command, and truncates `/sys/edit/ctl` to `0` bytes:

| Control Command | Behavior |
| --- | --- |
| `open <abs_path> [line]\n` | If `ed/dirty & 0x01` is clear, loads `<abs_path>` into `0x5100` and the gap buffer, jumps to optional 1-based `line`, and resets `undo/head = undo/tail = 0`. If dirty, displays `Unsaved! Put before open` in tag bar. |
| `goto <line> [col]\n` | Moves gap buffer to 1-based `line` and optional 1-based `col`, centering `view/top`. |
| `reload\n` | Reloads `0x5100` from disk if `ed/dirty & 0x01` is clear; otherwise appends ` [DiskChanged]` to tag bar. |
| `status <message>\n` | Displays `<message>` at the right edge of the tag bar until the next input event. |

---

## 8. Conformance & TAP Verification

A conformant `90K` implementation must pass headless TAP tests (`uxncli`) verifying:

1. **Gap Buffer & UTF-8 Invariants:** Inserting, moving across, backspacing, and forward-deleting 1-, 2-, 3-, and 4-byte UTF-8 sequences (`ä`, `—`, `🚀`) leaves valid UTF-8 boundaries and exact byte lengths.
2. **Undo Ring Round-Trip:** Performing mixed `INS` and `DEL` edits followed by `u` restores exact buffer bytes and cursor offset.
3. **Plumb Wire Formatting:** Triggering `KEY_PLUMB` inside `[[note#sec]]` emits `open <path>:<line> [[note#sec]]\n` to `/sys/plumb`.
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
| `0x1d` | `KEY_PLUMB` |
| `0x00` | Wake: drain `/sys/edit/ctl` (§9.6), repaint if dirty; no key event |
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

* `/sys/edit/ctl` (§7.4) is drained immediately after every input event and every wake byte (`0x00`), replacing the 15-frame countdown.
* The NUL wake byte (the utility profile's optional wake signal) lets a host push `status`, `open`, `goto`, and `reload` commands without user input.
* `ptr/hold` does not advance; the 400 ms long-press (§6.2 rule 7) never fires.

### 9.7 Text Rendering & Styling

* Rows are emitted as UTF-8 through `Console/write`, one byte per `DEO`; each codepoint occupies one cell of column accounting, matching §4. Every emitted row ends `CR LF`; the ROM never relies on host output post-processing.
* Control bytes and unmapped codepoints render as a single blank cell. Non-control codepoints are emitted as raw UTF-8 — the terminal's own font covers far more than the atlas. Codepoints a terminal renders double-width cause column drift until the next full repaint (§9.2.4); the ROM's cell accounting stays 1 cell per codepoint.
* SGR styling maps the §5 palette: ink (color 1) = default foreground; muted (color 3) = faint (`ESC[2m`); accent (color 2) = bold (`ESC[1m`); the Normal-mode cursor and Visual selection = reverse video (`ESC[7m`); the Insert-mode caret parks the terminal's hardware cursor on the cell, so the terminal's own block/beam style shows it. Every styled span resets with `ESC[0m`.

