## CardBrowserController — reusable filterable/sortable card grid with hover preview.
## Emits card_selected when a card is clicked. Parent scene decides what to do with it.
## Supports compact mode for popup contexts vs full-screen deck builder.
##
## Performance: the grid is VIRTUALISED — tiles exist only for the cards on screen, and are re-bound
## to different cards as it scrolls. Nothing here is O(catalogue) in widgets, so the same code serves
## a 40-card deck and a 50,000-card catalogue at the same cost. See the block comment above
## _source_cards for the data model, and _update_window for the recycler.
##
## Filtering and sorting touch plain CardDefinition arrays and no widgets at all; the tiles catch up
## afterwards, bounded by the viewport and by BIND_BUDGET_MS.
class_name CardBrowserController
extends VBoxContainer

## The single-node scene's runtime defaults, without a nested scene preload.
static func create_view() -> CardBrowserController:
	var view := CardBrowserController.new()
	view.name = "CardBrowser"
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.grow_horizontal = Control.GROW_DIRECTION_BOTH
	view.grow_vertical = Control.GROW_DIRECTION_BOTH
	return view


const FILTER_CHIPS = preload("res://shared/ui/filter_chip_layout.gd")
const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
var _art_subscriptions: Dictionary = {}
var _pending_art: Dictionary = {}
var _binding_generation := 0
var _build_builtin_filters := true
## Opt-in before mounting. Synchronous battle/popup consumers retain their immediate widget contract.
var phased_initialization := false
var initialized := false
signal initialization_finished(success: bool)

## Hosts must await this before accessing filter widgets or moving their containers.
func wait_initialized() -> bool:
	if initialized: return is_inside_tree() and not is_queued_for_deletion()
	if not is_inside_tree() or is_queued_for_deletion(): return false
	return await initialization_finished

var _filter_accordion: Node
var _update_depth := 0
var _refresh_pending := false

## Set before mounting for hosts with their own filters. Hidden controls are otherwise built.
func set_builtin_filters_enabled(enabled: bool) -> void:
	_build_builtin_filters = enabled

func begin_update() -> void:
	_update_depth += 1

func end_update() -> void:
	_update_depth = maxi(0, _update_depth - 1)
	if _update_depth == 0 and _refresh_pending:
		_refresh_pending = false
		_refresh_card_grid()

func _on_browser_visibility_changed() -> void:
	_window_dirty = true
	_update_window()

func _on_active_art_changed(card_id: StringName, _skin: StringName) -> void:
	for slot: Variant in _bound.keys():
		if (_slots[int(slot)] as CardDefinition).id == card_id:
			_park_tile(_bound[slot])
			_bound.erase(slot)
	_window_dirty = true
	_update_window()

signal card_selected(card_def: CardDefinition)
signal card_double_clicked(card_def: CardDefinition)
signal card_right_clicked(card_def: CardDefinition)
signal grid_refreshed(card_count: int)
## Emitted on hover regardless of whether this browser owns its floating preview, so an embedder
## (e.g. the conjure/graveyard popup) can route the preview through a full-viewport controller.
signal card_hovered(card_instance: TCGCardInstance, hand_card: HandCard)
signal presentation_hovered(model: Variant, hand_card: HandCard)
signal card_hover_exited

## Emitted whenever the filter or sort selection changes, so a host mirroring these filters onto
## another panel (see SYNC) can re-push them. Fired from the single choke point every filter setter
## already funnels through, so no setter can forget it.
signal filters_changed

## Emitted when the SYNC toggle is pressed, carrying its new state.
signal filter_sync_toggled(enabled: bool)

## Set on a filter chip whose colour lives in its BORDER (the mod-orange Source chips): carries the
## row's shared grey fill so _set_filter_button_active can light it without repainting the grey away.
const NEUTRAL_FILL_META: StringName = FILTER_CHIPS.NEUTRAL_FILL_META

## Optional presentation/ownership seams for detached catalogues; defaults preserve core behavior.
var menu_tiles := false
var tile_factory: Callable
var copy_count_provider: Callable
## Optional display-only binding. The catalogue still uses CardDefinition for identity/filtering.
## Capable tiles receive the returned CardPresentationModel without a synthetic match instance.
var presentation_provider: Callable

var _filter_source: String = "all"  # "all", "core", "modded", or "mod:<mod_id>" (a specific pack)

## season (Constants.Season) -> its "S2x:" title button, and the "Guilds" master header above them.
## Both carry the ACTIVE state for the season filter — see _highlight_season_titles.
var _season_titles: Dictionary = {}
var _guild_header: Button = null
## The Source filter's button options, in row order: "core", "modded", then one "mod:<id>" per loaded
## content pack. Used to map a filter value back to its button index for highlighting.
var _source_options: Array[String] = ["core", "modded"]
var _filter_type: int = -1          # -1 = all, or Constants.CardClass value
var _filter_rarity: int = -1        # -1 = all, or Constants.Rarity value
var _filter_guild: int = -1         # -1 = all, or Constants.GuildFaction value
var _filter_season: int = -1        # -1 = all, or Constants.Season value
var _sort_field: String = "guild"   # name, guild, rarity, hp, dmg, shd, spd
var _sort_ascending: bool = true
var _stacked := false
var _scroll_header: Control
var _header_height_provider: Callable
var _header_height := 0.0
var _card_size: Vector2 = Vector2(240, 340)
var _owned_only: bool = false       # when true, show only cards the player owns (deck builder)
# When true the grid ignores the per-profile season unlock (StatsMgr.is_season_unlocked) and shows
# locked-season cards — and their guild filter buttons — anyway. OFF for every player-facing grid: an
# unreached season is meant to be invisible, filter bar included, not merely unbuyable. The
# DevTools-gated Deck Editor and Card Editor turn it on, since they author the shipped content across
# every season. An explicit card source (set_card_source) bypasses the gate on its own — the caller
# already chose exactly which cards to show.
var _show_locked_seasons: bool = false
var _season_visibility: Callable = Callable()
# Optional caller-supplied gate (the shop hides cards not yet unlocked for purchase). When valid, a
# card is shown only if this predicate returns true for its CardDefinition. Invalid by default.
var _visibility_predicate: Callable = Callable()
# When > 0, cards are sized so this many fit across the grid's current width (recomputed on
# resize) instead of using the fixed _card_size. Lets the deck builder fit N cards per panel.
var _target_columns: int = 0
var _grid_width_scale: float = 1.0
## Optional floor for responsive target-column mode. Zero preserves the exact-column contract.
## When positive, the browser reduces columns before shrinking a card below this width.
var _responsive_min_card_width: float = 0.0
var _resolved_target_columns: int = 0
## False until _recompute_card_size has measured against a real (laid-out) grid width. While it is
## false _process keeps retrying, so the tile size cannot be left at its authored default by a
## viewport that settles after the synchronous build (the Android shop-scale bug).
var _card_size_settled: bool = false

# When overridden, the grid is built from exactly these CardDefinitions instead of the full
# CardDatabase catalogue. Lets callers (e.g. the Conjure menu, the deck builder's deck grid)
# show a small subset — even an empty one — without instantiating all 400+ cards.
# Set via set_card_source(); _card_source_overridden distinguishes an intentionally empty
# subset (show nothing) from "no override set" (show the full catalogue).
var _card_source_override: Array = []
var _card_source_overridden: bool = false

# ---------------------------------------------------------------------------
# The virtualised grid
#
# Tiles exist only for the cards on screen. A HandCard is ~30 Control nodes and holds ~1.1 MiB of
# art, so a tile per catalogue card put 15,000 canvas items and ~291 MiB of textures in one
# ScrollContainer at 492 cards — and every one of them cost transform and render work on every
# frame whether or not it was visible. Measured headless, that made scroll cost scale with the
# CATALOGUE (12.4 ms/frame at 492 cards, 47.8 ms at 2,000) rather than with what is on screen.
#
# So the card list and the widgets showing it are kept apart:
#   _source_cards   every card this browser may show (catalogue, or an explicit override)
#   _visible_cards  those that pass the filters, sorted — one entry per UNIQUE card
#   _slots          one entry per TILE POSITION (ungrouped repeats a card once per copy owned)
#   _tiles          the handful of real HandCards, re-bound to different cards as the grid scrolls
#
# Only _tiles costs nodes, and its size follows the VIEWPORT, not the catalogue. Filtering and
# sorting touch plain arrays and no widgets at all.
# ---------------------------------------------------------------------------

## Every card this browser can show, in source order (guild load order for the catalogue, as given
## for an explicit override).
var _source_cards: Array = []
## The cards passing the current filters, in sort order. One entry per unique card; the selection
## cursor indexes THIS, so arrow keys step card by card even when copies are shown separately.
var _visible_cards: Array = []
## One entry per tile position, in display order. Identical to _visible_cards while grouped;
## ungrouped, a card the player owns N copies of appears N times in a row.
var _slots: Array = []

## The live tiles, and the slot index each is currently showing (-1 when parked). Parallel arrays.
var _tiles: Array[HandCard] = []
var _tile_slot: Array[int] = []
## slot index -> the tile bound to it, for the tiles currently on screen.
var _bound: Dictionary = {}
var _tile_definitions: Dictionary = {}

## Uniform-grid layout, recomputed whenever the grid width or the card size changes.
var _columns: int = 1
var _row_stride: float = 0.0
## True when the visible window needs (re)binding — set by a scroll, a resize, or a refresh, and
## consumed by _process so a fast scrollbar drag cannot spend an unbounded frame rebinding.
var _window_dirty: bool = false

var _pool_ready: bool = false           # true once _source_cards is populated (the grid is usable)
var _own_preview_enabled: bool = true   # when false, parent provides its own static preview

# Selection cursor — a single highlighted "cursor" card so the grid is never blank and can be
# driven by arrow keys as well as the mouse. The glow (HandCard.set_selected) is only painted
# while this browser is the active selection grid; the deck builder toggles which of its two
# grids is active with TAB, the shop keeps its single grid active.
var _selected_index: int = -1                  # index into _visible_cards, or -1 when none

## GROUP toggle. On (the default) the grid shows one tile per unique card, as it always has. Off,
## a card the player owns N copies of takes N adjacent tiles, so heavily-stacked cards read at a
## glance instead of hiding behind a count.
##
## It is not a filter — it narrows nothing — so it lives as a lone toggle rather than a filter
## group, and the extra positions it creates are purely visual: selection, hover and click all
## still work per UNIQUE card (_visible_cards stays one entry per card), so arrow-key navigation
## does not have to step through four copies of the same thing. Under the virtualised grid this
## costs nothing but a longer _slots array — there are no extra widgets to build.
var _grouped: bool = true
var _group_toggle: Button = null

## UNLOCKED toggle, beside GROUP. On (the default) the grid hides every card the locked-predicate
## reports as locked, so the shop opens on what the player can actually buy — the same view it had
## before locked cards were listed at all. Off, they appear greyed and labelled LOCKED.
##
## Deliberately rarity-agnostic: it filters on the predicate's answer, not on what KIND of lock it
## is, so it already covers any future per-card gate as well as today's Exotic Icons.
var _unlocked_only: bool = true
var _unlocked_toggle: Button = null

## SYNC — mirrors THIS browser's filters onto the host's other card panel, so the deck being built
## can be sliced by the same filters for analysis ("show me just this deck's Odd minions"). The
## browser never reaches into the other panel itself: it owns the toggle and announces the state,
## and the host — which is the only thing that knows which grid is the deck panel on the page it is
## showing — does the mirroring. Available only on the pages that HAVE a second panel (see
## set_filter_sync_available), so it is hidden everywhere else.
var _sync_toggle: Button = null
var _filter_sync: bool = false
var _filter_sync_available: bool = false

## The row holding GROUP / UNLOCKED / SYNC, and the separation it shares with the filter grids
## above so the toggles land in the same columns.
var _toggle_row: GridContainer = null
const TOGGLE_ROW_SEPARATION: int = 4
## How much of the toggle line one toggle occupies — a quarter, matching the four-across filter
## grids. Three toggles therefore fill three quarters and the fourth column stays empty.
const TOGGLE_WIDTH_FRACTION: float = 0.25

