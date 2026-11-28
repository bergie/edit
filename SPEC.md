# Volvelle Text Editor Specification (`edit.rom`)
* **Version:** `100K` (Kelvin Versioning — initial implementation baseline)
* **License:** Specification CC0-1.0; Reference ROM EUPL-1.2
* **Target VM:** Uxn / Varvara (64 KB RAM, 2-bit 4-color display, `Console`, `Screen`, `Controller`, `Mouse`, `File` devices)
* **Target Hardware:** LilyGO T-Deck Max (320×240 e-ink, `TCA8418` matrix keyboard, capacitive touchscreen), Mobile Touchscreen (Android/Termux, Web PWA), Desktop (macOS/Linux with hardware keyboard and 3-button pointer)

---

## 1. Overview & Design Principles

`edit.rom` is a self-contained Uxn/Varvara text editor designed for the Volvelle permacomputing environment. It unifies three interaction paradigms inside a 64 KB address space without external VM dependencies:

1. **Modal Keyboard Editing (Vim-compatible):** Fast `Normal`, `Insert`, `Visual`, and `Visual-Line` editing when a physical keyboard is attached (T-Deck Max, laptop, desktop).
2. **Editable Command Tag Bar (Plan 9 Acme-inspired):** A top editable command bar populated with actionable verbs (`Put`, `Undo`, `Search`, `Plumb`, `Exit`) and arbitrary `:ex` commands, executable via desktop middle-click, touch long-press (400 ms), or `Enter`.
3. **Hypertext Plumbing & `$VISUAL` Contract:** Link-following (`[[wikilinks]]`, `[md](links)`, URLs, `file:line`) delegates path resolution, note creation, and live collaboration (`y-reticulum` / RRCP) to the host sidecar via `/sys/plumb` and `/sys/edit/ctl`, while honoring standard Unix `$VISUAL` blocking and exit-code semantics.

---

## 2. Memory Architecture (`0x0000–0xffff`)

All multi-byte values in zero-page and main memory are stored in **big-endian** byte order, matching Uxn's `DEI2`/`DEO2`/`LDA2`/`STA2` instructions.

### 2.1 Zero-Page Register Map (`0x0000–0x00ff`, 256 Bytes)

| Address | Size | Symbol | Description |
| :--- | :--- | :--- | :--- |
| `0x00–0x01` | 2 B | `buf/base` | Start address of gap buffer arena (`0x5400`). |
| `0x02–0x03` | 2 B | `buf/gap-s` | Gap start pointer (inclusive; equals `buf/base + cursor_byte_offset`). |
| `0x04–0x05` | 2 B | `buf/gap-e` | Gap end pointer (exclusive; first post-gap byte). |
| `0x06–0x07` | 2 B | `buf/end` | Exclusive upper bound of gap buffer (`0xfffe` sentinel avoids 16-bit wrap). |
| `0x08–0x09` | 2 B | `sel/anchor` | Logical byte offset of selection start (`0xffff` = no active selection). |
| `0x0a–0x0b` | 2 B | `view/top` | Logical byte offset of the first character on the top visible line. |
| `0x0c–0x0d` | 2 B | `view/row` | Cursor screen row (`0` to `visible_rows - 1`). |
| `0x0e–0x0f` | 2 B | `view/col` | Cursor screen column (`0` to `visible_cols - 1`). |
| `0x10` | 1 B | `ed/mode` | `0x00` Normal, `0x01` Insert, `0x02` Visual (Char), `0x03` Visual-Line. |
| `0x11` | 1 B | `ed/focus` | `0x00` Body buffer, `0x01` Top Acme tag bar. |
| `0x12` | 1 B | `ed/dirty` | Bitmask: `0x01` unsaved edits, `0x02` screen dirty, `0x04` full layout reflow. |
| `0x13` | 1 B | `ed/flags` | Bitmask: `0x01` `$VISUAL` temp mode, `0x02` collab active, `0x04` read-only. |
| `0x14–0x15` | 2 B | `ed/count` | Numeric motion multiplier prefix (`0` = unset, treated as `1`). |
| `0x16` | 1 B | `ed/op` | Pending operator (`0x00` none, `'d'`, `'c'`, `'y'`, `'g'`). |
| `0x17` | 1 B | `ed/reg` | Active register (`'"'` default internal, `'+'` `.snarf` file). |
| `0x18–0x19` | 2 B | `ptr/down-x` | X coordinate at pointer-down (`Mouse/state` `0x00 -> non-zero`). |
| `0x1a–0x1b` | 2 B | `ptr/down-y` | Y coordinate at pointer-down. |
| `0x1c` | 1 B | `ptr/prev` | Previous `Mouse/state` bitmask for edge and chord detection. |
| `0x1d` | 1 B | `ptr/hold` | Frame counter at 60 Hz (`0–255`); fires synthetic Middle-Click at `24` (`0x18`). |
| `0x1e–0x1f` | 2 B | `tag/len` | Byte length of string in Acme tag bar (`0–255`). |
| `0x20–0x21` | 2 B | `tag/cur` | Caret byte offset within Acme tag bar (`0..tag/len`). |
| `0x22–0x23` | 2 B | `line/cnt` | Number of valid entries in `line-idx` (`0..1024`). |
| `0x24–0x25` | 2 B | `line/cur` | Current 0-based line number of the body cursor. |
| `0x26–0x27` | 2 B | `undo/head` | Write offset into `0x4000` undo ring (`0x0000..0x07ff`). |
| `0x28–0x29` | 2 B | `undo/tail` | Oldest valid record offset in `0x4000` undo ring (`0x0000..0x07ff`). |
| `0x2a–0x2b` | 2 B | `sys/w` | Cached `Screen/width` (`#22 DEI2`). |
| `0x2c–0x2d` | 2 B | `sys/h` | Cached `Screen/height` (`#24 DEI2`). |
| `0x2e` | 1 B | `sys/tier` | Display breakpoint: `0` compact (`<=360px`, T-Deck), `1` mobile, `2` desktop. |
| `0x2f` | 1 B | `sys/poll` | Countdown timer (in frames) for polling `/sys/edit/ctl`. |
| `0x30–0x3f` | 16 B | `tmp/0..f` | Leaf-routine scratch registers (not preserved across `JSR2`). |
| `0x40` | 1 B | `ptr/gesture` | `0x00` IDLE, `0x01` DOWN_PENDING, `0x02` DRAG_SELECT, `0x03` LONG_FIRED, `0x04` CHORD_LOCK. |
| `0x41` | 1 B | `ed/saved-mode` | Body `ed/mode` preserved while `ed/focus == 0x01` (Tag). |
| `0x42–0xff` | 190 B | `reserved` | Reserved for search pattern buffer (`64 B`) and future peer cursor table (`32 B`). |

