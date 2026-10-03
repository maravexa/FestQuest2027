# FestQuest 2027 Architecture Overview

## Scope

FestQuest 2027 is one Godot 4.7 / GDScript project that produces several games and build targets. `project.godot` is authoritative for project boot, renderer, input, and autoload registration; `export_presets.cfg` is authoritative for export configuration.

## Domain map

| Domain | Implementation roots | Role |
| --- | --- | --- |
| Core platform | `core/`, `autoloads/`, `shared/` | Global services, shared data, reusable systems, UI, and utilities |
| FestQuest overworld | `ff27/`, `cyber_girl/` | 3D overworld, RPG systems, and the cross-layer shell |
| Mini-games | `icons_tcg/`, `icons_td/`, `empire_icon/`, `icon_arena/`, `icon_brawl/`, `icons_mini/` | Distinct game experiences that reuse selected shared services and data |
| Extension/build tooling | `addons/`, `tools/`, `deploy/`, `.github/` | Godot editor plugins, verification, export transforms, and deployment |
| Public contracts | `plugin_api/`, `mods/` | Character and mod extension surfaces |

## Layer model

The FestQuest meta layer and VR RPG maps run through the overworld shell. Mini-games are parallel experiences accessible through the CyberGIRL layer mechanism rather than children of one particular overworld map. This is a product and navigation model; it does not imply that all code is physically isolated.

`GameLayerMgr` is the cross-layer runtime seam. Cross-layer data and global services are registered as autoloads in `project.godot`.

## Build products

- **Full FestQuest:** boots the overworld/meta experience and includes all layers.
- **Icons TCG:** boots directly into the card game through `tcg_only` feature behavior.
- **Icons Mini:** boots a mini-game-oriented product.
- **Icons TCG web:** browser-targeted TCG build with web-specific constraints.

See [../systems/build-and-export.md](../systems/build-and-export.md) for the navigation contract and the detailed existing build references.

## Context boundaries

Start work in the smallest matching folder and document. Read `shared/`, `autoloads/`, `core/`, and `project.godot` when a change crosses a local game boundary. Use the matching game landing page. Icons TCG contracts no longer require a legacy reference.

## Current detailed references

- [../CORE_DATA_SPINE.md](../CORE_DATA_SPINE.md)
- [../FESTQUEST_2027.md](../FESTQUEST_2027.md)
- [Icons TCG](../games/icons-tcg/README.md)
- [TCG build contract](../systems/build/icons-tcg.md)
