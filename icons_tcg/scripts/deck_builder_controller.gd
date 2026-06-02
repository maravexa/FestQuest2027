## DeckBuilderController — the Icons & Minions deck builder + shop, sharing one card grid.
## Launched from the Mods menu (Deck Builder tab) or the ProfileBar's Shop button (Shop tab).
##
## Chrome:
##   Top: the shared ProfileBar overlay (username + doubloon counter / Shop button).
##   Bottom bar: the Deck Builder / Shop tab buttons (bottom-left) and a red Back button
##     (bottom-right).
##
## Deck Builder tab layout:
##   Three columns — the card filter bar as a narrow far-left column (20%), then the owned-card
##   inventory (40%) and the current deck (40%). The deck-controls row sits in a thin strip
##   above. Double-click an inventory card to add it; double-click a deck card to remove it.
##   Inventory and deck cards are sized to fit 4 across each panel. No hover preview — the deck
##   grid is a plain editing surface.
##
## Shop tab layout:
##   The same far-left filter column (20%), then the full catalogue (50%, also 4 cards across),
##   then a Buy / Sell panel (30%) with an embedded card-detail preview, an "Owned: N" readout,
##   and the cost-labelled Buy / Sell buttons.
##
## Defaults to the S25 season filter on open; the user can broaden via the filter bar.
class_name DeckBuilderController
extends PanelContainer

signal back_requested

## When true, the builder opens on the Shop tab instead of the Deck Builder tab. Set by the
## launcher (e.g. the ProfileBar's Shop button) before add_child() so _ready() honours it.
var start_on_shop_tab: bool = false

## Deck composition limits enforced by the builder. A legal deck is exactly
## DECK_SIZE cards with at most MAX_ICONS Icons and MAX_MINIONS Minions.
const DECK_SIZE: int = 40
const MAX_ICONS: int = 6
const MAX_MINIONS: int = 20

## The two tabs. Deck Builder edits the player's custom deck (owned cards); Shop buys/sells
## cards (full catalogue). Both share the left-hand card grid.
enum Tab { DECK_BUILDER, SHOP }

## Buying costs 100% of a card's cost; selling refunds SHOP_SELL_RATIO of it.
const SHOP_SELL_RATIO: float = 0.3

## Top margin that clears the ProfileBar overlay (matches the Mods / Campaign screens).
const TOP_BAR_CLEARANCE: float = 150.0

# UI references
var _top_controls: VBoxContainer = null
var _deck_controls_row: HBoxContainer = null
var _main_content: HBoxContainer = null
var _left_col: VBoxContainer = null
var _right_col: VBoxContainer = null
# Right-most 20% column hosting the (now vertical) card filter bar.
var _filter_col: PanelContainer = null
var _inventory_browser: CardBrowserController = null
var _deck_grid_browser: CardBrowserController = null
# Inventory/catalogue panel header (mirrors the Current Deck panel): a title, a card-count
# readout beside it, and a double-click hint. Title/hint text switch per tab.
var _inventory_title_label: Label = null
var _inventory_count_label: Label = null
var _inventory_hint_label: Label = null
# Lower-right swappable sections: deck grid (Deck Builder tab) vs Buy/Sell (Shop tab)
var _deck_section: VBoxContainer = null
var _shop_section: VBoxContainer = null
# Shop tab: an embedded static card-detail preview, an Owned readout, and the Buy/Sell actions.
var _shop_preview: CardDetailCreaturePanel = null
var _shop_owned_label: Label = null
var _buy_button: PanelContainer = null
var _sell_button: PanelContainer = null
var _buy_cost_label: Label = null
var _sell_cost_label: Label = null
var _shop_status_label: Label = null
var _deck_name_edit: LineEdit = null
var _deck_count_label: Label = null
var _clear_button: Button = null
var _saved_decks_dropdown: OptionButton = null
var _set_active_button: Button = null
var _save_button: Button = null
var _status_label: Label = null
# Bottom bar
var _deck_tab_button: Button = null
var _shop_tab_button: Button = null
var _back_button: Button = null

# Right-click detail preview (Deck Builder tab only): a floating hover-style card panel toggled
# on/off by right-clicking a card. _preview_card_id tracks which card it is currently showing.
var _detail_preview: CardPreviewController = null
var _preview_card_id: StringName = &""

# State
var _active_tab: Tab = Tab.DECK_BUILDER
# Deck Builder tab: which of the two grids the selection cursor (glow + arrow keys) drives.
# Inventory by default; TAB swaps to the deck grid and back. The Shop tab has only one grid.
var _active_grid_is_deck: bool = false
var _selected_card_def: CardDefinition = null
var _deck_card_ids: Array[StringName] = []
## Deck names backing the saved-decks dropdown, parallel to its items (dropdown index 0
## is the "Load saved deck…" placeholder, so item N maps to _saved_deck_names[N - 1]).
var _saved_deck_names: Array[StringName] = []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()
	DeckMgr.active_deck_changed.connect(_on_active_deck_changed)

# ---------------------------------------------------------------------------
# Keyboard navigation — arrow keys move the selection cursor, TAB swaps grids
# ---------------------------------------------------------------------------

