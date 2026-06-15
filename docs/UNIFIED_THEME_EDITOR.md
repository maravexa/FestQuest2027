# Unified Theme Editor

CSS-like, in-game theming for every menu/HUD surface, saveable as committable `.tres`.
One editor scene, context-aware, reachable from the title screen, the CyberGIRL Settings
menu, and every mini-game's pause screen.

## Goal

Author UI themes at runtime (colors, fonts/weight, borders, spacing, and even button
text), preview them live, and **Save to Core** — write the theme back into the project as a
`.tres` so it can be `git`-committed, exactly like the Card and Deck editors. Later, custom
themes can ship as mods; first we statically set the project's themes.

## Architecture

### `UITheme` — the token bundle (`shared/types/ui_theme.gd`)
A flat superset of style tokens for **one context**: background/text/border colors, fonts +
`font_weight` (FontVariation embolden) + sizes + outline, `border_width`/`corner_radius`,
`content_margin_h/v` + `separation`, and `text_overrides` (a `theme_key -> String` dict for
editable button/label text). `clone()` deep-copies a working copy for the editor.

### `UIThemeMgr` — the provider (`autoloads/ui_theme_mgr.gd`, autoload)
Holds the **active `UITheme` per context** and is the single source every themeable node
reads from.

- `get_theme(context) -> UITheme` — always non-null (synthesizes a code default for any
  context with no committed `.tres`). Code defaults reproduce today's look exactly, so
  nothing changes until a token is edited.
- `get_color(context, name)`, `get_font(context, role)`, `get_text(context, key, default)` —
  convenience getters. `get_color` also accepts the legacy CyberDeck names
  (`primary/dim/faint/bg_cell/border_normal/disabled`) for churn-free migration.
- `signal theme_changed(context_id)` — emitted on every set/preview/revert/save. Themeable
  nodes connect to this and reapply (the CyberGIRL `_apply_theme()` pattern, generalized).
- `set_active_theme` / `preview_theme` (live, no persist) / `revert_to_committed`.
- `save_theme_to_core(theme) -> Error` — `ResourceSaver.save` to
  `res://shared/data/themes/<context>/<theme_id>.tres`. Read-only `res://` in exported builds
  returns a non-OK code (the editor shows a status message); works in editor/debug.
- The player's **active selection** per context persists to `user://ui_theme_prefs.cfg`
  (so it survives in exported builds where the theme defs are read-only).

### Contexts
`UIThemeMgr.CONTEXTS` (per-game taxonomy): `main_title`, `cybergirl`, and per game
`{tcg,td,empire,fq}_menu`, `{tcg,td,empire,fq}_play`, `{tcg,td,empire}_profile`. Committed
defaults live under `shared/data/themes/<context>/default.tres`.

### CyberGIRL bridge
There is no shipped CyberDeck color-scheme picker (only F9/F10 debug cycling), so
`UIThemeMgr` **drives** the legacy `CyberDeckThemeMgr` from the unified `cybergirl` theme:
`_sync_cyberdeck()` builds a `CyberDeckColorScheme`/`CyberDeckFontSet` from the `cybergirl`
`UITheme` and re-emits `CyberDeckThemeMgr.theme_changed`. Every existing CyberGIRL
`_apply_theme()` handler restyles live with no per-screen changes. Runs at boot and whenever
the `cybergirl` theme changes.

## The editor (`shared/ui/theme_editor/theme_editor.{tscn,gd}`)
A full-screen overlay (`process_mode = ALWAYS`, so it works over a paused game). Open it with
`ThemeEditor.open_for(context_id, host)` — it instantiates into the host's viewport
(viewport-correct) and opens at that context.

- **Context dropdown** (top) switches which context's theme is edited — this is how
  button-less contexts (profile bars, mini-game menus) are reached.
- Grouped token fields (color pickers, spinboxes) + a **Button/Label Text** override editor.
- **Live preview**: edits call `UIThemeMgr.preview_theme()` (emits `theme_changed`, so every wired
  live screen restyles). The preview pane loads the **actual scene** for the selected context into an
  off-screen `SubViewport` (rendered at the project's design resolution) and shows it scaled-to-fit
  via a `TextureRect` (`EXPAND_IGNORE_SIZE` + `STRETCH_KEEP_ASPECT_CENTERED`), so the docked pane is a
  true thumbnail and **Fullscreen** just lets the *same render* grow rather than re-laying-out the
  scene. Because the real title / CyberGIRL / mini-game-menu / profile-bar scenes already restyle on
  `theme_changed`, the preview updates live on every edit with no per-widget mirroring — what you see
  is the real screen, not a facsimile. It's non-interactive (input is never routed into the viewport,
  so the loaded scene's wired buttons can't navigate). Mapped in `_PREVIEW_SCENES`; the `*_profile`
  contexts reuse their game's menu scene, which already floats the themeable `ProfileBar` on top, and
  the instance is kept (not reinstanced) when switching `*_menu ↔ *_profile`. Contexts with no single
  previewable scene yet — the battle/`*_play` screens (not theme-wired) and the FestQuest menus
  (scattered child controllers) — show a **placeholder** instead of a stand-in mock; the SubViewport
  is set to `UPDATE_DISABLED` for those. A **Fullscreen** toggle hides the field list so the preview
  fills the body between the top bar (title / context / close) and bottom bar (Save / Reset / Revert).
