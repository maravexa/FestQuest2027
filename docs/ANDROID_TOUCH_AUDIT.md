# Android / Touchscreen Audit — Icons TCG micro build

Audit + remediation record for making the **Icons TCG standalone** (the `tcg_only,season_s25`
micro build) playable on a touch-only Android device. Everything here is scoped to screens
reachable in that build; the other mini-games and the FQ/VR layers were explicitly out of scope.

## Build environment (done)

- **Android SDK** at `~/Android/Sdk` (`cmdline-tools`, `platform-tools`, `build-tools;35.0.0`,
  `platforms;android-35`), licenses accepted. Debug keystore generated at
  `~/.local/share/godot/keystores/debug.keystore` (pass `android`, alias `androiddebugkey`).
- Godot editor settings (`editor_settings-4.7.tres`): `android_sdk_path` was already set;
  `java_sdk_path` now points at `/usr/lib/jvm/java-26-openjdk` — Godot refuses to export
  (even a non-gradle APK) without a valid JDK path.
- **Export preset**: `"Icons TCG — Android"` (preset 5) in `export_presets.cfg` mirrors the
  Linux/Windows micro-build presets (`custom_features="tcg_only,season_s25"`, identical
  `exclude_filter`), arm64-v8a only, non-gradle, `com.maravexa.iconstcg`, immersive mode.
  Stock Android export templates — the custom 3D-less engine template exists only for desktop,
  so the APK keeps the stock (larger) binary; the `.pck` content is identical in spirit.
- `project.godot`: `display/window/handheld/orientation=4` (sensor landscape). The default
  `emulate_mouse_from_touch=true` is load-bearing: every pointer path below receives taps as
  left-button mouse events.
- Headless export works: `godot --headless --export-debug "Icons TCG — Android" <path>.apk`.

## The touch input model (what was built)

All touch behaviour is gated on `UITouch.is_touch_device()` (`shared/ui/touch_input.gd`) —
**a mouse-driven desktop is bit-identical to before**. The model:

| Desktop gesture | Touch equivalent | Mechanism |
|---|---|---|
| Left click | Tap (commits on **release**) | `UITouch.LongPressTracker` in `HandCard` / `CardSlot` |
| Right click (stance toggle in battle; pinned detail preview in deck builder/browser) | **Long-press** (0.55 s, 24 px slop) | same trackers, emitting the existing right-click signals |
| Double click (deck add/remove) | Double-tap | Godot's touch emulation carries `double_click` through |
| Hover → card preview | Tap-to-inspect: the emulated cursor moves to the tap point, so `mouse_entered` fires and the preview appears and **stays** until the next tap elsewhere | pre-existing hover path, unchanged |
| Hover → native tooltip | **Long-press over any control with `tooltip_text`** pops a floating panel | `TouchTooltip` autoload (`shared/ui/touch_tooltip.gd`) |
| OS cursor | Hidden on mobile touch platforms | `UITouch.should_hide_cursor()` in `TouchTooltip._ready` |

The two long-press consumers never collide: `HandCard`/`CardSlot` carry no `tooltip_text`, and
tooltip-bearing controls (pillar strips, filter toggles, stat rows) have no right-click action.

### Touch target size floors

`UITouch.button_height(px)` / `UITouch.min_target(px)` floor a control's smallest dimension at
**48 canvas px** on touch devices only (identity on desktop). Applied at the shared builders, so
one edit covered dozens of call sites:

- `MenuStyle.style_menu_button` — every styled menu button in the game (deck-builder action rows
  at 40, post-game 36, conjure Back 36, card-summary/close 36, mute 34, settings 38–46 …).
- `CombatLogController` in-match top bar — 34 → 48 on touch (Exit X, sound, speed, LOG toggle,
  filter dropdown); `CardBattleController` reads `control_height()` so overlays track it.
- `BottomBarController` — END TURN / HAND bar interior 24 → 48; hand-panel offsets follow
  `bar_height()`.