## Drives the selection cursor with the keyboard: arrow keys move the highlight within the active
## grid, TAB swaps which grid is active on the Deck Builder tab. Handled in _input (ahead of the
## default focus traversal) so a focused tab button can't swallow the arrows — but skipped while a
## text field or dropdown holds focus so they keep their native arrow/TAB behaviour.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed:
		return
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit or focus_owner is OptionButton:
		return
	# TAB: swap the active grid (Deck Builder tab only — the Shop has a single grid).
	if key.keycode == KEY_TAB and not key.echo:
		if _active_tab == Tab.DECK_BUILDER:
			_set_active_grid(not _active_grid_is_deck)
			get_viewport().set_input_as_handled()
		return
	# Arrow keys: walk the active grid's selection cursor (echo allowed so holding repeats).
	var browser: CardBrowserController = _active_selection_browser()
	if browser == null:
		return
	match key.keycode:
		KEY_LEFT:
			browser.move_selection_by(-1, 0)
		KEY_RIGHT:
			browser.move_selection_by(1, 0)
		KEY_UP:
			browser.move_selection_by(0, -1)
		KEY_DOWN:
			browser.move_selection_by(0, 1)
		_:
			return
	get_viewport().set_input_as_handled()

## The grid the keyboard currently drives: the catalogue on the Shop tab, or the inventory / deck
## grid on the Deck Builder tab depending on the TAB toggle.
func _active_selection_browser() -> CardBrowserController:
	if _active_tab == Tab.SHOP:
		return _inventory_browser
	return _deck_grid_browser if _active_grid_is_deck else _inventory_browser

## Switches which Deck Builder grid owns the selection cursor (glow + arrow keys), moving the
## highlight to the newly active grid and clearing it on the other.
func _set_active_grid(use_deck: bool) -> void:
	_active_grid_is_deck = use_deck
	if _inventory_browser != null:
		_inventory_browser.set_selection_active(not use_deck)
	if _deck_grid_browser != null:
		_deck_grid_browser.set_selection_active(use_deck)

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 16)
	frame.add_theme_constant_override("margin_right", 16)
	frame.add_theme_constant_override("margin_top", int(TOP_BAR_CLEARANCE))
	frame.add_theme_constant_override("margin_bottom", 12)
	add_child(frame)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 8)
	frame.add_child(root_vbox)

	_setup_top_panel(root_vbox)
	_setup_main_content(root_vbox)
	# Lift the filters out of the inventory browser (its _ready() built the filter bar) into the
	# right-hand 20% filter column, switching them to a vertical stack to suit the narrow column.
	_relocate_filter_bar()
	_setup_bottom_bar(root_vbox)

	# Identical top bar (profile left, Shop button right) overlaid on top of everything. The Shop
	# button is a no-op here — this screen already IS the Shop, so clicking it must not reload.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.shop_navigation_enabled = false
	add_child(profile_bar)

	# Floating right-click detail preview, overlaid above everything (it covers the full viewport
	# rect at z_index 100 and ignores mouse input, so it never blocks the grids beneath it).
	_detail_preview = CardPreviewController.new()
	add_child(_detail_preview)

	# Start on the Shop tab when launched from the Shop button, otherwise Deck Builder.
	_set_active_tab(Tab.SHOP if start_on_shop_tab else Tab.DECK_BUILDER)

## Full-width strip above the grids holding the deck-controls row (Deck Builder tab only). The
## card filter bar lives in the right-hand filter column, not here.
func _setup_top_panel(parent: VBoxContainer) -> void:
	_top_controls = VBoxContainer.new()
	_top_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_controls.add_theme_constant_override("separation", 6)

	_setup_deck_controls_row(_top_controls)

	parent.add_child(_top_controls)

## The deck-name field, saved-deck dropdown, Save, Set Active, and Clear All controls — all
## the deck-management actions, kept in the top panel. Hidden on the Shop tab.
func _setup_deck_controls_row(parent: VBoxContainer) -> void:
	_deck_controls_row = HBoxContainer.new()
	_deck_controls_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_controls_row.add_theme_constant_override("separation", 8)

	_deck_name_edit = LineEdit.new()
	_deck_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_name_edit.placeholder_text = "Custom Deck"
	_deck_name_edit.select_all_on_focus = true
	_deck_name_edit.add_theme_font_size_override("font_size", 16)
	_deck_controls_row.add_child(_deck_name_edit)

	# Saved-deck dropdown: selecting an entry loads that deck into the editor.
	_saved_decks_dropdown = OptionButton.new()
	_saved_decks_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_saved_decks_dropdown.add_theme_font_size_override("font_size", 14)
	_saved_decks_dropdown.item_selected.connect(_on_saved_deck_chosen)
	_deck_controls_row.add_child(_saved_decks_dropdown)

	_save_button = Button.new()
	_save_button.text = "Save Deck"
	MenuStyle.style_menu_button(_save_button, 15, 0, 40)
	_save_button.pressed.connect(_on_save_pressed)
	_deck_controls_row.add_child(_save_button)

	_set_active_button = Button.new()
	_set_active_button.text = "Set as Active Deck"
	MenuStyle.style_menu_button(_set_active_button, 15, 0, 40)
	_set_active_button.pressed.connect(_on_set_active_pressed)
	_deck_controls_row.add_child(_set_active_button)

	_clear_button = Button.new()
	_clear_button.text = "Clear All"
	MenuStyle.style_menu_button(_clear_button, 15, 0, 40)
	# Clear All wipes the whole deck — color it red so it reads as destructive.
	_apply_button_palette(_clear_button, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	_clear_button.disabled = true
	_clear_button.pressed.connect(_on_clear_pressed)
	_deck_controls_row.add_child(_clear_button)

	parent.add_child(_deck_controls_row)

func _setup_main_content(parent: VBoxContainer) -> void:
	_main_content = HBoxContainer.new()
	_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 8)
	parent.add_child(_main_content)

	# Filter column first so it sits on the far left, with the inventory and deck/shop
	# columns shifted to its right.
	_setup_filter_column()
	_setup_left_column()
	_setup_right_column()

