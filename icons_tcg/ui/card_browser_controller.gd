## CardBrowserController — reusable filterable/sortable card grid with hover preview.
## Emits card_selected when a card is clicked. Parent scene decides what to do with it.
## Supports compact mode for popup contexts vs full-screen deck builder.
##
## Performance: cards are instantiated once into an object pool at startup.
## Filter/sort changes toggle visibility and reorder existing nodes — no instantiation.
## Initial load is deferred across frames (BATCH_SIZE per frame) to avoid UI freeze.
class_name CardBrowserController
extends VBoxContainer

signal card_selected(card_def: CardDefinition)
signal card_double_clicked(card_def: CardDefinition)
signal card_right_clicked(card_def: CardDefinition)
signal grid_refreshed(card_count: int)
## Emitted on hover regardless of whether this browser owns its floating preview, so an embedder
## (e.g. the conjure/graveyard popup) can route the preview through a full-viewport controller.
signal card_hovered(card_instance: TCGCardInstance, hand_card: HandCard)
signal card_hover_exited

var _filter_source: String = "all"  # "all", "core", "modded", or "mod:<mod_id>" (a specific pack)
## The Source filter's button options, in row order: "core", "modded", then one "mod:<id>" per loaded
## content pack. Used to map a filter value back to its button index for highlighting.
var _source_options: Array[String] = ["core", "modded"]
var _filter_type: int = -1          # -1 = all, or Constants.CardClass value
var _filter_rarity: int = -1        # -1 = all, or Constants.Rarity value
var _filter_guild: int = -1         # -1 = all, or Constants.GuildFaction value
var _filter_season: int = -1        # -1 = all, or Constants.Season value
var _sort_field: String = "guild"   # name, guild, rarity, hp, dmg, shd, spd
var _sort_ascending: bool = true
var _card_size: Vector2 = Vector2(240, 340)
var _owned_only: bool = false       # when true, show only cards the player owns (deck builder)
# When true the grid ignores the per-profile season unlock (StatsMgr.is_season_unlocked) and shows
# locked-season cards — and their guild filter buttons — anyway. OFF for every player-facing grid: an
# unreached season is meant to be invisible, filter bar included, not merely unbuyable. The
# DevTools-gated Deck Editor and Card Editor turn it on, since they author the shipped content across
# every season. An explicit card source (set_card_source) bypasses the gate on its own — the caller
# already chose exactly which cards to show.
var _show_locked_seasons: bool = false
# Optional caller-supplied gate (the shop hides cards not yet unlocked for purchase). When valid, a
# card is shown only if this predicate returns true for its CardDefinition. Invalid by default.
var _visibility_predicate: Callable = Callable()
# When > 0, cards are sized so this many fit across the grid's current width (recomputed on
# resize) instead of using the fixed _card_size. Lets the deck builder fit N cards per panel.
var _target_columns: int = 0

# When overridden, the grid is built from exactly these CardDefinitions instead of the full
# CardDatabase catalogue. Lets callers (e.g. the Conjure menu, the deck builder's deck grid)
# show a small subset — even an empty one — without instantiating all 400+ cards.
# Set via set_card_source(); _card_source_overridden distinguishes an intentionally empty
# subset (show nothing) from "no override set" (show the full catalogue).
var _card_source_override: Array = []
var _card_source_overridden: bool = false

# Object pool — cards created once, shown/hidden per filter
var _card_pool: Array[Dictionary] = []  # Each entry: {instance: HandCard, card_def: CardDefinition}
var _pool_initialized: bool = false     # true once _initialize_pool() has been called
var _pool_ready: bool = false           # true once all cards are loaded and ready to filter
var _total_to_load: int = 0
var _loaded_count: int = 0
var _load_generation: int = 0           # incremented on reset to cancel in-flight _load_batch coroutines
var _own_preview_enabled: bool = true   # when false, parent provides its own static preview

# Selection cursor — a single highlighted "cursor" card so the grid is never blank and can be
# driven by arrow keys as well as the mouse. The glow (HandCard.set_selected) is only painted
# while this browser is the active selection grid; the deck builder toggles which of its two
# grids is active with TAB, the shop keeps its single grid active.
var _visible_entries: Array[Dictionary] = []   # currently visible pool entries, in display order
var _selected_index: int = -1                  # index into _visible_entries, or -1 when none

## GROUP toggle. On (the default) the grid shows one tile per unique card, as it always has. Off,
## a card the player owns N copies of takes N adjacent tiles, so heavily-stacked cards read at a
## glance instead of hiding behind a count.
##
## It is not a filter — it narrows nothing — so it lives as a lone toggle rather than a filter
## group, and the duplicate tiles it creates are purely visual: selection, hover and click all
## still work per UNIQUE card (_visible_entries stays one entry per card), so arrow-key navigation
## does not have to step through four copies of the same thing.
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

## Caller-supplied "is this card locked?" test (the shop's purchase gate). Invalid by default, which
## means nothing is locked — every grid outside the shop shows plain tiles as before.
var _locked_predicate: Callable = Callable()

