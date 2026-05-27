## DeckBuilderController — card browser + card detail + deck list.
## Launched from the Icons TCG main menu. Back button returns to the menu.
##
## Layout:
##   Left ~80%: CardBrowserController (filterable card grid).
##   Right ~20%: split vertically —
##     Top half: detailed preview of the currently selected card.
##     Bottom half: current custom deck list with Add / Remove buttons.
##
## Defaults to the S25 season filter on open; the user can broaden via the
## browser filter bar.
class_name DeckBuilderController
extends PanelContainer

signal back_requested

# UI references
var _top_bar: HBoxContainer = null
var _title_label: Label = null
var _count_label: Label = null
var _back_button: Button = null
var _main_content: HBoxContainer = null
var _card_browser: CardBrowserController = null
var _right_panel: PanelContainer = null
var _preview_host: Control = null
var _preview_empty_label: Label = null
var _card_preview: CardDetailCreaturePanel = null
var _deck_list: ItemList = null
var _deck_title: Label = null
var _add_button: Button = null
var _remove_button: Button = null

# State
var _selected_card_def: CardDefinition = null
var _deck_card_ids: Array[StringName] = []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 0)
	add_child(root_vbox)

	_setup_top_bar(root_vbox)
	_setup_main_content(root_vbox)

func _setup_top_bar(parent: VBoxContainer) -> void:
	_top_bar = HBoxContainer.new()
	_top_bar.custom_minimum_size.y = 40
	_top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_theme_constant_override("separation", 12)

	var left_margin: Control = Control.new()
	left_margin.custom_minimum_size.x = 12
	_top_bar.add_child(left_margin)

	_title_label = Label.new()
	_title_label.text = "Deck Builder"
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", Color.WHITE)
	_title_label.add_theme_constant_override("outline_size", 2)
	_title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_title_label)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_count_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_child(spacer)

	_back_button = Button.new()
	_back_button.text = "Back"
	MenuStyle.style_menu_button(_back_button, 16, 100, 36)
	_back_button.pressed.connect(_on_back_pressed)
	_top_bar.add_child(_back_button)

	var right_margin: Control = Control.new()
	right_margin.custom_minimum_size.x = 12
	_top_bar.add_child(right_margin)

	parent.add_child(_top_bar)

func _setup_main_content(parent: VBoxContainer) -> void:
	_main_content = HBoxContainer.new()
	_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 0)
	parent.add_child(_main_content)

	_setup_card_browser()
	_setup_right_panel()

func _setup_card_browser() -> void:
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_card_browser = browser_scene.instantiate()
	_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_stretch_ratio = 7.0
	# Right pane shows a static detail view on click — hover popup would race it.
	_card_browser.set_owns_hover_preview(false)
	_card_browser.card_selected.connect(_on_browser_card_selected)
	_card_browser.grid_refreshed.connect(_on_browser_grid_refreshed)
	_main_content.add_child(_card_browser)
	# Hide the browser's built-in count label since we show it in the top bar
	_card_browser.get_count_label().visible = false
	# Default to S25 only — user can broaden via the browser filter bar.
	_card_browser.set_season_filter(Constants.Season.S25)

func _on_browser_grid_refreshed(count: int) -> void:
	_count_label.text = "%d cards" % count

func _setup_right_panel() -> void:
	_right_panel = PanelContainer.new()
	_right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_panel.size_flags_stretch_ratio = 3.0

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.border_width_left = 2
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 8
	style.content_margin_right = 8
	_right_panel.add_theme_stylebox_override("panel", style)

	var split: VSplitContainer = VSplitContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_panel.add_child(split)

	_setup_preview_section(split)
	_setup_deck_section(split)

	_main_content.add_child(_right_panel)

