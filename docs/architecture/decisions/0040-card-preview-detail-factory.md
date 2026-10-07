# ADR 0040: Shared card presentation construction and loading

Status: accepted

Date: 2026-10-05

## Decision

`CardPreviewController` constructs its detail panel through the overridable
`_create_detail_panel()` factory, returning a `CardDetailCreaturePanel`.
The shared controller continues to own the panel's placement, sizing, hover
timing and lifecycle. Alternate rules presentations supply their detail subclass
at construction instead of building and discarding the default panel.

Asset picker variants likewise retain `ImagePickerGrid`'s bounded thumbnail
scheduler and provide only the main-thread texture-resolution hook. The mod's
art picker resolves the active donor skin through this hook rather than starting
unbounded asynchronous requests while constructing every cell. Default asset
pickers retain their existing texture selection. Deferred results must tolerate
the picker and its cells being freed or rebuilt.

Iconic Elements uses this seam for native card text and quanta presentation.
Its native engine remains the authority for Original rules; sharing presentation
does not authorize translating those rules into core Icons combat or AI.

## Related

- [Shared card tooling](0033-shared-card-tooling-and-element-symbols.md)
- [TCG presentation](../../games/icons-tcg/presentation-and-input.md)