## Lazily-built EXTRA tiles for the ungrouped view, keyed by card id — copies 2..N of a card, never
## copy 1 (that is the pool's own tile). Cached rather than rebuilt because instantiating the
## catalogue is the expensive part of this screen; toggling GROUP twice reuses what it made.
var _duplicate_tiles: Dictionary = {}
var _selected_card_id: StringName = &""        # selected card's id, to re-find it after re-sort/filter
var _selection_active: bool = false            # when true the selection glows and accepts arrow keys
var _pending_select_first: bool = false        # select the first card once the grid has any (deferred)
var _last_emitted_selection_id: StringName = &""  # de-dupes card_selected emits during progressive load

const BATCH_SIZE: int = 15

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
var _card_grid: FlowContainer = null
var _loading_label: Label = null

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

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)
	tree_exiting.connect(_on_tree_exiting)
	_build_ui()
	_initialize_pool()
	var mod_loader := get_node_or_null("/root/ModLoader")
	if mod_loader:
		mod_loader.mods_loaded.connect(_on_mods_reloaded)

## Invalidates any in-flight _load_batch coroutine so it won't resume on a
## freed _card_grid when the parent (e.g. deck builder) is closed mid-load.
func _on_tree_exiting() -> void:
	_load_generation += 1
	_pool_ready = false

## Call before adding this browser to the scene to suppress its own floating
## hover preview — used when the parent embeds a static detail view instead.
func set_owns_hover_preview(enabled: bool) -> void:
	_own_preview_enabled = enabled

## When true, the grid shows only cards the player owns (deck builder); when false, the
## full catalogue is shown (shop). Refreshes the grid if the pool is ready.
func set_owned_only(enabled: bool) -> void:
	if _owned_only == enabled:
		return
	_owned_only = enabled
	if _pool_ready:
		_refresh_card_grid()

## An optional caller-supplied gate: when valid, a card is shown only if the predicate returns true
## for its CardDefinition. The shop sets this to its rarity-unlock test so cards that aren't yet
## purchasable never appear in the shop grid (locked cards are hidden, not merely un-buyable). Pass
## an invalid Callable (the default) to clear the gate and show every card again.
func set_visibility_predicate(predicate: Callable) -> void:
	_visibility_predicate = predicate
	if _pool_ready:
		_refresh_card_grid()

## Sets the test that decides whether a card is LOCKED — listed, but greyed out and unbuyable.
## Distinct from set_visibility_predicate, which decides whether a card is listed at all: the shop
## lists everything in a season the player has reached and greys what they cannot buy yet.
## Pass an invalid Callable (the default) so no card is ever locked.
func set_locked_predicate(predicate: Callable) -> void:
	_locked_predicate = predicate
	_refresh_lone_toggle_visibility()
	if _pool_ready:
		_refresh_card_grid()

## Whether `card_def` is locked under the current predicate. False when no predicate is set.
func _is_locked(card_def: CardDefinition) -> bool:
	return _locked_predicate.is_valid() and bool(_locked_predicate.call(card_def))

## Public: re-run the current filters over the already-loaded pool. Cheap (no reload — it only
## re-tests and re-sorts the pooled cards), for callers whose visibility predicate depends on state
## that changed since the last refresh — the shop calls it after a buy or sell, since owning a copy
## is itself an unlock (see DeckBuilderController._is_card_unlocked).
func refresh_visibility() -> void:
	if _pool_ready:
		_refresh_card_grid()

func _on_mods_reloaded() -> void:
	_pool_initialized = false
	_load_generation += 1  # Cancel any in-flight _load_batch coroutines
	_card_pool.clear()
	# The duplicate cache indexes tiles about to be freed below — drop it with the pool, or the
	# next ungrouped refresh reads freed nodes.
	_duplicate_tiles.clear()
	_pool_ready = false
	_reset_selection_state()
	# Clear existing card instances from the grid
	for child in _card_grid.get_children():
		child.queue_free()
	_initialize_pool()

## Public: rebuild the card pool from the current catalogue. Callers that mutate CardDatabase outside
## the mod-reload signal (e.g. the Card Editor writing a new core card) use this to refresh the grid.
## Honours any card-source override. No-op before the pool has first initialised (_ready does that).
func rebuild_pool() -> void:
	if not _pool_initialized or _card_grid == null:
		return
	_on_mods_reloaded()

## Restrict the grid to an explicit list of CardDefinitions instead of the full catalogue.
## An empty list shows an empty grid (a deck with no cards), NOT the full catalogue — once
## set, the override stays in effect. Safe to call before the node enters the tree (the
## override is applied when the pool first builds) or afterwards (the pool is rebuilt from the
## new list). Avoids instantiating all 400+ cards for small, dynamic subsets.
func set_card_source(cards: Array) -> void:
	_card_source_override = cards.duplicate()
	_card_source_overridden = true
	if not _pool_initialized:
		return  # _initialize_pool() (from _ready) will pick up the override
	# Pool already built — tear it down and rebuild from the new source.
	_load_generation += 1
	_pool_initialized = false
	_pool_ready = false
	_card_pool.clear()
	# Dropped with the pool for the same reason as in _on_mods_reloaded: these tiles are freed below.
	_duplicate_tiles.clear()
	_reset_selection_state()
	if _card_grid != null:
		for child in _card_grid.get_children():
			_card_grid.remove_child(child)
			child.queue_free()
	_initialize_pool()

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
	if _pool_ready:
		_apply_card_size_to_tiles()
		_refresh_card_grid()
	# If still loading, new _card_size will be used for remaining batches;
	# _hide_loading_indicator() applies it to all cards before first refresh.

