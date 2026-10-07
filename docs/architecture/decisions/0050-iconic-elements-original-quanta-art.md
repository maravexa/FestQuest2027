# ADR 0050: Iconic Elements original quanta art

Status: superseded by [ADR 0051](0051-iconic-elements-cc0-mark-symbols.md)

Date: 2026-10-06

## Decision

Iconic Elements uses the full-colour 32×32 `e0.png` through `e12.png` quanta
orbs from the mod's pinned openEtG revision for all player-facing element pips
and enlarged Mark artwork. The files remain byte-identical to upstream and have
recorded source URLs and SHA-256 hashes. Preserve their low-resolution contours
when enlarging them; do not redraw them into generic modern silhouettes.

The Elements community wiki establishes the element names, Mark relationship and
historical use of the twelve quanta symbols. Do not bundle the wiki-hosted 18×18
or Mark-card PNGs without separate license evidence. The openEtG copies are used
because the repository already pins that revision for rules and retains its MIT
license. Chroma comes from the same source set.

Core Icons TCG continues using the shared CC0 monochrome symbol library. Its EtG
mapping remains a compatibility fallback, not the Iconic Elements presentation.
This decision supersedes only ADR 0033's requirement that Iconic Elements compose
the shared silhouettes into diagonal-gradient circles; the shared shell, core
symbol mappings and other presentation decisions remain accepted.

## Related

- [Shared card tooling and element symbols](0033-shared-card-tooling-and-element-symbols.md)
- [Iconic Elements asset record](../../../mods/iconic_elements/assets/original_quanta/README.md)
- [Pinned openEtG source](../../../mods/iconic_elements/third_party/openetg/README.md)
