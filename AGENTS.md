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
- UI changes follow the [responsive UI acceptance standard](docs/systems/ui/themes.md#ui-change-acceptance): use responsive text roles, preserve sensible component dimensions, and review whole-screen production contexts with touch/controller behavior. Record simulated checks separately from physical-device acceptance.
- Read the nearest relevant implementation and documentation before broader context.
- Keep instructions concise and tool-neutral. Link to a contract's owner instead of copying it.
- Record durable cross-domain decisions in `docs/architecture/decisions/` before relying on them. Supersede accepted decisions rather than rewriting them.
- Use the smallest relevant existing check. For broad GDScript changes, follow [verification guidance](docs/systems/verification.md).
- `docs/plans/` holds active work; remove completed plans after preserving durable outcomes. Git records development history.
- `docs/archive/` contains other-domain history, not current TCG instructions. Exclude it from routine context searches. Dated reports and release history do not establish current behavior.

## Local verification policy

GitHub Actions is disabled for this private repository to avoid consuming hosted CI minutes. Run all checks applicable to the change locally **before committing**, and report passed, failed, and unavailable checks accurately. Do not add or reactivate hosted workflows without Mara's explicit request. Retained `.github/workflows/*.yml.disabled` files are reference templates, not executable workflows. See [verification guidance](docs/systems/verification.md).

## Local verification entry points

Use the engine version pinned in [`.godot-version`](.godot-version) (currently
4.7.2); `project.godot` declares the 4.7 feature line. From the repository root,
`python3 tools/verify_tcg_docs.py` checks current documentation links/content and
Git visibility without launching Godot. For behavior checks, select the smallest
case via `python3 tools/run_tcg_contract_checks.py --godot godot --checks docs rules`
and follow the prerequisites and isolation rules in the linked verification guide.
Do not treat this example as a required full-game check for every edit. The runner
writes disposable evidence/profiles; it does not prepare imports. Do not run builds,
exports or integration workspaces as a side effect of instruction maintenance.