- `ThemedDropdown` — face and popup-row vertical padding floored so rows reach ~48 (the height
  estimate in `_layout_custom_popup` uses the same `_row_pad_v`, so the popup still measures).
- Card browser filter chips (30 → 48) and flat label/season toggles (glyph-height → 48).
- Deck-builder skin scroller ◀ ▶ (32 wide → 48), jukebox steppers (36×32 → 48×48), profile tab
  headers, `EditorNavBar` BACK, audio sliders (32 → 48 drag band).

## Verified

- `tools/verify_scripts_parse.tscn`: **PASS** (735 scripts, 0 new failures).
- Headless `--tcg-only` boot: no new startup errors (`TouchTooltip` loads clean).
- Debug APK exports end-to-end and signs (≈66 MB with S25-only art).

## Round 2 (on-device feedback)

**Two-finger swipe scrolling** — `TouchScroll` autoload (`shared/ui/touch_scroll.gd`). Godot's
ScrollContainer only pans on unconsumed single-finger drags, and the tile grids consume their
pointer events, so nothing swiped. Two fingers anywhere in a scrollable region now pan it: the
target is the nearest overflowing ScrollContainer (or any control with `get_v_scroll_bar()`:
RichTextLabel, ItemList, Tree) above the pointer; one finger stays the tap/long-press pointer;
index>=1 touches are consumed so a second finger never presses a button.

**"?" hover-info toggle** — the match top bar (touch devices only) gets a "?" toggle that
switches the hover card-info preview off/on, because on touch a tap is hover and click at once
and the panel can cover the squares the player is about to play. State persists as
Settings → Video → **Card Hover Info** (`MiniGameSettings`, key `hover_info`, read by
`CardPreviewController.hover_info_enabled()` which gates `queue_preview`; `show_card_floating`
— the deliberate pinned preview — is not gated).

**Phone text sizes** — two central levers plus site fixes:
- `UITextStandard.growth_for` now uses a density-aware floor (`min_physical_px()`): on touch
  screens the 12 px floor scales with dpi (ref 230 dpi, ≤2×, growth cap 1.6), so every
  role-routed label (CAPTION/SECTION 12 → ~19, BODY 15 → ~23 on a 440 dpi phone) lifts itself.
- `UITouch.font_px(authored)` mirrors that recipe for RAW font-size call sites (identity on
  desktop). Wired into `MenuStyle.style_menu_button` (pause menu, victory buttons, settings
  rows) and batch-applied to ~130 hardcoded `add_theme_font_size_override` sites across the
  player-facing TCG screens (post-game stats, deck builder hints/status, filter chips,
  settings popup, audio panel, confirm dialogs, conjure menu, board captions, dropdowns —
  including ThemedDropdown's 11 px minimum).
- Named fixes: bottom-bar HAND/END and post-game Continue had NO font override (theme 16 px) —
  now explicit `font_px(16)`; the STUNNED/FROZEN overlay and ZZZ labels lift before tile
  scaling; `BattleInfoPopups` built its `DeckPillarStrip` without the popup's 2× `ui_scale`
  (straight bug, fixed).
- Not lifted (fit-critical, flagged): card tile stat pips / fallback names (`_scaled()`
  shrink-to-fit), identity-square HP fit-to-box (floor 6 px), `card_detail_creature_panel`'s
  proportional sizes.

## Round 3 (layout for small screens)

**The unified red ✕** (`shared/ui/exit_button.gd`). Every menu used to end in a full-width bottom
bar whose only content was BACK — 70–110 px of the 1080 px canvas, on the axis a phone has least
of. Back is now one red ✕ chip in the **top-right corner**, in the same family as the ProfileBar's
">_" (green) and SOUND (white) chips. Two hosting shapes:
- `ProfileBar.exit_action = <callable>` builds one as the bar's right-most child. Wired on
  Campaign, About, Dev Console, Mods, Guild Select (Quickplay), Deck Builder / Shop, Card Editor,
  Player Profile, Profile Manager, and both multiplayer screens.
- `ExitButton.make_floating(host, action)` for a screen with no bar (the bracket selector).
The main menu deliberately has **no** ✕: its EXIT is a menu item, since there is nowhere to go back
to. Each screen's action is unchanged (`back_requested.emit()` / `_on_back_pressed()`) — only its
home moved, so no host rewiring was needed.

**Bottom-bar contents that had to go somewhere** — `ProfileBar` grew two host slots,
`add_left_widget()` (right of the profile row) and `add_right_widget()` (left of the chip cluster):
- **DECK EDITOR / CARD EDITOR** — `EditorNavBar` is no longer a 60 px bottom strip. It is a compact
  dev-only cluster in the top bar's LEFT slot; it lost its BACK button and its spacer, and its
  `back_requested` signal is gone.
- **Achievement progress %** — moved into the top bar's RIGHT slot (Player Profile), still shown
  only on the Achievements tab.
- **Picture / Banners / Colors** — became the Profile page's own **left panel** (a stacked column,
  `SUBTAB_PANEL_WIDTH`) instead of a row on the shared bottom bar.
