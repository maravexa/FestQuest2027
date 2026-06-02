## DeckEditorController — a developer-mode editor for the game's pre-authored decks.
##
## Reached from the Mods submenu (Deck Editor button). Where the Deck Builder edits the player's
## personal collection into custom decks (and sells/buys via its Shop tab), this tool edits the
## hand-authored DeckDefinition .tres files that ship with the game — the S25/S26 starter decks
## and the Common/Odd/Rare/Exotic/Tournament reward decks — and writes every change straight back
## to the .tres on disk, so deck tweaks don't require regenerating data or reloading the project.
##
## Differences from the Deck Builder it was copied from:
##   - No Shop tab. The whole screen is the editor; there is just a Back button on the bottom bar.
##   - The card catalogue shows EVERY card (developer mode), not only owned cards, and is not gated
##     by the campaign unlock track — any card can be dropped into any deck.
##   - A deck picker (grouped by source directory) loads any shipped deck for editing.
##   - There are no composition caps (size / copies / Icon / Minion limits): a developer may build
##     whatever a deck needs. The header shows live counts so the composition stays visible.
##   - Saving writes the edited deck back to its source .tres via ResourceSaver, in place.
##
## Chrome mirrors the Deck Builder: the ProfileBar overlay on top, three columns (filters / card
## catalogue / current deck), a deck-controls row above them, and a bottom bar with Back.
class_name DeckEditorController
extends PanelContainer

signal back_requested

## The directories of pre-authored DeckDefinition .tres files this editor browses and writes back
## to, each paired with the label that heads its group in the deck picker. Order drives grouping.
## Decks are grouped by season for the starter sets, then by rarity (Common/Odd/Rare) and finally
## by the Exotic/Tournament reward pools. The Icon test decks are not listed here — they stay on
## disk for the Act 1 bracket challenges that reference them, but are not browsable in this editor.
const DECK_DIRS: Array = [
	{"path": "res://shared/data/decks/s25_starter_decks/", "label": "S25 Starter Decks"},
	{"path": "res://shared/data/decks/s26_starter_decks/", "label": "S26 Starter Decks"},
	{"path": "res://shared/data/decks/common/", "label": "COMMON"},
	{"path": "res://shared/data/decks/odd/", "label": "ODD"},
	{"path": "res://shared/data/decks/rare/", "label": "RARE"},
	{"path": "res://shared/data/decks/exotic/", "label": "EXOTIC"},
	{"path": "res://shared/data/decks/tournament/", "label": "TOURNAMENT"},
]

## Top margin that clears the ProfileBar overlay (matches the Mods / Deck Builder screens).
const TOP_BAR_CLEARANCE: float = 150.0

# UI references
var _top_controls: VBoxContainer = null
var _deck_controls_row: HBoxContainer = null
var _main_content: HBoxContainer = null
var _left_col: VBoxContainer = null
var _right_col: VBoxContainer = null
# Far-left 20% column hosting the (vertical) card filter bar.
var _filter_col: PanelContainer = null
var _inventory_browser: CardBrowserController = null
var _deck_grid_browser: CardBrowserController = null
# Catalogue panel header: a title and a card-count readout beside it.
var _inventory_count_label: Label = null
var _deck_section: VBoxContainer = null
# Deck-controls row widgets.
var _deck_picker: OptionButton = null
var _deck_name_edit: LineEdit = null
var _save_button: Button = null
var _reload_button: Button = null
var _clear_button: Button = null
var _deck_count_label: Label = null
var _status_label: Label = null
# Bottom bar.
var _back_button: Button = null

# Right-click detail preview: a floating hover-style card panel toggled on/off by right-clicking a
# card. _preview_card_id tracks which card it is currently showing.
var _detail_preview: CardPreviewController = null
var _preview_card_id: StringName = &""

# State
# Which of the two grids the selection cursor (glow + arrow keys) drives. Catalogue by default;
# TAB swaps to the deck grid and back.
var _active_grid_is_deck: bool = false
var _deck_card_ids: Array[StringName] = []
## Path of the .tres deck currently loaded for editing (&"" when none is loaded).
var _current_deck_path: String = ""
## Entries parallel — index for index — to the deck-picker dropdown's items, including the leading
## placeholder and the per-directory separators. Selectable deck entries carry their .tres "path";
## the placeholder and separators carry an empty path so selecting them is a no-op.
var _picker_entries: Array[Dictionary] = []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()

