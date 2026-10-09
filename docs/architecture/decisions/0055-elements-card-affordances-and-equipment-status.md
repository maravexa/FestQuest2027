# ADR 0055: Elements card affordances and equipment status

Status: accepted

Date: 2026-10-08

## Decision

Iconic Elements uses the shared TCG cursor-adjacent placement for transient card
previews. Field ability captions float immediately below their source square;
hovered squares rise above neighboring rows. Freeze and delay markers render
above all content within their card square. Detail status prose prefixes each
trait with the same badge used on the compact card face, and header/footer quanta
orbs share one 34-pixel size.

Damage tracer tails are one third shorter than the corresponding shared TCG
duration. Other beat effects and cadence retain the shared timing scale.

Equipped weapons and shields are immune to freeze and delay. Equipment receives
one activation when equipped, because summoning sickness applies to creatures,
not equipment. This invariant lives in the native engine so legality, snapshots,
AI and presentation cannot disagree. Fire Shield and Fire Buckler display their
zero block alongside a green `-1` retaliation value.

This supersedes ADR 0054 only where it placed compact ability captions inside
creature squares. It also replaces the Iconic Elements edge-pinned hover choice;
the retained-board and shared pacing decisions otherwise remain unchanged.

## Consequences

- Hover details move consistently with the pointer and flip before clipping.
- Equipment abilities are available on the turn the item enters play.
- Status effects cannot suppress equipped weapon attacks or activations.
- State overlays and trait explanations use the same visual vocabulary.

## Related

- [Elements shared pacing and board scale](0054-elements-shared-pacing-and-board-scale.md)
- [TCG presentation and input](../../games/icons-tcg/presentation-and-input.md)