- **START MATCH** (Guild Select) stays, now centred without the two spacers BACK needed.

**Multiplayer, rebuilt for mobile** (`multiplayer_browser_controller.gd`,
`multiplayer_lobby_controller.gd`): both screens now carry the **ProfileBar** they never had (top
margin raised to 150 to clear it), and both use a **20% action column / 80% content** split
(`ACTION_COLUMN_RATIO` / `CONTENT_COLUMN_RATIO`) instead of a centred row of wide buttons under the
content. Action buttons are `ACTION_BUTTON_HEIGHT = 72` at font 24, filling the column. The
browser's redundant subtitle ("Local network games on this subnet" — it restated the title's "LAN")
is deleted, "JOIN AS SPECTATOR" shortened to "SPECTATE" for the narrower column, and the server
list's rows got touch-height separation. The lobby's roster gained the **ScrollContainer** it never
had (it seats up to `MAX_PEERS`), its role line moved into the action column (it carries live
information, unlike the browser's subtitle), and its raw 20/22 px fonts now go through
`UITouch.font_px`.

**Jukebox** (`jukebox_panel.gd`): the footer's hand-packed row (a spacer, the cycle button, a VBox
of two half-height steppers, then a picker — none of them aligned) is replaced by ONE four-column
**GridContainer** — caption | ◀ | value | ▶ — carrying VISUALS, PALETTE, HOLD and FADE, with the
cycle toggle spanning underneath. Every control is `CONTROL_HEIGHT = 80`, double the old 40/32, and
the browser column's filter / STOP / menu-music buttons match it. `_build_picker`, `_build_stepper`
and `STEPPER_HEIGHT` are gone.

**The bracket selector, repaired.** It had not compiled since `BracketProgress`'s static registry
moved to `TournamentMgr`: `BracketSelector.get_progress_for_bracket` still called the removed
`BracketProgress.get_progress` / `.create_for`, so the whole screen failed to attach its script and
sat in `verify_scripts_parse`'s `KNOWN_BROKEN` baseline. It now calls `TournamentMgr.get_or_create`,
which also means a bracket first touched there is REGISTERED and therefore saved. Behind that break
was a second bug the dead script had hidden: `_detail_panel.visible = false` and
`_populate_bracket_list()` sat at the bottom of `_unhandled_input` instead of `_ready`, so the
bracket list was only ever built after an Esc press — which also left the screen. Both fixed, the
baseline entry deleted, and the screen verified end to end (2 brackets listed, selection opens the
detail panel with 3 rounds, Begin Round enabled).