## Size cards so exactly `columns` fit across the grid's current width, recomputed whenever the
## grid resizes. Pass 0 to revert to the fixed _card_size (set_compact_mode). Used by the deck
## builder to keep 4 cards per 40%-wide panel regardless of resolution.
func set_target_columns(columns: int) -> void:
	_target_columns = columns
	if _card_grid_scroll != null and not _card_grid_scroll.resized.is_connected(_recompute_card_size):
		_card_grid_scroll.resized.connect(_recompute_card_size)
	_recompute_card_size()

## Recomputes _card_size from the grid width so _target_columns cards fit across, and applies it
## to the pool. No-op when not in target-columns mode or before the grid has been laid out.
func _recompute_card_size() -> void:
	if _target_columns <= 0 or _card_grid_scroll == null or _card_grid == null:
		return
	var avail: float = _card_grid_scroll.size.x
	if avail < 50.0:
		return  # not laid out yet — the resized signal will call us again
	var h_sep: float = float(_card_grid.get_theme_constant("h_separation"))
	var scrollbar: float = 16.0  # leave room for the vertical scrollbar
	var usable: float = avail - scrollbar - h_sep * float(_target_columns - 1)
	var card_w: float = floorf(usable / float(_target_columns))
	card_w = maxf(card_w, 60.0)
	# Keep the standard 240:340 card proportions.
	var new_size: Vector2 = Vector2(card_w, card_w * 340.0 / 240.0)
	if new_size.is_equal_approx(_card_size):
		return
	_card_size = new_size
	_apply_card_size_to_tiles()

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

## Whether cards and filter buttons for `season` belong in this grid at all — the profile's season
## unlock (StatsMgr), unless this browser was told to show locked seasons.
func _season_visible(season: int) -> bool:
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
# Pool initialization — deferred across frames to keep UI responsive
# ---------------------------------------------------------------------------

func _initialize_pool() -> void:
	if _pool_initialized:
		return
	_pool_initialized = true  # Prevent double-init
	_load_generation += 1
	var generation: int = _load_generation

	# Full catalogue streams in by guild load order (S25→S26→S27, hand-ordered
	# within each season) so cards reveal in a predictable, themed sequence. An
	# explicit override (e.g. the Conjure menu's curated subset) keeps its order.
	var all_cards: Array
	if _card_source_overridden:
		all_cards = _card_source_override
	else:
		all_cards = _sorted_by_guild_load_order(CardDatabase.get_all_cards())
	_total_to_load = all_cards.size()
	_loaded_count = 0

	_show_loading_indicator()
	_load_batch(all_cards, 0, generation)

## Orders cards for progressive lazy-loading: by the hand-authored guild order in
## Constants.GUILD_LOAD_ORDER (which is itself grouped by season), so the grid fills
## S25 factions first, then S26, then S27. Cards whose faction isn't listed (mods)
## stream in last. This only sets the reveal order — the visible grid is still sorted
## by the active sort field in _refresh_card_grid().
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

func _load_batch(all_cards: Array, start_index: int, generation: int) -> void:
	var end_index: int = mini(start_index + BATCH_SIZE, all_cards.size())

	for i: int in range(start_index, end_index):
		var card_def: CardDefinition = all_cards[i]
		_card_pool.append({
			"instance": _make_card_tile(card_def),
			"card_def": card_def,
		})

	_loaded_count = end_index
	_update_loading_progress()
	# Reveal what we've loaded so far so the user can start browsing immediately
	# instead of waiting for all 388 cards to instantiate.
	_refresh_card_grid()

	if end_index < all_cards.size():
		await get_tree().process_frame
		if generation != _load_generation or not is_inside_tree():
			return  # Pool was reset or node was torn down mid-load; discard this batch
		_load_batch(all_cards, end_index, generation)
	else:
		if not is_inside_tree():
			return
		# Apply current _card_size to all cards (set_compact_mode may have changed it mid-load)
		_apply_card_size_to_tiles()
		_pool_ready = true
		_hide_loading_indicator()
		_refresh_card_grid()

func _show_loading_indicator() -> void:
	if _loading_label == null:
		_loading_label = Label.new()
		_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_loading_label.add_theme_font_size_override("font_size", 12)
		_loading_label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.65))
		_loading_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_loading_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		# Insert just above the grid scroll so the grid stays visible underneath.
		add_child(_loading_label)
		var grid_index: int = _card_grid_scroll.get_index() if _card_grid_scroll else -1
		if grid_index >= 0:
			move_child(_loading_label, grid_index)
	_loading_label.visible = true
	# Grid stays visible — cards reveal progressively as batches arrive.

func _update_loading_progress() -> void:
	if _loading_label:
		_loading_label.text = "Loading cards... %d / %d" % [_loaded_count, _total_to_load]

