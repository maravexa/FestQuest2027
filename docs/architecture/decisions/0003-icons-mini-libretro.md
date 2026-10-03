# ADR 0003: Icons Mini 2D through a Linux libretro core

Status: accepted

Date: 2026-09-27

## Context

Icons Mini 2D needs to run inside RetroArch on Steam Deck. The existing Linux
executable is not a libretro core. RetroArch owns graphics, audio, input, and
frame pacing; the existing Godot game and product filters should remain shared.

## Decision

Build a Linux x86-64 shared core from a pinned Godot source revision with a small
libretro platform adapter. Export a separate PCK using the Icons Mini 2D product
contract. Keep engine patches and adapter sources under `tools/retroarch/` and
apply patches only to the ignored engine checkout in `build/`.

Use RetroArch's OpenGL context, framebuffer, audio callbacks, and save directory.
Provide controller-operated pointer input for the existing mouse-oriented UI.
Target a glibc 2.35 build environment with bundled C++ runtime so the artifact
does not inherit the development workstation's newer ABI requirements.

## Consequences

The engine adapter must be reviewed and tested when changing Godot versions.
Ordinary game saves are supported; whole-engine save states, rewind, run-ahead,
and RetroArch rollback netplay are outside the initial target. Other operating
systems and CPU architectures require separate core builds and verification.

## Related implementation and knowledge

- `tools/retroarch/`
- `tools/build_retroarch.sh`
- `export_presets.cfg`
- [Build products](../../systems/build/icons-tcg.md)
