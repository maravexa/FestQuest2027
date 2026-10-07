# FestQuest 2027

## Start here

The repository is the source of truth: code/configuration define executable behavior, tests define checked behavior, and `docs/` explains current contracts and design decisions. A disagreement between intended and implemented behavior is a finding to investigate, not permission to silently change either.

For **Icons & Minions TCG**, read [icons_tcg/AGENTS.md](icons_tcg/AGENTS.md), then the smallest relevant page under [docs/games/icons-tcg/](docs/games/icons-tcg/README.md). For other work, begin with [docs/README.md](docs/README.md) and the [architecture overview](docs/architecture/overview.md).

## Navigation

- Project boot and autoload registration: `project.godot`
- Shared systems, data, and reusable UI: `shared/`, `autoloads/`, `core/`
- Overworld and meta-layer: `ff27/`, `cyber_girl/`
- Mini-games: `icons_tcg/`, `icons_td/`, `empire_icon/`, `icon_arena/`, `icon_brawl/`, `icons_mini/`
- Build/export: `export_presets.cfg`, `addons/`, `tools/`, `deploy/`, `.github/`
- Public extension contracts: `plugin_api/`, `mods/`

## Working rules

- Keep work scoped; preserve unrelated changes and cross-game consumers.
- Menu titles stand alone: do not add subtitles or taglines beneath them. Put necessary guidance in help or beside the relevant control; follow the [shared UI standard](docs/systems/ui/themes.md).
- Read the nearest relevant implementation and documentation before broader context.
- Keep instructions concise and tool-neutral. Link to a contract's owner instead of copying it.
- Record durable cross-domain decisions in `docs/architecture/decisions/` before relying on them. Supersede accepted decisions rather than rewriting them.
- Use the smallest relevant existing check. For broad GDScript changes, follow [verification guidance](docs/systems/verification.md).
- `docs/plans/` holds active work; remove completed plans after preserving durable outcomes. Git records development history.
- `docs/archive/` contains other-domain history, not current TCG instructions. Exclude it from routine context searches. Dated reports and release history do not establish current behavior.
