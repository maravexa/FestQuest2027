# ADR 0087: Iconic Elements causal presentation

Status: accepted

Date: 2026-10-10

## Context

The Original rules engine commits an action atomically, while its board presentation takes time.
Starting damage text, HP changes, deaths, retaliation and next-turn affordances from the committed
snapshot made those results appear before their tracers arrived. Flat observation groups also could
not express an attack whose shield reaction returns damage to its source.

## Decision

Native state and RNG remain authoritative. Native presentation effects additionally report signed
quanta changes for the elemental pools actually spent. The Godot adapter retains causal IDs and
post-effect values; presentation compiles them into ordered beats without re-evaluating rules.

Every committed tracer has an arrival boundary independent of its fading tail. Impact particles,
sound, floating values and presented HP advance at arrival. A retaliation tracer launches from that
same boundary and completes before death reconciliation. Explicit creature deaths use the common
smoke puff. Permanent destruction removes the exact member from a retained identical-card group and
updates or hides that tile at impact. Self-targeted stat buffs use the common buff-rise preset tinted
to the card's element.
Hand-spell tracers originate at their player's Mark square.
Health observations carry the target's exact intermediate ATK as well as HP, so effects such as
Acceleration repaint both stats in the same impact refresh even across repeated attacks.

End-turn presentation groups one native revision without changing its authoritative event order.
It presents attacking creatures first, permanent resource generation second and Mark generation
last. Damage, death and retaliation observations remain attached to their causal attack beat.

The visible board, hand, quanta, turn affordances and deck counts remain on the presented revision
while a causal sequence is active. Input, AI, clocks, LAN acknowledgement and results share the
same completion boundary. A newly played card which is an observed event source enters an already
retained field pose immediately; unrelated replacement units still wait for causal reconciliation.
Privacy-filtered authoritative snapshots remain the only data source.

Iconic Elements interprets the three stored animation indices as speeds 1, 2 and 3. Independent
beats use delays of 0.50, 0.25 and 0.05 seconds respectively. Dependencies within one causal
sequence have no added pacing delay. All three speeds retain visible tracer travel and effect tails.

## Consequences

- Damage and resource values are shown at the visual event that applies them.
- Chroma costs can show one negative value at each pool actually consumed.
- New draws and playable highlights cannot disclose a new turn while prior effects are playing.
- Presentation protocol compatibility advances when these signed effects or sequencing fields change.
- Tests assert arrival and presented-state boundaries rather than tracer-launch side effects.

## Related

- [ADR 0053](0053-elements-action-presentation.md)
- [ADR 0054](0054-elements-shared-pacing-and-board-scale.md)
- [ADR 0076](0076-shared-presentation-lifecycle.md)
- [Iconic Elements guide](../../../mods/iconic_elements/README.md)

This decision supersedes ADR 0054's shared Instant/Fast/Slow timing and immediate live quanta and
affordance repaint for Iconic Elements. It supersedes ADR 0053's tracer-launch health timing.
