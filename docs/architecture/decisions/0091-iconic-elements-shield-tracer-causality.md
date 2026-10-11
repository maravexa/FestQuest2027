# ADR 0091: Iconic Elements shield tracer causality

Status: accepted

Date: 2026-10-11

## Context

Automatic attack observations previously named a shield only when it reduced, changed, or dodged
the hit. A zero-DR shield could therefore react while the tracer appeared to bypass it. Reactive
Freeze and Delay were also reconciled at the incoming tracer impact, which showed the result but not
its path back from the shield.

## Decision

Native presentation protocol version 7 names a present shield as the visual attack target whether or
not it changes damage. Momentum remains the sole player-square bypass while a shield is equipped.
Attack observations carry post-reaction Freeze and Delay
values so presentation can attribute those changes to the exact shield encounter.

The attacking creature flashes `MISS` for a dodge and otherwise flashes the resolved post-shield
damage. Shield-applied Freeze and Delay use an offset ranged return tracer from shield to attacker;
direct HP retaliation uses an offset melee return tracer. Returned state and damage land at the
corresponding return-tracer boundary.

## Consequences

- Shield presence, damage outcome, and reactive source remain visually distinct.
- Momentum still reads as a deliberate bypass rather than a shield interaction.
- Repeated and remote presentations use observation data instead of inferring status attribution
  solely from the final snapshot.
- Protocol 6 native artifacts are rejected and must be rebuilt.

This decision supersedes the reactive-shield timing portion of
[ADR 0090](0090-iconic-elements-impact-state-transitions.md); its replacement-card decision remains
in force.

## Related

- [ADR 0087](0087-iconic-elements-causal-presentation.md)
- [ADR 0090](0090-iconic-elements-impact-state-transitions.md)
