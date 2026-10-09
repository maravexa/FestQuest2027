# ADR 0061: Contextual particle quick palettes and core color mappings

Status: accepted

Date: 2026-10-09

## Context

Particle authors need shortcuts that match the vocabulary of the host game. Original element orbs
are appropriate for Iconic Elements, while Icons TCG uses faction colors and may later supply faction
logos. Some particle colors also require visual tuning that should be authorable without changing
code, and those tuned defaults must affect the production effect rather than only an editor swatch.

## Decision

The Particle Editor builds a context-specific quick palette. Core Icons TCG uses the complete faction
load order and fill colors. Iconic Elements uses its twelve named elements and supplies its quanta-orb
textures through the existing host callback. Any supplied icon is centered within its color cell.
Rainbow is one full-width gradient action above the quick-color grid.

Quick entries have stable context-local IDs. The editor can save the selected entry's current custom
color to `res://shared/data/particles/quick_color_mappings.tres` when Save to Core is available.
Consumers resolve a mapped color through `ParticleColorMappingLibrary` with their authored fallback.
Iconic Elements quanta-generation particles resolve this mapping before enforcing their saturation
contract.

## Consequences

- Host palettes can gain logos later without changing the shared editor layout or persistence format.
- Authors can visually tune shipped particle colors through the editor.
- A mapping in one context cannot silently recolor another game's shortcut with the same numeric ID.
- Exported/read-only builds can use mappings but cannot author them.

## Related implementation and knowledge

- Code: `shared/ui/particle_editor/particle_editor.gd`,
  `shared/util/particle_color_mapping_library.gd`,
  `shared/types/particle_color_mappings.gd`,
  `mods/iconic_elements/scripts/battle_view.gd`
- Data: `shared/data/particles/quick_color_mappings.tres`
- Extends: ADR 0060