# ---------------------------------------------------------------------------
# Keyboard navigation — arrow keys move the selection cursor, TAB swaps grids
# ---------------------------------------------------------------------------

## Drives the selection cursor with the keyboard: arrow keys move the highlight within the active
## grid, TAB swaps which grid is active. Handled in _input (ahead of the default focus traversal)
## so a focused button can't swallow the arrows — but skipped while a text field or dropdown holds
## focus so they keep their native arrow/TAB behaviour.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed:
		return
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit or focus_owner is OptionButton:
		return
	# TAB: swap the active grid (catalogue <-> current deck).
	if key.keycode == KEY_TAB and not key.echo:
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

## The grid the keyboard currently drives: the catalogue, or the current-deck grid, per the TAB
## toggle.
func _active_selection_browser() -> CardBrowserController:
	return _deck_grid_browser if _active_grid_is_deck else _inventory_browser

## Switches which grid owns the selection cursor (glow + arrow keys), moving the highlight to the
## newly active grid and clearing it on the other.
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
	# Lift the filters out of the catalogue browser (its _ready() built the filter bar) into the
	# far-left filter column, switching them to a vertical stack to suit the narrow column.
	_relocate_filter_bar()
	_setup_bottom_bar(root_vbox)

	# Identical top bar (profile left, Shop button right) overlaid on top of everything. The Shop
	# button is a no-op here — this is the developer deck editor, not the shop.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.shop_navigation_enabled = false
	add_child(profile_bar)

	# Floating right-click detail preview, overlaid above everything (full-viewport, z_index 100,
	# ignores mouse input, so it never blocks the grids beneath it).
	_detail_preview = CardPreviewController.new()
	add_child(_detail_preview)

	# Populate the deck picker with every shipped deck. Nothing is loaded for editing until the
	# developer picks one.
	_refresh_deck_picker()
	_refresh_deck_grid()

## Full-width strip above the grids holding the deck-controls row.
func _setup_top_panel(parent: VBoxContainer) -> void:
	_top_controls = VBoxContainer.new()
	_top_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_controls.add_theme_constant_override("separation", 6)
	_setup_deck_controls_row(_top_controls)
	parent.add_child(_top_controls)

## The deck picker, deck-name field, Save, Reload, and Clear All controls — all the deck-management
## actions, kept in the top panel.
func _setup_deck_controls_row(parent: VBoxContainer) -> void:
	_deck_controls_row = HBoxContainer.new()
	_deck_controls_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_controls_row.add_theme_constant_override("separation", 8)

	# Deck picker: choosing an entry loads that shipped deck's .tres into the editor.
	_deck_picker = OptionButton.new()
	_deck_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_picker.add_theme_font_size_override("font_size", 14)
	_deck_picker.item_selected.connect(_on_deck_chosen)
	_deck_controls_row.add_child(_deck_picker)

	_deck_name_edit = LineEdit.new()
	_deck_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_name_edit.placeholder_text = "Deck name"
	_deck_name_edit.select_all_on_focus = true
	_deck_name_edit.add_theme_font_size_override("font_size", 16)
	_deck_controls_row.add_child(_deck_name_edit)

	_save_button = Button.new()
	_save_button.text = "Save to .tres"
	MenuStyle.style_menu_button(_save_button, 15, 0, 40)
	# Saving writes to disk — color it green so it reads as the commit action.
	_apply_button_palette(_save_button, Color("#2E8B2E"), Color("#36A336"), Color("#236B23"), Color("#2A4A2A"))
	_save_button.disabled = true
	_save_button.pressed.connect(_on_save_pressed)
	_deck_controls_row.add_child(_save_button)

	_reload_button = Button.new()
	_reload_button.text = "Reload"
	_reload_button.tooltip_text = "Reload this deck from disk, discarding unsaved edits."
	MenuStyle.style_menu_button(_reload_button, 15, 0, 40)
	_reload_button.disabled = true
	_reload_button.pressed.connect(_on_reload_pressed)
	_deck_controls_row.add_child(_reload_button)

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

	# Filter column first (far left, 20%), then the catalogue (40%) and current-deck (40%) columns.
	_setup_filter_column()
	_setup_left_column()
	_setup_right_column()