## Left column: the shared card grid — owned cards (Deck Builder tab) or the full catalogue
## (Shop tab). Carries its own floating hover preview, the same as the card-battle scenes.
func _setup_left_column() -> void:
	_left_col = VBoxContainer.new()
	_left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_col.add_theme_constant_override("separation", 4)
	_main_content.add_child(_left_col)

	# Header mirrors the Current Deck panel: a title with the card count beside it. Both the
	# title and the hint below switch text per tab (Inventory vs the Shop catalogue).
	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_inventory_title_label = Label.new()
	_inventory_title_label.text = "Inventory"
	_inventory_title_label.add_theme_font_size_override("font_size", 16)
	_inventory_title_label.add_theme_color_override("font_color", Color.WHITE)
	_inventory_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_inventory_title_label)

	_inventory_count_label = Label.new()
	_inventory_count_label.text = "(0 cards)"
	_inventory_count_label.add_theme_font_size_override("font_size", 14)
	_inventory_count_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_inventory_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_inventory_count_label)

	_left_col.add_child(header)

	_inventory_hint_label = Label.new()
	_inventory_hint_label.text = "Double-click a card to add it."
	_inventory_hint_label.add_theme_font_size_override("font_size", 11)
	_inventory_hint_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_left_col.add_child(_inventory_hint_label)

	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_inventory_browser = browser_scene.instantiate()
	_inventory_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inventory_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No floating hover preview — card details show in the Shop tab's embedded preview, and the
	# deck builder reads cards from the grid directly.
	_inventory_browser.set_owns_hover_preview(false)
	_inventory_browser.card_selected.connect(_on_browser_card_selected)
	_inventory_browser.card_double_clicked.connect(_on_inventory_card_double_clicked)
	_inventory_browser.card_right_clicked.connect(_on_card_right_clicked)
	# The browser's own "N cards" count is hidden — the count lives in the panel header beside the
	# title (matching Current Deck), fed by the browser's grid_refreshed signal.
	_inventory_browser.set_count_label_visible(false)
	_inventory_browser.grid_refreshed.connect(_on_inventory_grid_refreshed)
	_left_col.add_child(_inventory_browser)
	# Default to S25 only — user can broaden via the filter bar.
	_inventory_browser.set_season_filter(Constants.Season.S25)

## Keeps the inventory/catalogue panel's count readout (beside the title) in sync with the
## number of cards currently visible in the grid.
func _on_inventory_grid_refreshed(card_count: int) -> void:
	if _inventory_count_label != null:
		_inventory_count_label.text = "(%d cards)" % card_count

## Right column: the current deck grid (Deck Builder tab) or the Buy/Sell panel (Shop tab),
## swapped by visibility in _set_active_tab.
func _setup_right_column() -> void:
	_right_col = VBoxContainer.new()
	_right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_child(_right_col)

	_setup_deck_section(_right_col)
	_setup_shop_section(_right_col)

## Far-left 20% column: a bordered panel hosting the card filter bar (reparented in by
## _relocate_filter_bar). The bar wraps its rows to fit this narrow column and scrolls
## vertically only, so nothing spills off the right edge.
func _setup_filter_column() -> void:
	_filter_col = PanelContainer.new()
	_filter_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14, 0.6)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(6)
	_filter_col.add_theme_stylebox_override("panel", style)
	_main_content.add_child(_filter_col)

	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	_filter_col.add_child(col)

	var header: Label = Label.new()
	header.text = "Filters"
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color.WHITE)
	col.add_child(header)

	# The filter bar (reparented in _relocate_filter_bar) wraps its rows to this column's width
	# and scrolls vertically only — horizontal scrolling is disabled so the rows are forced to
	# wrap within the panel instead of spilling off to the right.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.name = "FilterScroll"
	col.add_child(scroll)

## Deck Builder tab's right panel: a live grid of the cards in the current deck. Double-click
## a card here to remove a copy.
func _setup_deck_section(parent: VBoxContainer) -> void:
	_deck_section = VBoxContainer.new()
	_deck_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_section.add_theme_constant_override("separation", 4)

	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var title: Label = Label.new()
	title.text = "Current Deck"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_deck_count_label = Label.new()
	_deck_count_label.text = "(0/%d)" % DECK_SIZE
	_deck_count_label.add_theme_font_size_override("font_size", 14)
	_deck_count_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_deck_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_deck_count_label)

	_deck_section.add_child(header)

	var hint: Label = Label.new()
	hint.text = "Double-click a card to remove it."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_deck_section.add_child(hint)

	# The deck grid: a card browser seeded with just the deck's cards (set before it enters
	# the tree so it never instantiates the full catalogue). No filter bar — a deck is small.
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_deck_grid_browser = browser_scene.instantiate()
	_deck_grid_browser.set_card_source([])
	_deck_grid_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_grid_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No floating hover preview — the deck grid is a plain editing surface.
	_deck_grid_browser.set_owns_hover_preview(false)
	_deck_grid_browser.card_double_clicked.connect(_on_deck_card_double_clicked)
	_deck_grid_browser.card_right_clicked.connect(_on_card_right_clicked)
	# Clicking a deck card makes the deck grid the active selection grid (mouse mirrors TAB).
	_deck_grid_browser.card_selected.connect(_on_deck_grid_card_selected)
	_deck_section.add_child(_deck_grid_browser)
	_deck_grid_browser.set_filter_bar_visible(false)
	_deck_grid_browser.set_count_label_visible(false)
	# Size deck cards to fit 4 across this 40%-wide panel.
	_deck_grid_browser.set_target_columns(4)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.y = 26
	_deck_section.add_child(_status_label)

	parent.add_child(_deck_section)

	_refresh_saved_decks_dropdown()
	_refresh_deck_grid()

