# Original quanta symbols

These 32×32 PNGs archive the full-colour element/quanta orbs used by the pinned
openEtG client. Iconic Elements now uses the supplied [CC0 Mark symbols](../marks/README.md)
for elements 1–12. Only `e0.png` remains a runtime dependency because the
twelve-Mark set has no Chroma image.

The files are copied byte-for-byte from `serprex/openEtG` revision
`1a86d6f81e020d781ad7c203cede320cced1ca64`, the same revision as the vendored
rules engine. Upstream distributes the repository under the MIT license retained
at [`../../third_party/openetg/license`](../../third_party/openetg/license).
[`manifest.json`](manifest.json) records each raw URL and SHA-256 digest.

The Elements community wiki independently identifies the same twelve symbols as
the element/quanta icons and links 18×18 copies from its element and Mark pages.
Those wiki-hosted copies are not bundled: their file pages do not provide a clear
asset license, while the pinned openEtG copies have repository-level license
provenance. Chroma (`e0.png`) comes from openEtG and is retained for costs that
may consume any element.

Run `python3 mods/iconic_elements/assets/build_quanta.py --check` from the
repository root to verify the active CC0 set and retained Chroma image.
