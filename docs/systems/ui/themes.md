# Unified Theme Editor

CSS-like, in-game theming for every menu/HUD surface, saveable as committable `.tres`.
One editor scene, context-aware, reachable from the title screen, the CyberGIRL Settings
menu, and every mini-game's pause screen.

## Shared menu and profile standard

Menu headings use a title without a subtitle or tagline underneath. Reserve vertical space for
the menu's controls and content. Put necessary instructions in help or next to the control they
explain. This is the default for new and revised menus across all games and mods; see
[ADR 0030](../../architecture/decisions/0030-menu-titles-without-subtitles.md).

Main-menu action colors are semantic and survive theme changes: Exit/Back white on red,
Mods orange on black, Campaign currency/Shop gold on black, Quick Play (including
Play/Skirmish) silver on black, Multiplayer Deck purple on black, and editor entries green
on black. `MenuStyle` owns these treatments. Campaign text keeps the same gold through
hover and focus. Icons Mini's Play action uses green on black.

`ProfileBar` reserves 112 canvas pixels. Wide layouts use 76-pixel-tall controls; compact
layouts use a 56-pixel profile/currency row and 56-pixel actions below. Currency matches
the action height. Sound, Console and Exit are square; Shop and Deck are 1.6 times as wide
as their height. ProfileBar's X uses red on black. Console draws its glyph with compact
interior padding; Shop, Deck and currency use tighter padding to keep their labels prominent.
The banner fills the top-left section without outer padding. Hosts use
`ProfileBar.BAR_BOTTOM + 16` for content clearance. See [ADR 0023](../../architecture/decisions/0023-profile-proportions-and-mini-carousel.md).

## Responsive geometry standard

Responsive UI preserves both ownership and geometry; fitting a smaller viewport is not permission
to draw one sibling over another or distort a preview. Unless a control is an intentional overlay
documented by its owner, sibling rectangles must not intersect. Container allocation, explicit
layout bounds or scrolling must keep each control inside its parent and its actionable area clear.

Fixed-ratio content—cards, banners, board rows, portraits and preview canvases—keeps its authored
aspect ratio. When the full-width form does not fit, scale it down and center it, or put the owning
region in a scroll container; do not stretch it or allow a minimum size to widen/cover neighboring
content. A composite preview must preserve the production component's structural proportions and
meaningful regions rather than substitute an arbitrary grid.

New and revised screens must be exercised at the supported 1024×600 landscape floor and at a
portrait/narrow layout. Checks should assert sibling separation, parent/viewport containment and
important aspect ratios—not only that nodes exist. Hover/focus chrome may extend visually outside a
base rectangle only when it does not obscure another control or intercept that control's input.

## UI change acceptance

These criteria apply by default to new and revised UI in every game and mod, including shared components:

- Use the [responsive text roles](text.md) and their resize/theme bindings. Reflow real identifying names, long descriptions and localized-length text inside the intended component width; do not compensate for wrapping by expanding a small panel across the screen or shrinking readable text below its role floor.
- Start from the existing component's proportions. Preserve each component's intended dimensions and a bounded preferred width. Card inspection side panels remain narrow and span the full adjacent card height; TCG gear slots retain empty placeholders. Check their occupied area and the host controls they obscure, as well as containment and aspect ratio. Do not change a card flank's established height to fit sparse content.
- Exercise the actual production entry points and their surrounding screen. A card inspection change must be checked in matches and Oracle/reward views, not only in a standalone fixture. Review whole-screen screenshots with the triggering card, relevant controls and dismiss action visible; cropped component shots are supplementary.
- Check widescreen by default (for example 1280×720 and 1920×1080), the supported 1024×600 landscape floor, and 4:3 as the narrowest target (1024×768), with normal/enlarged or handheld text settings using the project's real stretch/canvas policy. Portrait is not a supported acceptance target; any exceptional portrait probe must be clearly marked supplemental and must not drive production layout. Record actual canvas/rendered dimensions: a portrait-sized window may still letterbox a landscape canvas. Include sparse and dense data, long labels, repeated opens and supported aspect changes. Assert concrete dimensions, text wrapping, content fit and control accessibility. Node existence and viewport containment alone are insufficient.
- Keep help and interactions appropriate to mouse, controller and touch. Verify focus/confirm/cancel, tap/release, drag cancellation and dismiss behavior as applicable; transient hover content must not depend on touch scrolling. Use shared semantic action styling for equivalent controls.
- Report separately what passed static checks, synthetic input, rendered context review, exported runtime and physical-device testing. A passing fixture or desktop screenshot does not certify phone readability or gestures. Record missing device acceptance rather than claiming it passed. If an existing check accepts an unusable layout, strengthen the acceptance check against the intended UI contract before treating the work as complete.

## Menu chrome lifetime

