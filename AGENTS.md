# FestQuest 2027

## Start here

Read this file, then open only the documentation and code relevant to the task. The repository is the source of truth:

1. Code and project configuration define executable behavior.
2. Tests, verification scenes, and probes define checked behavior.
3. `docs/` holds durable project knowledge; begin at [`docs/README.md`](docs/README.md) and its [architecture overview](docs/architecture/overview.md).
4. Architecture decisions live in `docs/architecture/decisions/`.
5. Active work plans live in `docs/plans/` and are deleted when complete.
6. Git records history; do not preserve conversational history as project documentation.

`CLAUDE.md` remains a temporary compatibility reference during this migration. Do not add new knowledge or instructions there. Prefer the model-neutral documentation paths above.

## Navigation

- Project-wide configuration and autoload registration: `project.godot`
- Cross-game systems, data, and reusable UI: `shared/`, `autoloads/`, `core/`
- FestQuest overworld and meta-layer: `ff27/`, `cyber_girl/`
- Mini-games: `icons_tcg/`, `icons_td/`, `empire_icon/`, `icon_arena/`, `icon_brawl/`, `icons_mini/`
- Build, export, deployment, and editor extensions: `export_presets.cfg`, `addons/`, `tools/`, `deploy/`, `.github/`
- Public extension contracts and examples: `plugin_api/`, `mods/`

## Working rules

- Keep tasks scoped. Do not refactor unrelated systems or create speculative documentation.
- Prefer local context: read the nearest relevant document and implementation before broader material.
- Preserve established cross-domain contracts; document a durable, cross-domain decision before relying on it.
- Verify changes with the smallest relevant existing check. For broad GDScript changes, see the verification guidance in `docs/README.md`.
- Keep instructions concise and tool-neutral. Tool-specific local configuration does not belong in this knowledge system.
