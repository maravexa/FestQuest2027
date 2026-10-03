# Build and Export

## Scope

This system covers Godot project configuration, export products, feature-tag behavior, export plugins, web packaging, and release automation.

## Authoritative sources

- `project.godot`: project features and feature-specific boot scenes.
- `export_presets.cfg`: export presets, filters, and custom features.
- `addons/`: export-time transforms and manifests.
- `.github/workflows/`: automated release behavior.

## Working constraints

- A build target is a product contract. Changes to feature tags, filters, boot scenes, or export plugins require checking the relevant target end-to-end.
- Do not infer physical source isolation from a runtime-disabled layer; autoloads and script references can still couple build contents.
- Keep measured size/performance claims dated and tied to a build method or commit.

## Read when

Changing export presets, `BuildProfile`, build feature tags, asset stripping/manifests, web packaging, or release CI.

## Current detailed references

- [retroarch.md](retroarch.md) — Icons Mini 2D Linux x86-64 RetroArch core and Steam Deck packaging.

- [Icons TCG native builds](build/icons-tcg.md)
- [Icons TCG web build](build/web.md)