## Shop tab's right panel, top to bottom: an embedded card-detail preview filling the remaining
## space, an "Owned: N" readout directly above the tall Buy / Sell buttons (each with a doubloon-
## cost subtitle), and a transient status line.
func _setup_shop_section(parent: VBoxContainer) -> void:
	_shop_section = VBoxContainer.new()
	_shop_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_section.add_theme_constant_override("separation", 8)

	# Card-detail preview — the same panel the hover preview used, now embedded here. Wrapped in
	# an AspectRatioContainer so it keeps the 5:7 portrait shape while filling the spare space.
	var preview_aspect: AspectRatioContainer = AspectRatioContainer.new()
	preview_aspect.ratio = 5.0 / 7.0
	preview_aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	preview_aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_section.add_child(preview_aspect)

	_shop_preview = CardDetailCreaturePanel.new()
	_shop_preview.visible = false
	preview_aspect.add_child(_shop_preview)

	# "Owned: N" — sits directly above the Buy / Sell buttons.
	_shop_owned_label = Label.new()
	_shop_owned_label.text = "Owned: 0"
	_shop_owned_label.add_theme_font_size_override("font_size", 16)
	_shop_owned_label.add_theme_color_override("font_color", Color.WHITE)
	_shop_owned_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_section.add_child(_shop_owned_label)

	# Tall Buy / Sell buttons (green Buy, red Sell), each with a doubloon-cost subtitle + coin.
	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("separation", 8)

	var buy: Array = _make_shop_action_button("BUY", Color("#2E8B2E"), _on_buy_pressed)
	_buy_button = buy[0]
	_buy_cost_label = buy[1]
	button_row.add_child(_buy_button)

	var sell: Array = _make_shop_action_button("SELL", Color("#A02323"), _on_sell_pressed)
	_sell_button = sell[0]
	_sell_cost_label = sell[1]
	button_row.add_child(_sell_button)

	_shop_section.add_child(button_row)

	_shop_status_label = Label.new()
	_shop_status_label.add_theme_font_size_override("font_size", 12)
	_shop_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shop_status_label.custom_minimum_size.y = 26
	_shop_section.add_child(_shop_status_label)

	parent.add_child(_shop_section)

## A tall Buy/Sell action button: a clickable PanelContainer with a big title and, beneath it, a
## smaller cost line (number + gold-with-black-border coin). Returns [panel, cost_label] so the
## caller can update the cost and wire enablement. on_press fires only while the button is enabled.
func _make_shop_action_button(title: String, base_color: Color, on_press: Callable) -> Array:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Slightly taller than the standard 36px menu button to fit the title + cost subtitle.
	panel.custom_minimum_size = Vector2(0, 56)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_meta("base_color", base_color)
	panel.set_meta("enabled", false)

	var content: VBoxContainer = VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 2)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(content)

	var title_label: Label = Label.new()
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 24)
	title_label.add_theme_color_override("font_color", Color.WHITE)
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(title_label)

	# Cost subtitle: the doubloon number followed by a gold coin with a black border.
	var cost_row: HBoxContainer = HBoxContainer.new()
	cost_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cost_row.add_theme_constant_override("separation", 6)
	cost_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(cost_row)

	var cost_label: Label = Label.new()
	cost_label.text = "0"
	cost_label.add_theme_font_size_override("font_size", 15)
	cost_label.add_theme_color_override("font_color", Color("#FFD24A"))
	cost_label.add_theme_constant_override("outline_size", 4)
	cost_label.add_theme_color_override("font_outline_color", Color.BLACK)
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_row.add_child(cost_label)

	cost_row.add_child(MenuStyle.make_coin(16, Color.BLACK, 1.0))

	panel.gui_input.connect(func(event: InputEvent) -> void:
		if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
			return
		if panel.get_meta("enabled", false):
			on_press.call())
	panel.mouse_entered.connect(_paint_shop_button.bind(panel, true))
	panel.mouse_exited.connect(_paint_shop_button.bind(panel, false))
	_paint_shop_button(panel, false)
	return [panel, cost_label]

## Paints a Buy/Sell button's fill from its base colour and current enabled/hover state, and
## dims it when disabled.
func _paint_shop_button(panel: PanelContainer, hovering: bool) -> void:
	var base: Color = panel.get_meta("base_color", Color.GRAY)
	var enabled: bool = panel.get_meta("enabled", false)
	var bg: Color
	if not enabled:
		bg = base.lerp(Color.BLACK, 0.6)
	elif hovering:
		bg = base.lightened(0.15)
	else:
		bg = base
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = bg.lightened(0.25)
	s.set_border_width_all(1)
	s.set_corner_radius_all(6)
	s.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", s)
	panel.modulate = Color.WHITE if enabled else Color(1, 1, 1, 0.5)
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled else Control.CURSOR_ARROW