## Left column: the full card catalogue (developer mode — every card, owned or not). Double-click a
## card to add a copy to the deck being edited.
func _setup_left_column() -> void:
	_left_col = VBoxContainer.new()
	_left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_col.size_flags_stretch_ratio = 2.0
	_left_col.add_theme_constant_override("separation", 4)
	_main_content.add_child(_left_col)

	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var title: Label = Label.new()
	title.text = "All Cards"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_inventory_count_label = Label.new()
	_inventory_count_label.text = "(0 cards)"
	_inventory_count_label.add_theme_font_size_override("font_size", 14)
	_inventory_count_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_inventory_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_inventory_count_label)

	_left_col.add_child(header)

	var hint: Label = Label.new()
	hint.text = "Double-click a card to add it. Right-click to preview."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_left_col.add_child(hint)

	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_inventory_browser = browser_scene.instantiate()
	_inventory_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inventory_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No floating hover preview — a right-click detail preview is provided instead.
	_inventory_browser.set_owns_hover_preview(false)
	_inventory_browser.card_double_clicked.connect(_on_inventory_card_double_clicked)
	_inventory_browser.card_right_clicked.connect(_on_card_right_clicked)
	_inventory_browser.card_selected.connect(_on_inventory_card_selected)
	# The browser's own "N cards" count is hidden — the count lives in the panel header beside the
	# title, fed by the browser's grid_refreshed signal.
	_inventory_browser.set_count_label_visible(false)
	_inventory_browser.grid_refreshed.connect(_on_inventory_grid_refreshed)
	_left_col.add_child(_inventory_browser)
	# Developer mode: show every card across every season, not just owned cards.
	_inventory_browser.set_owned_only(false)
	_inventory_browser.set_season_filter(-1)
	_inventory_browser.set_target_columns(4)

## Keeps the catalogue panel's count readout (beside the title) in sync with the number of cards
## currently visible in the grid.
func _on_inventory_grid_refreshed(card_count: int) -> void:
	if _inventory_count_label != null:
		_inventory_count_label.text = "(%d cards)" % card_count

## Right column: the current deck grid. Double-click a card here to remove a copy.
func _setup_right_column() -> void:
	_right_col = VBoxContainer.new()
	_right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_col.size_flags_stretch_ratio = 2.0
	_main_content.add_child(_right_col)
	_setup_deck_section(_right_col)

## Far-left 20% column: a bordered panel hosting the card filter bar (reparented in by
## _relocate_filter_bar). The bar wraps its rows to fit this narrow column and scrolls vertically
## only, so nothing spills off the right edge.
func _setup_filter_column() -> void:
	_filter_col = PanelContainer.new()
	_filter_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_filter_col.size_flags_stretch_ratio = 1.0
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

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.name = "FilterScroll"
	col.add_child(scroll)

## The right panel: a live grid of the cards in the deck being edited. Double-click a card here to
## remove a copy.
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
	_deck_count_label.text = "(0 cards)"
	_deck_count_label.add_theme_font_size_override("font_size", 14)
	_deck_count_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_deck_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_deck_count_label)

	_deck_section.add_child(header)

	var hint: Label = Label.new()
	hint.text = "Double-click a card to remove it. Right-click to preview."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_deck_section.add_child(hint)

	# The deck grid: a card browser seeded with just the deck's cards (set before it enters the tree
	# so it never instantiates the full catalogue). No filter bar — a deck is small.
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

## Lifts the catalogue browser's filter bar into the far-left filter column, switching it to a
## vertical stack (the column is narrow) inside that column's scroll container.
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

## Bottom bar: a "DECK EDITOR" caption on the left and a red Back button on the right.
func _setup_bottom_bar(parent: VBoxContainer) -> void:
	var bar: HBoxContainer = HBoxContainer.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size.y = 60
	bar.add_theme_constant_override("separation", 12)

	var caption: Label = Label.new()
	caption.text = "DECK EDITOR — DEVELOPER MODE"
	caption.add_theme_font_size_override("font_size", 18)
	caption.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(caption)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_back_button = Button.new()
	_back_button.text = "BACK"
	MenuStyle.style_menu_button(_back_button, 20, 0, 0)
	_back_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_back_button.custom_minimum_size = Vector2(180, 0)
	# BACK reads as the leave action: grey fill, red border + red text.
	MenuStyle.style_back_button(_back_button)
	_back_button.pressed.connect(_on_back_pressed)
	bar.add_child(_back_button)

	parent.add_child(bar)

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

