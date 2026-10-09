# ADR 0057: Iconic Elements authoritative match sandbox

Status: accepted

Date: 2026-10-09

## Context

Iconic Elements uses the native Original engine as its rules authority. Editing
Godot presentation dictionaries would make the board appear changed while AI,
targeting, later effects and snapshots continued from different native state.
Developer edits also must not become a way to earn campaign rewards.

## Decision

The match combat log exposes `/sandbox` only while Dev Tools are enabled and only
for local matches. Ctrl+Click editors submit bounded `sandbox` commands through
the mod match adapter to the running native game. Quanta, player rules, hands,
equipment, permanents, creatures and live instance stats therefore remain input
to subsequent Original rules and AI. Live abilities may be cleared or replaced
as a complete trigger set copied from another Original card; arbitrary skill-text
parsing is not part of the debug contract.

Sandbox mutations are administrative operations, not legal player actions. The
first enabled or applied sandbox edit permanently marks that match as ineligible
for currency, score, quest progress, achievements and Spoils of War, even if the
mode is later disabled. Multiplayer sandbox mutation remains out of scope until
the host-authority and visibility protocol carries explicit administrative edits.

## Consequences

- The native adapter validates numeric ranges, card kinds, owners, slots and live
  UIDs and restores the prior state when it rejects a mutation.
- Godot refreshes from the returned native snapshot instead of maintaining a
  second editable board model.
- Sandbox popups pause local AI so state cannot advance underneath an editor.
- The native debug command is not a public mod-action or LAN wire contract.

## Related implementation and knowledge

- Code/configuration: `mods/iconic_elements/native/src/backend.rs`,
  `mods/iconic_elements/scripts/match.gd`,
  `mods/iconic_elements/scripts/sandbox_controller.gd`
- Documentation: `mods/iconic_elements/README.md`,
  `docs/games/icons-tcg/presentation-and-input.md`
- Supersedes/superseded by: none
