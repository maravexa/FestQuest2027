# TCG presentation and input

Presentation reads production match state and submits legal actions through the controller/manager seams. It must not become a second combat engine. [Architecture](architecture.md) describes those boundaries; [networking](networking.md) describes viewer snapshots.

In ATTACK stance, select Empress Rachel and confirm her own highlighted square to
issue Command. The preview draws current forward lanes for eligible allies. Stampede
previews its flat wave and current friendly Beast lanes. Resolution recomputes lanes
after deaths, so previews do not promise later recipients or future proc rolls.
Momentum draws a separate straight-back tracer using the original attack's element
and type; inspection reports whether Momentum Cancel has enough live neighbours.
The same admitted self-target action serves local input and LAN viewers.

Quick Play and saved-deck popups share [`DeckPickerGrid`](../../../icons_tcg/ui/deck_picker_grid.gd): the art grid adapts its columns to available space, Random remains a compact action, and full-name faction/season controls open through **Show filters**. Collapsing filters preserves the selected filter and its summary. LAN browser build/platform text has its own full-width footer, and lobby identities appear below participant names so metadata can wrap without compressing into a narrow side column.

Reusable browsers and deck pickers expose public sort/group, filter-control, entry-metadata,
catalogue-refresh and popup-lifecycle methods. Catalogue tiles may bind a presentation-only model
while stable definitions retain filter and selection identity. This local display model is not a
snapshot or rules contract; TCG network/replay views continue through `CardViewCodec`. See
[ADR 0071](../../architecture/decisions/0071-public-card-presentation.md).

Compact filter strips share `FilterChipLayout` chrome while their consumers retain stable filter
IDs and selection policy; the Player Profile achievement games use this path without truncating
their horizontally scrollable labels. Combat-log category selectors use `ThemedDropdown` with the
mounting game's explicit play-theme context. Because the expanded log reparents that selector into
the host overlay, closing the log owner also retires the selector and its popup canvas.

Elements hand tiles, hover/click previews, reward choices and editor details bind
the display model directly. Filtered catalogues and authoring tools can still require
`CardDefinition` identity adapters, built without a runtime instance. Hidden rebinds
clear prior artwork and text; the local model does not authorize hidden information.
See [ADR 0075](../../architecture/decisions/0075-display-only-card-model-migration.md).

Core face-hit volleys and Elements native observation beats share
[`PresentationLifecycle`](../../../shared/util/presentation_lifecycle.gd) for ordered
work, live pacing and generation-based cancellation. Each consumer retains its own
event interpretation and grouping. The shared tracer overlay exposes idle/completion
instead of its private arrow storage; committed particle tails count as active, while
planning arrows do not. Named flash requests preserve the legacy positional adapter
and existing LAN/replay signal fields. See
[ADR 0076](../../architecture/decisions/0076-shared-presentation-lifecycle.md).
Committed tracer requests also expose a one-shot arrival boundary. Iconic Elements uses it to
advance impact particles, values, retained state and nested retaliation while the shared lifecycle
continues to own final tail completion. See
[ADR 0087](../../architecture/decisions/0087-iconic-elements-causal-presentation.md).
Path-bound beam presets retain the classic damage-type tracer as their readable core. Their
element textures emit in a narrow band along its full length, with only a small overflow for
flames, frost and similar accents rather than a widening source-to-target fan.
Icons TCG automatic attacks use that layered form: Fire, Storm and Frost keep dedicated accents,
while the other elements tint a generic mote beam from the attack element. Explicit authored
presets and suppression still win. Buff and debuff bursts likewise inherit the source element.

## Board layout

[`GameBoardController`](../../../icons_tcg/ui/game_board_controller.gd) owns row layout, card slots, support squares, and board coordinates. Creature slots remain square even when empty. `_apply_slot_square_heights()` derives their height from available width, bounded by row height; resize processing waits for layout before reapplying it.