**ESC no longer asks for confirmation outside a match.** `BackPrompt` — the "press Esc again to
confirm" dialog — is deleted, along with its use in all nine menu screens; Esc/pad-B now leaves
immediately. No battle screen ever used it (an active match is guarded by `PauseOverlay`), so the
class had no remaining callers.

## Round 4 (small-screen layout corrections)

**Global UI scale** — `VideoSettings` gained a `ui_scale` key (Auto / 75% … 200%), applied to the
root window's `content_scale_factor`, which multiplies the whole canvas at once. It sits in
`DISPLAY_KEYS` so it appears in every settings surface (the mini-game Settings → Video tab and the
overworld pause menu's Video panel, which iterates `VideoSettings.ORDER`). **Auto** returns 1.0 on
desktop — `keep_height` already renders the UI at the same proportion of a 4K panel as a 1080p one
— and scales up with density on a touchscreen (1.15 / 1.3 / 1.5 by dpi), which is the case that
actually breaks. A higher factor means bigger UI and correspondingly fewer logical pixels to lay
out in; that trade is the point of exposing it.

**The ✕ is a bold perfect square, and it is everywhere.** `ExitButton` now sizes itself to
`glyph_size + 2 * margin` on both axes (one `margin`, not an h/v pair) and pins that with
`custom_minimum_size`. The glyph is outlined in its OWN colour, which thickens the strokes instead
of ringing them — the trick the in-match top bar's X already used. A plain `Control` hosts the
label so the font's line height cannot push the panel taller than the square (it was coming out
76×95). It is now on the **title screen** too, where it exits the game — the one ✕ in the game
that confirms first, since that press ends the session rather than stepping back one screen. The
menu's EXIT item and Esc at the title screen route through the same confirmation, so one action
behaves one way however it is fired.

**The ProfileBar is identity + navigation only.** The Deck Editor / Card Editor chips briefly rode
in a left-hand bar slot and read as part of the profile banner. `ProfileBar.add_left_widget` and
its slot are **deleted** so it cannot happen again; `add_right_widget` stays for readouts (the
achievement progress %). The chips now lead their host's own action row: the deck builder's deck
controls row, ahead of the Format toggle, and the card editor's top bar.

**Jukebox: 3 columns, one fifth the height.** The four-column grid with a row per switch stood
~450 px and squashed the visualiser. Same five switches now sit in a **three-column** grid of
self-contained `caption ◀ value ▶` cells — two short rows, ~120 px total — with the cycle toggle
taking the first row's third cell beside the palette switch it belongs to. Control height is 56
(still above the 48 px finger floor), and the stage carries a `STAGE_MIN_HEIGHT` floor so a short
window squeezes the controls rather than the art.

**Profile picture: Preview / Crop tabs.** The crop panel used to sit *under* the preview, showing
the same picture twice with neither half given room. They are two views of one thing, so they now
share one frame behind a two-tab header (Preview left, Crop right). The Crop tab is disabled when
the picture has no separate source art to re-frame, falling back to Preview; the source art fills
the frame instead of being pinned to `FRAMING_SOURCE_HEIGHT`, which is now a floor.

**Deck stats text raised a step** throughout (12→16, 13→17, 14→18, 16→20, title 24→28), including
the chart legends, which were passing raw 12–14 px through `ChartLegend`'s options dictionary and
so bypassed the density lift entirely.

## Round 5 (the standard goes cross-game)

**Every mini-game now speaks the same exit language.** The red ✕ + Esc standard rolled out beyond
the TCG, through the shared components rather than per-screen rewrites:
- **Icons TD** (the next 2D Android target): the title shell, campaign board and level select all
  set `ProfileBar.exit_action`; their bottom BACK buttons are deleted. Esc keeps flowing through
  the CyberGIRL's `handle_back()` contract — the ✕ fires the same handlers.
- **Empire Icon / Icon Brawl / Icon Arena** menu shells: the shared bar's ✕ routes through each
  game's existing `handle_back()` walk, so ✕ / Esc / the EXIT menu item are one behaviour (setup
  screen steps back to the title; the bare title pops the layer). The setup screens' bottom BACK
  buttons are deleted; PLAY / FIGHT / DEPLOY stand centred.