## Enables/disables a Buy/Sell button (repainting it to match).
func _set_shop_button_enabled(panel: PanelContainer, enabled: bool) -> void:
	panel.set_meta("enabled", enabled)
	_paint_shop_button(panel, false)

## Lifts the inventory browser's filter bar into the right-hand 20% filter column, switching it
## to a vertical stack (the column is narrow) inside that column's scroll container.
func _relocate_filter_bar() -> void:
	var bar: Control = _inventory_browser.get_filter_bar_container()
	if bar == null:
		return
	var old_parent: Node = bar.get_parent()
	if old_parent != null:
		old_parent.remove_child(bar)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inventory_browser.set_filter_bar_vertical(true)
	var scroll: ScrollContainer = _filter_col.find_child("FilterScroll", true, false)
	if scroll != null:
		scroll.add_child(bar)

## Bottom bar: the Deck Builder / Shop tab buttons on the left (equal width, responsive) and a
## red Back button on the right.
func _setup_bottom_bar(parent: VBoxContainer) -> void:
	var bar: HBoxContainer = HBoxContainer.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size.y = 60
	bar.add_theme_constant_override("separation", 12)

	_deck_tab_button = _make_bottom_button("DECK BUILDER")
	_deck_tab_button.pressed.connect(_set_active_tab.bind(Tab.DECK_BUILDER))
	bar.add_child(_deck_tab_button)

	_shop_tab_button = _make_bottom_button("SHOP")
	_shop_tab_button.pressed.connect(_set_active_tab.bind(Tab.SHOP))
	bar.add_child(_shop_tab_button)

	# A wider gap pushes Back to the right while the tab buttons stay bottom-left.
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 2.0
	bar.add_child(spacer)

	_back_button = _make_bottom_button("BACK")
	# BACK reads as the leave action: grey fill, red border + red text.
	MenuStyle.style_back_button(_back_button)
	_back_button.pressed.connect(_on_back_pressed)
	bar.add_child(_back_button)

	parent.add_child(bar)

	# One shared, responsive font size so each button's text fills it as much as it can.
	MenuStyle.normalize_button_fonts([_deck_tab_button, _shop_tab_button, _back_button], 28, 14)

## A bottom-bar button: equal-width (expands to share the bar), full-height, clipped text.
func _make_bottom_button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 20, 0, 0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.size_flags_stretch_ratio = 1.0
	button.custom_minimum_size = Vector2.ZERO
	button.clip_text = true
	return button

## Paints a button's normal/hover/pressed/disabled fills (keeping white text in every state).
func _apply_button_palette(button: Button, normal_col: Color, hover_col: Color, pressed_col: Color, disabled_col: Color) -> void:
	var make_style: Callable = func(bg: Color) -> StyleBoxFlat:
		var s: StyleBoxFlat = StyleBoxFlat.new()
		s.bg_color = bg
		s.border_color = bg.lightened(0.25)
		s.set_border_width_all(1)
		s.set_corner_radius_all(6)
		s.content_margin_left = 12
		s.content_margin_right = 12
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	button.add_theme_stylebox_override("normal", make_style.call(normal_col))
	button.add_theme_stylebox_override("hover", make_style.call(hover_col))
	button.add_theme_stylebox_override("pressed", make_style.call(pressed_col))
	button.add_theme_stylebox_override("focus", make_style.call(hover_col))
	button.add_theme_stylebox_override("disabled", make_style.call(disabled_col))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))

## Switches the active tab: swaps the right panel (deck grid vs Buy/Sell), shows/hides the
## deck controls, repartitions the three columns (filter/inventory/deck = 20/40/40 for the deck
## builder; filter/catalogue/buy-sell = 20/50/30 for the shop), and points the shared grid at
## owned cards (deck) or the full catalogue (shop).
func _set_active_tab(tab: Tab) -> void:
	_active_tab = tab
	var is_deck: bool = tab == Tab.DECK_BUILDER
	# The right-click detail preview is a Deck Builder affordance — dismiss it when leaving.
	_hide_detail_preview()
	if _deck_section != null:
		_deck_section.visible = is_deck
	if _shop_section != null:
		_shop_section.visible = not is_deck
	if _deck_controls_row != null:
		_deck_controls_row.visible = is_deck
	# Deck builder: 40/40/20. Shop: 50/30/20 (a wider catalogue beside the Buy/Sell panel).
	_left_col.size_flags_stretch_ratio = 2.0 if is_deck else 5.0
	_right_col.size_flags_stretch_ratio = 2.0 if is_deck else 3.0
	if _filter_col != null:
		_filter_col.size_flags_stretch_ratio = 1.0 if is_deck else 2.0
	_deck_tab_button.modulate = Color.WHITE if is_deck else Color(0.5, 0.5, 0.55)
	_shop_tab_button.modulate = Color.WHITE if not is_deck else Color(0.5, 0.5, 0.55)
	# Deck Builder shows only owned cards; Shop shows the full catalogue. Both size cards to
	# fit 4 across their panel.
	if _inventory_browser != null:
		_inventory_browser.set_owned_only(is_deck)
		_inventory_browser.set_target_columns(4)
	# Retitle the left panel for its current role: the owned-card Inventory (deck builder) or the
	# buyable catalogue (shop), with a matching double-click / click hint.
	if _inventory_title_label != null:
		_inventory_title_label.text = "Inventory" if is_deck else "Shop"
	if _inventory_hint_label != null:
		_inventory_hint_label.text = "Double-click a card to add it." if is_deck \
			else "Click a card to buy or sell it."
	# Selection cursor: the inventory/catalogue grid is the active (glowing, arrow-driven) grid by
	# default on both tabs. On the Deck Builder tab, TAB swaps it to the deck grid. Activating a
	# grid auto-selects its first card so the highlight — and the Shop preview — is never blank.
	_active_grid_is_deck = false
	if _inventory_browser != null:
		_inventory_browser.set_selection_active(true)
	if _deck_grid_browser != null:
		_deck_grid_browser.set_selection_active(false)
	if not is_deck:
		# Pull the catalogue's current selection straight into the Buy/Sell readout (a live
		# selection arrives later via card_selected once the catalogue finishes loading).
		if _inventory_browser != null:
			_selected_card_def = _inventory_browser.get_selected_card_def()
		_refresh_shop_info()

