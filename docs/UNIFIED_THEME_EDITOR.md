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
`content_margin_h/v` + `separation`, `text_overrides` (a `theme_key -> String` dict for
editable button/label text), and `text_styles` (a `key -> UITextStyle` dict for the richer
per-widget styles below). `clone()` deep-copies a working copy for the editor (including a clone of
every `UITextStyle`).

### `UITextStyle` — a richer per-widget style (`shared/types/ui_text_style.gd`)
A small bundle for one labelled widget that needs more than a flat colour: glyph `text_color`,
`outline_color`/`outline_width` ("font-border"), `font_size` (0 = keep the consumer's default), and a
box behind the text (`fill_color`, `border_color`, `border_hover_color`, `border_width`,
`corner_radius`, transparent by default). One schema serves two places — the mini-game menu **title
words** (ICONS / & / MINIONS, ICONS / TD, EMPIRE / ICON), keyed `title_word_<i>`, and the profile
bar's **SHOP / DECK** buttons, keyed `shop_button` / `deck_button`. Instances live in
`UITheme.text_styles`; a consumer reads one via `UIThemeMgr.get_text_style(context, key)`, which
synthesises a code default (mirroring the hardcoded look) for any key not yet committed.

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
- **Context-specific field list.** The left panel is built per context (`_rebuild_fields`), not a
  fixed list:
  - *Title / CyberGIRL / mini-game menus* get the full flat-token groups (colors, fonts, borders,
    spacing) + the **Button/Label Text** override editor.
  - *Mini-game menus* additionally get a **Title Words** section — one group per heading word
    (color, outline color + width, font size, and an off-by-default box), driven by
    `UIThemeMgr.TITLE_WORDS` and bound to the working theme's `title_word_<i>` `UITextStyle`.
  - *Profile-bar contexts* (`*_profile`) get a focused **Profile Bar** set — the bar's bottom-rule
    color plus full **SHOP** and **DECK** button groups (text, outline, font, fill, border, hover
    border, corner radius). The generic token list is hidden there because the floating bar ignores
    it, so previously those fields did nothing; now every field updates the live preview.
- **Live preview**: edits call `UIThemeMgr.preview_theme()` (emits `theme_changed`, so every wired
  live screen restyles). The preview pane loads the **actual scene** for the selected context into an
  off-screen `SubViewport` (rendered at the project's design resolution) and shows it scaled-to-fit
  via a `TextureRect` (`EXPAND_IGNORE_SIZE` + `STRETCH_KEEP_ASPECT_CENTERED`), so the docked pane is a
  true thumbnail and **Fullscreen** just lets the *same render* grow rather than re-laying-out the
  scene. Because the real title / CyberGIRL / mini-game-menu / profile-bar scenes already restyle on
  `theme_changed`, the preview updates live on every edit with no per-widget mirroring — what you see
  is the real screen, not a facsimile. It is **hover-live but click-inert**: the preview forwards only
  mouse-*motion* into the viewport (remapped through the letterbox by `_texture_to_viewport`), so the
  wired widgets show their hover states — menu-button hovers, the SHOP/DECK border lift — while button
  presses are never forwarded, so nothing navigates. Mapped in `_PREVIEW_SCENES`; the `*_profile`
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
6. **Rich per-widget styles** (a coloured/outlined word or a branded button): read a `UITextStyle`
   with `UIThemeMgr.get_text_style(MY_CONTEXT, &"key")` and apply it — `MenuStyle.apply_title_word_theme`
   for a heading word, or build the box + label overrides yourself (see `ProfileBar._apply_branded_button`).
   Add the key + its code default to `UIThemeMgr.default_text_styles` (and, for a title row,
   `TITLE_WORDS`); the default is the fallback when a committed theme has no `text_styles`, so the look
   is preserved at boot even before any `default.tres` carries the styles, and the editor seeds editable
   fields from it.
7. **Fidelity rule**: a context's code default (or `default.tres`, if it carries the token) MUST equal
   the screen's current hardcoded values for every element you theme, or the look changes at boot.

## Status
- **Done:** `UITheme` + `UITextStyle` + `UIThemeMgr` + committed defaults; the editor (dropdown,
  **context-specific** field list, text overrides, context-aware **real-scene live preview** — the
  actual scene rendered into a scaled, fullscreenable `SubViewport`, now **hover-live** (motion-only
  forwarding), with placeholders for the not-yet-themed play screens — Save to Core, Revert/Reset);
  entry points (title, CyberGIRL Settings, all four pause screens); the shared `PauseOverlay`; the
  **CyberGIRL bridge** (the whole CyberGIRL UI is live-themeable + savable); the **title screen** and
  the **TCG / TD / Empire menus** (background + plain buttons restyle live via
  `MenuStyle.apply_button_theme`, font sizes left to `normalize_button_fonts`, **plus the title
  words** ICONS / & / MINIONS etc. via `MenuStyle.apply_title_word_theme`); and the **profile bar**
  (its bottom rule **and the SHOP / DECK buttons** — fill, border, hover border, text, outline, font —
  restyle per `*_profile` context; the remaining function-coded widgets keep their semantic colours).
- **Deferred (heavier):** FestQuest menus (scattered child controllers), play-screen chrome
  (card_battle board, ei_match HUD, campaign posters, jrpg battle), the remaining profile-bar widgets
  (the doubloon counter, the `>_` Console button, the avatar frame), and mod-theme loading.

## Gotchas
- `res://` is read-only in exported builds — Save to Core works in editor/debug; the editor
  reports failure gracefully. A `user://` mod-theme path is the shipped-build story (later).
- Text weight uses `FontVariation.variation_embolden` (no native theme weight constant).
- Borders are flat (width + corner radius); dashed/dotted styles aren't native (later).
- Free "floating" positioning is layout, not a theme token — out of scope; alignment/padding
  are covered.
- No Godot binary in the dev container: hand-review GDScript before committing.
