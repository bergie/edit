# AGENTS.md

This repository implements the Volvelle Text Editor Specification, version `100K` (Kelvin Versioning), as a Uxn/Varvara ROM.

Follow, in order of precedence:

1. `SPEC.md` — the pinned spec for this repository (version `100K`).
2. `~/.pi/agent/context/uxn-app.md` — Uxn/Varvara App Guidelines; authoritative for everything inside the ROM (layout tiers, keyboard-first input, themes, metadata, redraw discipline, `.tal` modularity, stack signatures, TAP testing).
3. `~/.pi/agent/context/varvara.md` — Varvara device reference (80K) for port layouts and device semantics.
4. `~/.pi/agent/context/uxn-utility.md` — Utility Spec (Uxn profile) for ROM/host boundary conventions; where it overlaps with `SPEC.md`, `SPEC.md` wins for editor behavior.

Known deliberate deviations from `SPEC.md` are documented in the `CHANGELOG.md` Unreleased segment and in module header comments:

- SPEC §2.1's "zero page" register map cannot live at `0x0000–0x00ff`: in Varvara that region is the device page. The register file lives at fixed RAM `0x2f00` (`rom/vars.tal`) with identical symbols and sizes; the register-file symbol is `@edit` (spec: `@ed`) because `ed` parses as a hex token.

Build and test with `make` (`make rom`, `make check`, `make test`, `make lint`). No Node/JS build tooling beyond the assembler fallback that `make` invokes.
