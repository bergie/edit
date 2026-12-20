# edit.rom user guide

This guide describes how to use `edit.rom`. It covers both front-ends, all modes, and the host contracts that you meet as a user. The pinned reference for every rule is `SPEC.md`.

`edit.rom` is a modal text editor for the [Varvara computer](https://wiki.xxiivv.com/site/varvara.html), written in [uxntal](https://wiki.xxiivv.com/site/uxntal.html). The design pairs the modal editing of vim with the command tags, plumb messages and mouse chords of Acme. The renderer draws markdown with a single-pass scanner.

One binary serves two front-ends. The graphical front-end runs on hosts with a `Screen` device (T-Deck Max, desktop emulators). The terminal front-end runs on hosts with only a `Console` device (`uxncli` over ssh, serial consoles, pipes).

## Terms

- **Plumb**: the platform message that hands a token to the host. The host opens the target content.
- **Tag bar**: the editable Acme bar that shows the file path and carries commands.
- **Snarf**: the `.snarf` file in the working directory. The editor uses it as the clipboard.
- **Deep link**: an argument or a request file that opens the editor at a position in the content.
- **Execute**: the Acme action that runs the token under the pointer as a command.
- **Toast**: the transient status message at the right edge of the tag bar.

## Run the editor

The ROM loads a file from its console arguments. The path is the first argument. The arguments after the path are deep links (see "Deep links and state recovery"). Run it like this:

    uxn2 rom/edit.rom ~/notes/index.md

With a `Screen` device present (a desktop emulator or the T-Deck), the graphical front-end runs. With `Screen/width = 0`, the terminal front-end runs. The Volvelle host `volvelle-cli` drives the terminal front-end under a real terminal. It replies to the ROM's size probe with the pane geometry:

    volvelle-cli rom/edit.rom ~/notes/index.md

Either front-end exits with a status code. A clean exit (`Exit`, `:q`, `:wq`) gives `0`. An abort (`:q!`, `Abort`) gives `1`. Callers such as `git` rely on this `$VISUAL` contract.

## The screen

The editor owns the whole canvas. The bars sit at the bottom, as in vim. The body fills the window from the top.

The body shows your text with soft wrap and a line-number gutter. The gutter shows absolute numbers while you type. It shows numbers relative to the cursor otherwise.

Below the body sits the filename bar. The filename bar is the Acme tag bar. It shows the file path as context. It becomes the command line when you summon it.

At the very bottom is the menubar. The menubar shows the commands of the active category as words. You can click a word or reach it with Alt+letter.

A toast appears at the right edge of the tag bar (for example "Unsaved! Use Abort or Put" or "[ SNARFED ]"). The toast clears on the next change.

## Modes

The editor is modal. Normal mode is the resting state. Each key gives one motion or one edit.

Press `i` to insert at the cursor. Press `a` to insert after it. Press `I` at the first column of the line. Press `A` at the line end. Press `o` to open a line below. Press `O` to open a line above.

`ESC` returns to Normal from any mode. It also clears a pending count, a pending operator and any selection.

Two visual modes select text. `v` anchors the selection at the cursor, one codepoint wide. `V` selects whole lines. Motions extend the selection. `ESC` collapses it. A second press of `v` or `V` also collapses it.

While a selection is active, the editor renders the selected text in video-inverted colors.

## Normal mode

Motions move the cursor. `h` and `l` step one codepoint. The step is UTF-8-aware, so a `🚀` is one cell. `j` and `k` step one wrapped row. `Enter` steps one line down.

`0` moves the caret to the line start. `$` moves it to the line end. `gg` jumps to the buffer start. When no count is pending, `0` does the same. `G` jumps to the buffer end.

A numeric count before a motion repeats it. `5j` steps five rows.

`x` deletes the codepoint under the cursor. `X` deletes the codepoint before it.

The `d` operator arms a linewise delete. `dd` deletes `count` lines and includes the newline. At buffer end, the cursor moves back onto the previous line. `D` deletes from the cursor to the line end. The newline stays.

`u` undoes the last edit. The undo ring coalesces contiguous single-character inserts. A burst of key presses is one undo step.

`:` opens the command line (see "The command line and Acme verbs").

## Insert mode

Each key press inserts UTF-8 directly at the cursor. `Enter` breaks the line. `Backspace` and `Delete` remove one codepoint per press, across the UTF-8 boundaries.

When the caret reaches the screen edge, the viewport follows. In the terminal front-end, the hardware cursor parks on the cell. The block or beam cursor of the terminal then shows the position.

## Visual selection

With `v` or `V` active, motions extend the selection. The edit keys act over the span. `d` or `x` cuts the span through the clipboard as one undo record. `c` cuts the span and enters Insert mode. `y` yanks the span to `.snarf` without a delete. `p` pastes over the span.

The span is the sorted range between the anchor and the caret. Visual-Line rounds the range to whole lines and includes the trailing newline. The plumb chord also works on a selection. The selected text becomes the plumb payload.

## The command line and Acme verbs

Press `:` to summon the ex command line. The editor appends ` :` to the filename bar and focuses the bar in insert mode. Type an ex command and press `Enter`. The editor executes the command and lifts it out of the bar. The bar returns to the bare filename, so the next `:` starts clean.

| Command | Action |
| :--- | :--- |
| `:w` | save |
| `:wq` | save and exit |
| `:q` | exit when the buffer is clean |
| `:q!` | abort, exit without saving |

`Exit` on a dirty buffer refuses and shows the "Unsaved! Use Abort or Put" status. `Put` saves and clears the flag.

The filename bar is also a plain Acme tag. Tap the bar and type. Separate commands with `|`. Run the word under the cursor as a command. That action is the Execute.

In the graphical front-end, the Execute is a middle-click. On the touch screen, it is a 400 ms long-press. With focus on the bar, the token under `tag/cur` runs.

In `$VISUAL` sessions (`/tmp/`, `/var/tmp/`, `/dev/shm/` or `COMMIT_EDITMSG`), the bar carries the `Put Exit | Abort | Undo` layout. The layout shows the contract that the blocking caller expects.

## Menubar

The bottom menubar shows the verbs of the active category. With body focus the category is `Edit` (`Undo Copy Cut Paste Screen Invert Plumb`). With tag-bar focus the category is `File` (`Put Exit Abort`).

Reach a verb in these ways:

- Press Alt+letter (`Alt+E` exits, `Alt+A` aborts, `Ctrl+S` or `Alt+S` saves).
- Tap the word (the SGR mouse in the terminal).
- Press the softkeys on the T-Deck.

The manifest scan maps `Ctrl+letter` and `Alt+letter` to the same vocabulary.

`Ctrl+Z` or the `Undo` verb undoes the last edit. `Invert` flips the Day/Night polarity of the theme. The user `.theme` file (six raw palette bytes in the ROM's working root) owns its classified side. The HIG built-ins serve the other side.

## Clipboard

Copy, cut and paste read and write UTF-8 plaintext to `.snarf` in the working directory. The Volvelle host bridges `.snarf` to the system clipboard. On bare emulators it is an ordinary file. The capacity is 4096 bytes.

The baseline commands act on the line of the caret. The cut takes the trailing newline. An active Visual selection overrides them with the span. Success and failure messages toast in the status.

## Plumb

Plumb sends a token to `sys/plumb`, the platform's URL-scheme sink. The token under the caret or the pointer becomes a `to:`/`path:`/`line:`/`col:` message with the token as the body.

Reach the plumb in these ways:

- `Alt+P`
- the right-click chord in the graphical front-end
- the `Ctrl+]`-style control byte in the terminal
- a Normal-mode `Enter` or tap over a `[[wiki link]]`, a `[markdown](link)` or a bare URL

When `sys/plumb` is absent, the editor shows `[ NO PLUMB ]` and stays standalone. Nothing queues and nothing blocks.

## Deep links and state recovery

Deep links open the editor at a position in the content. Put them in the arguments after the path. `+<N>` places the caret at byte offset N. `+<L>:<C>` places it at line L and column C. `p<N>` selects a page.

The `open` file is a flat `key: value` request. The host writes it into the ROM's working root. It carries the same keys (`path`, `cursor`, `line`/`col`). The editor consumes and deletes it on the wake pass. For the opened content, the request wins over state restoration.

Session state rides `edit.state` in the working root. The journal restores the caret and scroll of the file that owns it. An interrupted session reopens where it stopped. A host applies an `open` request or a NUL wake byte (the console's event-driven signal) without user input.

## Directories

Open the editor on a directory and it shows a listing. Each entry gets one row with the size and the name. A `/` marks a subdirectory.

The listing is read-only. Typing, deletes, paste and undo refuse with a `[ READ ONLY ]` toast, and the mode stays Normal. `Put` refuses the same way. A listing cannot be saved back to a directory.

You lose nothing by moving around. `Exit` always works. Motions, `Enter`, `G`, counts and the `:` command line behave as usual.

Plumb opens the row you are on. `Alt+P`, a right-click, the Button B chord or plain `Enter` over an entry sends it to a new editor opened on `directory/entry`. A subdirectory row opens another listing. This is how you walk the tree.

## The terminal front-end

The console front-end assumes raw-mode input. It paints every row itself with UTF-8 and SGR styling. Ink is the default foreground. Muted is faint. Accent is bold. The Normal cursor and the Visual selection are reverse video.

The Insert caret parks the hardware cursor of the terminal. Rows end with `CR LF`, one cell per codepoint. A terminal that renders some codepoints double-width causes column drift until the next full repaint.

The decoder maps the control sequences of the terminal onto the same events that the hardware devices produce:

- The arrow keys move like `h j k l`.
- `Home` moves to the line start.
- `End` goes to the line end.
- `PageUp` and `PageDown` move a viewport at a time.
- The forward-delete key deletes forward.
- Control bytes arrive as Ctrl chords (`0x01` to `0x1a` and similar).
- `ESC ESC` is harmless.

Console mode has no Alt chords. A lone `ESC` cannot be distinguished from a Meta prefix without a timer. Those actions stay reachable through the tag bar and the Ctrl variants.

Terminals do not report resizes. `Ctrl+L` re-emits the size probe and repaints. This also corrects wide-character drift. On every exit the ROM restores the terminal. It turns mouse tracking off, turns the cursor on and leaves the alternate screen.

## Keyboard reference

| Key | Normal | Insert | Visual |
| :--- | :--- | :--- | :--- |
| `h j k l` | `h` left, `j` and `k` one row, `l` right | - | extends the selection |
| `Enter` | one line down | new line | - |
| `0` or `$` | line start or end | - | extends |
| `gg` or `G` | buffer start or end | - | extends |
| `1` to `9` | motion count | - | motion count |
| `i a I A o O` | enter Insert | - | - |
| `x` or `X` | delete at or before the cursor | - | cut selection |
| `dd` or `D` | delete lines or to the line end | - | - |
| `d` `c` `y` `p` | arms `d`, others no action | - | cut, cut and insert, yank, paste |
| `u` | undo | - | - |
| `v` or `V` | char or line selection | - | leaves the mode |
| `:` | command line | - | - |
| `ESC` | clear count, operator, selection | back to Normal | back to Normal |
| `Ctrl+Z` `Ctrl+C` `Ctrl+X` `Ctrl+V` | undo, copy, cut, paste (line-based) | same | span over the selection |
| `Ctrl+S` or `Alt+S` | save (Put) | same | same |
| `Alt+E` `Alt+A` | exit or abort | same | same |
| `Alt+T` | cycle the font zoom: Standard, Compact, Large, then Standard | - | - |
| `Alt+P` | plumb | - | plumb the selection |
| `Ctrl+L` | (terminal) re-probe the size, repaint | - | - |

The pointer vocabulary is `Screen`-only. A middle-click runs the token under the cell (Execute). A right-click plumbs it. A left-button drag draws a selection.

A left+middle chord cuts. A left+right chord pastes. A 400 ms hold runs the Execute with the token box inverted.
