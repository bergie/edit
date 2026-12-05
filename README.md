edit: uxn text editor
=====================

`edit.rom` is a simple text editor written in [uxntal](https://wiki.xxiivv.com/site/uxntal.html) for the [varvara](https://wiki.xxiivv.com/site/varvara.html) computer.

It is inspired by both vim and the Acme editor.

`edit.com` supplies both a GUI editor, and the CLI editor (the latter can be executed for example with `volvelle-cli`).

## Plumbing

Plumbing is the platform's content hand-off: the editor never resolves a link itself — it packages the token under the cursor (a `[[wikilink]]`, a link target, a URL, a `path:line` pair, or the selection) and hands it to the host, which opens the right ROM at the right spot. In the editor: follow a link with `Enter` or a tap, plumb the token under the pointer with a right-click, or run the `Plumb` verb (`Alt+P` / Button B). The message is a flat UTF-8 `key: value` form with the token as its body:

```text
to: edit
path: notes/todo.md
line: 3
col: 7

my-target
```

The full wire and detection contract lives in [SPEC.md §7.3](SPEC.md); the inbound `open` request (deep links, argv) is §7.4. The platform-level plumb shape is defined in the Volvelle launcher spec (`../volvelle/docs/launcher.md`, §2.8).
