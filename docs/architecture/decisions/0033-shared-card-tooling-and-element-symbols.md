# ADR 0033: Shared card-tooling shell and element symbols

Status: accepted

Date: 2026-10-04

## Decision

Core Icons TCG and Iconic Elements use the same Deck/Shop shell and reusable card
browser. The shared shell owns the controls/filter sidebar, inventory column,
deck/detail column and responsive proportions. Optional presentation/data hooks
let the mod supply detached EtG cards, ownership, filters, deck limits and detail
views without registering original IDs in CardDatabase or applying core rules to
EtG decks. This replaces the separate library-based layout from ADR 0032 while
preserving its profile storage, deck identity, economy and navigation boundaries.

Element symbols are shared game assets with recorded CC0 source evidence. Keep
transparent black PNGs, matching white variants and source vectors for repeatable
exports. Icons TCG element types and Original quanta have explicit mappings;
overlapping concepts reuse symbols. Quanta keep their diagonal color pairs, with
a small contrasting black or white symbol in the center. Color remains meaningful
and the symbol provides another way to distinguish elements.

Pillars use flat element-colored artwork on card surfaces. Saved illustration
donors remain available for compatibility and non-card identity surfaces; flat
pillar presentation takes precedence over them. Hidden opponent card faces have
no title, icon, cost, rules or tooltip. Earned native reveal privileges still show
actual cards.

Supersede the two-row match layout in ADRs 0027/0029: creature fields use three
rows, with the original 23-creature capacity, preserved timer/flash corners and
native targeting. Panels extend toward the equipment bands. Any overlap is a
presentation choice and must keep interactive cards and ability captions usable.

## Related

- [Season flow](0032-iconic-elements-season-flow.md)
- [TCG presentation](../../games/icons-tcg/presentation-and-input.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