## Caller-supplied "is this card locked?" test (the shop's purchase gate). Invalid by default, which
## means nothing is locked — every grid outside the shop shows plain tiles as before.
var _locked_predicate: Callable = Callable()

## Test that decides whether a card is in VIOLATION of a rule — listed and fully interactive, but
## drawn with a red border. Distinct from _locked_predicate, which greys a card OUT of reach: a
## flagged card is one the host is asking the player to act on. Used by the deck builder's Current
## Deck grid. An invalid Callable (the default) flags nothing.
var _violation_predicate: Callable = Callable()

var _selected_card_id: StringName = &""        # selected card's id, to re-find it after re-sort/filter
var _selection_active: bool = false            # when true the selection glows and accepts arrow keys
var _pending_select_first: bool = false        # select the first card once the grid has any (deferred)
var _last_emitted_selection_id: StringName = &""  # de-dupes card_selected emits during progressive load

## Rows kept bound above and below the viewport, so a scroll reveals cards that already exist
## instead of blank space waiting on a bind. Two rows each way is a screenful of slack at the
## deck builder's 4-across sizing, for eight tiles' worth of memory.
const VIEWPORT_BUFFER_ROWS: int = 2

## Wall-clock budget (ms) one frame may spend binding tiles to cards.
##
## Scrolling by a row rebinds only the row that entered the window (four tiles at the deck
## builder's sizing), which never approaches this. It exists for the jump case — dragging the
## scrollbar across the whole catalogue asks for a completely fresh window at once — so that even
## then the frame stays inside its budget and the remainder lands on the next one.
const BIND_BUDGET_MS: float = 5.0
var _bind_budget_frame := -1
var _bind_budget_used_us := 0

## Horizontal / vertical gap between tiles. Was a FlowContainer theme constant; the uniform grid
## computes positions itself, so it owns the spacing too.
const TILE_H_SEPARATION: float = 8.0
const TILE_V_SEPARATION: float = 8.0

## Grid width (px) below which a layout is treated as "not resolved yet" — matches the floor
## _recompute_card_size refuses to size cards from.
const MIN_LAYOUT_WIDTH: float = 50.0


## Accent color for the non-stat sort buttons (Name/Guild/Rarity/Subclass). The stat sort
## buttons (HP/DMG/SHD/SPD) instead use their canonical Constants.STAT_COLORS tints.
const _SORT_NEUTRAL_COLOR: Color = Color(0.45, 0.45, 0.6)

# UI references
var _count_label: Label = null
# Pending visibility for the count label, honoured even when set before the node enters the
# tree (before _build_ui has created _count_label). Applied in _build_ui.
var _count_label_visible: bool = true
var _filter_bar: BoxContainer = null
# Pending vertical-layout request, honoured even when set before _setup_filter_bar runs.
var _filter_bar_vertical: bool = false
var _card_grid_scroll: ScrollContainer = null
## The scroll surface. A plain Control, NOT a Container: it reports the full content height through
## custom_minimum_size (so the scrollbar spans the whole catalogue) while holding only the handful
## of tiles currently on screen, each positioned by _position_tile rather than by a layout pass.
var _card_grid: Control = null

# Filter bar wrapper — kept so callers can hide the whole filter UI (set_filter_bar_visible)
# when filtering a tiny, fixed subset (e.g. a graveyard) would be pointless.
var _filter_bar_container: Control = null
# Pending visibility for the filter bar, honoured even when set before the node enters the
# tree (before _setup_filter_bar has created _filter_bar_container). Applied in _build_ui.
var _filter_bar_visible: bool = true

# Filter button grids for highlight tracking. Every filter group mirrors the guild sections:
# its title sits on its own line and its buttons sit in a 4-wide GridContainer below, equal
# width across the column. The grids hold ONLY filter buttons (the title lives above them), so
# a button's child index maps straight to its filter value.
var _source_row: GridContainer = null
var _type_row: GridContainer = null
var _rarity_row: GridContainer = null
# Each filter group's title doubles as its "All" toggle — clicking it clears that filter. Kept
# so the title can be highlighted when "All" is the active selection (no specific button lit).
var _source_title: Button = null
var _type_title: Button = null
var _rarity_title: Button = null
# Per-season guild grids — three buttons across, equal width, on the line below the season title.
var _guild_row_s25: GridContainer = null
var _guild_row_s26: GridContainer = null
var _guild_row_s27: GridContainer = null
var _sort_row: GridContainer = null

# Card preview
var _card_preview: CardPreviewController = null

var _pending_guild_buttons: Array = []
var _building_guild_buttons := false

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)
	tree_exiting.connect(_on_tree_exiting)
	visibility_changed.connect(_on_browser_visibility_changed)
	var skins := get_node_or_null("/root/CardSkinMgr")
	if skins != null and skins.has_signal("active_skin_changed"):
		skins.active_skin_changed.connect(_on_active_art_changed)
	await _build_ui()
	if not is_inside_tree() or is_queued_for_deletion(): return
	initialized = true
	var ready_started := Time.get_ticks_usec()
	# The card list is ready in this one call — there is no progressive load any more, because the
	# grid no longer needs a widget per card before it can show anything.
	_reload_source_cards()
	if phased_initialization: FrameWorkBudget.charge(ready_started)
	_refresh_card_grid()
	var mod_loader := get_node_or_null("/root/ModLoader")
	if mod_loader:
		mod_loader.mods_loaded.connect(_on_mods_reloaded)
		# A pack toggled on/off on a Mods screen changes the card set live — re-read the catalogue
		# so its cards appear/disappear without reopening the browser.
		mod_loader.mod_enabled_changed.connect(
			func(_id: StringName, _on: bool) -> void: _on_mods_reloaded())

	initialization_finished.emit(true)

## Drops the tiles when the parent (e.g. the deck builder) is closed, so a bind queued for this
## frame cannot resume against a freed grid.
func _on_tree_exiting() -> void:
	if not initialized: initialization_finished.emit(false)
	for tile: HandCard in _tiles:
		_park_tile(tile)
	_pool_ready = false
	_window_dirty = false

## Call before adding this browser to the scene to suppress its own floating
## hover preview — used when the parent embeds a static detail view instead.
func set_owns_hover_preview(enabled: bool) -> void:
	_own_preview_enabled = enabled

## When true, the grid shows only cards the player owns (deck builder); when false, the
## full catalogue is shown (shop).
func set_owned_only(enabled: bool) -> void:
	if _owned_only == enabled:
		return
	_owned_only = enabled
	_refresh_card_grid()

## An optional caller-supplied gate: when valid, a card is shown only if the predicate returns true
## for its CardDefinition. The shop sets this to its rarity-unlock test so cards that aren't yet
## purchasable never appear in the shop grid (locked cards are hidden, not merely un-buyable). Pass
## an invalid Callable (the default) to clear the gate and show every card again.
func set_visibility_predicate(predicate: Callable) -> void:
	_visibility_predicate = predicate
	_refresh_card_grid()

## Sets the test that decides whether a card is LOCKED — listed, but greyed out and unbuyable.
## Distinct from set_visibility_predicate, which decides whether a card is listed at all: the shop
## lists everything in a season the player has reached and greys what they cannot buy yet.
## Pass an invalid Callable (the default) so no card is ever locked.
func set_locked_predicate(predicate: Callable) -> void:
	_locked_predicate = predicate
	_refresh_lone_toggle_visibility()
	_refresh_card_grid()

## Whether `card_def` is locked under the current predicate. False when no predicate is set.
func _is_locked(card_def: CardDefinition) -> bool:
	return _locked_predicate.is_valid() and bool(_locked_predicate.call(card_def))

## Sets the test that decides whether a card is FLAGGED — see _violation_predicate. Safe to call
## before the grid has any cards; the predicate is consulted per tile at bind time.
func set_violation_predicate(predicate: Callable) -> void:
	_violation_predicate = predicate
	refresh_violations()

## Whether `card_def` breaks a rule under the current predicate. False when no predicate is set.
func _is_violation(card_def: CardDefinition) -> bool:
	return _violation_predicate.is_valid() and bool(_violation_predicate.call(card_def))

## Repaints the violation borders across the LIVE tiles, for a host whose predicate now answers
## differently — the deck builder recomputes after every add and remove. Bounded by the viewport
## window rather than the catalogue (the same shape as _apply_selection_visual), so it is far
## cheaper than a full grid refresh and does not disturb scroll position or selection.
func refresh_violations() -> void:
	for slot: Variant in _bound:
		_bound[slot].set_violation(_is_violation(_slots[int(slot)]))

## Public: re-run the current filters over the card list, for callers whose visibility predicate
## depends on state that changed since the last refresh — the shop calls it after a buy or sell,
## since owning a copy is itself an unlock (see DeckBuilderController._is_card_unlocked).
func refresh_visibility() -> void:
	_refresh_card_grid()

## Swap a caller-owned tile presentation while preserving the browser's data,
## filters, selection and scroll position. Live virtualized tiles are rebuilt lazily.
func set_tile_factory(factory: Callable) -> void:
	tile_factory = factory
	for tile: HandCard in _tiles:
		_park_tile(tile)
		tile.queue_free()
	_tiles.clear()
	_tile_slot.clear()
	_bound.clear()
	_tile_definitions.clear()
	_window_dirty = true

func set_presentation_provider(provider: Callable) -> void:
	presentation_provider = provider
	refresh_visibility()

func set_grouped(grouped: bool) -> void:
	if _grouped == grouped:
		return
	_grouped = grouped
	_refresh_card_grid()
	if _group_toggle != null:
		_set_filter_button_active(_group_toggle, grouped)

func set_stacked(enabled: bool) -> void:
	_stacked = enabled
	_relayout_grid()

func is_stacked() -> bool:
	return _stacked

func set_scroll_header(header: Control, height_provider: Callable = Callable()) -> void:
	_scroll_header = header
	_header_height_provider = height_provider
	if header.get_parent() != null: header.reparent(_card_grid)
	else: _card_grid.add_child(header)
	_relayout_grid()

func is_grouped() -> bool:
	return _grouped

func set_sort(field: String, ascending: bool = true) -> void:
	if field not in ["name", "guild", "rarity", "hp", "dmg", "shd", "spd"]:
		push_warning("Unsupported card-browser sort: %s" % field)
		return
	_sort_field = field
	_sort_ascending = ascending
	if _sort_row != null:
		_highlight_active_sort()
	_refresh_card_grid()

func create_filter_section(parent: VBoxContainer, title: String, clear_action: Callable) -> Array:
	return _add_filter_grid_section(parent, title, clear_action)

func create_filter_button(parent: Container, title: String, action: Callable) -> Button:
	return _add_filter_button(parent, title, action)

func create_filter_heading(title: String, font_size: int, color: Color, action: Callable) -> Button:
	return _make_label_button(title, font_size, color, action)

func set_filter_button_active(button: Button, active: bool) -> void:
	_set_filter_button_active(button, active)

func tint_filter_button(button: Button, color: Color) -> void:
	_tint_filter_button(button, color)

func _on_mods_reloaded() -> void:
	# The Source row is derived from the mod set, so it has to be rebuilt alongside the catalogue —
	# otherwise a pack toggled off leaves its button behind, filtering to an empty grid.
	_rebuild_source_buttons()
	rebuild_pool()

## Public: re-read the card list from the current catalogue. Callers that mutate CardDatabase outside
## the mod-reload signal (e.g. the Card Editor writing a new core card) use this to refresh the grid.
## Honours any card-source override.
##
## Re-reading the catalogue is now the whole job: no widget is tied to a particular card, so nothing
## has to be torn down and rebuilt. The live tiles simply re-bind to whatever the new list puts in
## front of them.
func rebuild_pool() -> void:
	_reload_source_cards()
	_refresh_card_grid()

