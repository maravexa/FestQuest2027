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

## When true, the builder opens on the Shop tab instead of the Deck Builder tab. Set by the
## launcher (e.g. the ProfileBar's Shop button) before add_child() so _ready() honours it.
var start_on_shop_tab: bool = false

## Deck composition limits enforced by the builder. A legal deck is exactly
## DECK_SIZE cards with at most MAX_ICONS Icons and MAX_MINIONS Minions.
const DECK_SIZE: int = 40
const MAX_ICONS: int = 6
const MAX_MINIONS: int = 20

## The two top-row tabs. Deck Builder edits the player's custom deck (unlocked cards);
## Shop buys/sells cards (all cards). Both share the card browser + preview pane.
enum Tab { DECK_BUILDER, SHOP }

## Buying costs 100% of a card's cost; selling refunds SHOP_SELL_RATIO of it.
const SHOP_SELL_RATIO: float = 0.3

# UI references
var _top_bar: HBoxContainer = null
var _deck_tab_button: Button = null
var _shop_tab_button: Button = null
var _count_label: Label = null
var _doubloon_label: Label = null
var _back_button: Button = null
var _main_content: HBoxContainer = null
var _card_browser: CardBrowserController = null
var _right_panel: PanelContainer = null
var _preview_host: Control = null
var _preview_empty_label: Label = null
var _card_preview: CardDetailCreaturePanel = null
var _preview_info_label: Label = null  # Cost + owned count for the selected card
# Lower-right swappable sections: deck editor (Deck Builder tab) vs Buy/Sell (Shop tab)
var _deck_section: VBoxContainer = null
var _shop_section: VBoxContainer = null
var _shop_info_label: Label = null
var _buy_button: Button = null
var _sell_button: Button = null
var _shop_status_label: Label = null
var _deck_list: ItemList = null
var _deck_name_edit: LineEdit = null
var _deck_count_label: Label = null
var _add_button: Button = null
var _remove_button: Button = null
var _clear_button: Button = null
var _save_button: Button = null
var _saved_decks_dropdown: OptionButton = null
var _load_button: Button = null
var _set_active_button: Button = null
var _status_label: Label = null

# State
var _active_tab: Tab = Tab.DECK_BUILDER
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

	# Tab buttons: "Deck Builder" (the original view) and "Shop" floats to its right.
	_deck_tab_button = _make_tab_button("Deck Builder")
	_deck_tab_button.pressed.connect(_set_active_tab.bind(Tab.DECK_BUILDER))
	_top_bar.add_child(_deck_tab_button)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_count_label)

	_shop_tab_button = _make_tab_button("Shop")
	_shop_tab_button.pressed.connect(_set_active_tab.bind(Tab.SHOP))
	_top_bar.add_child(_shop_tab_button)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_child(spacer)

	# Live doubloon total, golden-yellow, just left of the Back button.
	_doubloon_label = Label.new()
	_doubloon_label.add_theme_font_size_override("font_size", 18)
	_doubloon_label.add_theme_color_override("font_color", Color("#FFD24A"))
	_doubloon_label.add_theme_constant_override("outline_size", 2)
	_doubloon_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_doubloon_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_doubloon_label)
	_refresh_doubloon_label()
	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)

	_back_button = Button.new()
	_back_button.text = "Back"
	MenuStyle.style_menu_button(_back_button, 16, 100, 36)
	_back_button.pressed.connect(_on_back_pressed)
	_top_bar.add_child(_back_button)

	var right_margin: Control = Control.new()
	right_margin.custom_minimum_size.x = 12
	_top_bar.add_child(right_margin)

	parent.add_child(_top_bar)

func _on_doubloons_changed(_new_amount: int) -> void:
	_refresh_doubloon_label()

func _refresh_doubloon_label() -> void:
	if _doubloon_label != null:
		_doubloon_label.text = "Doubloons: %d" % CurrencyMgr.get_doubloons_raw()

## Builds a top-row tab button. Active/inactive emphasis is applied in _set_active_tab.
func _make_tab_button(label: String) -> Button:
	var button: Button = Button.new()
	button.text = label
	MenuStyle.style_menu_button(button, 18, 0, 36)
	return button