# ---------------------------------------------------------------------------
# Card selection / preview
# ---------------------------------------------------------------------------

## Single click selects a card — used by the Shop tab's Buy/Sell readout. Card details
## themselves appear in the browser's floating hover preview.
func _on_browser_card_selected(card_def: CardDefinition) -> void:
	_selected_card_def = card_def
	# Selecting an inventory card (click or arrow) returns the selection cursor to the inventory
	# grid when the deck grid had it (mouse mirrors TAB). No-op when inventory is already active.
	if _active_tab == Tab.DECK_BUILDER and _active_grid_is_deck:
		_set_active_grid(false)
	_refresh_shop_info()

## Clicking a deck card (Deck Builder tab) makes the deck grid the active selection grid, so TAB
## and the arrow keys then drive it. No-op when it's already active.
func _on_deck_grid_card_selected(_card_def: CardDefinition) -> void:
	if _active_tab == Tab.DECK_BUILDER and not _active_grid_is_deck:
		_set_active_grid(true)

## Right-clicking a card (Deck Builder tab only) toggles a floating detail preview of it: the
## first right-click pops the preview up at the cursor; right-clicking the same card again — or
## switching tabs — dismisses it. Right-clicking a different card swaps the preview to that card.
func _on_card_right_clicked(card_def: CardDefinition) -> void:
	if _active_tab != Tab.DECK_BUILDER or card_def == null:
		return
	if _detail_preview == null:
		return
	if _detail_preview.is_preview_visible() and _preview_card_id == card_def.id:
		_hide_detail_preview()
		return
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	_detail_preview.show_card_floating(inst, get_global_mouse_position())
	_preview_card_id = card_def.id

## Dismisses the right-click detail preview and forgets which card it was showing.
func _hide_detail_preview() -> void:
	if _detail_preview != null:
		_detail_preview.hide_preview()
	_preview_card_id = &""

# ---------------------------------------------------------------------------
# Deck editing (double-click to add / remove)
# ---------------------------------------------------------------------------

## Double-clicking an inventory card adds a copy to the deck (subject to the deck's caps).
## Only meaningful on the Deck Builder tab — the shared grid serves the Shop tab too.
func _on_inventory_card_double_clicked(card_def: CardDefinition) -> void:
	if _active_tab != Tab.DECK_BUILDER:
		return
	_add_card_to_deck(card_def)

## Double-clicking a deck card removes one copy of it.
func _on_deck_card_double_clicked(card_def: CardDefinition) -> void:
	var index: int = _deck_card_ids.find(card_def.id)
	if index < 0:
		return
	_deck_card_ids.remove_at(index)
	_refresh_deck_grid()