## Restrict the grid to an explicit list of CardDefinitions instead of the full catalogue.
## An empty list shows an empty grid (a deck with no cards), NOT the full catalogue — once
## set, the override stays in effect. Safe to call before or after the node enters the tree.
##
## This is the deck builder's per-keystroke path: it re-sources its deck grid on every card added or
## removed. That is now an array assignment and a re-bind of the tiles on screen, whatever the deck
## size — it used to tear down and rebuild a HandCard per card in the deck on every double-click.
func set_card_source(cards: Array) -> void:
	_card_source_override = cards.duplicate()
	_card_source_overridden = true
	_reload_source_cards()
	_refresh_card_grid()

## Re-reads _source_cards from whichever source is in effect. The catalogue is ordered by the
## hand-authored guild order (see _sorted_by_guild_load_order); an explicit override keeps the order
## the caller gave it.
func _reload_source_cards() -> void:
	if _card_source_overridden:
		_source_cards = _card_source_override
	else:
		_source_cards = _sorted_by_guild_load_order(CardDatabase.get_all_cards())
	_pool_ready = true

## Show or hide the entire filter bar. Hidden for tiny fixed subsets where filtering is moot.
## Safe to call before the node enters the tree — the value is applied once _build_ui runs.
func set_filter_bar_visible(p_visible: bool) -> void:
	_filter_bar_visible = p_visible
	if _filter_bar_container != null:
		_filter_bar_container.visible = p_visible

## Show or hide the "N cards" count label. Safe to call before the node enters the tree —
## the value is applied once _build_ui runs.
func set_count_label_visible(p_visible: bool) -> void:
	_count_label_visible = p_visible
	if _count_label != null:
		_count_label.visible = p_visible

## Switch between compact mode (popup) and full mode (deck builder).
func set_compact_mode(enabled: bool) -> void:
	if enabled:
		_card_size = Vector2(200, 280)
	else:
		_card_size = Vector2(240, 340)
	_relayout_grid()

## Size cards so exactly `columns` fit across the grid's current width, recomputed whenever the
## grid resizes. Pass 0 to revert to the fixed _card_size (set_compact_mode). Used by the deck
## builder to keep 4 cards per panel regardless of resolution. An expanded overlay uses
## width_scale=2 with eight columns to retain the original card dimensions.
func set_target_columns(columns: int, width_scale: float = 1.0) -> void:
	_target_columns = columns
	_grid_width_scale = maxf(1.0, width_scale)
	_responsive_min_card_width = 0.0
	_resolved_target_columns = columns
	if _card_grid_scroll != null and not _card_grid_scroll.resized.is_connected(_recompute_card_size):
		_card_grid_scroll.resized.connect(_recompute_card_size)
	# Unsettled until a measurement against a REAL width lands — see _recompute_card_size.
	_card_size_settled = false
	_recompute_card_size()
	if not _card_size_settled:
		set_process(true)

## Opt-in responsive form of set_target_columns(). `max_columns` is used while every card remains at
## least `min_card_width`; narrower hosts shed columns rather than compressing a fixed-ratio card's
## internal bands until their text overlaps. Exact-column deck panes continue using
## set_target_columns() and are unaffected.
func set_responsive_target_columns(max_columns: int, min_card_width: float) -> void:
	set_target_columns(max_columns)
	_responsive_min_card_width = maxf(60.0, min_card_width)
	_card_size_settled = false
	_recompute_card_size()
	if not _card_size_settled:
		set_process(true)

## Recomputes _card_size from the grid width so _target_columns cards fit across, and applies it
## to the pool. No-op when not in target-columns mode or before the grid has been laid out.
##
## The host builds this whole screen synchronously inside `_ready()` — before any layout pass — so
## the first call here always finds a zero-width scroll container and bails, leaving _card_size at
## its authored 240×340 default. Correction used to rest ENTIRELY on the scroll container's
## `resized` firing later, which is a single-shot promise with two hysteresis latches behind it
## (the is_equal_approx below, and HandCard's own content-scale epsilon). On Android, where the
## surface size settles on its own schedule after startup, that promise was not kept: the shop
## opened with 240 px tiles scaled for a 240 px slot and only corrected once a card click forced a
## scroll + rebind. So the measurement is also RETRIED from _process until it lands (see
## _card_size_settled), which costs one comparison per frame for the frame or two before layout.
func _recompute_card_size() -> void:
	if _target_columns <= 0 or _card_grid_scroll == null or _card_grid == null:
		return
	var avail: float = _card_grid_scroll.size.x / _grid_width_scale
	if avail < MIN_LAYOUT_WIDTH:
		return  # not laid out yet — the resized signal and the _process retry will call us again
	# A real width: whatever it produces is the settled answer, including "the size is already
	# right" below. Set BEFORE the early return so an unchanged size still ends the retry loop.
	_card_size_settled = true
	var scrollbar: float = 16.0  # leave room for the vertical scrollbar
	var sizing_columns: int = maxi(1, roundi(float(_target_columns) / _grid_width_scale))
	if _responsive_min_card_width > 0.0:
		var responsive_usable: float = maxf(0.0, avail - scrollbar)
		sizing_columns = clampi(int(floorf(
			(responsive_usable + TILE_H_SEPARATION)
			/ (_responsive_min_card_width + TILE_H_SEPARATION))), 1, sizing_columns)
	# width_scale deliberately sizes an exact expanded pane from fewer *sizing* columns while still
	# laying out its full target count (the deck builder's eight-across overlay). Only responsive mode
	# is allowed to change the rendered column count.
	var previous_resolved_columns := _resolved_target_columns
	_resolved_target_columns = sizing_columns if _responsive_min_card_width > 0.0 else _target_columns
	var usable: float = avail - scrollbar - TILE_H_SEPARATION * float(sizing_columns - 1)
	var card_w: float = floorf(usable / float(sizing_columns))
	card_w = maxf(card_w, 60.0)
	# Keep the standard 240:340 card proportions.
	var new_size: Vector2 = Vector2(card_w, card_w * 340.0 / 240.0)
	if new_size.is_equal_approx(_card_size):
		# Flooring can produce the same card width on opposite sides of a responsive column
		# threshold (for example 184px/one column and 360px/two columns both yield 168px cards).
		# Geometry still changed: rebuild row/slot placement for the new effective column count.
		if previous_resolved_columns != _resolved_target_columns:
			_relayout_grid()
		return
	_card_size = new_size
	_relayout_grid()

## Switch the filter bar between a wide horizontal layout (default) and a vertical stack, for
## hosting it in a narrow side column. Safe to call before the node enters the tree.
func set_filter_bar_vertical(enabled: bool) -> void:
	_filter_bar_vertical = enabled
	if _filter_bar != null:
		_filter_bar.vertical = enabled

## Returns the count label so parents can position it elsewhere if needed.
func get_count_label() -> Label:
	return _count_label

## Returns the filter-bar wrapper (a MarginContainer) so parents can reparent it elsewhere —
## e.g. the deck builder lifts it into a full-width panel above its 50/50 grids. The filter
## callbacks reference this controller, so the bar keeps working after being reparented.
func get_filter_bar_container() -> Control:
	return _filter_bar_container

## Sets the active season filter (-1 for all, or a Constants.Season value) and
## refreshes the highlight/grid. Safe to call before or after the pool is ready.
func set_season_filter(season: int) -> void:
	_set_season_filter(season)


## Public: set the Source filter ("all" / "core" / "modded" / "mod:<mod_id>").
##
## The shop and deck builder open on **"core"** so a pack's cards are opt-in rather than mixed into
## the catalogue unannounced — pressing Mods (or a specific pack) reveals them. The Card Editor's
## own picker deliberately does NOT do this: loading a custom card back in to edit it is its whole
## job, so it keeps the "all" default.
func set_source_filter(source: String) -> void:
	_set_source_filter(source)

## Reveals (true) or hides (false) seasons the profile has not unlocked yet — their cards AND their
## guild filter buttons. Player-facing grids leave this off so an unreached season is invisible; the
## DevTools-gated Deck Editor / Card Editor turn it on to author content across every season. Safe to
## call before the filter bar exists (the visibility pass is re-run when it is built).
func set_show_locked_seasons(show_locked: bool) -> void:
	if _show_locked_seasons == show_locked:
		return
	_show_locked_seasons = show_locked
	_refresh_season_filter_visibility()
	_refresh_card_grid()

## Shows or hides the SYNC toggle. Only a page with a SECOND card panel for the filters to act on
## — the Deck Builder and the Deck Editor, whose right-hand panel is the deck being edited — has
## anything for it to do, so every other host leaves it off. Safe to call before the filter bar
## exists; the visibility pass is re-run when it is built.
func set_filter_sync_available(available: bool) -> void:
	if _filter_sync_available == available:
		return
	_filter_sync_available = available
	_refresh_lone_toggle_visibility()

## Whether the SYNC toggle is currently on.
func is_filter_sync_enabled() -> bool:
	return _filter_sync

## This browser's filter + sort selection, in the form apply_filter_state() takes — what SYNC
## mirrors onto the other panel.
##
## Deliberately carries neither GROUP nor UNLOCKED. Those are display modes of the grid they are
## pressed on (how many tiles one card gets; whether unbuyable cards are hidden) rather than
## questions about WHICH cards belong in the grid, and the deck panel answers both differently:
## it has no lock concept at all, and its duplicate tiles are the deck's own copies.
func get_filter_state() -> Dictionary:
	return {
		"source": _filter_source, "type": _filter_type, "rarity": _filter_rarity,
		"guild": _filter_guild, "season": _filter_season,
		"sort_field": _sort_field, "sort_ascending": _sort_ascending,
	}

## Applies a get_filter_state() dictionary to this browser, refreshing the grid and its filter-bar
## highlights. Every key is optional and falls back to "all", so apply_filter_state({}) is how a
## host clears a panel it was mirroring onto.
func apply_filter_state(state: Dictionary) -> void:
	# Sort is set as plain state first: the setters below each end in a grid refresh, so having the
	# sort already in place means the first of them lays the grid out correctly rather than sorting
	# it twice.
	_sort_field = String(state.get("sort_field", "guild"))
	_sort_ascending = bool(state.get("sort_ascending", true))
	_set_source_filter(String(state.get("source", "all")))
	_set_type_filter(int(state.get("type", -1)))
	_set_rarity_filter(int(state.get("rarity", -1)))
	_set_guild_filter(int(state.get("guild", -1)))
	_set_season_filter(int(state.get("season", -1)))
	_highlight_active_sort()

## Whether cards and filter buttons for `season` belong in this grid at all — the profile's season
## unlock (StatsMgr), unless this browser was told to show locked seasons.
func _season_visible(season: int) -> bool:
	if not _show_locked_seasons and _season_visibility.is_valid():
		return bool(_season_visibility.call(season))
	if _show_locked_seasons:
		return true
	return StatsMgr.is_season_unlocked(season)

## Shows/hides each per-season guild filter section to match the current season unlocks. The rows are
## always BUILT — hiding the section (the grid's parent VBox, which also carries the "S26:" toggle) is
## what keeps a locked season out of the bar, so the highlight helpers keep walking real grids and a
## mid-session unlock needs nothing but another call to this. S25 is never hidden.
func _refresh_season_filter_visibility() -> void:
	_set_guild_section_visible(_guild_row_s26, Constants.Season.S26)
	_set_guild_section_visible(_guild_row_s27, Constants.Season.S27)

func _set_guild_section_visible(row: GridContainer, season: int) -> void:
	if row == null:
		return
	var section: Control = row.get_parent() as Control
	if section != null:
		section.visible = _season_visible(season)

# ---------------------------------------------------------------------------
# The virtualiser — layout, tile recycling, and the visible window
# ---------------------------------------------------------------------------

## Orders cards for display: by the hand-authored guild order in Constants.GUILD_LOAD_ORDER (which
## is itself grouped by season), so the catalogue reads S25 factions first, then S26, then S27.
## Cards whose faction isn't listed (mods) sort last. This is only the SOURCE order — the grid is
## then sorted by the active sort field in _refresh_card_grid().
func _sorted_by_guild_load_order(cards: Array) -> Array:
	var rank: Dictionary = {}
	for i: int in range(Constants.GUILD_LOAD_ORDER.size()):
		rank[Constants.GUILD_LOAD_ORDER[i]] = i
	var fallback: int = Constants.GUILD_LOAD_ORDER.size()
	var sorted: Array = cards.duplicate()
	sorted.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool:
		var ra: int = rank.get(a.faction, fallback)
		var rb: int = rank.get(b.faction, fallback)
		if ra != rb:
			return ra < rb
		return a.id < b.id
	)
	return sorted


