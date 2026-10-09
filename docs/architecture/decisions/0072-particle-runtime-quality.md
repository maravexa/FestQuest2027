# ADR 0072: Particle runtime quality and catalogue caches

- Status: Accepted
- Date: 2026-10-09

## Decision

Particle quality is a per-game `MiniGameSettings` video enum with stable values Off, Low,
Medium, and High. Icons TCG (`tcg`), Icons TD (`td`), and Iconic Elements
(`iconic_elements`) own independent values; High is the compatibility default. Animation speed
remains shared by the TCG rules host and Elements and is not part of this policy.

Shared runtime effects accept a settings-game identity separately from their particle catalogue
context. Quality may reduce cosmetic density and composite complexity or omit cosmetic emitters,
but must not alter simulation timing, authoritative RNG, required concealment, readable basic
feedback, or authored preset IDs. Live changes retire effects that exceed the new budget.

The preset library maintains a context-indexed effective catalogue. A context-local mod resource
deterministically shadows a core resource with the same ID. Both successful and missing lookups are
cached and editor saves/reloads invalidate the affected context. Color mappings follow the same
load-once/invalidate-on-save rule.

Particle profile browsers may build all lightweight buttons, but only a bounded visible set may
own active emitters, timers, or composite companions. Their grid adapts its column count to the
available width.

Profile buttons used directly by authoring forms and the full particle editor are explicit authored-
fidelity exceptions: one standalone preview remains live regardless of gameplay quality. Catalogue
browsers still own a separate bounded active-preview pool and suspend filtered/offscreen tiles.

## Consequences

- Settings identity (`td`), theme identity, and particle context (`icons_td`) remain distinct.
- Full authoring previews may show authored fidelity, while browsers and gameplay remain bounded.
- Rendered device profiling is still required to tune the initial numerical budgets.

## References

- [ADR 0058](0058-shared-particle-presets-and-editor.md)
- [ADR 0069](0069-live-particle-profiles-and-quanta-beams.md)
- `shared/vfx/particle_quality.gd`
- `shared/util/particle_preset_library.gd`
