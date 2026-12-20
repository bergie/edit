# AGENTS.md

This repository implements the Volvelle Text Editor Specification, version `128K` (Kelvin Versioning), as a Uxn/Varvara ROM.

Follow, in order of precedence:

1. `SPEC.md` — the pinned spec for this repository (version `128K`). Where the platform documents below overlap, `SPEC.md` wins for editor behavior.
2. `../volvelle/docs/app.md` — Uxn/Varvara App Guidelines (`100K`); authoritative for everything inside the ROM (viewport tiers, keyboard-first input, Acme command bars, `.snarf` clipboard, deep links, metadata, redraw discipline, persistence).
3. `../volvelle/docs/hig.md` — Volvelle Human Interface Guidelines (`100K`); display geometry, typography, chrome discipline, e-ink refresh hygiene, theme rules.
4. `../volvelle/docs/utility.md` — Utility Spec, Uxn profile (`100K`); the ROM/host boundary — console argv and transports, spool directories, state persistence, capability rules.
5. `~/.pi/agent/context/varvara.md` — offline Varvara device reference (`80K`) for port layouts and device semantics.

`../volvelle/docs/` holds the sibling platform documents (`reader.md`, `components.md`, `launcher.md`, `comms.md`, `fonts.md`, …); consult whichever matches the task at hand. The old context drafts `~/.pi/agent/context/uxn-app.md` and `uxn-utility.md` are superseded — do not follow them where they disagree with the Volvelle docs above.

The `128K` spec documents the register file at its real placement (§2.1: fixed RAM `0x2f00`, group symbol `@edit`), so there are currently no known deviations from `SPEC.md`. Any future deliberate deviations are documented in the `CHANGELOG.md` Unreleased segment and in module header comments.

`USER-GUIDE.md` is a user-facing document — it must be kept up to date with every behavior change. When a change lands that alters what a user sees or how the editor behaves, update the guide in the same round (the CHANGELOG's Unreleased entry signals what needs reflecting); do not let the guide drift.

Build and test with `make` (`make rom`, `make check`, `make test`, `make lint`). No Node/JS build tooling beyond the assembler fallback that `make` invokes.

In this repository coding agents _are_ allowed to make commits. Each commit must be atomic, keep the build green, and the commit message must be a short clear single-liner.
