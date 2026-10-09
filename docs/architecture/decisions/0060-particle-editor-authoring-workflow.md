# ADR 0060: Particle editor authoring workflow and host previews

Status: accepted

Date: 2026-10-09

## Context

The first shared Particle Editor required an explicit Load action, mixed window actions into its
title row, and reused catalogue hand tiles in the preview. That made preset switching slower,
allowed unsaved tuning to be replaced without warning, and did not show particles against the
production field-card surface authors were tuning for. The shared editor also cannot depend on an
alternate ruleset merely to obtain its field renderer or quanta artwork.

## Decision

Preset selection loads immediately. The title row owns preset selection and inline display-name
editing; New, Save and Close occupy the bottom action bar. Before selection, New or Close can
replace dirty work, the editor requires an explicit Save, Discard or Keep Editing choice.

The shared editor renders core cards with `CardSlot`. Hosts may separately supply a production
field-card renderer and textures for the twelve color shortcuts; the catalogue-tile factory remains
owned by the card picker. Iconic Elements supplies its square `CardView` and themed quanta orbs
through these callbacks, preserving the shared layer's dependency boundary.

## Consequences

- Preset browsing is selection-driven without risking silent loss of tuning.
- Display names are edited where saved presets are identified; the technical preset ID remains in
  the tuning form.
- Original color shortcuts can show actual theme-aware quanta art and expand with the form width.
- Particle previews use production field surfaces rather than full hand/detail cards.

## Related implementation and knowledge

- Code: `shared/ui/particle_editor/particle_editor.gd`, `shared/ui/pause_overlay.gd`,
  `mods/iconic_elements/scripts/collection_view.gd`, `mods/iconic_elements/scripts/battle_view.gd`
- Documentation: `docs/games/icons-tcg/decks-editors-and-history.md`
- Extends: ADR 0058