func _setup_preview_section(parent: VSplitContainer) -> void:
	_preview_host = Control.new()
	_preview_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Take ~60% of the right panel height; deck section takes the other ~40%.
	_preview_host.size_flags_stretch_ratio = 6.0

	_preview_empty_label = Label.new()
	_preview_empty_label.text = "Select a card to preview"
	_preview_empty_label.add_theme_font_size_override("font_size", 13)
	_preview_empty_label.add_theme_color_override("font_color", Color(0.4, 0.4, 0.5))
	_preview_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_preview_empty_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_host.add_child(_preview_empty_label)

	# AspectRatioContainer enforces the standard 5:7 portrait card ratio (MTG /
	# standard playing-card proportions) so the panel never gets stretched into a
	# shape that clips the ATK / DEF / Class ability text. Mirrors the pattern
	# from card_editor_controller.gd:_setup_previews().
	var aspect: AspectRatioContainer = AspectRatioContainer.new()
	aspect.ratio = 5.0 / 7.0
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_host.add_child(aspect)

	_card_preview = CardDetailCreaturePanel.new()
	_card_preview.visible = false
	aspect.add_child(_card_preview)

	parent.add_child(_preview_host)

func _setup_deck_section(parent: VSplitContainer) -> void:
	var deck_vbox: VBoxContainer = VBoxContainer.new()
	deck_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Pairs with _preview_host's 6.0 ratio to give the card preview ~60% of the
	# right panel height and the deck list ~40%.
	deck_vbox.size_flags_stretch_ratio = 4.0
	deck_vbox.add_theme_constant_override("separation", 6)

	_deck_title = Label.new()
	_deck_title.text = "Custom Deck (0)"
	_deck_title.add_theme_font_size_override("font_size", 14)
	_deck_title.add_theme_color_override("font_color", Color.WHITE)
	_deck_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_vbox.add_child(_deck_title)

	_deck_list = ItemList.new()
	_deck_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_list.add_theme_font_size_override("font_size", 12)
	_deck_list.allow_reselect = true
	_deck_list.item_selected.connect(_on_deck_item_selected)
	deck_vbox.add_child(_deck_list)

	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("separation", 6)

	_add_button = Button.new()
	_add_button.text = "Add"
	_add_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_button.disabled = true
	_add_button.pressed.connect(_on_add_pressed)
	button_row.add_child(_add_button)

	_remove_button = Button.new()
	_remove_button.text = "Remove"
	_remove_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_remove_button.disabled = true
	_remove_button.pressed.connect(_on_remove_pressed)
	button_row.add_child(_remove_button)

	deck_vbox.add_child(button_row)

	parent.add_child(deck_vbox)

# ---------------------------------------------------------------------------
# Card selection / preview
# ---------------------------------------------------------------------------

func _on_browser_card_selected(card_def: CardDefinition) -> void:
	_selected_card_def = card_def
	if card_def == null:
		_card_preview.visible = false
		_preview_empty_label.visible = true
	else:
		var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
		_card_preview.apply_guild_style(card_def.faction)
		_card_preview.update_card(instance, false, null, true)
		_card_preview.visible = true
		_preview_empty_label.visible = false
	_update_button_state()

# ---------------------------------------------------------------------------
# Deck list
# ---------------------------------------------------------------------------

func _on_deck_item_selected(_index: int) -> void:
	_update_button_state()

func _on_add_pressed() -> void:
	if _selected_card_def == null:
		return
	_deck_card_ids.append(_selected_card_def.id)
	_refresh_deck_list()

func _on_remove_pressed() -> void:
	var selected: PackedInt32Array = _deck_list.get_selected_items()
	if selected.is_empty():
		return
	var index: int = selected[0]
	if index < 0 or index >= _deck_card_ids.size():
		return
	_deck_card_ids.remove_at(index)
	_refresh_deck_list()

func _refresh_deck_list() -> void:
	_deck_list.clear()
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		var label: String = card.card_name if card != null else str(cid)
		_deck_list.add_item(label)
	_deck_title.text = "Custom Deck (%d)" % _deck_card_ids.size()
	_update_button_state()

func _update_button_state() -> void:
	_add_button.disabled = _selected_card_def == null
	_remove_button.disabled = _deck_list.get_selected_items().is_empty()

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	back_requested.emit()