## Switches the active tab: swaps the lower-right section (deck editor vs Buy/Sell) and
## emphasizes the selected tab button. The card browser + preview pane are shared.
func _set_active_tab(tab: Tab) -> void:
	_active_tab = tab
	var is_deck: bool = tab == Tab.DECK_BUILDER
	if _deck_section != null:
		_deck_section.visible = is_deck
	if _shop_section != null:
		_shop_section.visible = not is_deck
	_deck_tab_button.modulate = Color.WHITE if is_deck else Color(0.5, 0.5, 0.55)
	_shop_tab_button.modulate = Color.WHITE if not is_deck else Color(0.5, 0.5, 0.55)
	# Deck Builder shows only owned cards; Shop shows the full catalogue.
	if _card_browser != null:
		_card_browser.set_owned_only(is_deck)
	_refresh_preview_info()
	if not is_deck:
		_refresh_shop_info()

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

	# Lower-right host holds both swappable sections; only the active tab's is visible.
	# Pairs with _preview_host's 7.0 ratio to give the preview ~70% of the panel height.
	var lower_host: VBoxContainer = VBoxContainer.new()
	lower_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lower_host.size_flags_stretch_ratio = 3.0
	lower_host.add_theme_constant_override("separation", 6)
	split.add_child(lower_host)

	_setup_deck_section(lower_host)
	_setup_shop_section(lower_host)

	_main_content.add_child(_right_panel)

	# Start on the Shop tab when launched from the Shop button, otherwise Deck Builder.
	_set_active_tab(Tab.SHOP if start_on_shop_tab else Tab.DECK_BUILDER)

func _setup_preview_section(parent: VSplitContainer) -> void:
	# Wrapper takes ~70% of the right-panel height (deck/shop section gets the rest)
	# and stacks the card preview above a cost/owned-count info bar.
	var preview_vbox: VBoxContainer = VBoxContainer.new()
	preview_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_vbox.size_flags_stretch_ratio = 7.0
	preview_vbox.add_theme_constant_override("separation", 4)

	_preview_host = Control.new()
	_preview_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_host.size_flags_vertical = Control.SIZE_EXPAND_FILL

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

	preview_vbox.add_child(_preview_host)

	# Cost + owned-count readout under the card preview.
	_preview_info_label = Label.new()
	_preview_info_label.add_theme_font_size_override("font_size", 14)
	_preview_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_info_label.custom_minimum_size.y = 22
	preview_vbox.add_child(_preview_info_label)

	parent.add_child(preview_vbox)
	_refresh_preview_info()

func _setup_deck_section(parent: VBoxContainer) -> void:
	var deck_vbox: VBoxContainer = VBoxContainer.new()
	deck_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deck_vbox.add_theme_constant_override("separation", 6)
	_deck_section = deck_vbox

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
	# Clear All wipes the whole deck — color it red so it reads as destructive and
	# is harder to misclick as a routine Add/Remove action.
	var clear_normal: StyleBoxFlat = StyleBoxFlat.new()
	clear_normal.bg_color = Color("#A02323")
	clear_normal.set_corner_radius_all(4)
	clear_normal.set_content_margin_all(4)
	var clear_hover: StyleBoxFlat = clear_normal.duplicate()
	clear_hover.bg_color = Color("#C62F2F")
	var clear_pressed: StyleBoxFlat = clear_normal.duplicate()
	clear_pressed.bg_color = Color("#7A1A1A")
	var clear_disabled: StyleBoxFlat = clear_normal.duplicate()
	clear_disabled.bg_color = Color("#5A2A2A")
	_clear_button.add_theme_stylebox_override("normal", clear_normal)
	_clear_button.add_theme_stylebox_override("hover", clear_hover)
	_clear_button.add_theme_stylebox_override("pressed", clear_pressed)
	_clear_button.add_theme_stylebox_override("disabled", clear_disabled)
	_clear_button.add_theme_color_override("font_color", Color.WHITE)
	_clear_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_clear_button.add_theme_color_override("font_pressed_color", Color.WHITE)
	_clear_button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))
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

	# Mark the deck selected in the dropdown as the active deck — the one Campaign
	# matches play with. The active deck is flagged with "★ Active" in the dropdown.
	_set_active_button = Button.new()
	_set_active_button.text = "Set as Active Deck"
	_set_active_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_active_button.pressed.connect(_on_set_active_pressed)
	deck_vbox.add_child(_set_active_button)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.y = 26
	deck_vbox.add_child(_status_label)

	parent.add_child(deck_vbox)

	_refresh_saved_decks_dropdown()