- **Shared screens**: `UnifiedMods` (every game's Mods page) swapped its full-width bottom BACK
  for `exit_action`; `EditorTabHost` (every game's editor shell) replaced its "Close (Esc)" text
  button with an `ExitButton.make_square` in the tab bar's corner.
- **For future mini-games** the standard is three calls: `ProfileBar.exit_action = <back>` (or
  `ExitButton.make_floating`), `ExitButton.attach_escape(screen, <back>)` where no host routes
  Esc, and `UITouch`-floored sizes via the shared builders. Input parity comes with them:
  pointer (click ✕), keyboard/pad (Esc / ui_cancel, PanelButtonFocus on the chips), touch (tap;
  the ✕ is a 48 px-floored square).

**Icons TD touch/text pass** (Android-prep): the field gained the same long-press tracker as the
TCG's CardSlot — press-and-hold a tower flips its stance, hold with a card armed disarms it, taps
commit on release. All raw font sizes in TD's player-facing screens now route through
`UITouch.font_px` (the 14 px tower-palette names and the in-match hints included).

**Audio mixer, full-screen**: `AudioSettingsPopup` now fills ~88% × 86% of the screen (anchored,
not a fixed 700 px dialog) and passes `ui_scale = 1.5` into `AudioSettingsPanel`, which scales its
fonts, sliders, and mute buttons; the panel's embedded use in the Settings popup's Audio tab stays
at 1.0.

## Round 6 (cross-game chrome + Esc)

**Esc finally works on every mini-game menu.** The diagnosis: outside the TCG, the ONLY route to a
game's `handle_back()` was the CyberGIRL controller's root `_unhandled_input` hop — TD had no Esc
handler at all, EI/IB/IA disable theirs while hosted (`cyber_girl_visible` stays true the entire
time the overlay exists), and `ExitButton.attach_escape` had zero call sites. The systemic fix:
**ProfileBar wires the Esc half wherever it wires the ✕** — `exit_action` now also attaches an
`EscapeCloser` (opt-out via `escape_enabled = false` for the two screens whose root handlers do
something richer: the deck builder closes its preview first, the Player Profile offers Esc to the
active tab). The CyberGIRL hop is hardened into a pure fallback (`PROCESS_MODE_ALWAYS`, dead
visibility guard dropped). Prompts appear ONLY at the three big exits: leaving a mini-game
(confirm dialogs on all five titles), forfeiting a match (the pause overlays, unchanged), and
closing an editor (`EditorTabHost.request_close` now confirms). `PauseOverlay` and the TD match
pause switched from raw `KEY_ESCAPE` to `ui_cancel`, so pad-B pauses/resumes too; other raw-Escape
sites are listed in the Esc investigation and can be converted incrementally.

**Editors joined the standard.** `EditorTabHost` mounts each game's ProfileBar on top (built by
the same `_make_profile_bar` factory the menus use; its ✕ = confirmed close) and renders its panes
at **2× dev scale** (`content_scale`, scale-up + lay-out-smaller) — dev tools were authored at
desktop-dense sizes. The TD map editor therefore now has the bar it was missing, as do the EI/IB/IA
editors.

**CollapsiblePanel** (`shared/ui/collapsible_panel.gd`): any edge-docked panel folds to a slim
slice with a mirrored chevron — `‹`/`›` sideways, `▲`/`▼` up-down (never ◀/▶, which are the steppers
elsewhere). Content is hidden, never freed, so filter state / armed selections / readouts survive.
Applied to: deck builder filter + deck columns (per-tab ratios via `set_expanded_ratio`), TD match
tower column, jukebox browser, both multiplayer action columns, profile sub-tab panel, the shared
`SideFilterLayout`, and both TD map-editor sidebars — all sideways, via `wrap(panel, edge_left)`.

The **top/bottom** form (`wrap_edge(panel, Edge.TOP/BOTTOM)`) folds vertically; the jukebox control
block is its first user. The two axes place the chevron differently on purpose: a side panel is tall
and narrow, so its chevron OVERLAYS the inner-edge top corner, while a top/bottom panel is wide and
short, where an overlay would sit on the controls — it gets a RESERVED strip along the inner edge,
which is also what remains on screen once it folds.

**Chrome polish**: the ✕ is now a DRAWN glyph (two bold strokes) — geometrically centred, spanning
almost the whole chip; `ProfileBar._unify_chip_sizes()` gives every chip one height (taken from
DECK/SHOP) with squares pinned square; the bracket selector traded its floating ✕ for a full
ProfileBar (every menu screen now carries the bar).

**Emberheart Amulet**: `gg_grilldaddy_amulet` → `gg_emberheart_amulet` (id, card name, creature
tag, `AmuletEmberheart` ability, art files, 58 deck lists, the rules-verifier). No save alias —
same precedent as the five 0.5 renames.

## Known gaps / deferred (flagged, not fixed)

- **Commit-blind targeting**: on desktop, hovering a target with an attacker/special/gear
  selected previews damage tracers and "+N" tokens before the click commits. A tap is hover and
  commit in the same frame, so a touch player never sees the preview. A two-step
  tap-to-preview → tap-again-to-confirm flow would fix it but changes the core battle input
  state machine; deliberately not attempted in this pass. (Keyboard nav's cursor already
  previews without committing — a future controller-style touch cursor could reuse it.)
- **Deck / graveyard squares** (`deck_square.tscn`, `graveyard_square.tscn`): 50×90 — 50 px wide
  is at the floor but they sit in the board layout; widening them moves board geometry, so left
  as-is pending a real-device check.
- **Theme editor internals** (`shared/ui/theme_editor/`): reachable from the pause overlay's
  "Theme" button but sized like a dev tool (28 px colour wells, glyph-sized ✕ buttons,
  SpinBoxes). Needs its own pass if theming should be usable on phones.
- **LineEdits** (deck name, profile name): ~24 px focus targets; Android IME does pop once
  focused. Low stakes, untouched.
- **Android back button**: not mapped; leaving screens relies on the on-screen BACK/X buttons
  (which now meet the size floor). Worth wiring to `ui_cancel` later.
- **To verify on a real device**: two-finger scroll feel (no momentum/fling yet), the text
  lift on very high dpi (cap 1.6× may still be conservative), double-tap → `double_click`
  emulation, long-press feel (0.55 s), profile-stats donut readouts (tap moves the emulated cursor, so the hover readouts
  should respond to taps), and the GL Compatibility renderer on a low-end phone.
- **Launcher icon**: `config/icon` points at a nonexistent `res://icon.svg` (pre-existing;
  the desktop presets set no icons either), so the APK ships Godot's default robot icon.
  Needs a 192×192 PNG (`launcher_icons/main_192x192` in the preset) when there's art for it.
- **Icons TD touch gaps before an Android build**: selling a tower is Shift+right-click only
  (needs a Sell button on the pinned tower popup); the tower hover popup is cursor-driven
  (`TDPreviewController.refresh` re-derives from mouse position — tap-to-pin works, but
  unpinned hover info doesn't); `td_battle_controller` pauses on a raw `KEY_ESCAPE`, not
  `ui_cancel`, so pad B doesn't pause; `MenuStyle.normalize_button_fonts(..., 16)` can fit
  menu-list text below the phone floor.
- **Icon Arena has no post-game results screen** (pre-existing): `_ended` / `_ended_won` in
  `ia_match_controller.gd` are read but never written; no `MatchResultOverlay` is ever built.
- Dev-only screens (sandbox editor, card editor spinboxes, dev console) intentionally ignored.
