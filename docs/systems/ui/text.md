# UI Text Standard

Use `UITextStandard` in `shared/ui/text/` for all player-facing UI text. New UI chooses a role; do not introduce arbitrary font sizes or contrast rules.

## Roles

| Role | Base / floor px | Use |
| --- | --- | --- |
| DISPLAY | 48 / 36 | Hero headings |
| TITLE | 26 / 22 | Screen and panel titles |
| SUBTITLE | 20 / 16 | Secondary headings and HUD prompts |
| HEADER | 16 / 14 | Tabs and column headers |
| SECTION | 12 / 11 | Muted group labels |
| BODY | 15 / 13 | Prose and list rows |
| CAPTION | 12 / 11 | Hints and secondary labels |
| STAT | 26 / 20 | Gameplay HUD counters; always outlined |

## Rules

- Do not use literal sizes below 12px for text a player must read. Document any geometric exception with `# text-standard: allow`.
- Dark-panel text uses the shared primary/secondary/muted palette and a luminance floor of 0.60; use `ensure_legible()` for supplied greys.
- Outlines use `max(2, round(size * 0.14))` with `Color(0,0,0,0.85)`.
- The `keep_height` canvas is pinned at 1080 logical pixels. Do not scale text from visible-rect height; use the standard's short-window compensation.
- Use `AUTOWRAP_WORD_SMART` for identifying names instead of truncating them where layout permits.
- Use `CardTextMarkup.colorize()` for semantic card-rule colour rather than authored BBCode.
- Sibling menu tabs divide their row evenly. The active tab uses the standard gold text treatment
  through `MenuStyle.style_tab_state()`; inactive tabs use secondary text.
- Player-facing controls must remain reachable at the supported 1024×600 landscape floor. Avoid
  fixed-width footer rows whose combined minimums exceed the viewport; use equal expanding cells.

Key/value lists use shared key and value columns across their rows. Measure their contents, reserve padding after rounding, and wrap at word boundaries; do not size each row's value position independently. Separate maxima and other named statistics into their own keys.

Responsive text is a default implementation requirement, not a follow-up polish task. Use resize/theme-aware bindings (`attach()` or `UIText`/`UIRichText`) for live layouts. Verify actual wrapping inside the intended panel width and the complete host screen; follow the [UI change acceptance criteria](themes.md#ui-change-acceptance).

## Usage and verification

Use `UITextStandard.apply()`, `attach()`, or `UIText` / `UIRichText`; per-context overrides use `UIThemeMgr` `text_<role>` styles.

Run `tools/check_text_standard.py --strict` and `godot --headless tools/verify_text_standard.tscn` after UI text work. Check new symbol glyphs with `tools/probe_font_coverage.tscn` before relying on them in browser builds.
