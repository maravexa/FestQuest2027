# ADR 0104: Layer Icons TCG combat particles over bounded readable tracers

Status: accepted

Date: 2026-10-12

## Context

Multiple same-path attack tracers obscured one another, so a fast creature could look like it made
one unusually long attack. Icons TCG also had element-colored line and impact feedback but did not
consistently use the newer shared beam accents or distinguish buff, debuff and spawning states with
particles. Authored particle IDs, LAN/replay fields and the shared quality budget are compatibility
surfaces.

## Decision

Repeated face attacks use three stable parallel lanes: the original center line followed by one lane
on either side. Forecasts show at most those three lanes while their damage number still includes
every remaining attack; committed volleys cycle the same bounded lanes.

An empty Icons TCG tracer ID resolves to an automatic core preset. Fire, Storm and Frost use
dedicated effects. Other elements use one generic path-bound mote preset whose palette inherits the
attack element. These particles decorate the existing damage-type tracer, which remains the readable
glowing core. Explicit IDs and `__none__` keep their established meaning.

Buff and debuff effects use target-local rise/fall presets whose palettes inherit the source element.
The SPAWNING card plate loops a quality-scaled rainbow ring based on Aether Orbit's motion. These
effects run through the shared particle-quality and active-effect limits and do not change match
state, event order or animation admission. Tracer relay dictionaries add optional normalized offset
fields; older events remain center-lane compatible and older readers ignore the additive keys.

## Consequences

Fast creatures remain legible without unbounded screen clutter. Core elements share motion tuning
without losing their colors, while elements with a strong authored identity retain it. Disabling
particles preserves base tracer and text feedback and removes the spawning ornament.

## Related implementation and knowledge

- `shared/ui/attack_arrows_overlay.gd`
- `shared/vfx/element_particle_defaults.gd`
- `shared/vfx/particle_path_effect_2d.gd`
- `icons_tcg/scripts/battle/battle_results_presenter.gd`
- `icons_tcg/ui/card_slot.gd`
- [TCG presentation and input](../../games/icons-tcg/presentation-and-input.md)
- [ADR 0068](0068-authored-ability-presentation.md)
- [ADR 0069](0069-live-particle-profiles-and-quanta-beams.md)