func _hide_loading_indicator() -> void:
	if _loading_label:
		_loading_label.visible = false

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_setup_filter_bar()

	# Count label between filter bar and grid
	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	add_child(_count_label)

	_card_grid_scroll = ScrollContainer.new()
	_card_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_card_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_card_grid_scroll)

	_card_grid = FlowContainer.new()
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 8)
	_card_grid.add_theme_constant_override("v_separation", 8)
	_card_grid_scroll.add_child(_card_grid)

	if _own_preview_enabled:
		_card_preview = CardPreviewController.new()
		add_child(_card_preview)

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

func _setup_filter_bar() -> void:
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
	_add_filter_button(_source_row, "Core", func(): _set_source_filter("core"))
	_add_filter_button(_source_row, "Mods", func(): _set_source_filter("modded"))
	# One button per loaded content pack, so cards can be browsed grouped under their mod pack
	# (e.g. the bundled "Example Pack"). Mirrors the source filter into a per-pack drill-down.
	_source_options = ["core", "modded"]
	for mod: Dictionary in ModLoader.get_loaded_mods():
		var mid: String = str(mod.get("mod_id", ""))
		if mid == "" or mid == ModLoader.CUSTOM_MOD_ID:
			continue
		var pack_name: String = str(mod.get("name", mid))
		var value: String = "mod:" + mid
		_add_filter_button(_source_row, pack_name, func(): _set_source_filter(value))
		_source_options.append(value)

	# TYPE — the "Type" title doubles as the "All" toggle; its four buttons fill one grid line.
	var type_section: Array = _add_filter_grid_section(left_col, "Type", func(): _set_type_filter(-1))
	_type_title = type_section[0]
	_type_row = type_section[1]
	_add_filter_button(_type_row, "Icon", func(): _set_type_filter(Constants.CardClass.ICON))
	_add_filter_button(_type_row, "Minion", func(): _set_type_filter(Constants.CardClass.MINION))
	_add_filter_button(_type_row, "Gear", func(): _set_type_filter(Constants.CardClass.GEAR))
	_add_filter_button(_type_row, "Special", func(): _set_type_filter(Constants.CardClass.SPECIAL))

	# RARITY — the "Rarity" title doubles as the "All" toggle; its four buttons fill one grid line.
	var rarity_section: Array = _add_filter_grid_section(left_col, "Rarity", func(): _set_rarity_filter(-1))
	_rarity_title = rarity_section[0]
	_rarity_row = rarity_section[1]
	_add_rarity_button(_rarity_row, "Common", Constants.Rarity.COMMON, Color("#A46628"))
	_add_rarity_button(_rarity_row, "Odd", Constants.Rarity.ODD, Color("#999999"))
	_add_rarity_button(_rarity_row, "Rare", Constants.Rarity.RARE, Color("#CCAC00"))
	_add_rarity_button(_rarity_row, "Exotic", Constants.Rarity.EXOTIC, Color("#7C26CC"))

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

	# GROUP + UNLOCKED — the two lone toggles. Neither is a filter GROUP (no title line, no "All"),
	# so they share ONE horizontal row instead of taking a titled section each: two stacked rows of
	# chrome for two booleans is a poor trade in a column this narrow.
	#
	# They also wear the same shape as the grouped filter buttons (Icon / Minion / Common / HP …)
	# rather than the section-title style they started with, because that is what they behave like —
	# something you press that lights up — whereas a title's press means "clear this group".
	var toggle_row: HBoxContainer = HBoxContainer.new()
	toggle_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle_row.add_theme_constant_override("separation", 4)
	left_col.add_child(toggle_row)

	_group_toggle = _add_filter_button(toggle_row, "Group", _toggle_grouped)
	_group_toggle.tooltip_text = ("On: one tile per card.\n"
		+ "Off: one tile per copy owned, so duplicates repeat in the grid.")

	_unlocked_toggle = _add_filter_button(toggle_row, "Unlocked", _toggle_unlocked_only)
	_unlocked_toggle.tooltip_text = ("On: hide cards you cannot buy yet.\n"
		+ "Off: show them too, greyed out and marked LOCKED.")

	# Right column: Guild header + per-season sections (title line + 3-wide guild grid).
	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right_col.add_theme_constant_override("separation", 16)
	_filter_bar.add_child(right_col)

	# "Guilds" section header — styled to match the deck builder's "Filters" header, and doubles
	# as the master "all seasons, all factions" toggle.
	var guild_header: Button = _make_label_button("Guilds", 16, Color.WHITE, func():
		_set_season_filter(-1)
		_set_guild_filter(-1)
	)
	right_col.add_child(guild_header)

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
	_highlight_active_sort()
	_set_filter_button_active(_group_toggle, _grouped)
	_set_filter_button_active(_unlocked_toggle, _unlocked_only)
	_refresh_lone_toggle_visibility()

	# Drop the season sections the profile hasn't unlocked out of the bar (S26 until the Tournament
	# bounty tier, S27 until the `opensesame` cheat) so no filter advertises hidden content.
	_refresh_season_filter_visibility()

# ---------------------------------------------------------------------------
# Filter button helpers
# ---------------------------------------------------------------------------

