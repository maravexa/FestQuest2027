# UI Systems

This domain holds shared UI contracts, presentation systems, and reusable editor-facing UI infrastructure.

- [asset-catalogues.md](asset-catalogues.md): shared catalogue ownership, virtual asset pickers and bounded loading.
- [themes.md](themes.md): UI theme tokens, runtime theme selection, and the unified theme editor.

## Touch input

`shared/ui/touch_scroll.gd` is the project-wide touch-scroll path. On touch devices, one finger
pans the nearest overflowing `ScrollContainer` or scrollbar-backed control under the press; this
applies to every mini-game through the `TouchScroll` autoload. Individual games must not add their
own finger-count or drag-speed rules. Still presses continue to the control as taps/long-presses,
while extra fingers are ignored for scrolling and consumed to prevent accidental activation.

The focused regression scene is `tools/verify_touch_ui.tscn`.

Read the relevant game document for context-specific UI behavior and presentation.