[`CardSlot`](../../../icons_tcg/ui/card_slot.gd) owns the displayed card within that square. Its plain `Control` hosts isolate content minimum sizes from board layout. Preserve that boundary: text/content must not enlarge the square or push an entire row beyond the board. `MIN_SLOT_PX` supplies the fallback floor. Stance changes affect the internal card frame rather than redefining the board cell.

Preview cards use a 5:7 portrait aspect ratio. Reuse the established preview controller and shared components rather than copying another layout. Numeric details and active effects must read effective runtime values; a change signature must include the derived maxima needed by HP/SHD bars, not just current pool values.

Iconic Elements detail headers always show their quanta orb, with no number for zero costs.
Their stats float over the art at bottom right and optional status badges occupy the footer. Bazaar thumbnails render
the normal 5:7 detail composition at a fixed logical size and scale the whole card
into each browser tile, preserving useful name width and proportional typography.

Alternate rulesets override `CardPreviewController._create_detail_panel()` with
a `CardDetailCreaturePanel` subclass. The controller owns construction placement,
sizing and lifecycle; consumers do not replace its initialized children.
See [ADR 0040](../../architecture/decisions/0040-card-preview-detail-factory.md).

Catalogue grids reuse `CardBrowserController` and its shared
[`card_artwork_service.gd`](../../../icons_tcg/scripts/presentation/card_artwork_service.gd).
The browser owns visible-window requests, cancellation, same-ID binding generations and hidden-grid
suspension. Artwork loads at most four sources concurrently, queues at most 256 sources and retains
at most 96 textures / 96 MiB by conservative RGBA8 estimates. Live widgets and explicit editor
overrides can retain additional textures. Queue saturation leaves placeholders visible and retries;
selected previews have higher priority than visible tiles, which precede buffer rows.

Detached adapters supply metadata-only `CardDefinition` entries and an optional
`CardPresentationModel` provider. Put a source path in `model.artwork_reference = {"path": path}`;
an optional `revision` distinguishes source revisions. Use `{"texture": texture}` only for generated
or already-owned artwork. Hidden models request no art. Renderers inherit the browser input surface,
honor `browser_art_managed`, implement `apply_browser_artwork(texture)` and release all nested textures
and presentation references in `release_art()`. They must not decode art while binding metadata.
The ordinary core tile resolves active skins through CardDatabase using this same service.

Call `set_builtin_filters_enabled(false)` before mounting a browser with host-owned filters.
Use `begin_update()` / `end_update()` around related source/filter/sort changes to perform one final
refresh. Shop hosts create inactive deck/editor panes on first use. Conventional mods index image
paths during discovery; synchronous texture getters remain compatible and share the bounded cache.
See [ADR 0108](../../architecture/decisions/0108-shared-card-browser-artwork-lifecycle.md).

Asset picker variants use `ImagePickerGrid._thumbnail_texture(entry, result)`
to customize main-thread texture selection while retaining the shared bounded
thumbnail queue. Iconic Elements uses this for active donor skins. Queued
completions weakly reference the picker and cell so closing a picker is safe.
`AssetPickerGrid` keeps type, source and category as stable-ID `ThemedDropdown`
domains; its shared filter bar stacks those selectors above search at narrow
picker widths without rebuilding the query or thumbnail scheduler. A host may
set `filter_theme_context` before mounting it; an empty context keeps the shared
dropdown default.

[`TCGNotation`](../../../icons_tcg/scripts/match/tcg_notation.gd) defines engine-space square names used by logs and events. A mirrored guest screen does not redefine the authoritative coordinate system.

