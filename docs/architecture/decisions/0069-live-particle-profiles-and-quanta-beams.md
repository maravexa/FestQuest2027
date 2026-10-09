# ADR 0069: Live particle profiles and quanta beams

Status: accepted

Date: 2026-10-09

## Context

Text-only particle dropdowns made visually similar presets difficult to compare while authoring an
Iconic Elements card. The card editor also placed its large form in the narrow right column, while
the less interactive card preview occupied the wider center. An automatic tracer still meant the
classic line even though each quanta faction now has a distinct particle vocabulary.

## Decision

The Iconic Elements card editor places tuning controls in the Shop shell's wide center column and
the card preview in the narrower right column. Tracer and impact fields use square, continuously
animated particle profiles. Activating one opens a filterable grid built from the shared preset
library; preview emitters cap their particle count and restart locally so browsing does not affect
gameplay effects.

An empty Iconic Elements tracer resolves by card element to one of thirteen shipped quanta beam
presets. Fire and Water reuse the flame and frost beams; the remaining factions have matching beam
presets. Explicit preset IDs and `__none__` retain the authored-presentation semantics established
by ADR 0068. Missing explicit presets continue to fall back safely at the runtime overlay boundary.

## Consequences

- Authors compare actual motion, color and composite effects before choosing a preset.
- Particle selection no longer consumes horizontal space with long dropdown entries.
- Existing cards gain faction-specific automatic travel effects without profile migrations.
- The picker remains bounded even when the shared catalogue grows.

## Related implementation and knowledge

- Code/configuration: `shared/ui/particle_profile_button.gd`,
  `shared/ui/particle_preset_picker.gd`, `mods/iconic_elements/scripts/particle_defaults.gd`,
  `mods/iconic_elements/scripts/card_settings_editor.gd`
- Documentation: `docs/games/icons-tcg/decks-editors-and-history.md`,
  `mods/iconic_elements/README.md`
- Extends: ADR 0033, ADR 0067 and ADR 0068
