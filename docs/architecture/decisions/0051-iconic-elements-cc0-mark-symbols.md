# ADR 0051: Iconic Elements CC0 Mark symbols

Status: accepted

Date: 2026-10-06

## Decision

Iconic Elements uses the twelve user-supplied 128×128 CC0 Mark images for both
Mark card artwork and player-facing quanta symbols. Runtime PNGs remove only the
connected opaque white canvas so the symbols compose correctly in small UI pips;
the supplied WebPs remain unchanged under `assets/import/marks/` and both source
and output hashes are recorded.

Original has twelve elemental Marks and the supplied set therefore has no Chroma
image. Element zero retains the pinned openEtG rainbow orb for Chroma-only costs.
No other player-facing element uses the openEtG orb set. Core Icons TCG continues
using its shared monochrome CC0 library.

This decision supersedes ADR 0050's use of the openEtG orbs for elements 1–12.
It does not change the shared shell or fallback mappings owned by ADR 0033.

## Related

- [CC0 Mark asset record](../../../mods/iconic_elements/assets/marks/README.md)
- [Superseded openEtG orb decision](0050-iconic-elements-original-quanta-art.md)
- [Shared card tooling and element symbols](0033-shared-card-tooling-and-element-symbols.md)