Core element stack pips retain one circle per stack and add a contrasting
silhouette from the shared [CC0 symbol assets](../../../assets/element_symbols/README.md).
[`element_symbols.gd`](../../../shared/ui/element_symbols.gd) resolves the
explicit Icons TCG and fallback EtG enum mappings. Color-only pip callers remain
valid; `NONE` does not produce an affinity symbol. Iconic Elements instead uses
its supplied [CC0 full-colour Mark symbols](../../../mods/iconic_elements/assets/marks/README.md)
for costs, filters, pools, status badges and Mark art. Chroma uses text without an orb.
Its mirrored classic
board keeps edge hands and the wider identity/quanta columns outside each
side's support and creature field. Native creature slots begin in the middle
of the centre row and expand outward across three rows while retaining the
23-creature limit and reserved timer corners. The settled Flooding boundary's
first six zero-based slots therefore remain together on that centre row; the
brief eight-slot entry boundary is still represented by native slot order.
Identity portraits sit against their outer screen edge; the inward remainder has
centered card-shaped deck and graveyard controls. The deck face shows only its
numeric count and the graveyard face only a skull; the grave count remains in its
tooltip and browser title. Iconic Elements challenge portraits use the level as
their compact caption, except named False Gods, and an idle portrait click opens
the shared read-only profile pattern with the full deck name. The graveyard
reuses the shared filtered card browser over presentation-only Original discard
and death history. Quanta columns use the Original half-row stagger and framed
cells, while Mark art uses the rectangular faction crop in its equipment
slot. Adjacent logical panels use one eight-pixel gap. Creature squares are 110
logical pixels; weapon, shield and Mark squares use their panel's full 140-pixel
vertical fit; and 92-pixel permanent cards scatter across six clear positions
before later supports backfill the two rows with controlled overlap. Every card
center remains targetable at full capacity. Creature ability
captions float as outlined text without a backing bar immediately beneath their source square; hovering raises that
square and caption above neighboring rows.
Its public opposing plays flash in the top-left opponent hand/deck area, outside
the local hand; consecutive plays stack downward with each earlier card name
left visible. Board updates retain fixed controls, reconcile field/hand cards
by public UID and permanent groups by side/card, and resolve privacy once per side
per refresh. Focus, hover and support scrolling survive ordinary updates; hidden
data clears all previously visible card details. Shared flash-content and tracer
color hooks support the alternate presentation without replacing core lifecycles.
Iconic Elements uses the shared anchor-adjacent preview placement, preferring the right side,
flipping left when needed and clamping at viewport edges. When neither side fits, the bounded
inspection may overlap its source to preserve readable text. Desktop pointer hover and touch press share this transient path; releasing or cancelling the
touch retires the preview before its play/target action. Persistent, scrollable inspection belongs
to explicit browser and reward-detail actions rather than battlefield card taps. Its interaction tracers cover creature,
weapon and player-square endpoints; a spell played from hand originates at its
owner's Mark square, and actual damage drives the shared tracer-width ramp.
Multi-target ability observations from one native action coalesce into one presentation beat even
when native nested groups assign a separate suffix to each victim, so AOE damage rays launch together.
During a blocking Iconic Elements turn transition, its retained public view also owns the hand,
deck count and readiness affordances. The next draw and refreshed controls release together after
the final causal beat; cards authoritatively removed from the retained hand disappear immediately,
and nonblocking manual actions retain immediate same-turn hand reconciliation.
Native removal observations identify the exact object removed by direct destruction so the retained
pose reconciles at impact.
Resolved face-attack volleys step the identity HP bar once per staggered tracer
in both board presentations while authoritative state remains fully resolved. The
board remains input-locked through that queue and a terminal result waits for its
last tracer; identity and post-game HP retain the volley's negative overkill.
When presented creature HP reaches zero, its retained card disappears in that same impact beat;
the already-captured tracer endpoint remains valid, but the dead creature does not linger through
the remaining effect tail or a following poison/death observation.
Destroyed permanents follow the same impact boundary. Identical permanent groups remove the exact
destroyed native member and update their visible stack count without hiding surviving copies.
Death replacements such as Phoenix becoming Ash enter the vacated slot in that same impact callback,
so the field never renders an empty frame between the two instances. Reactive shield Freeze and Delay
travel back on offset ranged tracers and update the attacker at their return impact; shield HP
retaliation instead uses an offset melee return tracer.
Intermediate ATK and HP values share that arrival boundary, so Acceleration and repeated attacks
never show one changed stat against the other beat's value.
Original automatic attacks send the tracer to a present shield even when it reduces no damage;
Momentum is the exception and bypasses directly to the player square. Gravity Pull redirects both
ordinary creature and weapon attacks to its guard. The attacking creature flashes `MISS` for a dodge or its
actual post-shield damage otherwise. Creature HP, retaliation damage and colored resource gains advance with
the same queue; charge shields such as Bone Wall repaint their count at each attack impact rather
than reconciling the whole volley at its end. Generated quanta also flashes beside its matching table counter.
End-turn visuals run attacking creatures first, permanent generation second and
Mark generation last without changing the native rules order.
Each side's attack-ready creature and weapon values are summed as a raw, pre-shield yellow forecast
on the opposing identity HP bar, independent of whose turn is active. Within that total,
adjacent full-height segments show prevented damage in yellow and the cloned native resolution's
actual player-HP damage in orange after shields, dodges, gravity pull and other prevention. Iconic Elements
identity HP stays green at every health level so both segments remain distinct; the committed
forecast remains visible through the automatic attack timeline while an older combat pose is
retained for animation. When raw and delivered damage are equal, yellow is redundant and collapses
into one full-height orange bar. See
[ADR 0092](../../architecture/decisions/0092-iconic-elements-damage-forecast.md) and
[ADR 0107](../../architecture/decisions/0107-iconic-elements-inline-damage-forecast.md).
Quanta-producing Marks and field cards
emit a restrained element-tinted glow of sparse twinkles distributed across their square;
permanent-card particles may bleed above their support panel and finish their alpha fade, while
horizontal clipping still follows the scrolled permanent viewport. Quantum and Chroma generation
use a full rainbow palette rather than white Light-like sparks.
An opposing Cloak covers both concealed creature and permanent zones with continuous oversized
Darkness-generation particles behind the public board layer and announces `CLOAKED` in large glowing
white text. Damage tracers render beneath this fog, concealing their source before the visible path
emerges toward its target. The effect communicates concealment without exposing any hidden card
identity or count.
Quanta cells are compact and padded inside their panel. Their border-only 0–75
meter illuminates the top and bottom edges together from left to right while leaving the moving end
open, then connects the right edge only at full capacity; enlarged Mark symbols stand taller than their rows and are
bisected by the cell's left edge without protruding into adjacent board sections.
The equipment strip reads shield, weapon, then Mark. With Dev Tools enabled, the
match console's `/sandbox` command enables authoritative Iconic Elements test edits:
Ctrl+Click the quanta table, either hand, equipment, field cards or empty cells,
permanents, or either identity square. Sandbox-touched matches never grant rewards
or progression. Card spawning uses a virtualized, nearly full-screen picker with compact Iconic
Elements type and element filters in its left rail. Its default order matches the Bazaar: element
first, then card name alphabetically.
Live quanta totals and legal-action glows repaint from authoritative state even
while a pre-action field pose is retained. Newly generated units wait until their
causal boundary, unless the new unit is itself an observed source; exact death
replacements use the impact behavior described above.
Each newly played source enters that pose on its own refresh, including consecutive
creature plays made while an earlier cosmetic effect is still finishing.
Negative Original poison is presented as blue healing,
and each actual tick emits green floating recovery text.
Runtime trait badges occupy the bottom stat band immediately left of `ATK|HP`;
element-associated traits use the bundled Original quanta orb, including Time for
Immaterial, Air for Airborne and Darkness for Nocturnal. Presented player and
creature damage plays the normal hit sound, while spell plays and field ability
uses play the magic hit sound.
See [ADR 0044](../../architecture/decisions/0044-iconic-elements-retained-board.md).
The shared pacing and scaled board contract is recorded in
[ADR 0054](../../architecture/decisions/0054-elements-shared-pacing-and-board-scale.md).