### 2.2 Main Memory Map (`0x0100–0xffff`)

| Address Range | Size | Region Name | Contents & Purpose |
| :--- | :--- | :--- | :--- |
| `0x0100–0x2fff` | 12,032 B | **ROM Code** | Reset vector, device handlers, input router, gap buffer, renderer, and plumbing I/O. |
| `0x3000–0x3fff` | 4,096 B | **Glyph Atlas** | Embedded 1-bit bitmap fonts and UTF-8 lookup table (see Section 4). |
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

### 3.3 Undo Ring Record Format (`0x4000–0x47ff`)
Each undo entry is doubly length-framed to allow backward scanning from `undo/head`:

```text
[type: 1B] [logical_offset: 2B] [payload_len: 2B] [bytes: payload_len B] [payload_len: 2B]

```

* `type = 0x01` (`INS`): Bytes were inserted at `logical_offset`; undo deletes `payload_len` bytes at `logical_offset`.
* `type = 0x02` (`DEL`): Bytes were deleted at `logical_offset`; undo inserts `bytes` at `logical_offset`.
* Contiguous single-character ASCII typing within the same `Insert` session may coalesce into a single `INS` record up to `64` bytes.

---

## 4. Typography & 4 KB Glyph Atlas (`0x3000–0x3fff`)

`edit.rom` embeds pre-rasterized 1-bit (`1 B` per row, `8 px` wide) bitmap glyphs in `0x3000–0x3fff`:

| Address | Size | Contents |
| --- | --- | --- |
| `0x3000–0x35ff` | 1,536 B | **Atkinson Hyperlegible Mono (Body):** 96 ASCII glyphs (`0x20–0x7f`) × 16 B (`8×16` cells). |
| `0x3600–0x3bff` | 1,536 B | **Atkinson Hyperlegible Sans (Tag/UI):** 96 ASCII glyphs (`0x20–0x7f`) × 16 B (`8×16` cells; rendered at `8×12` stride on `sys/tier == 0`). |
| `0x3c00–0x3eff` | 768 B | **Extended Latin & Punctuation Pack:** 48 curated glyphs × 16 B (`Ä Ö Å Ø Æ Ü ä ö å ø æ ü ß é è ê ñ ç – — ‘ ’ “ ” • … × ÷ ° ± ← → ↑ ↓ ✓ ✗`). |
| `0x3f00–0x3f8f` | 144 B | **Unicode Lookup Table:** 48 sorted entries × 3 B (`[codepoint_hi:1B][codepoint_lo:1B][slot_0_to_47:1B]`). |
| `0x3f90–0x3fff` | 112 B | **Fallback & UI Sprites:** `0x3f90` = `□` unmapped codepoint box (`16 B`), plus cursor and pill-endcap sprites. |

* **Display Face (`c-base Ceva`):** Ceva is not stored in `0x3000–0x3fff`. If `/sys/fonts/ceva-16.uf2` is present on startup, `edit.rom` streams needed title glyphs transiently into `0x5200` (I/O staging) to draw the splash screen, then reclaims `0x5200` for plumbing and `.snarf` I/O.
* **Column Advance:** During rendering, each UTF-8 leading byte advances `view/col` by `1` cell (`8 px`).

---

## 5. Varvara 4-Color Palette & Markdown Styling

