# ADR 0052: Elements original grids and ordered health presentation

Status: accepted

Date: 2026-10-08

## Decision

Iconic Elements uses the Original engine's slot order: creatures occupy staggered
8/7/8 rows, with the middle row offset by half a column; permanents occupy 9/7
rows. This supersedes ADR 0034's single-row permanent band. The shared interface,
square cards, mirrored sides, equipment area and vertical hands remain adaptations.
The native slot index owns combat order; layout never reorders engine entities.

Native observations carry the actual health immediately after each effect.
Godot presents healing and damage through one ordered queue, preserving negative
HP and the first native winner. Neither animation timing nor a final-state
reconciliation may fabricate a lethal dip by applying attacks before earlier
healing. Input and results wait for this queue. This is a presentation contract,
not a second implementation of combat or a change to native effect order.

The native observation contract and LAN version advance together to 0.6.2 so
older loaded binaries fail explicitly and require rebuilding.

## Related

- [Elements evidence and fidelity limits](../../../mods/iconic_elements/RESEARCH.md)
- [Onboarding and previews](0034-iconic-elements-onboarding-and-readable-previews.md)
- [Fidelity and currency policy](0046-elements-fidelity-and-mod-currencies.md)
