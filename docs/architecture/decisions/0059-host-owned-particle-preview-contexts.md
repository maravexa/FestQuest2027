# ADR 0059: Host-owned particle preview contexts

Status: accepted

Date: 2026-10-09

## Context

The shared Particle Editor originally previewed effects over full card controls. IconsTD needs the
same presets and controls, but its particles are judged against square tower portraits and the much
darker buildable-cell grid. Importing TD renderers into shared UI would reverse the dependency from
a mini-game into the shared layer.

## Decision

Particle Editor hosts may supply an optional backdrop factory alongside their card catalogue and
card-tile factory. The editor exposes a context toggle when that factory exists, asks it to render
the current card (or an empty backing), and changes the emitter anchor from the bottom of a card to
the center of the backing surface.

IconsTD supplies a three-by-three buildable grid using `TDPalette` and renders the selected Icon in
the center with `TDCreepPortrait`, the production tower footprint and its firing-element border. It
uses the `icons_td` preset context from both the title menu and Pause → Dev Settings, so saved
overrides live under `user://mods/particles/icons_td/` and can shadow shared core presets.

## Consequences

- Shared particle controls and serialization remain game-neutral.
- A host can add another production-shaped preview without adding its types to the shared layer.
- TD authors can compare particles against either the field/tower square or the ordinary full card.

## Related implementation and knowledge

- Code: `shared/ui/particle_editor/particle_editor.gd`, `shared/ui/pause_overlay.gd`,
  `icons_td/scripts/ui/td_particle_tower_preview.gd`
- Documentation: `docs/games/icons-td/README.md`
- Extends: ADR 0058