Collapse/expand arrows stay in their owning screen's canvas and sibling draw order, not an
elevated Z layer. Expanded deck content remains under its wrapper and returns to the dock when
hidden. Migrated full-screen ProfileBar overlays register with the viewport-owned overlay host so older
screen chrome cannot draw through them; local Z values remain internal composition values. See
[ADR 0198](../../architecture/decisions/0198-owned-ui-overlay-scopes.md). Owner-hidden or owner-freed popups must retire their
separate root/canvas-layer surfaces. `tools/verify_menu_layout_refresh.tscn` checks these transitions
and can render coverage checks with `-- --no-mods --capture` and isolated test data.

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

A **third** consumer now shares the schema: the eight **text roles** keyed `text_display`,
`text_title`, `text_subtitle`, `text_header`, `text_section`, `text_body`, `text_caption`,
`text_stat` — the tiers every screen's ordinary text is built from (`UITextStandard`; see
`docs/systems/ui/text.md`). These behave differently from the title-word / branded-button
keys in two ways worth knowing:

- **Zero means "defer to the role", not "none".** `font_size = 0` keeps the role's responsive
  size and `outline_width = 0` keeps the role's own outline decision. Committing a non-zero value
  *pins* that dimension and takes the text off the responsive path — which is a legitimate choice,
  just an explicit one. The editor labels these fields accordingly.
- **Their defaults do NOT live in `UIThemeMgr`.** They come from
  `UITextStandard.default_role_styles()`. `UIThemeMgr` is a generic theme store and must not
  reference a `class_name` global: an autoload cannot rely on those being registered when its
  `_ready()` runs, and doing so threw `Nonexistent function` five times at boot under `--script`.
  `get_text_style` therefore returns **null** for an uncommitted role key, and each consumer
  supplies the default — `UITextStandard.apply()` at runtime, and the editor's
  `_ensure_text_style()` when seeding fields.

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
- `save_theme_to_core(theme) -> int` (an Error code) — `ResourceSaver.save` to
  `res://shared/data/themes/<context>/<theme_id>.tres`. Read-only `res://` in exported builds
  returns a non-OK code (the editor shows a status message); works in editor/debug.
- The player's **active selection** per context persists to `user://ui_theme_prefs.cfg`
  (so it survives in exported builds where the theme defs are read-only).

### Contexts
`UIThemeMgr.CONTEXTS` (per-game taxonomy): `main_title`, `cybergirl`, and per game
`{tcg,td,empire,arena,brawl}` × `{menu,play,profile}`. Committed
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
- **Pause screens** via `shared/ui/pause_overlay.gd` (`PauseOverlay`, Resume / Settings / Quit):
  Icons TCG and Icons TD adopt it on Escape; Empire Icon has a Theme button on
  its native pause menu. Each opens the editor at that game's `*_play` context.
  **Theme now sits inside the pause menu's `Dev Settings` submenu** (alongside "3D Objects"), and
  that submenu's button only appears when `DevTools.is_dev_tools_enabled()` — the theme editor is an
  authoring tool, not a player-facing option, and it was being offered mid-match between Resume and
  Quit. The editor opens at `ThemeEditor.OVERLAY_Z_INDEX`, above the pause menu it was launched from
  and above whatever the play screen has raised (the Icons TCG hand panel sits at z 10).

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
7. **Ordinary text** (the common case — you do not need a bespoke `UITextStyle` key for it): call
   `UITextStandard.attach(label, UITextStandard.Role.BODY, {"context": MY_CONTEXT})`. That one call
   gives the label its size tier, contrast floor, outline policy, live re-styling on window resize
   **and** on `theme_changed` for this context. Prefer this over hand-rolling a size + colour; see
   `docs/systems/ui/text.md` for the role table. A layer usually declares its context once as
   a `TEXT_CONTEXT` const and passes it from its text-building helper.
8. **Fidelity rule**: a context's code default (or `default.tres`, if it carries the token) MUST equal
   the screen's current hardcoded values for every element you theme, or the look changes at boot.

## Status
- **Done:** `UITheme` + `UITextStyle` + `UIThemeMgr` + committed defaults; the editor (dropdown,
  **context-specific** field list, text overrides, context-aware **real-scene live preview** — the
  actual scene rendered into a scaled, fullscreenable `SubViewport`, now **hover-live** (motion-only
  forwarding), with placeholders for the not-yet-themed play screens — Save to Core, Revert/Reset);
  entry points (title, CyberGIRL Settings, the three pause-screen adopters); the shared `PauseOverlay`; the
  **CyberGIRL bridge** (the whole CyberGIRL UI is live-themeable + savable); the **title screen** and
  the **TCG / TD / Empire menus** (background + plain buttons restyle live via
  `MenuStyle.apply_button_theme`, font sizes left to `normalize_button_fonts`, **plus the title
  words** ICONS / & / MINIONS etc. via `MenuStyle.apply_title_word_theme`); and the **profile bar**
  (its bottom rule **and the SHOP / DECK buttons** — fill, border, hover border, text, outline, font —
  restyle per `*_profile` context; the remaining function-coded widgets keep their semantic colours).
