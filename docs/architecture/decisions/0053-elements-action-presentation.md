# ADR 0053: Elements action presentation

Status: accepted

Date: 2026-10-08

## Decision

Native rules remain authoritative. Observations identify each attack and its
resolved interception outcome without extra RNG calls. The mod presents each
attack's tracer, health changes and sound together, preserving effect order and
native post-effect HP. Only health events update displayed health. Input, AI,
turn clocks and results wait for combat effects to finish.

Iconic Elements interprets the existing speed indices as 3×, 2×, 1×. Attack
intervals scale inversely with speed; tracer lifetimes scale by 0.5, 0.7, 1.0.
Other games retain their existing timing semantics.

The twelve supplied CC0 Mark symbols are the sole elemental symbol assets.
Chroma uses text, without an orb. Cards contain their own decorations in their
stacking order. Hands use fixed spacing; opponent flashes use the same size.
Creature captions and activation costs remain visible beneath their squares.
Freeze and delay use large triangles; delay has no additional face badge.
Permanent rows overlap vertically by one third, with no horizontal overlap.

This refines the presentation boundary in [ADR 0052](0052-elements-original-layout-and-health-events.md).
This supersedes the mod-specific symbol composition in [ADR 0033](0033-shared-card-tooling-and-element-symbols.md).
The [mod guide](../../../mods/iconic_elements/README.md) owns the user-facing contract.