`edit.rom` renders strictly with Varvara's 4 color indices (`0..3`) configured via `System` (`0x08–0x0d`), ensuring crisp readability on both 4-level e-ink (T-Deck Max) and color screens without anti-aliasing.

| Color Index | Semantic Role | Default Light / E-Ink | Tactical Dark (Night Watch) | UI & Syntax Element Assignment |
| --- | --- | --- | --- | --- |
| **`0` (BG)** | Primary Canvas | `#f4f1ea` | `#0d0f12` | Main document background; unfocused tag bar background. |
| **`1` (FG)** | Primary Ink | `#111111` | `#e6e2d8` | Body text; Normal-mode inverted cursor block; tag bar text; `1 px` tag divider. |
| **`2` (ACCENT)** | Interactive & Structure | `#003399` | `#ffcc00` | `[[wikilinks]]`, `[md](links)`, `http(s)://` URLs; Markdown `#` heading text; `2 px` focused tag bar border; Insert-mode `2 px` vertical caret. |
| **`3` (MUTED)** | Chrome & Syntax Markers | `#8c8880` | `#4a5058` | Dimmed Markdown punctuation (`#`, `*`, `_`, ```, `[[`, `]]`); `~` empty-line markers; Visual selection background fill; tag action verb pill backgrounds. |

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
* `sys/w <= 360` $\rightarrow$ `sys/tier = 0` (Compact / T-Deck Max: 40 cols × 13 body rows + 1 tag row).
* `360 < sys/w <= 720` $\rightarrow$ `sys/tier = 1` (Mobile portrait).
* `sys/w > 720` $\rightarrow$ `sys/tier = 2` (Desktop / tablet landscape).


2. **T-Deck Max Key Normalization (`Controller` `0x80`):**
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

### 6.3 Keyboard Precedence (`Controller` `0x80`)

| Priority | Focus / Mode | Key | Action & State Transition |
| --- | --- | --- | --- |
| **1** | Any | `KEY_ESC` (`0x1b`) | Clear `ed/count`, `ed/op`, and `sel/anchor = 0xffff`; set `ed/focus = Body` (`0x00`), `ed/mode = Normal` (`0x00`). |
| **2** | `Tag` (`Insert`) | `Enter` (`0x0d`) | Execute command segment containing `tag/cur` (bounded by `|` or line ends); return `ed/focus = Body`, `ed/mode = Normal`. |
| **3** | `Tag` (`Insert`) | `KEY_PLUMB` (`0x1d`) | Plumb token under `tag/cur` to `/sys/plumb`. |
| **4** | `Body` (`Insert`) | UTF-8 char / `Enter` / `Tab` | `gap-ins` at `buf/gap-s`; set `ed/dirty |= 0x03`. |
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

Yanking (`y`), cutting (`d`/`c` or Acme Cut chord), and pasting (`p`/`P` or Acme Paste chord) read and write UTF-8 plaintext via `.snarf` in the current working directory (or `/sys/snarf` when mounted by the Volvelle host) using `512 B` chunks staged through `0x5200`.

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

During idle operation, `edit.rom` polls `/sys/edit/ctl` every `15` frames (`250 ms`). If non-empty, it reads up to `512` bytes into `0x5200`, executes the first `\n`-terminated command, and truncates `/sys/edit/ctl` to `0` bytes:

| Control Command | Behavior |
| --- | --- |
| `open <abs_path> [line]\n` | If `ed/dirty & 0x01` is clear, loads `<abs_path>` into `0x5100` and the gap buffer, jumps to optional 1-based `line`, and resets `undo/head = undo/tail = 0`. If dirty, displays `Unsaved! Put before open` in tag bar. |
| `goto <line> [col]\n` | Moves gap buffer to 1-based `line` and optional 1-based `col`, centering `view/top`. |
| `reload\n` | Reloads `0x5100` from disk if `ed/dirty & 0x01` is clear; otherwise appends ` [DiskChanged]` to tag bar. |
| `status <message>\n` | Displays `<message>` at the right edge of the tag bar until the next input event. |

---

## 8. `v0.1` (`100K`) Conformance & TAP Verification

A conformant `100K` implementation must pass headless TAP tests (`uxncli`) verifying:

1. **Gap Buffer & UTF-8 Invariants:** Inserting, moving across, backspacing, and forward-deleting 1-, 2-, 3-, and 4-byte UTF-8 sequences (`ä`, `—`, `🚀`) leaves valid UTF-8 boundaries and exact byte lengths.
2. **Undo Ring Round-Trip:** Performing mixed `INS` and `DEL` edits followed by `u` restores exact buffer bytes and cursor offset.
3. **Plumb Wire Formatting:** Triggering `KEY_PLUMB` inside `[[note#sec]]` emits `open <path>:<line> [[note#sec]]\n` to `/sys/plumb`.
4. **`$VISUAL` Exit Semantics:** Invoking `:q!` writes `#01` to `System/state` (`0x0f`); invoking `:wq` writes the file and writes `#80` to `0x0f`.