- **Done (2026-08, text):** the editor's **Text Roles** section — all eight tiers editable per
  context, with the box fields hidden (these are labels, not buttons) and the zero-means fields
  relabelled. The `*_play` contexts are no longer write-only: `tcg_play`, `td_play`, `empire_play`,
  `arena_play` and `brawl_play` are each **read** by their layer's text entry point
  (`EIWidgets`, `IAMatchController._hud_label`, `IBMatchController._outline_hud`,
  `TDBattleController._stat_label` + `TDPreviewPopup`, and the TCG battle preview widgets), so
  editing a role restyles a whole surface. `brawl_play` also gained its first entry point — a
  Theme button on the Brawl pause menu, mirroring Arena's.
- **Deferred (heavier):** play-screen **chrome** — panels, borders and backgrounds on the
  card_battle board, the ei_match HUD and the campaign posters (their *text* is now themed, their
  boxes are not) — the remaining profile-bar widgets (the doubloon counter, the `>_` Console
  button, the avatar frame), and mod-theme loading.

## Gotchas
- `res://` is read-only in exported builds — Save to Core works in editor/debug; the editor
  reports failure gracefully. A `user://` mod-theme path is the shipped-build story (later).
- Text weight uses `FontVariation.variation_embolden` (no native theme weight constant).
- Borders are flat (width + corner radius); dashed/dotted styles aren't native (later).
- Free "floating" positioning is layout, not a theme token — out of scope; alignment/padding
  are covered.
- **An autoload must not reference a `class_name` global** (see the `UITextStyle` section above):
  global classes are not reliably registered when autoload `_ready()` runs. Keep such data with the
  class that owns it and let consumers pull it.
- **GDScript static functions are unreachable under `--script`** in Godot 4.7 — the call reports
  `Nonexistent function '<name>' in base 'GDScript'` whether it goes through the `class_name` or a
  `preload()` const, while script *constants* resolve normally. Headless tests for a static API
  must run as a **scene** (`godot --headless some_test.tscn`); see `tools/verify_text_standard.tscn`.
- On the primary dev machine `/usr/bin/godot` is Godot 4.7.1 and headless works — prefer a real
  compile (`--headless --editor --quit`) over hand-review. Hand-review only where no binary exists.

## Shared dropdown selectors

Use `ThemedDropdown.make(context)` for runtime selectors. The default custom popup
filters live from the selector line, supports Up/Down/Enter/Escape, and preserves
OptionButton IDs, metadata and selection indices. Use `set_item_text_color(index,
color)` for semantic text colors and `add_icon_item` / `set_item_icon` for thumbnail
art. Non-square icons are padded to a bounded square; deck portraits use
`DropdownBadgeFactory.square_thumbnail()` for a cropped profile image. Disabled
entries and group separators remain non-selectable when filtering.

Pass the owning UI theme context explicitly; resource override IDs and settings
game IDs are not theme IDs. Particle Editor uses `td_menu` for IconsTD authoring
and `tcg_menu` for core/Elements authoring; Elements sandbox selectors use `tcg_menu`.
Read stable item IDs or metadata for domain values, not filtered display positions.

Face and list use the same font metrics by default. Taller faces can grow their
text; hosts with responsive font ownership call `refresh_face_metrics()` after
resizing. Custom popup lifecycle signals are `popup_opened` / `popup_closed`.
See [the shared selector decision](../../architecture/decisions/0007-shared-searchable-dropdown.md).

## Shared action button

Use [MenuActionButton](../../../shared/ui/menu_action_button.gd) or its
[scene](../../../shared/ui/menu_action_button.tscn) for ordinary menu/editor
actions. `make(label, callable, options)` accepts context, intent, accent, font and
minimum dimensions, alignment, sound identity/handler or opt-out, and optional
start/end widgets. Keep the owning screen's theme context explicit. The default
label is centered; equal margins reserve the larger end widget's width. Natural
width follows responsive text metrics; `minimum_width` is a lower bound and
`max_label_width` bounds unusually long labels. Slots own
only fresh parentless passive controls and reject foreign ownership. Put separate
interactive controls beside the action. The shared AudioMgr hook remains the
only click owner. Native UI pad fallbacks preserve existing key/pad mappings.
See [ADR 0165](../../architecture/decisions/0165-shared-action-button-contract.md),
[ADR 0166](../../architecture/decisions/0166-native-menu-pad-fallbacks.md) and the
[bounded migration evidence](../../audit/2026-11-10-action-ui-followups.md).
