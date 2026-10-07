# ADR 0037: Iconic Elements desktop packaging

Status: accepted

Date: 2026-10-04

Iconic Elements ships as a built-in mod in the full and standalone Icons TCG Linux and Windows
desktop products. The mod resources are stored in the Godot pack. Its Original rules engine remains
behind `mods/iconic_elements/native/.gdignore` and is added only during a supported export: an export
plugin injects the extension descriptor and copies the platform library beside the executable at the
same `mods/iconic_elements/native/bin/` path.

Clean release staging treats the ignored Linux and Windows libraries as required generated inputs.
Release validation inspects both the packed mod files and the external native library before creating
an artifact. Android, Web, macOS, Icons Mini, and RetroArch exclude Iconic Elements until their own
native adapter is built and tested; they must not expose a mode whose authoritative engine cannot
load.