## Recomputes the uniform grid (column count, row pitch) and the scroll surface's height from the
## current card size and slot count, then marks the visible window for rebinding.
func _relayout_grid() -> void:
	if _card_grid == null or _card_grid_scroll == null:
		return
	var avail: float = _card_grid_scroll.size.x
	if _target_columns > 0:
		_columns = maxi(1, _resolved_target_columns)
	elif avail >= MIN_LAYOUT_WIDTH and _card_size.x > 1.0:
		_columns = maxi(1, int(floorf((avail + TILE_H_SEPARATION) / (_card_size.x + TILE_H_SEPARATION))))
	else:
		_columns = maxi(1, _columns)
	_row_stride = maxf(48.0, _card_size.y * 0.28) if _stacked else _card_size.y + TILE_V_SEPARATION
	_header_height = maxf(0.0, float(_header_height_provider.call()) if _header_height_provider.is_valid() else _card_size.y) if is_instance_valid(_scroll_header) else 0.0
	if is_instance_valid(_scroll_header):
		_scroll_header.position = Vector2.ZERO
		_scroll_header.size = Vector2(avail, _header_height)

	var rows: int = int(ceilf(float(_slots.size()) / float(_columns)))
	# The surface reports the height of the WHOLE list even though it holds a screenful of tiles —
	# that is what gives the scrollbar an honest range to travel over.
	var content_h: float = _header_height + (float(rows - 1) * _row_stride + _card_size.y if rows > 0 else 0.0)
	_card_grid.custom_minimum_size = Vector2(0, content_h)
	_window_dirty = true
	set_process(true)


## Where slot `index` sits on the scroll surface.
func _slot_position(index: int) -> Vector2:
	var col: int = index % _columns
	var row: int = index / _columns
	return Vector2(float(col) * (_card_size.x + TILE_H_SEPARATION), _header_height + float(row) * _row_stride)


## The half-open slot range the viewport covers. `pad` adds VIEWPORT_BUFFER_ROWS either side — the
## rows kept ready just off screen; without it this is exactly what the player can see.
func _window_slot_range(pad: bool = true) -> Vector2i:
	if _slots.is_empty() or _row_stride <= 0.0:
		return Vector2i(0, 0)
	var buffer: int = VIEWPORT_BUFFER_ROWS if pad else 0
	var view_top: float = float(_card_grid_scroll.scroll_vertical) - _header_height
	if _stacked: buffer += ceili(_card_size.y / _row_stride)
	var view_h: float = maxf(_card_grid_scroll.size.y, _row_stride)
	var first_row: int = maxi(0, int(floorf(view_top / _row_stride)) - buffer)
	var last_row: int = int(floorf((view_top + view_h) / _row_stride)) + buffer
	var first: int = first_row * _columns
	var last: int = mini(_slots.size(), (last_row + 1) * _columns)
	return Vector2i(mini(first, _slots.size()), last)


## Brings the tiles in line with the current scroll position: parks whatever scrolled out of the
## window and binds whatever scrolled in, inside BIND_BUDGET_MS. Anything the budget could not reach
## stays pending and lands on the next frame, so even a scrollbar thrown across the whole catalogue
## cannot blow a frame.
func _update_window() -> void:
	if _card_grid == null or _card_grid_scroll == null:
		return
	if not is_visible_in_tree():
		for slot: Variant in _bound:
			_park_tile(_bound[slot])
		_bound.clear()
		_window_dirty = true
		set_process(false)
		return
	var window: Vector2i = _window_slot_range()

	# Park tiles that have left the window. Parking is what releases their card art: a tile keeps a
	# hard reference to its texture, and without this the grid would accumulate the art of every card
	# ever scrolled past — which is exactly how the pre-virtual grid defeated the texture cache cap.
	for slot: Variant in _bound.keys():
		var idx: int = int(slot)
		if idx < window.x or idx >= window.y:
			_park_tile(_bound[slot])
			_bound.erase(slot)
	for tile: HandCard in _pending_art.keys():
		var pending_art: Dictionary = _pending_art[tile]
		_request_tile_art(tile, pending_art.reference, pending_art.generation, pending_art.priority)

	# What the player can actually see is bound FIRST, and only then the off-screen buffer rows. The
	# order matters exactly when the budget runs out — a scrollbar thrown down the list — and binding
	# the buffer first would spend that frame's whole budget above the viewport, leaving the rows
	# under the cursor blank for another frame.
	# Resizes/filter refreshes can invoke this several times in one frame. They
	# share the same budget rather than each granting another five milliseconds.
	var frame := Engine.get_process_frames()
	if frame != _bind_budget_frame:
		_bind_budget_frame = frame
		_bind_budget_used_us = 0
	var binding_started := Time.get_ticks_usec()
	var deadline_us: int = binding_started + mini(FrameWorkBudget.remaining_us(), maxi(0, int(BIND_BUDGET_MS * 1000.0) - _bind_budget_used_us))
	var visible: Vector2i = _window_slot_range(false)
	var pending: bool = _bind_range(visible.x, visible.y, deadline_us)
	if not pending:
		if _menu_loading():
			pending = window != visible
		else:
			pending = _bind_range(window.x, window.y, deadline_us)
	_bind_budget_used_us += Time.get_ticks_usec() - binding_started
	FrameWorkBudget.charge(binding_started)
	if _stacked:
		var indices := _bound.keys()
		indices.sort()
		for index: int in indices: _card_grid.move_child(_bound[index], -1)
	_window_dirty = pending or not _pending_art.is_empty()
	set_process(_window_dirty)


## Binds every unbound slot in [from, to), re-asserting the position of ones already bound. Returns
## true when it ran out of budget with work left.
func _bind_range(from: int, to: int, deadline_us: int) -> bool:
	for idx: int in range(from, to):
		if _bound.has(idx):
			# Already showing the right card — just keep its position honest after a resize.
			_position_tile(_bound[idx], idx)
			continue
		if Time.get_ticks_usec() >= deadline_us:
			return true
		var tile: HandCard = _take_tile()
		_bind_tile(tile, idx)
		_bound[idx] = tile
	return false


## A parked tile, or a newly built one when every tile is in use. The array only ever grows to the
## window size, so this settles after the first screenful.
func _take_tile() -> HandCard:
	for i: int in range(_tiles.size()):
		if _tile_slot[i] < 0:
			return _tiles[i]
	var tile: HandCard = _make_card_tile()
	_tiles.append(tile)
	_tile_slot.append(-1)
	return tile


## Hides a tile and marks it free, releasing the card art it was holding.
func _park_tile(tile: HandCard) -> void:
	_pending_art.erase(tile)
	ArtworkService.shared().cancel(int(_art_subscriptions.get(tile, 0)))
	_art_subscriptions.erase(tile)
	tile.set_meta("browser_art_generation", -1)
	var i: int = _tiles.find(tile)
	if i >= 0:
		_tile_slot[i] = -1
	tile.visible = false
	tile.release_art()
	_tile_definitions.erase(tile)


## Points a tile at the card in `index` and moves it into place.
func _bind_tile(tile: HandCard, index: int) -> void:
	var card_def: CardDefinition = _slots[index]
	var i: int = _tiles.find(tile)
	if i >= 0:
		_tile_slot[i] = index
	_tile_definitions[tile] = card_def
	var model: Variant = null
	if presentation_provider.is_valid() and tile.has_method("setup_presentation"):
		model = presentation_provider.call(card_def)
		tile.call("setup_presentation", model, -1)
	else:
		tile.setup(TCGCardInstance.create_from_definition(card_def, true), -1)
	tile.set_locked(_is_locked(card_def))
	tile.set_violation(_is_violation(card_def))
	tile.set_selected(_selection_active and card_def.id == _selected_card_id)
	_position_tile(tile, index)
	tile.visible = true
	_binding_generation += 1
	var generation := _binding_generation
	tile.set_meta("browser_art_generation", generation)
	tile.set_meta("browser_art_complete", false)
	var reference: Dictionary = {}
	if model == null:
		reference = CardDatabase.get_active_card_artwork_reference(card_def.id)
	elif not model.hidden:
		reference = model.artwork_reference if not model.artwork_reference.is_empty() else {"texture": model.artwork}
	var visible_window := _window_slot_range(false)
	var priority := 10 if index >= visible_window.x and index < visible_window.y else 0
	_request_tile_art(tile, reference, generation, priority)

func _request_tile_art(tile: HandCard, reference: Dictionary, generation: int, priority: int) -> void:
	var weak_tile: WeakRef = weakref(tile)
	var token: int = ArtworkService.shared().subscribe(reference, tile,
		func(texture: Texture2D) -> void:
			var current: HandCard = weak_tile.get_ref()
			if current != null and current.is_inside_tree() and int(current.get_meta("browser_art_generation", -1)) == generation:
				current.apply_browser_artwork(texture)
				current.set_meta("browser_art_complete", true), priority)
	if token < 0:
		_pending_art[tile] = {"reference": reference, "generation": generation, "priority": priority}
	else:
		_art_subscriptions[tile] = token
		_pending_art.erase(tile)


## Places a bound tile at its slot's coordinates. The scroll surface is a plain Control, so a tile
## is positioned outright rather than by a container layout pass.
func _position_tile(tile: HandCard, index: int) -> void:
	tile.custom_minimum_size = _card_size
	tile.size = _card_size
	tile.position = _slot_position(index)


## Repaints the selection glow across the live tiles. Bounded by the window, not the catalogue.
func _apply_selection_visual() -> void:
	for slot: Variant in _bound:
		var card_def: CardDefinition = _slots[int(slot)]
		_bound[slot].set_selected(
			_selection_active and _selected_card_id != &"" and card_def.id == _selected_card_id)


## Scrolls the row holding `index` into view.
func _scroll_slot_into_view(index: int) -> void:
	if _card_grid_scroll == null or _row_stride <= 0.0 or index < 0:
		return
	var row: int = index / _columns
	var top: float = float(row) * _row_stride
	var view_h: float = _card_grid_scroll.size.y
	var cur: float = float(_card_grid_scroll.scroll_vertical)
	if top < cur:
		_card_grid_scroll.scroll_vertical = int(top)
	elif top + _card_size.y > cur + view_h:
		_card_grid_scroll.scroll_vertical = int(top + _card_size.y - view_h)


## The first slot showing `card_id`, or -1. Slots repeat a card when ungrouped, so this finds the
## first of its run — the one the selection cursor should scroll to.
func _slot_of_card(card_id: StringName) -> int:
	for i: int in range(_slots.size()):
		if (_slots[i] as CardDefinition).id == card_id:
			return i
	return -1


func _on_scroll_changed(_value: float) -> void:
	_window_dirty = true
	_update_window()


