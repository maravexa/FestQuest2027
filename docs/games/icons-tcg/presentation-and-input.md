# TCG presentation and input

Presentation reads production match state and submits legal actions through the controller/manager seams. It must not become a second combat engine. [Architecture](architecture.md) describes those boundaries; [networking](networking.md) describes viewer snapshots.

Quick Play and saved-deck popups share [`DeckPickerGrid`](../../../icons_tcg/ui/deck_picker_grid.gd): the art grid adapts its columns to available space, Random remains a compact action, and full-name faction/season controls open through **Show filters**. Collapsing filters preserves the selected filter and its summary. LAN browser build/platform text has its own full-width footer, and lobby identities appear below participant names so metadata can wrap without compressing into a narrow side column.

## Board layout

[`GameBoardController`](../../../icons_tcg/ui/game_board_controller.gd) owns row layout, card slots, support squares, and board coordinates. Creature slots remain square even when empty. `_apply_slot_square_heights()` derives their height from available width, bounded by row height; resize processing waits for layout before reapplying it.

[`CardSlot`](../../../icons_tcg/ui/card_slot.gd) owns the displayed card within that square. Its plain `Control` hosts isolate content minimum sizes from board layout. Preserve that boundary: text/content must not enlarge the square or push an entire row beyond the board. `MIN_SLOT_PX` supplies the fallback floor. Stance changes affect the internal card frame rather than redefining the board cell.

Preview cards use a 5:7 portrait aspect ratio. Reuse the established preview controller and shared components rather than copying another layout. Numeric details and active effects must read effective runtime values; a change signature must include the derived maxima needed by HP/SHD bars, not just current pool values.

Alternate rulesets override `CardPreviewController._create_detail_panel()` with
a `CardDetailCreaturePanel` subclass. The controller owns construction placement,
sizing and lifecycle; consumers do not replace its initialized children.
See [ADR 0040](../../architecture/decisions/0040-card-preview-detail-factory.md).

Asset picker variants use `ImagePickerGrid._thumbnail_texture(entry, result)`
to customize main-thread texture selection while retaining the shared bounded
thumbnail queue. Iconic Elements uses this for active donor skins. Queued
completions weakly reference the picker and cell so closing a picker is safe.

[`TCGNotation`](../../../icons_tcg/scripts/match/tcg_notation.gd) defines engine-space square names used by logs and events. A mirrored guest screen does not redefine the authoritative coordinate system.

Core element stack pips retain one circle per stack and add a contrasting
silhouette from the shared [CC0 symbol assets](../../../assets/element_symbols/README.md).
[`element_symbols.gd`](../../../shared/ui/element_symbols.gd) resolves the
explicit Icons TCG and fallback EtG enum mappings. Color-only pip callers remain
valid; `NONE` does not produce an affinity symbol. Iconic Elements instead uses
its supplied [CC0 full-colour Mark symbols](../../../mods/iconic_elements/assets/marks/README.md)
for costs, filters, pools and Mark art, with a retained rainbow orb for Chroma.
Its mirrored classic
board keeps edge hands and the wider identity/quanta columns outside each
side's support and creature field. Native creature slots begin in the middle
of the centre row and expand outward across three rows while retaining the
23-creature limit and reserved timer corners. The settled Flooding boundary's
first six zero-based slots therefore remain together on that centre row; the
brief eight-slot entry boundary is still represented by native slot order.
Its public opposing plays flash in the top-left opponent hand/deck area, outside
the local hand. Board updates retain fixed controls, reconcile field/hand cards
by public UID and permanent groups by side/card, and resolve privacy once per side
per refresh. Focus, hover and support scrolling survive ordinary updates; hidden
data clears all previously visible card details. Shared flash-content and tracer
color hooks support the alternate presentation without replacing core lifecycles.
Iconic Elements pins transient hover details to the screen edge opposite their
source so the centre remains targetable. Its interaction tracers cover creature,
weapon and player-square endpoints; a spell played from hand originates at its
owner's identity square. Negative Original poison is presented as blue healing,
and each actual tick emits green floating recovery text.
See [ADR 0044](../../architecture/decisions/0044-iconic-elements-retained-board.md).

## Previews and effects

`TCGMatchManager.preview_attack()` and `SpecialResolver` feed hover/tracer presentation. A preview must not consume RNG or mutate the match. Distinguish possible retaliation from a guaranteed outcome, and damaged/healed pools from raw attack values. See [known limitations](../../../KNOWN_ISSUES.md) and the verification results before assuming preview/commit agreement for every effect.

`AttackPreview.return_components` describes Parry and ward damage independently, including each component's probability, element and attack type. Hover rendering displays separate return tracers; it must not combine a possible counter and guaranteed ward into one guaranteed amount. Single-component compatibility fields remain available, but mixed results require the component list.

Battle results/audio presenters consume engine signals; viewer/replay presentation reconstructs events from snapshots. Retain the referee-view mute path so a hidden authoritative engine and its local spectator do not play the same audio twice.

[`BattleResultsPresenter`](../../../icons_tcg/scripts/battle/battle_results_presenter.gd) receives explicit board/log/arrow/text controls and callbacks for card references, refresh scheduling and animation delay. It owns result formatting and effects without retaining the battle controller or its selection state. Delayed effects must tolerate the view being removed while awaiting a timer.

Shared text formatting is owned by [`CardTextMarkup`](../../../shared/ui/card_text_markup.gd) and [UI text rules](../../systems/ui/text.md). Preserve readable effect attribution and authored card text; history about how a layout used to work belongs outside current instructions.