## Builds one filter group into `parent`, mirroring the guild sections: a title (which doubles
## as the group's "All"/reset toggle) on its own line, then a GridContainer of equal-width filter
## buttons four across on the lines below. Returns [title_button, button_grid] so the caller can
## track the title for highlighting and append buttons to the grid.
func _add_filter_grid_section(parent: VBoxContainer, title_text: String, all_callback: Callable) -> Array:
	# Group the title and its button grid tightly so they read as one block; the left column's
	# wider separation pads each group apart from the next.
	var section: VBoxContainer = VBoxContainer.new()
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 4)
	parent.add_child(section)

	var title: Button = _make_label_button(title_text, 13, Color(0.7, 0.7, 0.7), all_callback)
	section.add_child(title)

	# Four buttons across, equal width, on the lines below the title.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	section.add_child(grid)
	return [title, grid]

## A label-styled button used as a filter group's title (Source/Type/Rarity/Sort) and for the
## season toggles + "Guild" master toggle. It sits on its own line above the button grid — never
## inside it — so the highlight helpers, which only walk the grid's children, never restyle it.
func _make_label_button(text: String, font_size: int, font_color: Color, callback: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", font_color)
	button.add_theme_color_override("font_hover_color", Color(0.95, 0.95, 0.98))
	button.custom_minimum_size.x = 60
	button.pressed.connect(callback)
	return button

## Adds one filter button to `row` and returns it. `row` is a Container rather than a GridContainer
## so the lone GROUP / UNLOCKED toggles can share the exact look of the grouped filter buttons while
## sitting in their own horizontal row.
func _add_filter_button(row: Container, text: String, callback: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 12)
	# Equal width across the 4-column grid; clip long labels rather than stretch the column.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, 30)
	button.pressed.connect(callback)

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.15, 0.2, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = Color(0.25, 0.25, 0.35, 0.95)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(button)
	return button

func _add_rarity_button(row: GridContainer, text: String, rarity: int, rarity_color: Color) -> void:
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 12)
	# Equal width across the 4-column grid; clip rather than stretch the column.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, 30)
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

	# The "S2x" title doubles as a toggle for all factions in that season — on its own line.
	section.add_child(_make_label_button(season_label, 13, Color(0.7, 0.7, 0.7), func():
		_set_season_filter(season)
		_set_guild_filter(-1)
	))

	# Guild buttons: three across, equal width, on the line below the season title.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	section.add_child(grid)

	for guild: int in Constants.GUILD_LOAD_ORDER:
		if Constants.GUILD_SEASON_MAP.get(guild, -1) != season:
			continue
		var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
		var guild_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
		_add_guild_button(grid, guild_name, guild, guild_color, season)
	return grid

## season: the season this guild belongs to, applied to the season filter when
## the button is pressed so an S26/S27 guild click isn't silently rejected by a
## still-active S25 season filter. Pass -1 to leave the season filter alone.
func _add_guild_button(row: Container, text: String, guild: int, guild_color: Color, season: int = -1) -> void:
	var guild_alt: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_color)
	var button: Button = Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 11)
	# Equal width across the 3-column grid; clip long faction names rather than stretch the column.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, 30)
	# Stashed so _highlight_guild_row can rebuild the style without re-deriving the
	# faction colors, keeping the primary fill / alt border intact across highlights.
	button.set_meta("fill_color", guild_color)
	button.set_meta("alt_color", guild_alt)
	button.pressed.connect(func():
		if season >= 0:
			_set_season_filter(season)
		_set_guild_filter(guild)
	)

	# Background = faction primary (fill) color; border + text = faction alt color.
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = guild_color
	style.border_color = guild_alt
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	# Tight horizontal margins so faction names fit the narrow 1/3-width cells.
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = guild_color.lerp(Color.WHITE, 0.15)
	button.add_theme_stylebox_override("hover", hover)

	button.add_theme_color_override("font_color", guild_alt)
	row.add_child(button)

## Adds a sort button to the sort grid. `accent` tints it: the stat fields (HP/DMG/SHD/SPD) pass
## their canonical Constants.STAT_COLORS, the rest pass _SORT_NEUTRAL_COLOR. The field/label/accent
## are stashed as meta so _highlight_active_sort can repaint from the accent (active vs dimmed)
## without re-deriving it, and append the ascending/descending arrow to the active button.
func _add_sort_button(label: String, field: String, accent: Color) -> void:
	var button: Button = Button.new()
	button.add_theme_font_size_override("font_size", 12)
	# Equal width across the 4-column grid; clip rather than stretch the column.
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, 30)
	button.set_meta("sort_field", field)
	button.set_meta("sort_label", label)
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
	if button == null:
		return
	var base_style: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
	if base_style == null:
		return
	var style: StyleBoxFlat = base_style.duplicate()
	style.bg_color = style.border_color.lerp(Color.BLACK, 0.3 if active else 0.7)
	style.set_border_width_all(2 if active else 1)
	button.add_theme_stylebox_override("normal", style)