## Previews and effects

`TCGMatchManager.preview_attack()` and `SpecialResolver` feed hover/tracer presentation. A preview must not consume RNG or mutate the match. Distinguish possible retaliation from a guaranteed outcome, and damaged/healed pools from raw attack values. See [known limitations](../../../KNOWN_ISSUES.md) and the verification results before assuming preview/commit agreement for every effect.

`AttackPreview.return_components` describes Parry and ward damage independently, including each component's probability, element and attack type. Hover rendering displays separate return tracers; it must not combine a possible counter and guaranteed ward into one guaranteed amount. Single-component compatibility fields remain available, but mixed results require the component list.

Repeated face attacks use at most three parallel tracer lanes: the original center line, then one
on either side. Preview damage still totals every remaining swing above that visual cap, and
committed volleys cycle the same three lanes so overlapping tails do not read as one long attack.
The SPAWNING card plate uses a looping rainbow orbit derived from Aether Orbit motion; particle
quality Off removes this ornament without removing the SPAWNING label. See
[ADR 0104](../../architecture/decisions/0104-tcg-layered-tracers-and-status-particles.md).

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
presentation timing, not the authoritative turn clock. Iconic Elements retains
the stored indices but presents them as speeds 1, 2 and 3 with 0.50, 0.25 and
0.05-second automatic-beat delays under ADR 0087. Local manual casts remain actionable
while their cosmetic tails finish and add no theatrical inter-beat delay; targeted
impact still waits for its visible tracer, while a suppressed self-buff tracer applies
its impact immediately under [ADR 0088](../../architecture/decisions/0088-iconic-elements-manual-action-concurrency.md).
It executes one AI step
between frames and cancels pending work when its match, view or selected profile changes.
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

