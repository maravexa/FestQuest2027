# ADR 0054: Elements shared pacing and board scale

Status: accepted

Date: 2026-10-08

## Decision

Iconic Elements uses the shared TCG animation preference without relabeling or
reinterpretation. The combat-bar control, tooltips and persisted indices remain
Instant, Fast and Slow; Instant has no inter-beat timers or effect tails. Native
state stays authoritative, while live quanta totals and legal-action affordances
may repaint immediately during a retained combat pose.

Automatic-action snapshots retain pre-effect field entities until their causal
tracers finish. Newly visible replacement units are not added merely because
they occupy the final native state; only a new unit which is itself an observed
source may enter the retained snapshot. This prevents transformations such as
Skull Shield's Skeleton from appearing before the triggering attack.

The classic board uses one eight-pixel gap between adjacent logical panels.
Creature squares are 110 logical pixels, permanent squares are 92, and the
weapon, shield and Mark squares consume the maximum 140-pixel vertical fit of
their support panel. Permanent rows overlap on both axes while leaving each
card's center targetable, so all sixteen native slots remain available without
scrolling. Compact creature ability captions sit inside their own square above
the stat band, since external captions cannot coexist with three enlarged rows.

This supersedes ADR 0053's Iconic Elements-specific 3×/2×/1× timing and its
no-horizontal-overlap permanent layout. It refines ADR 0052's ordered
presentation boundary without changing native event or RNG order.

## Consequences

- The speed control and timing behavior match Icons & Minions.
- Instant drains a complete observation batch without one frame per event group.
- Presentation snapshots can lag field mutation, but never resource totals or
  the affordances derived from current legal state.
- Larger board targets retain the Original 8/7/8 and 9/7 slot ordering.

## Related

- [Elements action presentation](0053-elements-action-presentation.md)
- [Elements original grids and ordered health presentation](0052-elements-original-layout-and-health-events.md)
- [TCG presentation and input](../../games/icons-tcg/presentation-and-input.md)