## Guild buttons keep their faction primary fill as the background regardless of
## selection state — unlike _highlight_active_filter, which derives the fill from
## the border. The active guild is marked with a thicker alt-colored border. The grid
## holds only guild buttons (the season title lives above it), so active_index maps
## directly to a child index.
func _highlight_guild_row(grid: GridContainer, active_index: int) -> void:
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
	for button: Node in _sort_row.get_children():
		if not (button is Button):
			continue
		var b: Button = button as Button
		var field: String = str(b.get_meta("sort_field", ""))
		var label: String = str(b.get_meta("sort_label", b.text))
		var accent: Color = b.get_meta("accent", _SORT_NEUTRAL_COLOR)
		var active: bool = field == _sort_field

		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.bg_color = accent.lerp(Color.BLACK, 0.3 if active else 0.65)
		style.border_color = accent
		style.set_border_width_all(2 if active else 1)
		style.set_corner_radius_all(4)
		style.content_margin_left = 6
		style.content_margin_right = 6
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		b.add_theme_stylebox_override("normal", style)

		var hover: StyleBoxFlat = style.duplicate()
		hover.bg_color = accent.lerp(Color.BLACK, 0.15 if active else 0.45)
		b.add_theme_stylebox_override("hover", hover)

		b.add_theme_color_override("font_color", Color.WHITE)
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

func _set_season_filter(season: int) -> void:
	_filter_season = season
	_refresh_card_grid()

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
# Card grid — pool-based: toggle visibility + reorder, no instantiation
# ---------------------------------------------------------------------------

## Pushes the current _card_size onto every tile in the grid — the pool's AND the ungrouped view's
## cached duplicates, which would otherwise keep whatever size they were built at and render at the
## wrong scale after a resize or a compact-mode switch.
func _apply_card_size_to_tiles() -> void:
	for entry: Dictionary in _card_pool:
		entry.instance.custom_minimum_size = _card_size
	for id: Variant in _duplicate_tiles:
		for tile: HandCard in _duplicate_tiles[id]:
			tile.custom_minimum_size = _card_size


## Builds one grid tile for `card_def`, added to the grid hidden. Shared by the initial pool load
## and by the ungrouped view's duplicate tiles so a copy behaves exactly like the card it copies —
## same hover preview, same click/double-click/right-click routing.
func _make_card_tile(card_def: CardDefinition) -> HandCard:
	var card_instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	var hand_card: HandCard = preload("res://icons_tcg/ui/hand_card.tscn").instantiate()
	hand_card.mouse_filter = Control.MOUSE_FILTER_STOP
	hand_card.visible = false
	# A catalogue tile is a listing, not a card in play: print the card's PRINTED stats rather
	# than the stance-modified effective ones a freshly spawned instance would report.
	hand_card.show_base_stats = true

	hand_card.hand_card_hovered.connect(_on_card_hovered.bind(card_instance, hand_card))
	hand_card.hand_card_hover_exited.connect(_on_card_hover_exited)
	hand_card.hand_card_clicked.connect(_on_card_clicked.bind(card_def))
	hand_card.hand_card_double_clicked.connect(_on_card_double_clicked.bind(card_def))
	hand_card.hand_card_right_clicked.connect(_on_card_right_clicked.bind(card_def))

	_card_grid.add_child(hand_card)
	# Size AFTER add_child: HandCard._ready()/_build_ui() resets custom_minimum_size
	# to its tiny default, so setting it earlier gets clobbered and the card renders
	# squished (content clipped) until the post-load fixup. Setting it here gives each
	# card its final size the moment it appears.
	hand_card.custom_minimum_size = _card_size
	hand_card.setup(card_instance, -1)
	return hand_card


## Flips the GROUP toggle and re-lays the grid. See _grouped.
func _toggle_grouped() -> void:
	_grouped = not _grouped
	_set_filter_button_active(_group_toggle, _grouped)
	_refresh_card_grid()


## Flips the UNLOCKED toggle and re-lays the grid. See _unlocked_only.
func _toggle_unlocked_only() -> void:
	_unlocked_only = not _unlocked_only
	_set_filter_button_active(_unlocked_toggle, _unlocked_only)
	_refresh_card_grid()


## Hides the UNLOCKED toggle on grids that have no lock concept (the deck builder inventory, the
## deck grid, a conjure pool): a control that can never change anything is worse than no control.
func _refresh_lone_toggle_visibility() -> void:
	if _unlocked_toggle != null:
		_unlocked_toggle.visible = _locked_predicate.is_valid()


## How many tiles a card occupies in the ungrouped view: one per copy owned, and always at least
## one so a card the player does not own (the shop's catalogue) still shows up exactly once.
func _tile_count_for(card_def: CardDefinition) -> int:
	return maxi(1, CardCollectionMgr.get_owned_count(card_def.id))


## The EXTRA tiles for `card_def` beyond its pool tile, creating any that don't exist yet.
## Returns exactly `needed` of them (possibly none); previously-built surplus stays cached and
## hidden for the next time the card's count or the filter brings it back.
func _extra_tiles_for(card_def: CardDefinition, needed: int) -> Array:
	var cached: Array = _duplicate_tiles.get(card_def.id, [])
	while cached.size() < needed:
		cached.append(_make_card_tile(card_def))
	_duplicate_tiles[card_def.id] = cached
	return cached.slice(0, needed)