## Builds the Shop tab's lower-right section: the same preview pane as the Deck Builder,
## but with Buy / Sell controls in place of the deck editor list.
func _setup_shop_section(parent: VBoxContainer) -> void:
	var shop_vbox: VBoxContainer = VBoxContainer.new()
	shop_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_vbox.add_theme_constant_override("separation", 6)
	_shop_section = shop_vbox

	var header: Label = Label.new()
	header.text = "Shop"
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color.WHITE)
	shop_vbox.add_child(header)

	# Price + ownership readout for the selected card.
	_shop_info_label = Label.new()
	_shop_info_label.add_theme_font_size_override("font_size", 13)
	_shop_info_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	_shop_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shop_info_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_vbox.add_child(_shop_info_label)

	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("separation", 6)

	_buy_button = Button.new()
	_buy_button.text = "Buy"
	_buy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buy_button.disabled = true
	_buy_button.pressed.connect(_on_buy_pressed)
	button_row.add_child(_buy_button)

	_sell_button = Button.new()
	_sell_button.text = "Sell"
	_sell_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sell_button.disabled = true
	_sell_button.pressed.connect(_on_sell_pressed)
	button_row.add_child(_sell_button)

	shop_vbox.add_child(button_row)

	_shop_status_label = Label.new()
	_shop_status_label.add_theme_font_size_override("font_size", 11)
	_shop_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shop_status_label.custom_minimum_size.y = 26
	shop_vbox.add_child(_shop_status_label)

	parent.add_child(shop_vbox)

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
	_refresh_preview_info()
	_refresh_shop_info()

## Updates the cost + owned-count readout beneath the card preview for the selection.
func _refresh_preview_info() -> void:
	if _preview_info_label == null:
		return
	if _selected_card_def == null:
		_preview_info_label.text = ""
		return
	var owned: int = CardCollectionMgr.get_owned_count(_selected_card_def.id)
	_preview_info_label.text = "Cost: %d   •   Owned: %d" % [
		_selected_card_def.get_doubloon_cost(), owned]
	_preview_info_label.add_theme_color_override("font_color", Color("#FFD24A"))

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
	# Ownership cap: you can only stack as many copies as you actually own.
	var owned: int = CardCollectionMgr.get_owned_count(_selected_card_def.id)
	if current >= owned:
		if owned == 0:
			_show_status("You don't own '%s' — buy it from the Shop first." % _selected_card_def.card_name, false)
		else:
			var owned_word: String = "copy" if owned == 1 else "copies"
			_show_status("You only own %d %s of '%s'." % [owned, owned_word, _selected_card_def.card_name], false)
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

## Updates the Shop tab's price/ownership readout and Buy/Sell button enablement for
## the currently selected card. Safe to call regardless of the active tab.
func _refresh_shop_info() -> void:
	if _shop_info_label == null:
		return
	if _selected_card_def == null:
		_shop_info_label.text = "Select a card to buy or sell."
		_buy_button.disabled = true
		_sell_button.disabled = true
		return
	var owned: int = CardCollectionMgr.get_owned_count(_selected_card_def.id)
	_shop_info_label.text = "%s\nBuy: %d  •  Sell: %d  •  Owned: %d" % [
		_selected_card_def.card_name,
		_card_buy_price(_selected_card_def),
		_card_sell_price(_selected_card_def),
		owned]
	_buy_button.disabled = false
	_sell_button.disabled = owned <= 0

func _on_buy_pressed() -> void:
	if _selected_card_def == null:
		return
	var price: int = _card_buy_price(_selected_card_def)
	if not CurrencyMgr.spend_doubloons(price):
		_show_shop_status("Not enough doubloons — '%s' costs %d." % [
			_selected_card_def.card_name, price], false)
		return
	CardCollectionMgr.add_card(_selected_card_def.id, "shop")
	_refresh_shop_info()
	_refresh_preview_info()
	_show_shop_status("Bought '%s' for %d doubloons." % [
		_selected_card_def.card_name, price], true)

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
	_refresh_preview_info()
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