The shared slot presentation uses a four-second spin: one second cycling, two seconds of staggered
reel locks, and a one-second result hold. Card wins also populate the prize flash beside the reels;
that flash survives intervening misses, is replaced by the next card win, and clears after the final
spin. Alternate reward sources supply the card texture and color through the existing hooks.
The shared double-ring reward marker identifies an unviewed or claimable reward without relying on
a font glyph. Iconic Elements uses it on Quests and Oracle only while their reward is available, with
each marker inheriting its button's semantic accent color.
The opening side remains a seeded 50/50 engine decision in both rulesets and is
announced by a shared translucent middle-third banner before normal interaction.
The coin spins for two seconds and holds the resolved side for one second. The
TCG-family preset uses the Living and Undead glyphs for its two faces; other callers
may supply their own labelled faces. Result identity is explicit and independent of
localized winner copy, and hosts keep action/AI/clock gates closed until presentation
finishes. See [ADR 0102](../../architecture/decisions/0102-authoritative-opening-presentation.md).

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

Alternate reward sources may supply a `currency` presentation definition to `PostGameController.configure_reward_source`; core screens retain Doubloons. The shared slot machine accepts named texture face descriptors, an optional per-reel cycling provider and an optional fixed status caption. Iconic Elements Oracle puts its cyan title in the full-width top band, then uses a vertical split: its Aether-cyan twelve-sector dial fills the left half, while persisted fortune prose, three equal responsive reward rectangles, the gold UTC-reset countdown and bottom actions occupy the right. Column headings stay at the reward container's top while the rectangles float beneath. The wheel reuses the active card/match quanta textures and pairs them with gold zodiac glyphs beneath a fixed pointer. The pet artwork is visible inside its quanta-colored frame while its name remains concealed as `???`; Electrum uses a gold frame, gold value and the same `currency_symbol.gd` component as the profile bar. Its mod service remains the sole owner of the atomic daily claim. See [ADR 0095](../../architecture/decisions/0095-iconic-elements-oracle-wheel.md), [ADR 0096](../../architecture/decisions/0096-iconic-elements-oracle-fortunes-and-pets.md) and [ADR 0100](../../architecture/decisions/0100-iconic-elements-oracle-live-symbols.md).
Alternate sources may instead provide a live status callback and request the mirrored left-side spin
counter, leaving the right-side square for the latest won card. They may float that status above
independently centred reels so it does not shift the reel axis. Reel-settled events synchronize
feedback with an individual lock without moving reward authority into the shared presentation.
The three reels are the primary Spoils content: responsive fitting sizes their row before the side
counter and latest-prize square, which shrink independently into the remaining gutters. The action
bar and status remain contained without making secondary squares reserve two additional reel widths.