- **Save to Core / Revert / Reset to Default** + a status line.

### Entry points
- **Title screen** (`ff27/scripts/main_menu.gd`): "Theme Editor" button under Character
  Creator → `main_title`.
- **CyberGIRL** (`cyber_girl/scripts/settings_panel.gd`, a clone of the Mods panel with a
  "Themes" row): Controls → Settings → Themes → `cybergirl`.
- **Pause screens** via `shared/ui/pause_overlay.gd` (`PauseOverlay`, Resume / Theme / Quit):
  Icons TCG, Icons TD and FestQuest JRPG adopt it on Escape; Empire Icon has a Theme button on
  its native pause menu. Each opens the editor at that game's `*_play` context.

## How to make a screen consume a theme (the Phase 3 pattern)
1. Build UI, **storing references** to the themeable buttons/labels.
2. In `_ready()`: `UIThemeMgr.theme_changed.connect(_on_theme_changed)` then `_apply_theme()`.
3. `_on_theme_changed(ctx)`: `if ctx == MY_CONTEXT: _apply_theme()`.
4. `_apply_theme()`: read `var t := UIThemeMgr.get_theme(MY_CONTEXT)` and restyle the stored
   refs from `t`'s tokens. For buttons, add a themed MenuStyle helper, e.g.:
   ```gdscript
   static func style_menu_button_themed(button: Button, t: UITheme, font_size := 22, min_w := 350, min_h := 50) -> void:
       style_menu_button(button, font_size, min_w, min_h)  # geometry/layout
       var normal := _themed_box(t, t.bg_cell, t.border_normal)
       button.add_theme_stylebox_override("normal", normal)
       button.add_theme_stylebox_override("hover", _themed_box(t, t.bg_hover, t.border_normal.lightened(0.25)))
       button.add_theme_stylebox_override("pressed", _themed_box(t, t.bg_pressed, t.border_normal))
       button.add_theme_color_override("font_color", t.text_primary)
       button.add_theme_color_override("font_hover_color", t.text_hover)
   # _themed_box(t, fill, border) builds a StyleBoxFlat from t.border_width / corner_radius / content margins.
   ```
5. **Button text**: tag a widget with `set_meta("theme_key", &"...")` and in `_apply_theme()`
   set `btn.text = UIThemeMgr.get_text(MY_CONTEXT, &"...", default_text)`.
6. **Fidelity rule**: a context's `default.tres` tokens MUST equal the screen's current
   hardcoded values for every element you theme, or the look changes at boot. Verify in Godot.

## Status
- **Done:** `UITheme` + `UIThemeMgr` + committed defaults; the editor (dropdown, fields,
  text overrides, context-aware **real-scene live preview** — the actual scene rendered into a
  scaled, fullscreenable `SubViewport`, with placeholders for the not-yet-themed play screens —
  Save to Core, Revert/Reset); entry points (title, CyberGIRL Settings, all four pause screens); the
  shared `PauseOverlay`; the **CyberGIRL bridge** (the
  whole CyberGIRL UI is live-themeable + savable); the **title screen** and the **TCG / TD /
  Empire menus** (background + plain buttons restyle live via `MenuStyle.apply_button_theme`,
  font sizes left to `normalize_button_fonts`); and the **profile bar** (bounded — its bottom
  rule restyles per `*_profile` context; the function-coded widgets keep their semantic colours).
- **Deferred (heavier):** FestQuest menus (scattered child controllers), play-screen chrome
  (card_battle board, ei_match HUD, campaign posters, jrpg battle), richer profile-bar tokens
  (the semantically-coloured Shop/Deck/Console widgets), and mod-theme loading.

## Gotchas
- `res://` is read-only in exported builds — Save to Core works in editor/debug; the editor
  reports failure gracefully. A `user://` mod-theme path is the shipped-build story (later).
- Text weight uses `FontVariation.variation_embolden` (no native theme weight constant).
- Borders are flat (width + corner radius); dashed/dotted styles aren't native (later).
- Free "floating" positioning is layout, not a theme token — out of scope; alignment/padding
  are covered.
- No Godot binary in the dev container: hand-review GDScript before committing.
