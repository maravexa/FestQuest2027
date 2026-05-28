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

## Deck composition limits enforced by the builder. A legal deck is exactly
## DECK_SIZE cards with at most MAX_ICONS Icons and MAX_MINIONS Minions.
const DECK_SIZE: int = 40
const MAX_ICONS: int = 6
const MAX_MINIONS: int = 20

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
var _deck_name_edit: LineEdit = null
var _deck_count_label: Label = null
var _add_button: Button = null
var _remove_button: Button = null
var _clear_button: Button = null
var _save_button: Button = null
var _saved_decks_dropdown: OptionButton = null
var _load_button: Button = null
var _status_label: Label = null

# State
var _selected_card_def: CardDefinition = null
var _deck_card_ids: Array[StringName] = []
## Deck names backing the saved-decks dropdown, parallel to its items (dropdown index 0
## is the "Load saved deck…" placeholder, so item N maps to _saved_deck_names[N - 1]).
var _saved_deck_names: Array[StringName] = []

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
	# Take ~70% of the right panel height; deck section takes the other ~30%.
	_preview_host.size_flags_stretch_ratio = 7.0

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
	# Pairs with _preview_host's 7.0 ratio to give the card preview ~70% of the
	# right panel height and the deck list ~30%.
	deck_vbox.size_flags_stretch_ratio = 3.0
	deck_vbox.add_theme_constant_override("separation", 6)

	# Editable deck name + live card count. The name field doubles as the old
	# "Custom Deck (N)" label — click it to rename the deck before saving.
	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_theme_constant_override("separation", 6)

	_deck_name_edit = LineEdit.new()
	_deck_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_name_edit.placeholder_text = "Custom Deck"
	_deck_name_edit.select_all_on_focus = true
	_deck_name_edit.add_theme_font_size_override("font_size", 14)
	name_row.add_child(_deck_name_edit)

	_deck_count_label = Label.new()
	_deck_count_label.text = "(0)"
	_deck_count_label.add_theme_font_size_override("font_size", 14)
	_deck_count_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_deck_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_row.add_child(_deck_count_label)

	deck_vbox.add_child(name_row)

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

	_clear_button = Button.new()
	_clear_button.text = "Clear All"
	_clear_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clear_button.disabled = true
	_clear_button.pressed.connect(_on_clear_pressed)
	button_row.add_child(_clear_button)

	deck_vbox.add_child(button_row)

	_save_button = Button.new()
	_save_button.text = "Save Deck"
	_save_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_button.pressed.connect(_on_save_pressed)
	deck_vbox.add_child(_save_button)

	# Load row: a dropdown of previously saved decks + an explicit Load button so a
	# stray dropdown click can't wipe unsaved progress.
	var load_row: HBoxContainer = HBoxContainer.new()
	load_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_row.add_theme_constant_override("separation", 6)

	_saved_decks_dropdown = OptionButton.new()
	_saved_decks_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_saved_decks_dropdown.add_theme_font_size_override("font_size", 12)
	load_row.add_child(_saved_decks_dropdown)

	_load_button = Button.new()
	_load_button.text = "Load"
	_load_button.pressed.connect(_on_load_pressed)
	load_row.add_child(_load_button)

	deck_vbox.add_child(load_row)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.y = 26
	deck_vbox.add_child(_status_label)

	parent.add_child(deck_vbox)

	_refresh_saved_decks_dropdown()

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
	# Total deck size cap.
	if _deck_card_ids.size() >= DECK_SIZE:
		_show_status("Deck is full — %d cards is the limit." % DECK_SIZE, false)
		return
	# Copy limits by rarity: Rare/Exotic are unique (1), Odd up to 3, Common up to 5.
	var max_copies: int = Constants.MAX_COPIES.get(_selected_card_def.rarity, 1)
	var current: int = _count_in_deck(_selected_card_def.id)
	if current >= max_copies:
		var rarity_name: String = Constants.Rarity.keys()[_selected_card_def.rarity].capitalize()
		var copy_word: String = "copy" if max_copies == 1 else "copies"
		_show_status("%s cards are limited to %d %s — '%s' is at the limit." % [
			rarity_name, max_copies, copy_word, _selected_card_def.card_name], false)
		return
	# Class composition caps: at most MAX_ICONS Icons, MAX_MINIONS Minions.
	if _selected_card_def.card_class == Constants.CardClass.ICON \
			and _count_class_in_deck(Constants.CardClass.ICON) >= MAX_ICONS:
		_show_status("A deck can hold at most %d Icons." % MAX_ICONS, false)
		return
	if _selected_card_def.card_class == Constants.CardClass.MINION \
			and _count_class_in_deck(Constants.CardClass.MINION) >= MAX_MINIONS:
		_show_status("A deck can hold at most %d Minions." % MAX_MINIONS, false)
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

func _on_clear_pressed() -> void:
	if _deck_card_ids.is_empty():
		return
	_deck_card_ids.clear()
	_refresh_deck_list()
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

func _refresh_deck_list() -> void:
	_deck_list.clear()
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		var label: String = card.card_name if card != null else str(cid)
		_deck_list.add_item(label)
	# Auto-select the last item so repeated Remove clicks chew through the deck
	# without the user re-selecting after each removal.
	if _deck_list.item_count > 0:
		var last: int = _deck_list.item_count - 1
		_deck_list.select(last)
		_deck_list.ensure_current_is_visible()
	var count: int = _deck_card_ids.size()
	_deck_count_label.text = "(%d/%d  %dI %dM)" % [
		count, DECK_SIZE,
		_count_class_in_deck(Constants.CardClass.ICON),
		_count_class_in_deck(Constants.CardClass.MINION)]
	var at_size: bool = count == DECK_SIZE
	_deck_count_label.add_theme_color_override(
		"font_color", Color("#66CC66") if at_size else Color(0.7, 0.7, 0.8))
	_update_button_state()

func _update_button_state() -> void:
	_add_button.disabled = _selected_card_def == null
	_remove_button.disabled = _deck_list.get_selected_items().is_empty()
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

func _on_load_pressed() -> void:
	var index: int = _saved_decks_dropdown.selected
	if index <= 0 or index > _saved_deck_names.size():
		_show_status("Pick a saved deck from the list first.", false)
		return
	var deck_name: StringName = _saved_deck_names[index - 1]
	var deck: DeckDefinition = DeckMgr.get_deck(deck_name)
	if deck == null:
		_show_status("Could not load '%s'." % deck_name, false)
		return
	_deck_card_ids = deck.card_ids.duplicate()
	_deck_name_edit.text = deck.deck_name
	_refresh_deck_list()
	_show_status("Loaded deck '%s'." % deck.deck_name, true)

func _refresh_saved_decks_dropdown() -> void:
	_saved_decks_dropdown.clear()
	_saved_deck_names.clear()
	_saved_decks_dropdown.add_item("Load saved deck…")
	for deck: DeckDefinition in DeckMgr.get_all_decks():
		_saved_decks_dropdown.add_item(deck.deck_name)
		_saved_deck_names.append(StringName(deck.deck_name))

## Shows a transient status message. ok=true renders green, ok=false renders amber.
func _show_status(message: String, ok: bool) -> void:
	_status_label.text = message
	_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	back_requested.emit()