## Only ever runs while a bind is outstanding — _update_window turns processing back off the moment
## the window is complete, so an idle grid costs nothing per frame.
func _process(_delta: float) -> void:
	# Tile size first: it decides the slot geometry _update_window binds tiles into, so measuring it
	# in the same tick avoids binding a row at the old size and re-binding it in the next.
	if not _card_size_settled and _target_columns > 0:
		_recompute_card_size()
	if _window_dirty:
		_update_window()
	elif _card_size_settled or _target_columns <= 0:
		set_process(false)

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	if _build_builtin_filters:
		await _setup_filter_bar()
		if not is_inside_tree() or is_queued_for_deletion(): return
	else:
		_filter_bar_container = Control.new()
		add_child(_filter_bar_container)

	var grid_started := Time.get_ticks_usec()
	# Count label between filter bar and grid
	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", UITouch.font_px(14))
	_count_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	add_child(_count_label)

	_card_grid_scroll = ScrollContainer.new()
	_card_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_card_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_card_grid_scroll)

	# A plain Control, deliberately NOT a Container: it must report the height of the WHOLE card list
	# (so the scrollbar spans it) while holding only the tiles currently on screen, and a container
	# would instead derive its size from those few children and fight the virtualiser for their
	# positions. _relayout_grid owns the height; _position_tile owns the positions.
	_card_grid = Control.new()
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_grid_scroll.add_child(_card_grid)
	# Re-bind the window whenever the view moves or changes shape.
	_card_grid_scroll.get_v_scroll_bar().value_changed.connect(_on_scroll_changed)
	_card_grid_scroll.resized.connect(_relayout_grid)


	# Honour a target-columns request made before the node entered the tree (e.g. the deck
	# grid sets it right after instantiation, when _card_grid_scroll didn't exist yet). Now
	# that the scroll exists, wire its resize hook so cards size to fit N across.
	if _target_columns > 0 and not _card_grid_scroll.resized.is_connected(_recompute_card_size):
		_card_grid_scroll.resized.connect(_recompute_card_size)
		_recompute_card_size()

	# Honour any visibility set before the node entered the tree (e.g. a deck grid that hides
	# its filter bar and count label before being parented in).
	_filter_bar_container.visible = _filter_bar_visible
	_count_label.visible = _count_label_visible
	if phased_initialization: FrameWorkBudget.charge(grid_started)

func _setup_filter_bar() -> void:
	var phase_started := Time.get_ticks_usec()
	_filter_accordion=preload("res://shared/ui/design/filter_accordion.gd").new()
	add_child(_filter_accordion)
	# A plain BoxContainer (not HBoxContainer): Godot's BoxContainer.set_vertical() refuses to
	# flip the orientation of an HBoxContainer/VBoxContainer, so set_filter_bar_vertical() can
	# only take effect on a base BoxContainer. Defaults to horizontal (two side-by-side columns
	# for the battle scenes); the deck builder/shop flip it vertical for a single stacked column.
	_filter_bar = BoxContainer.new()
	_filter_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_bar.add_theme_constant_override("separation", 24)
	# Honour a vertical layout requested before the node entered the tree (narrow side column).
	_filter_bar.vertical = _filter_bar_vertical

	var padded: MarginContainer = MarginContainer.new()
	padded.add_theme_constant_override("margin_left", 12)
	padded.add_theme_constant_override("margin_right", 12)
	padded.add_theme_constant_override("margin_top", 4)
	padded.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padded.add_child(_filter_bar)
	add_child(padded)
	_filter_bar_container = padded

	# Left column: Source, Type, Rarity, Sort. Expands to fill so its rows get a real width to
	# wrap within (in horizontal mode they share the bar; in vertical mode they fill the column).
	# A generous separation pads each filter group apart so they read as distinct blocks.
	var left_col: VBoxContainer = VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	left_col.add_theme_constant_override("separation", 16)
	_filter_bar.add_child(left_col)

	# SOURCE — the "Source" title doubles as the "All" toggle (no separate All button); its two
	# buttons sit in the 4-wide grid below.
	var source_section: Array = _add_filter_grid_section(left_col, "Source", func(): _set_source_filter("all"))
	_source_title = source_section[0]
	_source_row = source_section[1]
	_rebuild_source_buttons()

	if phased_initialization:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	# TYPE — the "Type" title doubles as the "All" toggle; its four buttons fill one grid line.
	var type_section: Array = _add_filter_grid_section(left_col, "Type", func(): _set_type_filter(-1))
	_type_title = type_section[0]
	_type_row = type_section[1]
	_add_filter_button(_type_row, "Icon", func(): _set_type_filter(Constants.CardClass.ICON))
	_add_filter_button(_type_row, "Minion", func(): _set_type_filter(Constants.CardClass.MINION))
	_add_filter_button(_type_row, "Gear", func(): _set_type_filter(Constants.CardClass.GEAR))
	_add_filter_button(_type_row, "Special", func(): _set_type_filter(Constants.CardClass.SPECIAL))

	if phased_initialization:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	# RARITY — the "Rarity" title doubles as the "All" toggle; its four buttons fill one grid line.
	var rarity_section: Array = _add_filter_grid_section(left_col, "Rarity", func(): _set_rarity_filter(-1))
	_rarity_title = rarity_section[0]
	_rarity_row = rarity_section[1]
	_add_rarity_button(_rarity_row, "Common", Constants.Rarity.COMMON, Color("#A46628"))
	_add_rarity_button(_rarity_row, "Odd", Constants.Rarity.ODD, Color("#999999"))
	_add_rarity_button(_rarity_row, "Rare", Constants.Rarity.RARE, Color("#CCAC00"))
	_add_rarity_button(_rarity_row, "Exotic", Constants.Rarity.EXOTIC, Color("#7C26CC"))

	if phased_initialization:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	# SORT — no "All" concept, so its title is a static toggle that simply re-applies the current
	# sort. Eight options fill two grid lines: Name/Guild/Rarity/Subclass, then the four stat
	# fields (HP/DMG/SHD/SPD), each carrying its canonical stat color.
	var sort_section: Array = _add_filter_grid_section(left_col, "Sort", func(): _refresh_card_grid())
	_sort_row = sort_section[1]
	var stat_colors: Dictionary = Constants.STAT_COLORS
	for sort_opt: Array in [
		["Name", "name", _SORT_NEUTRAL_COLOR], ["Guild", "guild", _SORT_NEUTRAL_COLOR],
		["Rarity", "rarity", _SORT_NEUTRAL_COLOR], ["Subclass", "subclass", _SORT_NEUTRAL_COLOR],
		["HP", "hp", stat_colors["hp"]], ["DMG", "dmg", stat_colors["dmg"]],
		["SHD", "shd", stat_colors["shd"]], ["SPD", "spd", stat_colors["spd"]],
	]:
		_add_sort_button(sort_opt[0], sort_opt[1], sort_opt[2])

	if phased_initialization:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	# GROUP + UNLOCKED + SYNC — the lone toggles. None of them is a filter GROUP (no title line, no
	# "All"), so they share ONE line instead of taking a titled section each: three stacked rows of
	# chrome for three booleans is a poor trade in a column this narrow.
	#
	# They also wear the same shape as the grouped filter buttons (Icon / Minion / Common / HP …)
	# rather than the section-title style they started with, because that is what they behave like —
	# something you press that lights up — whereas a title's press means "clear this group".
	#
	# Each toggle is a FIXED QUARTER of the line, in the same columns as the Type / Rarity / Sort
	# grids above it, so three toggles fill three quarters and leave the fourth empty.
	#
	# The width is imposed in _resize_lone_toggles rather than by letting the row share itself out,
	# because how many of these toggles are shown depends on the host: UNLOCKED only appears where
	# something can be locked, SYNC only where there is a second panel to filter. Left to a
	# container, two visible toggles would take half the line each and three a third — the chip size
	# would move with the host's configuration and line up with nothing above it. A 4-column grid
	# has the same problem from the other side: a hidden child takes no cell, so the survivors slide
	# left into the wrong columns.
	var toggle_row: GridContainer = GridContainer.new()
	toggle_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle_row.add_theme_constant_override("separation", TOGGLE_ROW_SEPARATION)
	toggle_row.resized.connect(_resize_lone_toggles)
	_toggle_row = toggle_row
	preload("res://shared/ui/design/filter_grid.gd").attach(toggle_row,12,_sort_row)
	left_col.add_child(toggle_row)

	_group_toggle = _add_filter_button(toggle_row, "Group", _toggle_grouped)
	_group_toggle.tooltip_text = ("On: one tile per card.\n"
		+ "Off: one tile per copy owned, so duplicates repeat in the grid.")

	_unlocked_toggle = _add_filter_button(toggle_row, "Unlocked", _toggle_unlocked_only)
	_unlocked_toggle.tooltip_text = ("On: hide cards you cannot buy yet.\n"
		+ "Off: show them too, greyed out and marked LOCKED.")

	_sync_toggle = _add_filter_button(toggle_row, "Sync", _toggle_filter_sync)
	_sync_toggle.tooltip_text = ("On: these filters also apply to the deck panel, so the deck can\n"
		+ "be sliced the same way for analysis.\n"
		+ "Off: the deck panel always shows the whole deck.")

	if phased_initialization:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	# Right column: Guild header + per-season sections (title line + 3-wide guild grid).
	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_col.add_theme_constant_override("separation", 16)
	_filter_bar.add_child(right_col)

	# "Guilds" section header — styled to match the deck builder's "Filters" header, and doubles
	# as the master "all seasons, all factions" toggle.
	_guild_header = _make_label_button("Guilds", 16, Color.WHITE, func():
		_set_season_filter(-1)
		_set_guild_filter(-1)
	)
	right_col.add_child(_guild_header)

	# One section per season: the season title on its own line, then a grid of guild buttons
	# three across below it. Buttons follow Constants.GUILD_LOAD_ORDER, the same order cards
	# stream into the grid, so the filter matches the reveal.
	_guild_row_s25 = _add_guild_filter_section(right_col, "S25:", Constants.Season.S25)
	_guild_row_s26 = _add_guild_filter_section(right_col, "S26:", Constants.Season.S26)
	_guild_row_s27 = _add_guild_filter_section(right_col, "S27:", Constants.Season.S27)

	# Apply initial highlights — every group defaults to "All", so no specific button is lit and
	# each title carries the active state instead.
	_highlight_active_filter(_source_row, -1)
	_highlight_active_filter(_type_row, -1)
	_highlight_active_filter(_rarity_row, -1)
	_set_filter_title_active(_source_title, true)
	_set_filter_title_active(_type_title, true)
	_set_filter_title_active(_rarity_title, true)
	_highlight_guild_row(_guild_row_s25, -1)
	_highlight_guild_row(_guild_row_s26, -1)
	_highlight_guild_row(_guild_row_s27, -1)
	_highlight_season_titles()
	_highlight_active_sort()
	_set_filter_button_active(_group_toggle, _grouped)
	_set_filter_button_active(_unlocked_toggle, _unlocked_only)
	_set_filter_button_active(_sync_toggle, _filter_sync)
	_refresh_lone_toggle_visibility()
	_resize_lone_toggles()

	# Drop the season sections the profile hasn't unlocked out of the bar (S26 until the Tournament
	# bounty tier, S27 until the `opensesame` cheat) so no filter advertises hidden content.
	_refresh_season_filter_visibility()
	right_col.reparent(left_col, false)
	left_col.move_child(right_col, _source_title.get_parent().get_index() + 1)
	_filter_accordion.add_section(_source_title.get_parent(),"Source",_accordion_summary.bind("Source"),_source_title)
	_filter_accordion.add_section(right_col,"Guilds",_accordion_summary.bind("Guilds"),_guild_header)
	for entry in [[_type_title,"Type"],[_rarity_title,"Rarity"],[_sort_row.get_parent().get_child(0),"Sort"]]:
		_filter_accordion.add_section(entry[0].get_parent(),entry[1],_accordion_summary.bind(entry[1]),entry[0])
	var display_section := VBoxContainer.new()
	left_col.add_child(display_section)
	_toggle_row.reparent(display_section,false)
	_filter_accordion.add_section(display_section,"Display",_accordion_summary.bind("Display"))
	filters_changed.connect(_filter_accordion.refresh)
	_filter_accordion.mount.call_deferred()
	if phased_initialization: FrameWorkBudget.charge(phase_started)