The shared [`CombatLogController`](../../../shared/ui/combat_log_controller.gd)
uses 56-pixel event rows in Icons TCG and Iconic Elements. Explicit card-reference
spans become square illustrations framed by the card's authored `ArtFocus`; their
names remain in tooltips, accessibility text and the compact top-bar preview.
Missing artwork falls back to the original name. Other games retain compact
text rows. Ordinary prose and chat never infer cards from matching names.

Core presenters mark known card references before appending an event. The log
extracts those markers into a presentation sidecar and keeps the original named
BBCode in stored event text and the replay sink. Existing replay lines remain
readable without requiring new identity fields. Iconic Elements attaches exact
public name spans to its native action messages; its bounded LAN log window
includes validated references, while cloaked actions carry no card identity.
See [ADR 0035](../../architecture/decisions/0035-match-readability-and-illustrated-logs.md).

## Shared mod presentation APIs

`MatchAnimation` reads the host game's existing animation setting. Its three TCG
levels are Instant, Fast and Slow: inter-action delays are 0, 0.5 and 1 seconds,
and effect durations scale by 0, 1 and 2 relative to Fast. The combat bar's speed
button writes that same preference and exposes `animation_speed_changed`,
`animation_delay()` and `animation_duration(base_seconds)` to consumers. This is
presentation timing, not the authoritative turn clock. Iconic Elements executes
one AI step between frames even at Instant and cancels pending work when its
match, view or selected profile changes.
Local AI also waits for the shared pause overlay to close, including its Settings
screen; this does not pause authoritative LAN clocks or other players.

Alternate postgame presenters use `PostGameController.configure_reward_source`,
`set_summary_rows` and `set_spoils_note`; the shared controller owns slot-machine
construction and reward lifecycle. Detail adapters use named `stat_controls`,
`set_stat_display`, section proportions and primary-attack-icon visibility, not
parent-chain assumptions. Image pickers set `pin_filters` before construction to
keep filters outside the scrolling grid; `get_grid_scroll_container()` exposes
the resulting scroll control. Defaults preserve existing core consumers.
See [ADR 0045](../../architecture/decisions/0045-shared-mod-presentation-apis.md).

Mods may register namespaced picture and banner providers with `ProfileMgr` while the shared
profile remains the persistence owner. Iconic Elements uses this seam for owned Original card art
and its twelve collector banners without registering alternate-rules cards in `CardDatabase`.
See [ADR 0048](../../architecture/decisions/0048-mod-profile-cosmetics.md).

The shared Player Profile opens on a lightweight identity landing page: a fixed-ratio banner over a
live, player-side board preview. The preview preserves the production two-row player-side
layout, including the central identity, deck and graveyard controls, without constructing match
state. Its 9:2 rectangle and the 5.14:1 banner scale together when vertical space is constrained, so
they remain separated rather than stretching or overlapping. The avatar, username, banner region and board open separate
full-screen editors. The banner editor shows responsive three-column live previews with the current
avatar, saved typography and each banner's own name; unlocked choices precede a disabled grey roster
of locked banners. The board editor temporarily reuses the landing page's exact player-side preview,
stretched across the popup width, and returns it on close; color, authored image and Theme Default
changes therefore repaint the same node live. Picture metadata and thumbnails and achievement-photo
checks are constructed only after those clicks; picture art remains asynchronous and virtualized,
with search, season, faction, element and card-type filters. This keeps profile entry off the
catalogue-loading path in every mini-game and lets `ProfileBar` open it without an intermediate
loading screen. See
[ADR 0049](../../architecture/decisions/0049-lazy-profile-customization.md).

Board customization combines the existing solid-color override with an optional half-board image.
Each player owns only their 9:2 side; a match independently resolves the bottom player's and top
opponent's roster ids, with the procedural parchment/cyber theme visible wherever no image is
selected. LAN registration and replay headers carry ids rather than resource paths. Authored images
are opaque sRGB PNGs at 2880×640 and use aspect-preserving cover crop at runtime; keep important
content inside the central 80% width and 70% height. The asset contract and generated source record
live in [`assets/board_backgrounds/README.md`](../../../assets/board_backgrounds/README.md).

## Input

[`BattleKeyboardNav`](../../../icons_tcg/scripts/battle/battle_keyboard_nav.gd) manages hand/board focus and routes confirmation/stance actions into the same controller handlers used by pointer input. Mouse right-click, the configured stance action, and touch long-press share the stance path. Bindings belong to `project.godot` and the per-game input settings; do not document one fixed key as an immutable rule when the binding is configurable.

Whole-side specials use their target-type contract; selection highlights must not imply a target the engine rejects. Face previews and END must preserve the player's attacker toggles. Opening or closing the hand, pause, profile overlays, and modal pickers must preserve action state and prevent clicks leaking into the board.

For Card3D authoring, `CardEditorController` guards 3D loading through `BuildProfile`; standalone no-3D templates cannot resolve unavailable class references just because a control is hidden. `CardDefinition.model_scene` is an optional cross-game representation, separate from TCG card art.

## Verification

Use the relevant existing `verify_card_slot_bars`, `verify_battle_overlay_order`, `verify_touch_ui`, `verify_help_menu`, `verify_editor_dropdown_layout`, and menu/layout checks. Read their entry points and assertions before running them. Headless layout checks do not establish readability, touch comfort, animation timing, or controller usability on hardware; inspect those on the intended target. [Verification](verification.md) records the tested subset and gaps.

Alternate reward sources may supply a `currency` presentation definition to `PostGameController.configure_reward_source`; core screens retain Doubloons. The shared slot machine accepts named texture face descriptors, an optional per-reel cycling provider and an optional fixed status caption. Oracle uses these to reveal an element, matching zodiac and card while its mod service owns the atomic daily claim. Mod currencies use the shared `currency_symbol.gd` control, including custom textures or a letter over the standard coin.