## Hides every cached duplicate tile that is not part of the current layout, so switching GROUP on
## (or filtering a card out) leaves no orphan copies visible in the grid.
func _hide_unused_duplicates(shown: Dictionary) -> void:
	for id: Variant in _duplicate_tiles:
		for tile: HandCard in _duplicate_tiles[id]:
			if not shown.has(tile):
				tile.visible = false


func _refresh_card_grid() -> void:
	if _card_grid == null:
		return
	# Tolerates a partial pool: while loading we re-filter what's loaded so far
	# after every batch; the final batch flips _pool_ready and triggers one last
	# refresh from _load_batch's tail.

	var visible_cards: Array[Dictionary] = []

	for entry: Dictionary in _card_pool:
		var passes: bool = _passes_filter(entry.card_def)
		entry.instance.visible = passes
		if passes:
			visible_cards.append(entry)

	visible_cards.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _compare_cards(a.card_def, b.card_def)
	)

	# Build the final tile order. Grouped (the default) that is exactly the visible cards; ungrouped
	# each card is followed by its extra copies, so a card owned x4 occupies four adjacent slots.
	var tiles: Array[Control] = []
	var shown: Dictionary = {}
	for entry: Dictionary in visible_cards:
		# Re-asserted every refresh rather than once at build time: a card stops being locked the
		# moment it is bought, unlocked, or its bounty tier lands, and the shop refreshes on each.
		var locked: bool = _is_locked(entry.card_def)
		entry.instance.set_locked(locked)
		tiles.append(entry.instance)
		if _grouped:
			continue
		for extra: HandCard in _extra_tiles_for(entry.card_def, _tile_count_for(entry.card_def) - 1):
			extra.set_locked(locked)
			extra.visible = true
			shown[extra] = true
			tiles.append(extra)
	_hide_unused_duplicates(shown)

	# Move the ordered tiles to the front; hidden cards trail behind out of layout flow.
	for i: int in range(tiles.size()):
		_card_grid.move_child(tiles[i], i)

	# _visible_entries stays ONE entry per unique card even when ungrouped: the duplicates are a
	# visual stack, so arrow-key navigation and the selection cursor still step card by card
	# rather than walking through four copies of the same one.
	_visible_entries = visible_cards
	# Re-anchor the selection cursor to the new visible/sorted set before announcing the refresh.
	_reconcile_selection()
	# The label counts TILES (what is on screen); the signal reports unique cards, which is what
	# its consumers (the deck builder's inventory header) mean by "how many cards match".
	_count_label.text = "%d cards" % tiles.size()
	grid_refreshed.emit(visible_cards.size())

func _passes_filter(card_def: CardDefinition) -> bool:
	# Season progression gate — the profile's unlocked seasons (see set_show_locked_seasons). Skipped
	# for an explicit card source: a deck grid / graveyard / conjure pool shows the cards actually in
	# play, and a card already on the board is never hidden by a menu unlock.
	if not _card_source_overridden and not _season_visible(card_def.season):
		return false
	# Caller-supplied gate — whether the card is listed at all (the shop's season gate).
	if _visibility_predicate.is_valid() and not _visibility_predicate.call(card_def):
		return false
	# UNLOCKED toggle: a listed-but-unbuyable card is hidden until the player asks to see it.
	if _unlocked_only and _is_locked(card_def):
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

func _compare_cards(a: CardDefinition, b: CardDefinition) -> bool:
	var result: bool
	match _sort_field:
		"name":
			var an := a.card_name.to_lower()
			var bn := b.card_name.to_lower()
			result = an < bn if an != bn else a.id < b.id
		"guild":
			if a.faction != b.faction:
				result = a.faction < b.faction
			else:
				var an := a.card_name.to_lower()
				var bn := b.card_name.to_lower()
				result = an < bn if an != bn else a.id < b.id
		"rarity":
			if a.rarity != b.rarity:
				result = a.rarity < b.rarity
			else:
				var an := a.card_name.to_lower()
				var bn := b.card_name.to_lower()
				result = an < bn if an != bn else a.id < b.id
		"subclass":
			var asc := a.subclass.to_lower()
			var bsc := b.subclass.to_lower()
			if asc != bsc:
				result = asc < bsc
			else:
				var an := a.card_name.to_lower()
				var bn := b.card_name.to_lower()
				result = an < bn if an != bn else a.id < b.id
		"hp":
			result = a.hp > b.hp if a.hp != b.hp else a.card_name.to_lower() < b.card_name.to_lower()
		"dmg":
			result = a.attack > b.attack if a.attack != b.attack else a.card_name.to_lower() < b.card_name.to_lower()
		"shd":
			result = a.defense > b.defense if a.defense != b.defense else a.card_name.to_lower() < b.card_name.to_lower()
		"spd":
			result = a.speed > b.speed if a.speed != b.speed else a.card_name.to_lower() < b.card_name.to_lower()
		_:
			var an := a.card_name.to_lower()
			var bn := b.card_name.to_lower()
			result = an < bn if an != bn else a.id < b.id
	return result if _sort_ascending else !result

func _on_card_hovered(_index: int, card_instance: TCGCardInstance, hand_card: HandCard) -> void:
	card_hovered.emit(card_instance, hand_card)
	if _card_preview == null:
		return
	_card_preview.queue_preview(card_instance, hand_card.global_position, true)

