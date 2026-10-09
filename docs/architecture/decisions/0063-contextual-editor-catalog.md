# ADR 0063: Contextual developer editor catalogue

Status: accepted

Date: 2026-10-09

## Context

Mini-game authoring tools were reachable through unrelated title-menu buttons, card-tooling tabs,
and the in-match Dev Settings submenu. The shared developer screen exposed commands and logs but did
not provide one place to discover the editors valid for the game or enabled mod currently in use.
Moving the original buttons would break established workflows, while eagerly referencing every
editor from shared UI would also create unwanted cross-game/export dependencies.

## Decision

The shared developer screen has three horizontally paged sections in this order: Editors, Dev
Console, and Log Viewer. Dev Console remains the initially selected section. `DevEditorRegistry`
builds the Editors list from the effective game/mod context and includes an entry only when its
required resource ships in the current build. Launches use resource paths, and the originating
`ProfileBar` remains the owner of card-tooling launches so roster and mod context survive the handoff.

Top-level document editors are listed. Object-bound match inspectors, crop controls, wave subpanels,
and similar editors that require a selected live object remain embedded in their owning workflow.
Existing title-menu, pause-menu, and editor-to-editor entry points remain available.

Iconic Elements supplies a mod-local launch adapter for its catalogue, faction, and particle render
contracts. Shared code discovers that adapter only while Iconic Elements is the effective enabled
context, and does not compile against the mod's implementation classes.

The audited top-level inventory is:

| Context | Context-owned editors | Shared editors |
| --- | --- | --- |
| Icons & Minions | Card, Deck | Modpack, Particle, Theme, 3D Object when available |
| IconsTD | Map, Card | Modpack, Particle (with TD tower preview), Theme, 3D Object when available |
| Empire Icon | Faction, Research Tree, Card | Modpack, Particle, Theme, 3D Object when available |
| Icon Arena | Map, Card | Modpack, Particle, Theme, 3D Object when available |
| Icon Brawl | Stage, Card | Modpack, Particle, Theme, 3D Object when available |
| Iconic Elements enabled over Icons & Minions | Card, Deck, Faction | Modpack, Particle (with Original renderers), Theme, 3D Object when available |

Icons Mini is a launcher for these contexts, not a sixth game/editor context; after it launches a
game, that game's `ProfileBar.game_context` supplies the inventory.

## Consequences

- Every mini-game has one predictable editor inventory without losing existing shortcuts.
- Stripped builds omit unavailable rows rather than exposing buttons that fail after selection.
- Adding another top-level editor requires one catalogue entry and a path-based launch contract.
- Editors that need a live match selection are intentionally not promoted into the global list.

## Related implementation and knowledge

- Code: `shared/util/dev_editor_registry.gd`, `icons_tcg/scripts/dev_console_controller.gd`,
  `icons_tcg/scripts/profile_bar.gd`, `mods/iconic_elements/scripts/dev_editor_launcher.gd`
- Check: `tools/verify_dev_editor_menu.tscn`
- Related: [ADR 0058](0058-shared-particle-presets-and-editor.md),
  [ADR 0059](0059-host-owned-particle-preview-contexts.md)