func _add_card_to_deck(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	# Total deck size cap.
	if _deck_card_ids.size() >= DECK_SIZE:
		_show_status("Deck is full — %d cards is the limit." % DECK_SIZE, false)
		return
	# Copy limits by rarity: Rare/Exotic are unique (1), Odd up to 3, Common up to 5.
	var max_copies: int = Constants.MAX_COPIES.get(card_def.rarity, 1)
	var current: int = _count_in_deck(card_def.id)
	if current >= max_copies:
		var rarity_name: String = Constants.Rarity.keys()[card_def.rarity].capitalize()
		var copy_word: String = "copy" if max_copies == 1 else "copies"
		_show_status("%s cards are limited to %d %s — '%s' is at the limit." % [
			rarity_name, max_copies, copy_word, card_def.card_name], false)
		return
	# Ownership cap: you can only stack as many copies as you actually own.
	var owned: int = CardCollectionMgr.get_owned_count(card_def.id)
	if current >= owned:
		if owned == 0:
			_show_status("You don't own '%s' — buy it from the Shop first." % card_def.card_name, false)
		else:
			var owned_word: String = "copy" if owned == 1 else "copies"
			_show_status("You only own %d %s of '%s'." % [owned, owned_word, card_def.card_name], false)
		return
	# Class composition caps: at most MAX_ICONS Icons, MAX_MINIONS Minions.
	if card_def.card_class == Constants.CardClass.ICON \
			and _count_class_in_deck(Constants.CardClass.ICON) >= MAX_ICONS:
		_show_status("A deck can hold at most %d Icons." % MAX_ICONS, false)
		return
	if card_def.card_class == Constants.CardClass.MINION \
			and _count_class_in_deck(Constants.CardClass.MINION) >= MAX_MINIONS:
		_show_status("A deck can hold at most %d Minions." % MAX_MINIONS, false)
		return
	_deck_card_ids.append(card_def.id)
	_refresh_deck_grid()

func _on_clear_pressed() -> void:
	if _deck_card_ids.is_empty():
		return
	_deck_card_ids.clear()
	_refresh_deck_grid()
	_show_status("Cleared the deck.", true)

## Returns how many copies of card_id are already in the working deck.
func _count_in_deck(card_id: StringName) -> int:
	var n: int = 0
	for cid: StringName in _deck_card_ids:
		if cid == card_id:
			n += 1
	return n

## Returns how many cards of the given class are in the working deck.
func _count_class_in_deck(card_class: Constants.CardClass) -> int:
	var n: int = 0
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null and card.card_class == card_class:
			n += 1
	return n

## Rebuilds the deck grid from _deck_card_ids and refreshes the count readout.
func _refresh_deck_grid() -> void:
	if _deck_grid_browser != null:
		var defs: Array = []
		for cid: StringName in _deck_card_ids:
			var card: CardDefinition = CardDatabase.get_card(cid)
			if card != null:
				defs.append(card)
		_deck_grid_browser.set_card_source(defs)

	var count: int = _deck_card_ids.size()
	_deck_count_label.text = "(%d/%d  %dI %dM)" % [
		count, DECK_SIZE,
		_count_class_in_deck(Constants.CardClass.ICON),
		_count_class_in_deck(Constants.CardClass.MINION)]
	var at_size: bool = count == DECK_SIZE
	_deck_count_label.add_theme_color_override(
		"font_color", Color("#66CC66") if at_size else Color(0.7, 0.7, 0.8))
	_clear_button.disabled = _deck_card_ids.is_empty()

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	var deck_name: String = _deck_name_edit.text.strip_edges()
	if deck_name.is_empty():
		_show_status("Enter a deck name before saving.", false)
		return
	if _deck_card_ids.size() != DECK_SIZE:
		_show_status("A deck must have exactly %d cards to save (currently %d)." % [
			DECK_SIZE, _deck_card_ids.size()], false)
		return
	if _count_class_in_deck(Constants.CardClass.ICON) > MAX_ICONS:
		_show_status("A deck can hold at most %d Icons." % MAX_ICONS, false)
		return
	if _count_class_in_deck(Constants.CardClass.MINION) > MAX_MINIONS:
		_show_status("A deck can hold at most %d Minions." % MAX_MINIONS, false)
		return
	var deck: DeckDefinition = DeckDefinition.new()
	deck.deck_name = deck_name
	deck.card_ids = _deck_card_ids.duplicate()
	DeckMgr.save_deck(deck)
	_refresh_saved_decks_dropdown()
	_show_status("Saved deck '%s' (%d cards)." % [deck_name, deck.card_ids.size()], true)

## Selecting a saved deck in the dropdown loads it into the editor (index 0 is the placeholder).
func _on_saved_deck_chosen(index: int) -> void:
	if index <= 0 or index > _saved_deck_names.size():
		return
	var deck_name: StringName = _saved_deck_names[index - 1]
	var deck: DeckDefinition = DeckMgr.get_deck(deck_name)
	if deck == null:
		_show_status("Could not load '%s'." % deck_name, false)
		return
	_deck_card_ids = deck.card_ids.duplicate()
	# The loaded deck's name is already shown (and selected) in the saved-decks dropdown, so the
	# deck-name field is left as-is rather than echoing it on a redundant second line.
	_refresh_deck_grid()
	_show_status("Loaded deck '%s'." % deck.deck_name, true)

func _refresh_saved_decks_dropdown() -> void:
	_saved_decks_dropdown.clear()
	_saved_deck_names.clear()
	_saved_decks_dropdown.add_item("Load saved deck…")
	for deck: DeckDefinition in DeckMgr.get_all_decks():
		var label: String = deck.deck_name
		if DeckMgr.is_active_deck(StringName(deck.deck_name)):
			label += "   ★ Active"
		_saved_decks_dropdown.add_item(label)
		_saved_deck_names.append(StringName(deck.deck_name))

## Marks the deck currently chosen in the saved-decks dropdown as the active deck.
func _on_set_active_pressed() -> void:
	var index: int = _saved_decks_dropdown.selected
	if index <= 0 or index > _saved_deck_names.size():
		_show_status("Pick a saved deck from the list to make it active.", false)
		return
	var deck_name: StringName = _saved_deck_names[index - 1]
	DeckMgr.set_active_deck(deck_name)
	_show_status("'%s' is now your active deck." % deck_name, true)

## Keeps the dropdown's active-deck marker in sync when the active deck changes
## (here or elsewhere), preserving the current selection.
func _on_active_deck_changed(_deck_name: StringName) -> void:
	if _saved_decks_dropdown == null:
		return
	var sel: int = _saved_decks_dropdown.selected
	_refresh_saved_decks_dropdown()
	if sel >= 0 and sel < _saved_decks_dropdown.item_count:
		_saved_decks_dropdown.select(sel)

## Shows a transient status message. ok=true renders green, ok=false renders amber.
func _show_status(message: String, ok: bool) -> void:
	_status_label.text = message
	_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))

# ---------------------------------------------------------------------------
# Shop
# ---------------------------------------------------------------------------

## Buy price (copper doubloons) for a card — its full cost (per-card or rarity default).
func _card_buy_price(card_def: CardDefinition) -> int:
	return card_def.get_doubloon_cost()