func _on_card_hover_exited() -> void:
	card_hover_exited.emit()
	if _card_preview == null:
		return
	_card_preview.hide_preview()

func _on_card_clicked(_index: int, card_def: CardDefinition) -> void:
	# Route mouse clicks through the same selection cursor the arrow keys drive, so clicking and
	# arrow-navigating share one highlighted card. Falls back to a plain emit if the clicked card
	# somehow isn't in the current visible set.
	var idx: int = _visible_index_of(card_def.id)
	if idx >= 0:
		_select_visible_index(idx)
	else:
		card_selected.emit(card_def)

func _on_card_double_clicked(_index: int, card_def: CardDefinition) -> void:
	card_double_clicked.emit(card_def)

func _on_card_right_clicked(_index: int, card_def: CardDefinition) -> void:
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

## Selects the first visible card. Defers until cards are loaded/filtered if the grid is empty
## right now (e.g. called on open before the pool has streamed in) — resolved in _reconcile_selection.
func select_first_card() -> void:
	if _visible_entries.is_empty():
		_pending_select_first = true
		return
	_pending_select_first = false
	_select_visible_index(0)

## Moves the selection cursor by (dx, dy) grid steps: dx walks left/right within a row, dy walks
## up/down by whole rows. Clamped to the grid; no-op when the grid is empty.
func move_selection_by(dx: int, dy: int) -> void:
	if _visible_entries.is_empty():
		return
	var base: int = _selected_index if _selected_index >= 0 else 0
	var delta: int = dx + dy * get_selection_columns()
	_select_visible_index(clampi(base + delta, 0, _visible_entries.size() - 1))

## Number of columns the grid lays cards out in, used for up/down arrow stepping. Uses the explicit
## target-columns count when set (deck builder/shop both use 4), else estimates from the laid-out
## width and current card size.
func get_selection_columns() -> int:
	if _target_columns > 0:
		return _target_columns
	if _card_grid != null and _card_size.x > 1.0:
		var per_row: int = int(floorf(_card_grid.size.x / (_card_size.x + 8.0)))
		return maxi(per_row, 1)
	return 1

## The currently selected card definition, or null when nothing is selected.
func get_selected_card_def() -> CardDefinition:
	if _selected_index >= 0 and _selected_index < _visible_entries.size():
		return _visible_entries[_selected_index].card_def
	return null

## Index of card_id within the current visible set, or -1 if it isn't visible.
func _visible_index_of(card_id: StringName) -> int:
	for i: int in range(_visible_entries.size()):
		if _visible_entries[i].card_def.id == card_id:
			return i
	return -1

## Selects the visible card at `index`: updates the glow, scrolls it into view, and emits
## card_selected. This is the explicit (user-driven) path, so it always emits.
func _select_visible_index(index: int) -> void:
	if index < 0 or index >= _visible_entries.size():
		return
	_selected_index = index
	var card_def: CardDefinition = _visible_entries[index].card_def
	_selected_card_id = card_def.id
	_apply_selection_visual()
	if _card_grid_scroll != null:
		_card_grid_scroll.ensure_control_visible(_visible_entries[index].instance)
	_last_emitted_selection_id = card_def.id
	card_selected.emit(card_def)

## Repaints the selection glow: only the active grid's selected card shows the highlighted border;
## every other pooled card is cleared.
func _apply_selection_visual() -> void:
	for entry: Dictionary in _card_pool:
		entry.instance.set_selected(false)
	if _selection_active and _selected_index >= 0 and _selected_index < _visible_entries.size():
		_visible_entries[_selected_index].instance.set_selected(true)

## Re-anchors the selection after the visible set changes (filter/sort/progressive load): keeps the
## same card selected if it's still visible, otherwise falls back to the first card when this grid
## should always show a highlight (it's active, or a deferred select-first is pending). An inactive
## grid keeps its index in sync silently — no glow, no emit — so it restores cleanly when re-activated.
func _reconcile_selection() -> void:
	if _visible_entries.is_empty():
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
	# Emit only for grids that own a visible highlight, and only when the card actually changes —
	# so progressive-load refreshes that re-pick the same first card don't spam listeners.
	var should_emit: bool = _selection_active or _pending_select_first
	_pending_select_first = false
	_selected_index = new_index
	_selected_card_id = _visible_entries[new_index].card_def.id
	_apply_selection_visual()
	if should_emit:
		_emit_selection(_visible_entries[new_index].card_def)

## Emits card_selected for the passive (reconcile) path, de-duped against the last emit so a stable
## auto-selected first card doesn't re-fire every load frame.
func _emit_selection(card_def: CardDefinition) -> void:
	if card_def.id == _last_emitted_selection_id:
		return
	_last_emitted_selection_id = card_def.id
	card_selected.emit(card_def)

## Clears the per-instance selection bookkeeping when the pool is torn down/rebuilt (mods reload,
## new deck source). Keeps _selected_card_id / _pending_select_first / _selection_active so the
## cursor re-anchors to the same card — or re-picks a first card — once the new pool refreshes.
func _reset_selection_state() -> void:
	_visible_entries = []
	_selected_index = -1
