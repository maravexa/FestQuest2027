# ADR 0062: Particle quick mappings include blend overrides

Status: accepted

Date: 2026-10-09

## Context

ADR 0061 introduced context-local particle color mappings. Color alone is insufficient for an
achromatic entry such as Iconic Elements Darkness: its black particles read correctly with Mix but
disappear or acquire an unintended glow under the shared Add default.

## Decision

A quick-palette mapping may also store a ParticlePreset blend mode. Saving a selected quick entry to
core records both its tuned color and the editor's current blend selection. Loading that entry restores
both values. Runtime consumers that support mapped quick colors also apply the mapped blend override.

Iconic Elements Darkness (`iconic_elements:11`) ships with Mix. Entries without a blend override keep
the active preset's blend mode, preserving color-only mappings and existing consumers.

This supersedes the color-only persistence portion of ADR 0061; its remaining decisions stay in force.

## Consequences

- Darkness retains opaque black particle detail without additive glow.
- Authors can tune color and its required compositing behavior in one save operation.
- Existing mappings remain compatible because blend overrides are optional.

## Related implementation and knowledge

- Code: `shared/ui/particle_editor/particle_editor.gd`,
  `shared/util/particle_color_mapping_library.gd`,
  `mods/iconic_elements/scripts/battle_view.gd`
- Data: `shared/data/particles/quick_color_mappings.tres`
- Supersedes in part: ADR 0061
