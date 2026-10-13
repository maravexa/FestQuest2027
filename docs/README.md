# Engineering Knowledge

This directory is the model-neutral, version-controlled source of project knowledge. Read the smallest relevant document first; implementation and verification artifacts remain authoritative for current behavior.

## How to navigate

- **Architecture and decisions:** `architecture/`
- **Cross-game systems:** `systems/` as they are extracted from existing references
- **Game domains:** `games/` as they are extracted from existing references
- **Indexes:** `indexes/` for curated maps, not duplicated technical truth
- **Active work:** `plans/`
- **Other-domain historical evidence:** `docs/archive/`; completed TCG review copies have been removed
- **Mod authoring:** `modding/`
- **Historic audits and findings:** `audit/`, `findings/`; treat their evidence as time-bound unless a current document adopts it

## Current entry points

| Area | Current reference |
| --- | --- |
| Project architecture | [architecture/overview.md](architecture/overview.md) |
| Durable decisions | [architecture/decisions/](architecture/decisions/) |
| Shared data and global services | [systems/data-spine.md](systems/data-spine.md) |
| Build/export and verification | [systems/build-and-export.md](systems/build-and-export.md), [systems/verification.md](systems/verification.md) |
| Core data, autoloads, saves, mods | [CORE_DATA_SPINE.md](CORE_DATA_SPINE.md) and `project.godot` |
| Icons TCG | [games/icons-tcg/README.md](games/icons-tcg/README.md); current TCG contracts and checks |
| Overworld and FestQuest layers | [games/festquest-overworld/](games/festquest-overworld/) then [FESTQUEST_2027.md](FESTQUEST_2027.md) |
| Shared character systems | [systems/character/](systems/character/), [systems/character/animation.md](systems/character/animation.md) |
| FestQuest skills and Script Forge | [games/festquest-overworld/skills.md](games/festquest-overworld/skills.md), [games/festquest-overworld/script-forge.md](games/festquest-overworld/script-forge.md) |
| Icons TCG AI and networking | [games/icons-tcg/ai.md](games/icons-tcg/ai.md), [games/icons-tcg/networking.md](games/icons-tcg/networking.md) |
| Combat rules | [systems/combat/damage.md](systems/combat/damage.md), [systems/combat/elements.md](systems/combat/elements.md) |
| Cutscenes | [systems/cutscenes.md](systems/cutscenes.md) |
| Per-game settings | [systems/settings.md](systems/settings.md) |
| Shared audio | [systems/audio.md](systems/audio.md) |
| Shared UI themes | [systems/ui/themes.md](systems/ui/themes.md) |
| Shared mini-game UI | [systems/shared-mini-game-ui.md](systems/shared-mini-game-ui.md) |
| UI text standard | [systems/ui/text.md](systems/ui/text.md) |
| FestQuest crafting and water | [games/festquest-overworld/crafting.md](games/festquest-overworld/crafting.md), [games/festquest-overworld/water.md](games/festquest-overworld/water.md) |
| Build products and exports | [systems/build/icons-tcg.md](systems/build/icons-tcg.md), [systems/build/web.md](systems/build/web.md), `export_presets.cfg` |
| Mini-games | [games/icons-td/](games/icons-td/), [games/empire-icon/](games/empire-icon/), [games/icon-arena/](games/icon-arena/), [games/icon-brawl/](games/icon-brawl/) |
| Modding contracts | [modding/mod_json_schema.md](modding/mod_json_schema.md) |
| Available checks and probes | `tools/`; use the nearest system document and tool README where available |

## Documentation lifecycle

- **Current architecture/system/game documentation** explains durable behavior, constraints, and navigation.
- **ADRs** record durable, cross-domain decisions and are never rewritten; later ADRs supersede earlier ones.
- **Plans** describe current work only. Delete a plan when its work is complete; record lasting reasoning in an ADR or architecture document first.
- **TCG documentation** is maintained only at its canonical paths; completed review material was retired under [ADR 0014](architecture/decisions/0014-tcg-review-retirement.md).
- **Audits, findings, and measurements** are historical evidence. Keep their dates/baselines visible and do not treat them as current contracts by default.
- **Guides** explain repeatable contributor or mod-author workflows.

Markdown links are the relationship mechanism. Do not add a database, generated metadata registry, or mandatory frontmatter without an approved architecture decision.

## Verification

Use the narrowest relevant existing verification artifact under `tools/`. Before broad GDScript refactors, `tools/verify_scripts_parse.tscn` is the project-wide parse-loading check. Confirm tool availability and instructions before running it.