func _accordion_summary(section: String) -> String:
	match section:
		"Source":return "All sources" if _filter_source=="all" else _filter_source.capitalize()
		"Type":return "All types" if _filter_type<0 else str({Constants.CardClass.ICON:"Icon",Constants.CardClass.MINION:"Minion",Constants.CardClass.GEAR:"Gear",Constants.CardClass.SPECIAL:"Special"}.get(_filter_type,"Selected"))
		"Rarity":return "All rarities" if _filter_rarity<0 else str({Constants.Rarity.COMMON:"Common",Constants.Rarity.ODD:"Odd",Constants.Rarity.RARE:"Rare",Constants.Rarity.EXOTIC:"Exotic"}.get(_filter_rarity,"Selected"))
		"Sort":return _sort_field.capitalize()+(" ↑" if _sort_ascending else " ↓")
		"Guilds":
			var guild := "All guilds" if _filter_guild<0 else str(Constants.GUILD_DISPLAY_NAMES.get(_filter_guild,"Selected guild"))
			var season := str({Constants.Season.S25:"S25",Constants.Season.S26:"S26",Constants.Season.S27:"S27"}.get(_filter_season,""))
			return guild+(" · "+season if not season.is_empty() else "")
		"Display":return ("Grouped" if _grouped else "Every copy")+(" · unlocked only" if _unlocked_only and _unlocked_toggle.visible else "")+(" · synced" if _filter_sync else "")
	return "All"

# ---------------------------------------------------------------------------
# Filter button helpers
# ---------------------------------------------------------------------------

## (Re)builds the Source group's buttons: Core / Mods, then one button per content pack that is
## both ENABLED and actually contributing cards to the catalogue.
##
## Both of those tests matter. A pack toggled off on the Mods screen keeps its `_loaded_mods` entry
## (so the Mods screen can re-enable it) but has all of its content unregistered, so a button built
## from the raw list would filter the grid down to nothing with no way to tell why. The card_count
## test drops the packs that ship content for OTHER layers only — an Empire Icon or IconsTD pack has
## no business advertising itself in the Icons TCG card picker.
##
## Rebuilt rather than built-once because the mod set changes live: the browser re-reads its
## catalogue on `mod_enabled_changed`, and this row has to follow it or it goes stale.
func _rebuild_source_buttons() -> void:
	if _source_row == null:
		return
	for child: Node in _source_row.get_children():
		_source_row.remove_child(child)
		child.queue_free()
	_source_options = ["core", "modded"]
	_add_filter_button(_source_row, "Core", func(): _set_source_filter("core"))
	# Mods — and every individual pack below it — wear the shared mod ORANGE, the same signal the
	# MODS button on every title screen carries. Tinting the BORDER (not just the text) is what makes
	# the lit/dimmed states follow suit for free: _set_filter_button_active derives both fills from
	# the button's own border colour, exactly as the rarity chips rely on.
	_tint_filter_button(_add_filter_button(_source_row, "Mods", func(): _set_source_filter("modded")),
		MenuStyle.MOD_ORANGE)
	for mod: Dictionary in ModLoader.get_loaded_mods():
		var mid: String = str(mod.get("mod_id", ""))
		if mid == "" or mid == ModLoader.CUSTOM_MOD_ID:
			continue
		if not bool(mod.get("enabled", true)) or int(mod.get("card_count", 0)) <= 0:
			continue
		# …and it has to be a pack for THIS game. A manifest's `games` list is the pack's own
		# statement of what it is for, and the two shipped example packs declare `icons_td` /
		# `empire_icon` while still carrying one Icon apiece (Icons are the shared currency between
		# the layers) — so the card_count test alone let both advertise themselves in the Icons &
		# Minions catalogue as "EXAMPLE P…" chips nobody here can use. An EMPTY or absent list still
		# passes: the loader documents that as "applies to all games".
		if not _mod_targets_this_game(mod):
			continue
		var pack_name: String = str(mod.get("name", mid))
		var value: String = "mod:" + mid
		_tint_filter_button(_add_filter_button(_source_row, pack_name, func(): _set_source_filter(value)),
			MenuStyle.MOD_ORANGE)
		_source_options.append(value)

	# A filter still pointing at a pack that just went away would empty the grid with no lit button
	# to explain it — fall back to "all". Otherwise re-light the current selection, since the buttons
	# the highlight indexes were just replaced.
	if _filter_source.begins_with("mod:") and not _source_options.has(_filter_source):
		_set_source_filter("all")
	else:
		_highlight_active_filter(_source_row, _source_options.find(_filter_source))
		_set_filter_title_active(_source_title, _filter_source == "all")

## Builds one filter group into `parent`, mirroring the guild sections: a title (which doubles
## as the group's "All"/reset toggle) on its own line, then a GridContainer of equal-width filter
## buttons four across on the lines below. Returns [title_button, button_grid] so the caller can
## track the title for highlighting and append buttons to the grid.
func _add_filter_grid_section(parent: VBoxContainer, title_text: String, all_callback: Callable) -> Array:
	var section := FILTER_CHIPS.create_section(parent, title_text, all_callback)
	preload("res://shared/ui/design/filter_grid.gd").attach(section[1])
	preload("res://shared/ui/design/filter_grid.gd").chip(section[0])
	return section

## A label-styled button used as a filter group's title (Source/Type/Rarity/Sort) and for the
## season toggles + "Guild" master toggle. It sits on its own line above the button grid — never
## inside it — so the highlight helpers, which only walk the grid's children, never restyle it.
func _make_label_button(text: String, font_size: int, font_color: Color, callback: Callable) -> Button:
	var heading := FILTER_CHIPS.create_heading(text, maxi(18,font_size), font_color, callback)
	heading.custom_minimum_size.y = 56
	return heading

## Adds one filter button to `row` and returns it. `row` is a Container rather than a GridContainer
## so the lone GROUP / UNLOCKED toggles can share the exact look of the grouped filter buttons while
## sitting in their own horizontal row.
func _add_filter_button(row: Container, text: String, callback: Callable) -> Button:
	var button := FILTER_CHIPS.create_button(row, text, callback)
	preload("res://shared/ui/design/filter_grid.gd").chip(button)
	return button

## True when this loaded mod declares Icons & Minions among its target games — or declares none at
## all, which the loader treats as "applies to every game".
func _mod_targets_this_game(mod: Dictionary) -> bool:
	var games: Variant = mod.get("games", [])
	if not (games is Array) or (games as Array).is_empty():
		return true
	for game: Variant in games as Array:
		if String(game) == "icons_and_minions":
			return true
	return false


## Recolours a filter chip's BORDER and TEXT to a semantic colour (mod orange today), keeping the
## shared dark-grey fill every other chip wears.
##
## Border-and-text only, deliberately: the Source row sits among the Type / Rarity / Guild rows, and
## a chip with a coloured FILL stops reading as part of that set — the grey is what gives the label
## its contrast and what makes the row scan as one group. The lit/dimmed states are the reason this
## needs its own bookkeeping: _set_filter_button_active derives both fills from the button's own
## border colour, which for a tinted chip would repaint the grey away the first time the row is
## highlighted. NEUTRAL_FILL_META carries the grey forward so that helper can honour it.
func _tint_filter_button(button: Button, color: Color) -> void:
	FILTER_CHIPS.tint(button, color)


func _add_rarity_button(row: GridContainer, text: String, rarity: int, rarity_color: Color) -> void:
	var button: Button = Button.new()
	button.text = text.to_upper()
	button.add_theme_font_size_override("font_size", 18)
	# Equal width across the 4-column grid; clip rather than stretch the column.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(56,56)
	button.pressed.connect(func(): _set_rarity_filter(rarity))

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = rarity_color.lerp(Color.BLACK, 0.6)
	style.border_color = rarity_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = rarity_color.lerp(Color.BLACK, 0.4)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", rarity_color)
	row.add_child(button)

## Builds one season's guild filter section into `parent`: a season-toggle title on its own
## line, then a grid of faction buttons three across (equal width) on the line below. Buttons
## are ordered by Constants.GUILD_LOAD_ORDER so they match the order cards stream into the grid.
## Returns the guild button grid so callers can track it for highlight updates.
func _add_guild_filter_section(parent: VBoxContainer, season_label: String, season: int) -> GridContainer:
	# Group the season title and its grid tightly together so they read as one block, with the
	# wider right-column separation padding this whole section apart from the next season.
	var section: VBoxContainer = VBoxContainer.new()
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 4)
	parent.add_child(section)

	# The "S2x" title doubles as a toggle for all factions in that season — on its own line. Kept in
	# _season_titles so _set_season_filter can light the active one (see there).
	var season_title: Button = _make_label_button(season_label, 13, Color(0.7, 0.7, 0.7), func():
		_set_season_filter(season)
		_set_guild_filter(-1)
	)
	_season_titles[season] = season_title
	section.add_child(season_title)

	# Guild buttons: three across, equal width, on the line below the season title.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.set_meta("minimum_columns", 2)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	section.add_child(grid)

	for guild: int in Constants.GUILD_LOAD_ORDER:
		if Constants.GUILD_SEASON_MAP.get(guild, -1) != season:
			continue
		var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
		var guild_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
		_pending_guild_buttons.append([grid, guild_name, guild, guild_color, season])
	if not _building_guild_buttons:
		_building_guild_buttons = true
		_build_guild_buttons.call_deferred()
	return grid

# Keep synchronous browser/container setup compatible with its owners. Only expensive
# faction tiles are phased; the readiness contract includes this queue even when collapsed.
func _build_guild_buttons() -> void:
	while not _pending_guild_buttons.is_empty():
		if not is_inside_tree() or is_queued_for_deletion(): return
		while FrameWorkBudget.remaining_us() == 0:
			await get_tree().process_frame
			if not is_inside_tree() or is_queued_for_deletion(): return
		var started := Time.get_ticks_usec()
		while not _pending_guild_buttons.is_empty():
			var entry: Array = _pending_guild_buttons.pop_front()
			if is_instance_valid(entry[0]):
				_add_guild_button(entry[0], entry[1], entry[2], entry[3], entry[4])
			FrameWorkBudget.charge(started)
			started = Time.get_ticks_usec()
			if FrameWorkBudget.remaining_us() == 0: break
		_highlight_guild_rows()
		if not _pending_guild_buttons.is_empty(): await get_tree().process_frame
	_building_guild_buttons = false
	for grid in [_guild_row_s25, _guild_row_s26, _guild_row_s27]:
		if is_instance_valid(grid): grid.resized.emit()
	if _filter_accordion != null: _filter_accordion.refresh()

## season: the season this guild belongs to, applied to the season filter when
## the button is pressed so an S26/S27 guild click isn't silently rejected by a
## still-active S25 season filter. Pass -1 to leave the season filter alone.
func _add_guild_button(row: Container, text: String, guild: int, guild_color: Color, season: int = -1) -> void:
	var button: Button = preload("res://icons_tcg/ui/faction_filter_button.gd").create(guild)
	button.pressed.connect(func():
		if season >= 0:
			_set_season_filter(season)
		_set_guild_filter(guild))
	row.add_child(button)

## Adds a sort button to the sort grid. `accent` tints it: the stat fields (HP/DMG/SHD/SPD) pass
## their canonical Constants.STAT_COLORS, the rest pass _SORT_NEUTRAL_COLOR. The field/label/accent
## are stashed as meta so _highlight_active_sort can repaint from the accent (active vs dimmed)
## without re-deriving it, and append the ascending/descending arrow to the active button.
func _add_sort_button(label: String, field: String, accent: Color) -> void:
	var button: Button = Button.new()
	button.add_theme_font_size_override("font_size", 18)
	# Equal width across the 4-column grid; clip rather than stretch the column.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(56,56)
	button.set_meta("sort_field", field)
	button.set_meta("sort_label", label.to_upper())
	button.set_meta("accent", accent)
	button.pressed.connect(func():
		if _sort_field == field:
			_sort_ascending = !_sort_ascending
		else:
			_sort_field = field
			_sort_ascending = true
		_highlight_active_sort()
		_refresh_card_grid()
	)
	_sort_row.add_child(button)

# ---------------------------------------------------------------------------
# Active filter highlighting
# ---------------------------------------------------------------------------

## Lights the active filter button in `grid` (or none when active_index < 0). The grid holds only
## filter buttons — the title lives above it — so a button's child index maps straight to its
## filter value (Core=0/Mods=1, Icon=0…Special=3, Common=0…Exotic=3).
func _highlight_active_filter(grid: GridContainer, active_index: int) -> void:
	if grid == null:
		return
	for i: int in range(grid.get_child_count()):
		var button: Button = grid.get_child(i) as Button
		if button == null:
			continue
		_set_filter_button_active(button, i == active_index)

