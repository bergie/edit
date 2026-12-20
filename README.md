# edit: uxn text editor

This file gives a short overview of the editor and points to the detailed documents. Read `USER-GUIDE.md` for daily use. Read `SPEC.md` for the pinned specification.

`edit.rom` is a text editor for the [Varvara computer](https://wiki.xxiivv.com/site/varvara.html). The ROM is written in [uxntal](https://wiki.xxiivv.com/site/uxntal.html). The design combines the modal editing of vim with the command tags and mouse chords of the Acme editor.

One binary serves two front-ends: a graphical front-end for hosts with a `Screen` device, and a terminal front-end for hosts with only a `Console` device. Run the terminal front-end with `volvelle-cli`.

## Plumb

Plumb is the platform content hand-off. The editor never resolves a link itself. It packages the token under the cursor and sends the message to the host. The host opens the correct ROM at the correct position.

The token is a `[[wikilink]]`, a link target, a URL, a `path:line` pair, or the current selection. Follow a link with `Enter` or a tap. Plumb the token under the pointer with a right-click. Run the `Plumb` verb with `Alt+P` or Button B.

The message is a flat UTF-8 `key: value` form with the token as its body:

```text
to: edit
path: notes/todo.md
line: 3
col: 7

my-target
```

The full wire and detection contract is `SPEC.md` §7.3. The inbound `open` request (deep links, argv) is §7.4. The platform-level plumb shape is in `../volvelle/docs/launcher.md` §2.8.