## Elements causal replay and explanatory effects

Presentation protocol 12 retains native mutation order, accepted quanta pool values and intermediate status snapshots. Resource updates stay with their generating attack; the renderer never reads a later authoritative status to animate an earlier arrival. Contributor fan-out has no per-edge pacing and uses eligible identities captured at calculation time. Hope and swarm continuously derive their values without repeating triggered healing or generation. See [ADR 0116](../../architecture/decisions/0116-elements-causal-presentation.md).

Private Elements audio uses verified placement-level trimming, envelopes, loops, independent voices and presentation-owner cancellation. Public builds exclude the private payload. Particle preset discovery supports exported resource remaps; native effect quality and sound controls remain independent. Elements result screens offer Spin and Spin All with frame-derived mode schedules. Storage recovery retries reuse their precommitted receipt; original single-reel reroll economics are not introduced by a timing profile.

## Shared card inspection

TCG and Elements share side-panel and portrait components. Only match hosts enable status/equipment. The top-bar question mark cycles Off (struck ?), Card (?), and Card + status (??), using one existing `tcg.hover_info` preference; legacy on/off values retain their meaning. Oracle and other menu View Card actions always show only card details. The original TCG effect/equipment components define the compact layout reference. Elements scalar statuses use aligned key/value columns, with separate ATK, Max ATK, HP, and Max HP rows; only passive abilities carry a category label. Its status width follows content within the original TCG width cap. Narrow status/equipment panels span the full adjacent card height, TCG gear retains all five empty-slot placeholders, and hover surfaces never scroll. Supported acceptance targets are widescreen and 4:3, with portrait excluded. Match previews reserve the player hand: left of the vertical Elements hand and above the full-width TCG hand. Card descriptions match the effective status-caption size, and element titles choose contrast against their actual surface. See [ADR 0159](../../architecture/decisions/0159-match-inspection-modes-and-aligned-status.md).

Ruleset adapters own status meaning and hidden-information redaction. Native Elements retains current/full/base/printed ATK in its display payload; status UI presents current/max ATK and HP as separate keys, plus counters, traits and abilities. Native Skill::passive identifies Lobotomize-resistant passives; other automatic skills are Triggered and Cast skills Active. Original player weapons/shields are not fabricated as creature attachments.

Permanent groups submit one legal native target or the next available native activation per tap. Native destruction and charges are unchanged. Their ready number follows native availability; ordinary support squares show art/counters while weapon/shield titles remain. Touch swipes do not activate squares. Tracker help follows the current input mode; cluster links and transaction accordions expose retained details. See [ADR 0157](../../architecture/decisions/0157-touch-first-inspection-and-ledger-details.md).

Compact inspection dimensions and real-context acceptance are established by [ADR 0158](../../architecture/decisions/0158-compact-inspection-context-acceptance.md) and the [shared UI acceptance criteria](../../systems/ui/themes.md#ui-change-acceptance). Both score and currency tracker Close actions use the shared red exit style.

## Environment presentation

Barrier draws purple glowing borders around all creature cells and the identity,
including empty cells that later receive a protected creature. Weather uses bounded
snow/ember/lightning particles with shared TCG particle quality. Effects Off keeps
static state borders and stops animation. The overlay is a noninteractive Node2D,
so it consumes neither container space nor GUI/controller focus. Storm arcs use
shared Storm tracers/impacts independently of the affected creature's weapon art.
The identity popup reports the environment and remaining owner upkeeps. See the
[environment contract](balance-playtest.md#environments-weather-and-barrier).
