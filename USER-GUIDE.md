# edit.rom user guide

edit.rom is a modal text editor for the [Varvara computer](https://wiki.xxiivv.com/site/varvara.html), written in [uxntal](https://wiki.xxiivv.com/site/uxntal.html). It pairs vim's modal editing with Acme's command tags, plumbing and mouse chords, and renders markdown with a single-pass scanner. One binary serves two front-ends: a graphical one for hosts with a `Screen` device (T-Deck Max, desktop emulators) and a terminal one for hosts that only offer a `Console` device (`uxncli` over ssh, serial consoles, pipes). This guide describes the shipped behavior; the pinned reference for every rule is `SPEC.md`.

## Running it

The ROM loads a file from its console arguments (the path is the first argument; anything after it is a deep link, below):

    uxn2 rom/edit.rom ~/notes/index.md

With a `Screen` device present (a desktop emulator or the T-Deck) the graphical front-end runs; with `Screen/width = 0` the terminal front-end runs. The Volvelle host `volvelle-cli` drives the terminal front-end under a real tty and replies to the ROM's size probe with the pane geometry:

    volvelle-cli rom/edit.rom ~/notes/index.md

Either front-end exits with a status code: a clean exit (`Exit`, `:q`, `:wq`) is `0`, an abort (`:q!`, `Abort`) is `1` — the contract `$VISUAL`-style callers such as `git` rely on.

## The screen

The editor owns the whole canvas and the bars live at the bottom, vim-style. The body — your text, soft-wrapped, with a line-number gutter (absolute numbers while typing, relative to the cursor otherwise) — fills the window from the top. Below it sits the filename bar: the Acme tag bar, showing the file path as context and doubling as the command line when you summon it. At the very bottom is the menubar, showing the active category's commands as words you can click or reach with Alt+letter.

A transient status message ("Unsaved! Use Abort or Put", "[ SNARFED ]", "[ NO PLUMB ]") appears at the tag bar's right edge and clears on the next change.

## Modes

The editor is modal. Normal mode is the resting state: motions and edits, one key per action. Press `i` to insert at the cursor, `a` after it, `I` at the line's first column, `A` at the line end, `o` to open a line below, `O` above. `ESC` returns to Normal from anywhere — it also clears a pending count, a pending operator and any selection.

Two visual modes select text: `v` anchors the selection at the cursor (character-wise), `V` selects whole lines. Motions extend the selection; `ESC` (or `v`/`V` again) collapses it. While a selection is active the spanning text renders in video-inverted colors.

## Normal mode

Motions move the cursor: `h` and `l` step one codepoint (UTF-8-aware — a `🚀` is one cell), `j` and `k` step one wrapped row, `Enter` steps one line down. `0` homes the caret to the line start, `$` to the end, `gg` (or `0` when no count is pending) jumps to the buffer start, `G` to the end. A numeric count before a motion repeats it: `5j` steps five rows.

Edits: `x` deletes the codepoint under the cursor, `X` the one before it. The `d` operator arms a linewise delete — `dd` deletes `count` lines (the newline included, with the cursor stepping back onto the previous line at buffer end), `D` deletes from the cursor to the line end without the newline. `u` undoes the last edit; the undo ring coalesces contiguous single-character inserts so a burst of typing is one undo step.

`:` opens the command line (below).

## Insert mode

Typing inserts UTF-8 directly at the cursor; `Enter` breaks the line, `Backspace`/`Delete` remove a codepoint at a time across the UTF-8 boundaries. When the caret reaches the screen edge the viewport follows; in the terminal front-end the hardware cursor parks on the cell, so the terminal's own block/beam cursor shows the position.

## Visual selection

With `v` or `V` active, the motions extend the selection and the acting keys work over it: `d` or `x` cuts the span (staged through the clipboard, one undo record), `c` cuts and inserts, `y` yanks to `.snarf` without deleting, `p` pastes over it. The span is the sorted range between the anchor and the caret; Visual-Line rounds it out to whole lines including the trailing newline. The plumb chord also works on a selection — the selected text becomes the plumb payload.

## The command line and Acme verbs

Press `:` to summon the ex command line: the editor appends ` :` to the filename bar and focuses it in insert mode. Type an ex command and press `Enter` to execute it; executed commands lift out of the bar, restoring the bare filename, so the next `:` starts clean. The verbs:

| Command | Action |
| :--- | :--- |
| `:w` | save |
| `:wq` | save and exit |
| `:q` | exit when the buffer is clean |
| `:q!` | abort — exit without saving |

`Exit` on a dirty buffer refuses with the "Unsaved! Use Abort or Put" status; `Put` saves and clears the flag.

The filename bar is also a plain Acme tag: tap it and type, `|`-separate commands, and run the word under the cursor as a command (the Acme execute — a middle-click in the GUI, a 400 ms long-press on the touch screen, or the token under `tag/cur` when focus is on the bar). In `$VISUAL` sessions (`/tmp/`, `/var/tmp/`, `/dev/shm/` or `COMMIT_EDITMSG`) the bar carries the `Put Exit | Abort | Undo` layout so the blocking caller's contract reads at a glance.

## Menubar

The bottom menubar shows the active category's verbs: `Edit` for body focus (`Undo Copy Cut Paste Screen Invert Plumb`), `File` when the tag bar has focus (`Put Exit Abort`). Reach them with Alt+letter (`Alt+E` exits, `Alt+A` aborts, `Ctrl+S`/`Alt+S` puts), by tapping a word (the SGR mouse in the terminal), with the softkeys on the T-Deck, or by the manifest scan that dedupes `Ctrl+letter` and `Alt+letter` into the same vocabulary.

`Ctrl+Z` (or `Undo`) undoes; `Invert` flips the theme's Day/Night polarity — the user `.theme` (six raw palette bytes in the ROM's working root) owns its classified side and the HIG built-ins serve the other.