## Paints ONE filter button lit or dimmed — the two looks _highlight_active_filter applies across a
## group, factored out so the lone GROUP / UNLOCKED toggles (which live in a plain row, not a grid,
## and each carry their own independent on/off) can wear exactly the same states.
##
## Both fills are derived from the button's own border colour, so this stays correct for the tinted
## buttons (rarity, sort) as well as the plain ones, and re-applying it is idempotent — duplicate()
## carries the border colour forward untouched.
func _set_filter_button_active(button: Button, active: bool) -> void:
	if button != null and button in [_group_toggle,_unlocked_toggle,_sync_toggle]:
		preload("res://shared/ui/design/filter_choice.gd").apply(button,active,_SORT_NEUTRAL_COLOR)
	else:
		FILTER_CHIPS.set_active(button, active)

## Guild buttons keep their faction primary fill as the background regardless of
## selection state — unlike _highlight_active_filter, which derives the fill from
## the border. The active guild is marked with a thicker alt-colored border. The grid
## holds only guild buttons (the season title lives above it), so active_index maps
## directly to a child index.
func _highlight_guild_row(grid: GridContainer, active_index: int) -> void:
	if grid == null:
		return
	for i: int in range(grid.get_child_count()):
		var button: Button = grid.get_child(i) as Button
		if button == null:
			continue
		var base_style: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
		if base_style == null:
			continue
		var style: StyleBoxFlat = base_style.duplicate()
		style.bg_color = button.get_meta("fill_color", style.bg_color)
		style.border_color = button.get_meta("alt_color", style.border_color)
		style.set_border_width_all(3 if i == active_index else 1)
		button.add_theme_stylebox_override("normal", style)

## Repaints every sort button from its stashed accent: the active field gets a thicker, brighter
## border plus the ascending/descending arrow on its label; the rest dim back to their accent. The
## sort grid holds only sort buttons, so every child is repainted (no title to skip).
func _highlight_active_sort() -> void:
	if _sort_row == null:
		return
	for button: Node in _sort_row.get_children():
		if not (button is Button):
			continue
		var b: Button = button as Button
		var field: String = str(b.get_meta("sort_field", ""))
		var label: String = str(b.get_meta("sort_label", b.text))
		var accent: Color = b.get_meta("accent", _SORT_NEUTRAL_COLOR)
		var active: bool = field == _sort_field

		preload("res://shared/ui/design/filter_choice.gd").apply(b,active,accent)
		b.text = label + (" ▲" if _sort_ascending else " ▼") if active else label

# ---------------------------------------------------------------------------
# Filter setters
# ---------------------------------------------------------------------------

func _set_source_filter(source: String) -> void:
	_filter_source = source
	# "all" lights the title instead of a button; Core/Modded and each per-pack button follow the
	# row order tracked in _source_options.
	var active_index: int = _source_options.find(source)
	_highlight_active_filter(_source_row, active_index)
	_set_filter_title_active(_source_title, source == "all")
	_refresh_card_grid()

## Sets the season filter and — the part that was missing — SHOWS which season is now active.
##
## Every other filter setter lights its own control (_set_type_filter, _set_rarity_filter,
## _set_source_filter, _set_guild_filter all call a highlight helper); this one changed the filter
## silently. Clicking a season title visibly did nothing, and in the SHOP — which opens pinned to
## S25 — clicking "S25:" genuinely did nothing at all, so the control read as broken. The grid was
## always filtering correctly underneath.
func _set_season_filter(season: int) -> void:
	_filter_season = season
	_highlight_season_titles()
	_refresh_card_grid()

## Lights the active season's title (white) and dims the others; with no season filter (-1) they all
## dim and the "Guilds" master header carries the active state instead.
func _highlight_season_titles() -> void:
	for season: int in _season_titles:
		_set_filter_title_active(_season_titles[season], season == _filter_season)
	_set_filter_title_active(_guild_header, _filter_season < 0 and _filter_guild < 0)

func _set_type_filter(type: int) -> void:
	_filter_type = type
	# "all" (type < 0) lights the title; a specific class maps straight to its button index.
	var active_index: int = -1 if type < 0 else type
	_highlight_active_filter(_type_row, active_index)
	_set_filter_title_active(_type_title, type < 0)
	_refresh_card_grid()

func _set_rarity_filter(rarity: int) -> void:
	_filter_rarity = rarity
	# "all" (rarity < 0) lights the title; a specific rarity maps straight to its button index.
	var active_index: int = -1 if rarity < 0 else rarity
	_highlight_active_filter(_rarity_row, active_index)
	_set_filter_title_active(_rarity_title, rarity < 0)
	_refresh_card_grid()

## Brightens a filter group's title when its "All" state is active, dimming it otherwise — so the
## title reads as the lit toggle when no specific option in that group is selected.
func _set_filter_title_active(title: Button, active: bool) -> void:
	if title == null:
		return
	title.add_theme_color_override("font_color", Color.WHITE if active else Color(0.5, 0.5, 0.55))

func _set_guild_filter(guild: int) -> void:
	_filter_guild = guild
	_highlight_guild_rows()
	# A guild button also pins its season (see _add_guild_button), so the season titles have to
	# follow the pick rather than going stale beside a lit guild chip.
	_highlight_season_titles()
	_refresh_card_grid()

func _highlight_guild_rows() -> void:
	var s25_index: int = -1
	var s26_index: int = -1
	var s27_index: int = -1
	# When no specific guild is selected, the season toggles / "Guild" master
	# toggle own the "all" state — no per-guild button is highlighted. Otherwise
	# resolve the button's position from GUILD_LOAD_ORDER (not enum value) so the
	# highlight tracks the hand-authored S26/S27 button order.
	if _filter_guild >= 0:
		var season: int = Constants.GUILD_SEASON_MAP.get(_filter_guild, -1)
		var idx: int = _guild_index_in_season(_filter_guild, season)
		match season:
			Constants.Season.S25:
				s25_index = idx
			Constants.Season.S26:
				s26_index = idx
			Constants.Season.S27:
				s27_index = idx
	_highlight_guild_row(_guild_row_s25, s25_index)
	_highlight_guild_row(_guild_row_s26, s26_index)
	_highlight_guild_row(_guild_row_s27, s27_index)

## The 0-based position of a guild within its season's filter row, matching the
## button order built from Constants.GUILD_LOAD_ORDER. Returns -1 if not found.
func _guild_index_in_season(guild: int, season: int) -> int:
	var idx: int = 0
	for g: int in Constants.GUILD_LOAD_ORDER:
		if Constants.GUILD_SEASON_MAP.get(g, -1) != season:
			continue
		if g == guild:
			return idx
		idx += 1
	return -1

# ---------------------------------------------------------------------------
# Card grid — filter, sort, and hand the result to the virtualiser
# ---------------------------------------------------------------------------

## Builds one recyclable grid tile, added to the scroll surface hidden and bound to nothing yet.
##
## The click/hover signals carry no card: a tile shows a different card every time it is recycled,
## so binding a CardDefinition into the connection (as the per-card tiles used to) would route the
## click of whatever card the tile shows NOW to whatever card it showed when it was built. The tile
## reports which card it is currently displaying instead — see HandCard.get_card_def.
func _make_card_tile() -> HandCard:
	var hand_card: HandCard = tile_factory.call() if tile_factory.is_valid() else preload("res://icons_tcg/ui/menu_card_view.gd").new() if menu_tiles else HandCard.create_view()
	hand_card.mouse_filter = Control.MOUSE_FILTER_STOP
	hand_card.visible = false
	hand_card.browser_art_managed = true
	# A catalogue tile is a listing, not a card in play: print the card's PRINTED stats rather
	# than the stance-modified effective ones a freshly spawned instance would report.
	hand_card.show_base_stats = true

	hand_card.hand_card_hovered.connect(_on_tile_hovered.bind(hand_card))
	hand_card.hand_card_hover_exited.connect(_on_card_hover_exited)
	hand_card.hand_card_clicked.connect(_on_tile_clicked.bind(hand_card))
	hand_card.hand_card_double_clicked.connect(_on_tile_double_clicked.bind(hand_card))
	hand_card.hand_card_right_clicked.connect(_on_tile_right_clicked.bind(hand_card))

	_card_grid.add_child(hand_card)
	# Size AFTER add_child: HandCard._ready()/_build_ui() resets custom_minimum_size to its tiny
	# default, so setting it earlier gets clobbered and the card renders squished.
	hand_card.custom_minimum_size = _card_size
	return hand_card


## Flips the GROUP toggle and re-lays the grid. See _grouped.
##
## Ungrouping is now free: it lengthens _slots and nothing else. It used to instantiate a whole
## extra HandCard per owned copy, which on a deep collection was a multi-second frozen frame.
func _toggle_grouped() -> void:
	_grouped = not _grouped
	_set_filter_button_active(_group_toggle, _grouped)
	_refresh_card_grid()


## Flips the UNLOCKED toggle and re-lays the grid. See _unlocked_only.
func _toggle_unlocked_only() -> void:
	_unlocked_only = not _unlocked_only
	_set_filter_button_active(_unlocked_toggle, _unlocked_only)
	_refresh_card_grid()


## Flips the SYNC toggle and announces it. Mirroring the filters is the HOST's job — this browser
## has no idea which of the page's grids is the deck panel, or whether the page even has one.
func _toggle_filter_sync() -> void:
	_filter_sync = not _filter_sync
	_set_filter_button_active(_sync_toggle, _filter_sync)
	filter_sync_toggled.emit(_filter_sync)


## Pins every lone toggle to a fixed quarter of its row, in the same columns as the four-across
## filter grids above. Re-run whenever the row is resized and whenever a toggle is shown or hidden,
## so the chips never resize themselves to share out the line between however many are visible.
func _resize_lone_toggles() -> void:
	if _toggle_row == null:return
	for toggle: Button in [_group_toggle,_unlocked_toggle,_sync_toggle]:
		if toggle != null:toggle.size_flags_horizontal=Control.SIZE_EXPAND_FILL


## Hides the lone toggles that can do nothing on this grid, because a control that can never change
## anything is worse than no control: UNLOCKED on grids with no lock concept (the deck builder
## inventory, the deck grid, a conjure pool), and SYNC on every page without a second card panel to
## mirror the filters onto.
func _refresh_lone_toggle_visibility() -> void:
	if _unlocked_toggle != null:
		_unlocked_toggle.visible = _locked_predicate.is_valid()
	if _sync_toggle != null:
		_sync_toggle.visible = _filter_sync_available
	_resize_lone_toggles()


## How many slots a card occupies in the ungrouped view: one per copy owned, and always at least
## one so a card the player does not own (the shop's catalogue) still shows up exactly once.
func _tile_count_for(card_def: CardDefinition) -> int:
	return maxi(1, int(copy_count_provider.call(card_def)) if copy_count_provider.is_valid() else CardCollectionMgr.get_owned_count(card_def.id))


## Re-derives what the grid shows: filter, sort, expand to slots, then re-lay and re-bind.
##
## Touches no widget per card — the whole pass is array work, so its cost follows the catalogue only
## in the cheapest possible way. The tiles catch up in _update_window, bounded by the viewport.
func _refresh_card_grid() -> void:
	if _update_depth > 0:
		_refresh_pending = true
		return
	if _card_grid == null:
		return

	_visible_cards = []
	for card_def: CardDefinition in _source_cards:
		# The shop's lock predicate reaches into StatsMgr and CardCollectionMgr, so it is asked once
		# per card per refresh and the answer is reused by the bind.
		if _passes_filter(card_def, _is_locked(card_def)):
			_visible_cards.append(card_def)

	_sort_visible_cards()

	# Grouped (the default) shows one slot per card; ungrouped, a card the player owns N copies of
	# takes N adjacent slots. _visible_cards stays one entry per card either way, so the selection
	# cursor and arrow keys still step card by card rather than through four copies of the same one.
	if _grouped:
		_slots = _visible_cards
	else:
		_slots = []
		for card_def: CardDefinition in _visible_cards:
			for _copy: int in range(_tile_count_for(card_def)):
				_slots.append(card_def)

	# Every bound tile may now be showing the wrong card — drop them all and let the window rebind
	# against the new list. Parking is cheap; it is binding that costs, and only the visible window
	# is ever bound.
	for slot: Variant in _bound:
		_park_tile(_bound[slot])
	_bound.clear()

	_relayout_grid()
	# Re-anchor the selection cursor to the new visible/sorted set before announcing the refresh.
	_reconcile_selection()
	_update_window()

	# The label counts SLOTS (what is on screen); the signal reports unique cards, which is what
	# its consumers (the deck builder's inventory header) mean by "how many cards match".
	if _count_label != null:
		_count_label.text = "%d cards" % _slots.size()
	grid_refreshed.emit(_visible_cards.size())
	# The SYNC hook. Announced from here rather than from each filter setter because this is the
	# one call every one of them already ends in, so a setter added later cannot forget it. A host
	# must only ever connect this on the browser it mirrors FROM: apply_filter_state() refreshes the
	# grid it is applied to, so cross-connecting two browsers would ping-pong.
	filters_changed.emit()