# ---------------------------------------------------------------------------
# Card selection / preview
# ---------------------------------------------------------------------------

## Selecting a catalogue card (click or arrow) returns the selection cursor to the catalogue grid
## when the deck grid had it (mouse mirrors TAB). No-op when the catalogue is already active.
func _on_inventory_card_selected(_card_def: CardDefinition) -> void:
	if _active_grid_is_deck:
		_set_active_grid(false)

## Clicking a deck card makes the deck grid the active selection grid, so TAB and the arrow keys
## then drive it. No-op when it's already active.
func _on_deck_grid_card_selected(_card_def: CardDefinition) -> void:
	if not _active_grid_is_deck:
		_set_active_grid(true)

## Right-clicking a card toggles a floating detail preview of it: the first right-click pops the
## preview up at the cursor; right-clicking the same card again dismisses it. Right-clicking a
## different card swaps the preview to that card.
func _on_card_right_clicked(card_def: CardDefinition) -> void:
	if card_def == null or _detail_preview == null:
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

## Double-clicking a catalogue card adds a copy to the deck being edited. No ownership, copy, or
## composition caps — this is a developer tool, so any card may be added freely.
func _on_inventory_card_double_clicked(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	if _current_deck_path.is_empty():
		_show_status("Pick a deck to edit first.", false)
		return
	_deck_card_ids.append(card_def.id)
	_refresh_deck_grid()

## Double-clicking a deck card removes one copy of it.
func _on_deck_card_double_clicked(card_def: CardDefinition) -> void:
	var index: int = _deck_card_ids.find(card_def.id)
	if index < 0:
		return
	_deck_card_ids.remove_at(index)
	_refresh_deck_grid()

func _on_clear_pressed() -> void:
	if _deck_card_ids.is_empty():
		return
	_deck_card_ids.clear()
	_refresh_deck_grid()
	_show_status("Cleared the deck — save to write the empty deck, or reload to undo.", true)

## Returns how many cards of the given class are in the working deck.
func _count_class_in_deck(card_class: Constants.CardClass) -> int:
	var n: int = 0
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null and card.card_class == card_class:
			n += 1
	return n

## Rebuilds the deck grid from _deck_card_ids and refreshes the count readout. Card IDs that aren't
## in the database (e.g. stale test decks) can't be shown in the grid, but they stay in the working
## list and are preserved on save — the header flags how many are hidden so they aren't a mystery.
func _refresh_deck_grid() -> void:
	var defs: Array = []
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null:
			defs.append(card)
	if _deck_grid_browser != null:
		_deck_grid_browser.set_card_source(defs)

	var total: int = _deck_card_ids.size()
	var missing: int = total - defs.size()
	var text: String = "(%d cards · %dI %dM)" % [
		total,
		_count_class_in_deck(Constants.CardClass.ICON),
		_count_class_in_deck(Constants.CardClass.MINION)]
	if missing > 0:
		text += "  +%d unknown" % missing
	_deck_count_label.text = text
	_deck_count_label.add_theme_color_override(
		"font_color", Color("#CCAA33") if missing > 0 else Color(0.7, 0.7, 0.8))

	var has_deck: bool = not _current_deck_path.is_empty()
	_clear_button.disabled = _deck_card_ids.is_empty()
	_save_button.disabled = not has_deck
	_reload_button.disabled = not has_deck

# ---------------------------------------------------------------------------
# Deck picker / load / save
# ---------------------------------------------------------------------------

## Rebuilds the deck picker from the shipped deck directories, grouped by source with a separator
## per group. Pass a path to re-select that deck after the rebuild (e.g. after a rename-and-save);
## otherwise the leading "Select a deck…" placeholder is selected.
func _refresh_deck_picker(select_path: String = "") -> void:
	_deck_picker.clear()
	_picker_entries.clear()
	# Index 0: a non-deck placeholder so the picker opens on no selection.
	_deck_picker.add_item("Select a deck to edit…")
	_picker_entries.append({"path": ""})

	var select_index: int = -1
	for dir_info: Dictionary in DECK_DIRS:
		var dir_path: String = dir_info["path"]
		var files: PackedStringArray = _list_tres(dir_path)
		if files.is_empty():
			continue
		# A separator heads each group. Separators are non-selectable but still occupy an index, so
		# _picker_entries gets a matching empty-path entry to stay parallel with the popup items.
		_deck_picker.add_separator(dir_info["label"])
		_picker_entries.append({"path": ""})
		for fname: String in files:
			var full: String = dir_path + fname
			var deck: DeckDefinition = load(full) as DeckDefinition
			var dname: String = deck.deck_name if deck != null and not deck.deck_name.is_empty() else fname
			_deck_picker.add_item("   %s" % dname)
			_picker_entries.append({"path": full})
			if full == select_path:
				select_index = _deck_picker.item_count - 1

	if select_index >= 0:
		_deck_picker.select(select_index)
	else:
		_deck_picker.select(0)

## Returns the sorted .tres file names in a directory. Exported builds expose resources as ".remap"
## stubs, so a "<name>.tres.remap" is normalized back to "<name>.tres" and de-duplicated.
func _list_tres(dir_path: String) -> PackedStringArray:
	var names: Dictionary = {}
	for fname: String in DirAccess.get_files_at(dir_path):
		if fname.ends_with(".tres"):
			names[fname] = true
		elif fname.ends_with(".tres.remap"):
			names[fname.trim_suffix(".remap")] = true
	var out: PackedStringArray = PackedStringArray(names.keys())
	out.sort()
	return out

## Loads the deck chosen in the picker into the editor (placeholder / separators are no-ops).
func _on_deck_chosen(index: int) -> void:
	if index < 0 or index >= _picker_entries.size():
		return
	var path: String = _picker_entries[index].get("path", "")
	if path.is_empty():
		return
	_load_deck_from_path(path)

## Loads a deck's .tres into the editor. force_disk re-reads the file past the resource cache
## (used by Reload to drop unsaved edits even if another system holds the cached resource).
func _load_deck_from_path(path: String, force_disk: bool = false) -> void:
	var deck: DeckDefinition
	if force_disk:
		deck = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as DeckDefinition
	else:
		deck = load(path) as DeckDefinition
	if deck == null:
		_show_status("Could not load %s." % path.get_file(), false)
		return
	_current_deck_path = path
	_deck_card_ids = deck.card_ids.duplicate()
	_deck_name_edit.text = deck.deck_name
	_hide_detail_preview()
	_refresh_deck_grid()
	_show_status("Editing '%s' (%s)." % [deck.deck_name, path.get_file()], true)

func _on_save_pressed() -> void:
	if _current_deck_path.is_empty():
		_show_status("Pick a deck to edit before saving.", false)
		return
	var deck_name: String = _deck_name_edit.text.strip_edges()
	if deck_name.is_empty():
		_show_status("Enter a deck name before saving.", false)
		return
	# Mutate the loaded resource in place so the cached copy the rest of the game reads stays in
	# sync with what we write to disk — no project reload needed to see the edit take effect.
	var deck: DeckDefinition = load(_current_deck_path) as DeckDefinition
	if deck == null:
		deck = DeckDefinition.new()
	deck.deck_name = deck_name
	deck.card_ids = _deck_card_ids.duplicate()
	var err: int = ResourceSaver.save(deck, _current_deck_path)
	if err != OK:
		_show_status("Save failed (error %d). The project files may be read-only." % err, false)
		return
	_show_status("Saved '%s' (%d cards) to %s." % [
		deck_name, deck.card_ids.size(), _current_deck_path.get_file()], true)
	# Re-list so a renamed deck shows its new name in the picker, keeping it selected.
	_refresh_deck_picker(_current_deck_path)

func _on_reload_pressed() -> void:
	if _current_deck_path.is_empty():
		_show_status("Pick a deck to edit first.", false)
		return
	_load_deck_from_path(_current_deck_path, true)
	_show_status("Reloaded '%s' from disk." % _current_deck_path.get_file(), true)

## Shows a transient status message. ok=true renders green, ok=false renders amber.
func _show_status(message: String, ok: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = message
	_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	back_requested.emit()