## Clipboard

Copy, cut and paste read and write UTF-8 plaintext to `.snarf` in the working directory (the Volvelle host bridges it to the system clipboard; on bare emulators it is an ordinary file), capped at 4096 bytes. The baseline commands act on the caret's line — the cut takes the trailing newline — and an active Visual selection overrides them with the span. Success and failure toast in the status.

## Plumbing

Plumb sends a token to `sys/plumb`, the platform's URL-scheme sink: the caret's or the pointer's token becomes a `to:`/`path:`/`line:`/`col:` message (the token as the body). Reach it with `Alt+P`, the right-click chord in the GUI, the `Ctrl+]`-style control byte in the terminal, or a Normal-mode `Enter`/tap over a `[[wiki link]]`, a `[markdown](link)` or a bare URL. When `sys/plumb` is absent the editor toasts `[ NO PLUMB ]` and stays standalone — nothing queues, nothing blocks.

## Deep links and state recovery

Deep links open the editor straight at content. Through the arguments, after the path: `+<N>` places the caret at byte offset N, `+<L>:<C>` at line L column C, `p<N>` selects a page. The `open` file form — a flat `key: value` request the host writes into the ROM's working root — carries the same keys (`path`, `cursor`, `line`/`col`) and is consumed and deleted on the wake pass; the request wins over state restoration for the opened content.

Session state rides `edit.state` in the working root: the journal restores the caret and scroll of the file that owns it, so an interrupted session reopens where it left. A host pushing an `open` request or a NUL wake byte (the console's event-driven signal) applies it without user input.

## Directories

Open the editor on a directory and it shows a listing: one row per entry with the size and the name, `/` marking subdirectories. The listing is read-only — typing, deletes, paste and undo refuse with a `[ READ ONLY ]` toast (the mode stays Normal), and `Put` refuses the same way, since a listing cannot be saved back to a directory. Nothing is lost by wandering: `Exit` always works, and motions, `Enter`, `G`, counts and the `:` command line behave as usual.

Plumb opens the row you are on: `Alt+P`, the right-click, the Button B chord or plain `Enter` over an entry sends it to a new editor opened on `directory/entry`. A subdirectory row opens another listing — this is how you walk the tree.

## The terminal front-end

The console front-end assumes raw-mode input and paints every row itself with UTF-8 and SGR styling: ink is the default foreground, muted is faint, accent is bold, the Normal cursor and Visual selection are reverse video, and the Insert caret parks the terminal's hardware cursor. Rows end with `CR LF`, one cell per codepoint — a terminal that renders some codepoints double-width causes column drift until the next full repaint.

The decoder maps the terminal's control sequences onto the same events the hardware devices produce: arrows move (`h/j/k/l` equivalents), `Home` homes, `End` goes to the line end, `PageUp`/`PageDown` move a viewport at a time, the forward-delete key deletes forward, control bytes (`0x01`–`0x1a` and friends) arrive as Ctrl chords, and `ESC ESC` is harmless. No Alt chords exist in console mode — a lone `ESC` cannot be distinguished from a Meta prefix without a timer — so those actions stay reachable through the tag bar and the Ctrl variants. Terminals do not report resizes: `Ctrl+L` re-emits the size probe and repaints, which also corrects any wide-character drift. On every exit the ROM restores the terminal: mouse tracking off, cursor on, alternate screen left.

## Keyboard reference

| Key | Normal | Insert | Visual |
| :--- | :--- | :--- | :--- |
| `h j k l` | step left / row / right | — | extends the selection |
| `Enter` | one line down | new line | — |
| `0` / `$` | line start / end | — | extends |
| `gg` / `G` | buffer start / end | — | extends |
| `1`–`9` | motion count | — | motion count |
| `i a I A o O` | enter Insert | — | — |
| `x` / `X` | delete at / before cursor | — | cut selection |
| `dd` / `D` | delete lines / to EOL | — | — |
| `d` `c` `y` `p` | arm `d`; others — | — | cut / cut+insert / yank / paste |
| `u` | undo | — | — |
| `v` / `V` | char / line selection | — | leaves the mode |
| `:` | command line | — | — |
| `ESC` | clear count/op/selection | back to Normal | back to Normal |
| `Ctrl+Z` `Ctrl+C` `Ctrl+X` `Ctrl+V` | undo, copy, cut, paste (line-based) | same | span over the selection |
| `Ctrl+S` / `Alt+S` | save (Put) | same | same |
| `Alt+E` `Alt+A` | exit / abort | same | same |
| `Alt+T` | cycle the font zoom: Standard → Compact → Large → Standard | — | — |
| `Alt+P` | plumb | — | plumb the selection |
| `Ctrl+L` | (terminal) re-probe the size, repaint | — | — |

The `Screen`-only pointer vocabulary: middle-click runs the token under the cell (Acme Execute), right-click plumbs it, holding the left button drags a selection, a left+middle chord cuts and a left+right chord pastes, and a 400 ms hold runs the execute with the token box inverted.