## `locked` is the card's already-resolved lock state, passed in rather than re-derived — see the
## entry loop in _refresh_card_grid.
func _passes_filter(card_def: CardDefinition, locked: bool) -> bool:
	# Season progression gate — the profile's unlocked seasons (see set_show_locked_seasons). Skipped
	# for an explicit card source: a deck grid / graveyard / conjure pool shows the cards actually in
	# play, and a card already on the board is never hidden by a menu unlock.
	if not _card_source_overridden and not _season_visible(card_def.season):
		return false
	# Caller-supplied gate — whether the card is listed at all (the shop's season gate).
	if _visibility_predicate.is_valid() and not _visibility_predicate.call(card_def):
		return false
	# UNLOCKED toggle: a listed-but-unbuyable card is hidden until the player asks to see it.
	if _unlocked_only and locked:
		return false
	# Ownership filter (deck builder shows only owned cards; shop shows all)
	if _owned_only and CardCollectionMgr.get_owned_count(card_def.id) <= 0:
		return false
	# Source filter
	if _filter_source == "core" and card_def.season == Constants.Season.MOD:
		return false
	if _filter_source == "modded" and card_def.season != Constants.Season.MOD:
		return false
	# A specific pack: show only that mod's cards (ids are prefixed "mod_<mod_id>_").
	if _filter_source.begins_with("mod:"):
		var want: String = "mod_%s_" % _filter_source.substr(4)
		if not String(card_def.id).begins_with(want):
			return false
	# Season filter
	if _filter_season >= 0 and card_def.season != _filter_season:
		return false
	# Type/Rarity/Guild filters
	if _filter_type >= 0 and card_def.card_class != _filter_type:
		return false
	if _filter_rarity >= 0 and card_def.rarity != _filter_rarity:
		return false
	if _filter_guild >= 0 and card_def.faction != _filter_guild:
		return false
	return true

## The ordering key for `card_def` under the active sort field, as an Array — Godot compares Arrays
## lexicographically, so the key doubles as the whole ordering rule.
##
## Every key ends in the card id, so no two cards ever compare equal. That matters: the descending
## branch is the ascending answer negated, and negating "equal" reports BOTH a < b and b < a, which
## is not a valid strict ordering and leaves the sort free to do anything with the tie.
##
## Stat sorts negate the value because "ascending" on HP/DMG/SHD/SPD has always meant biggest first.
func _sort_key(card_def: CardDefinition) -> Array:
	var name_key: String = card_def.card_name.to_lower()
	var id_key: String = String(card_def.id)
	match _sort_field:
		"guild":
			return [card_def.faction, name_key, id_key]
		"rarity":
			return [card_def.rarity, name_key, id_key]
		"subclass":
			return [card_def.subclass.to_lower(), name_key, id_key]
		"hp":
			return [-card_def.hp, name_key, id_key]
		"dmg":
			return [-card_def.attack, name_key, id_key]
		"shd":
			return [-card_def.defense, name_key, id_key]
		"spd":
			return [-card_def.speed, name_key, id_key]
	return [name_key, id_key]


## Sorts _visible_cards in place by the active field, decorate–sort–undecorate.
##
## The comparator used to call to_lower() on both cards inside every comparison — two String
## allocations per comparison, O(N log N) times. Computing each card's key once makes that string
## work linear in the card count, which is what keeps re-sorting cheap as the catalogue grows into
## the thousands (a filter change re-sorts the whole visible set).
func _sort_visible_cards() -> void:
	var keyed: Array = []
	keyed.resize(_visible_cards.size())
	for i: int in range(_visible_cards.size()):
		var card_def: CardDefinition = _visible_cards[i]
		keyed[i] = [_sort_key(card_def), card_def]
	if _sort_ascending:
		keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	else:
		keyed.sort_custom(func(a: Array, b: Array) -> bool: return b[0] < a[0])
	for i: int in range(keyed.size()):
		_visible_cards[i] = keyed[i][1]

## Tile signal handlers. A recycled tile shows a different card over its life, so each of these asks
## the tile which card it is displaying RIGHT NOW rather than trusting a card bound at build time.
func _on_tile_hovered(_index: int, tile: HandCard) -> void:
	if presentation_provider.is_valid() and tile.has_method("get_presentation"):
		presentation_hovered.emit(tile.call("get_presentation"), tile)
		return
	var inst: TCGCardInstance = tile.get_card_instance()
	if inst == null:
		return
	card_hovered.emit(inst, tile)
	if _own_preview_enabled and _card_preview == null:
		_card_preview = CardPreviewController.new()
		add_child(_card_preview)
	if _card_preview == null:
		return
	_card_preview.queue_preview(inst, tile.global_position, true)

func _on_card_hover_exited() -> void:
	card_hover_exited.emit()
	if _card_preview == null:
		return
	_card_preview.hide_preview()

func _on_tile_clicked(_index: int, tile: HandCard) -> void:
	# Route mouse clicks through the same selection cursor the arrow keys drive, so clicking and
	# arrow-navigating share one highlighted card. Falls back to a plain emit if the clicked card
	# somehow isn't in the current visible set.
	var card_def: CardDefinition = _tile_definitions.get(tile, tile.get_card_def())
	if card_def == null:
		return
	var idx: int = _visible_index_of(card_def.id)
	if idx >= 0:
		_select_visible_index(idx)
	else:
		card_selected.emit(card_def)

func _on_tile_double_clicked(_index: int, tile: HandCard) -> void:
	var card_def: CardDefinition = _tile_definitions.get(tile, tile.get_card_def())
	if card_def != null:
		card_double_clicked.emit(card_def)

func _on_tile_right_clicked(_index: int, tile: HandCard) -> void:
	var card_def: CardDefinition = _tile_definitions.get(tile, tile.get_card_def())
	if card_def != null:
		card_right_clicked.emit(card_def)

# ---------------------------------------------------------------------------
# Selection cursor — a highlighted card driven by the mouse or arrow keys
# ---------------------------------------------------------------------------

## Marks this browser as the active selection grid: its selected card glows and it responds to
## arrow-key navigation (driven by the parent). When activated with nothing selected yet it picks
## the first card, so the highlight — and any preview that follows card_selected — is never blank.
## The deck builder toggles this between its inventory and deck grids with TAB; the shop's single
## grid keeps it on.
func set_selection_active(active: bool) -> void:
	_selection_active = active
	if active and _selected_index < 0:
		select_first_card()
	_apply_selection_visual()

## Whether this browser is currently the active selection grid.
func is_selection_active() -> bool:
	return _selection_active

## Selects the first visible card. Defers if the grid is empty right now (e.g. called before the
## source list has been set) — resolved in _reconcile_selection.
func select_first_card() -> void:
	if _visible_cards.is_empty():
		_pending_select_first = true
		return
	_pending_select_first = false
	_select_visible_index(0)

## Moves the selection cursor by (dx, dy) grid steps: dx walks left/right within a row, dy walks
## up/down by whole rows. Clamped to the grid; no-op when the grid is empty.
func move_selection_by(dx: int, dy: int) -> void:
	if _visible_cards.is_empty():
		return
	var base: int = _selected_index if _selected_index >= 0 else 0
	var delta: int = dx + dy * get_selection_columns()
	_select_visible_index(clampi(base + delta, 0, _visible_cards.size() - 1))

## Number of columns the grid lays cards out in, used for up/down arrow stepping. This is the
## uniform grid's own column count, so the arrows always match what is on screen.
func get_selection_columns() -> int:
	return maxi(1, _columns)

## The currently selected card definition, or null when nothing is selected.
func get_selected_card_def() -> CardDefinition:
	if _selected_index >= 0 and _selected_index < _visible_cards.size():
		return _visible_cards[_selected_index]
	return null

## Index of card_id within the current visible set, or -1 if it isn't visible.
func _visible_index_of(card_id: StringName) -> int:
	for i: int in range(_visible_cards.size()):
		if (_visible_cards[i] as CardDefinition).id == card_id:
			return i
	return -1

## Selects the visible card at `index`: updates the glow, scrolls it into view, and emits
## card_selected. This is the explicit (user-driven) path, so it always emits.
func _select_visible_index(index: int) -> void:
	if index < 0 or index >= _visible_cards.size():
		return
	_selected_index = index
	var card_def: CardDefinition = _visible_cards[index]
	_selected_card_id = card_def.id
	_apply_selection_visual()
	_scroll_slot_into_view(_slot_of_card(card_def.id))
	_last_emitted_selection_id = card_def.id
	card_selected.emit(card_def)

## Re-anchors the selection after the visible set changes (filter/sort/source change): keeps the
## same card selected if it's still visible, otherwise falls back to the first card when this grid
## should always show a highlight (it's active, or a deferred select-first is pending). An inactive
## grid keeps its index in sync silently — no glow, no emit — so it restores cleanly when re-activated.
func _reconcile_selection() -> void:
	if _visible_cards.is_empty():
		_selected_index = -1
		_apply_selection_visual()
		return
	var new_index: int = -1
	if _selected_card_id != &"":
		new_index = _visible_index_of(_selected_card_id)
	if new_index < 0:
		if _selection_active or _pending_select_first:
			new_index = 0
		else:
			_selected_index = -1
			_apply_selection_visual()
			return
	# Emit only for grids that own a visible highlight, and only when the card actually changes.
	var should_emit: bool = _selection_active or _pending_select_first
	_pending_select_first = false
	_selected_index = new_index
	_selected_card_id = (_visible_cards[new_index] as CardDefinition).id
	_apply_selection_visual()
	if should_emit:
		_emit_selection(_visible_cards[new_index])

## Emits card_selected for the passive (reconcile) path, de-duped against the last emit so a stable
## auto-selected first card doesn't re-fire on every refresh.
func _emit_selection(card_def: CardDefinition) -> void:
	if card_def.id == _last_emitted_selection_id:
		return
	_last_emitted_selection_id = card_def.id
	card_selected.emit(card_def)

## Mini-game hosts may own a different season unlock track from TCG.
func set_season_visibility(predicate: Callable) -> void:
	_season_visibility = predicate
	_refresh_season_filter_visibility()
	_refresh_card_grid()

## Initial menu readiness includes every visible card widget, but not offscreen overscan or art.
func menu_content_ready() -> bool:
	if not is_visible_in_tree(): return true
	if not initialized or _building_guild_buttons or _card_grid_scroll == null or _update_depth > 0: return false
	var window := _window_slot_range(false)
	for index in range(window.x, window.y):
		if not _bound.has(index): return false
	return true

## Completion includes resolved missing art, but excludes offscreen overscan.
func menu_visible_art_ready() -> bool:
	if not menu_content_ready(): return false
	var window := _window_slot_range(false)
	for index in range(window.x, window.y):
		if not bool(_bound[index].get_meta("browser_art_complete", false)): return false
	return true

## Offscreen overscan never competes with another browser's visible startup work.
func _menu_loading() -> bool:
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_meta("menu_ready") and not bool(ancestor.get_meta("menu_ready")): return true
		ancestor = ancestor.get_parent()
	return false