## Sell price (copper doubloons) for a card — SHOP_SELL_RATIO of its buy price.
func _card_sell_price(card_def: CardDefinition) -> int:
	return int(_card_buy_price(card_def) * SHOP_SELL_RATIO)

## The campaign bounty tier that gates a rarity in the shop — matching StatsMgr's unlock track.
## Unlocking a tier's bounties unlocks every card of that rarity for purchase.
func _rarity_tier_id(rarity: int) -> String:
	match rarity:
		Constants.Rarity.ODD:
			return "odd"
		Constants.Rarity.RARE:
			return "rare"
		Constants.Rarity.EXOTIC:
			return "exotic"
		_:
			return "common"

## Whether a card may be bought from the shop yet. Cards are gated by their rarity's campaign
## bounty tier — a rarity becomes buyable once that tier's bounties are unlocked (Common from the
## start, then Odd / Rare / Exotic as the campaign progresses). Exotic Icons are the exception:
## they unlock per-card only once owned (won from a tournament, the slot machine, or any other
## source), never via the bounty track.
func _is_card_unlocked(card_def: CardDefinition) -> bool:
	if card_def == null:
		return false
	if card_def.rarity == Constants.Rarity.EXOTIC and card_def.card_class == Constants.CardClass.ICON:
		return CardCollectionMgr.has_card(card_def.id)
	return StatsMgr.is_tier_unlocked(_rarity_tier_id(card_def.rarity))

## Human-readable reason a card can't be bought yet, for the Buy/Sell readout. Empty when unlocked.
func _card_lock_reason(card_def: CardDefinition) -> String:
	if card_def == null or _is_card_unlocked(card_def):
		return ""
	if card_def.rarity == Constants.Rarity.EXOTIC and card_def.card_class == Constants.CardClass.ICON:
		return "Locked — win the '%s' Exotic Icon to unlock it in the shop." % card_def.card_name
	var rarity_name: String = Constants.Rarity.keys()[card_def.rarity].capitalize()
	return "Locked — unlock %s bounties to buy %s cards." % [rarity_name, rarity_name]

## Updates the Shop tab's embedded card preview, "Owned: N" readout, Buy/Sell costs, and button
## enablement for the currently selected card. Safe to call regardless of the active tab.
func _refresh_shop_info() -> void:
	if _shop_owned_label == null:
		return
	if _selected_card_def == null:
		_shop_owned_label.text = "Select a card to buy or sell."
		_buy_cost_label.text = "0"
		_sell_cost_label.text = "0"
		_set_shop_button_enabled(_buy_button, false)
		_set_shop_button_enabled(_sell_button, false)
		if _shop_preview != null:
			_shop_preview.visible = false
		return
	var owned: int = CardCollectionMgr.get_owned_count(_selected_card_def.id)
	_shop_owned_label.text = "Owned: %d" % owned
	_buy_cost_label.text = str(_card_buy_price(_selected_card_def))
	_sell_cost_label.text = str(_card_sell_price(_selected_card_def))
	# Buy is gated by the card's rarity unlock (Exotic Icons by ownership); selling needs a copy.
	var unlocked: bool = _is_card_unlocked(_selected_card_def)
	_set_shop_button_enabled(_buy_button, unlocked)
	_set_shop_button_enabled(_sell_button, owned > 0)
	# Surface why a locked card can't be bought yet, so the disabled Buy button isn't a mystery.
	if unlocked:
		_shop_status_label.text = ""
	else:
		_show_shop_status(_card_lock_reason(_selected_card_def), false)
	if _shop_preview != null:
		var inst: TCGCardInstance = TCGCardInstance.create_from_definition(_selected_card_def, true)
		_shop_preview.update_card(inst)
		_shop_preview.apply_guild_style(_selected_card_def.faction)
		_shop_preview.visible = true

func _on_buy_pressed() -> void:
	if _selected_card_def == null:
		return
	# Enforce the rarity/ownership gate even if the button was somehow triggered while locked.
	if not _is_card_unlocked(_selected_card_def):
		_show_shop_status(_card_lock_reason(_selected_card_def), false)
		return
	var price: int = _card_buy_price(_selected_card_def)
	if not CurrencyMgr.spend_doubloons(price):
		_show_shop_status("Not enough doubloons — '%s' costs %d." % [
			_selected_card_def.card_name, price], false)
		return
	CardCollectionMgr.add_card(_selected_card_def.id, "shop")
	_refresh_shop_info()
	_show_shop_status("Bought '%s' for %d doubloons." % [
		_selected_card_def.card_name, price], true)
	# Buying cards can complete a collection achievement (e.g. "Collect all Season 25 common
	# cards"); re-check so the unlock and its popup fire immediately.
	get_node("/root/AchievementMgr").check_all()

func _on_sell_pressed() -> void:
	if _selected_card_def == null:
		return
	if not CardCollectionMgr.has_card(_selected_card_def.id):
		_show_shop_status("You don't own '%s'." % _selected_card_def.card_name, false)
		return
	var price: int = _card_sell_price(_selected_card_def)
	CardCollectionMgr.remove_card(_selected_card_def.id)
	CurrencyMgr.add_doubloons(price)
	_refresh_shop_info()
	_show_shop_status("Sold '%s' for %d doubloons." % [
		_selected_card_def.card_name, price], true)

## Shows a transient Shop status message. ok=true renders green, ok=false renders amber.
func _show_shop_status(message: String, ok: bool) -> void:
	_shop_status_label.text = message
	_shop_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	back_requested.emit()
