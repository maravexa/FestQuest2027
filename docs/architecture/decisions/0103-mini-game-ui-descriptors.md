# ADR 0103: Register mini-game UI descriptors at the trusted plugin boundary

Status: accepted

Date: 2026-10-12

## Context

Icons Mini hardcoded five scene routes while CyberGIRL enumerated plugin entries. Pause help and
credits and the mini-game settings catalogue were separate static tables. Metadata methods used by the
launchers were not part of `IMiniGame`, so a new first-party game needed coordinated edits across
unrelated shared screens. Data mods, meanwhile, deliberately have no scene-reference authority.

## Decision

Each trusted `IMiniGame` entry exposes a validated, data-first UI descriptor with stable identity,
launcher metadata, availability, theme contexts and declarative help/settings capabilities. Icons Mini,
CyberGIRL and shared pause/settings surfaces read that descriptor rather than owning game-path tables.
Registration and removal follow the trusted plugin lifecycle and reject duplicate stable IDs.

This does not widen the ordinary mod manifest or `IModHook`. Data-only packs continue to receive the
host game's standard UI automatically and may provide only explicitly supported declarative content.
Bundled alternate ruleset providers remain deliberately registered and reviewed under ADR 0078.
Arbitrary executable mini-games or UI from user mod directories require a separate decision covering
trust, version negotiation, export reachability and lifecycle.

## Consequences

First-party and reviewed plugin metadata has one owner, launchers stay synchronized, and shared chrome
can discover capabilities without importing game scripts. Existing plugin entries receive backwards-
compatible descriptor defaults during migration. A descriptor is not permission to inject nodes into
another game's private UI.

## Related implementation and knowledge

- `plugin_api/i_mini_game.gd`
- `core/plugin_loader.gd`
- `icons_mini/scripts/mini_main_controller.gd`
- `shared/ui/pause_overlay.gd`
- `autoloads/mini_game_settings.gd`
- [Shared mini-game UI](../../systems/shared-mini-game-ui.md)
- [ADR 0078](0078-tcg-ruleset-host-providers.md)
- [ADR 0025](0025-iconic-elements-mod-engine.md)
