extends PanelContainer
## Elements supplies data and actions to the same shell and virtualized browsers as core TCG.
signal closed
const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
var _detail_art_subscription := 0

func _exit_tree() -> void:
	_autosave_deck()
	ArtworkService.shared().cancel(_detail_art_subscription)

const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const SettingsEditor = preload("res://mods/iconic_elements/scripts/card_settings_editor.gd")
const FactionEditor = preload("res://mods/iconic_elements/scripts/faction_settings_editor.gd")
const DeckCode = preload("res://mods/iconic_elements/scripts/deck_code.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const FactionTheme = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const ElementHeader = preload("res://mods/iconic_elements/scripts/deck_header.gd")
const Shell = preload("res://icons_tcg/ui/deck_shop_shell.gd")
const FilterChips = preload("res://shared/ui/filter_chip_layout.gd")
const HandTile = preload("res://mods/iconic_elements/scripts/hand_card.gd")
const FieldTile = preload("res://mods/iconic_elements/scripts/card_view.gd")
const StackedTile = preload("res://mods/iconic_elements/scripts/stacked_card.gd")
const MenuTile = preload("res://mods/iconic_elements/scripts/menu_card_view.gd")
const ShopTile = preload("res://mods/iconic_elements/scripts/shop_card.gd")
const ElementsPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
const TYPE_LABELS := ["CREATURES", "WEAPONS", "SHIELDS", "SPELLS", "PERMANENTS"]
const TYPE_KEYS := ["creature", "weapon", "shield", "spell", "permanent"]
const ELEMENT_FILTER_HEIGHT := 60
const BUY_COLOR := Color("#2E8B2E")
const SELL_COLOR := Color("#A02323")
var currency_id := Collection.CURRENCY_ID
var supports_upgrades := true
var allow_rule_editing := true
var allow_portrait_editing := true
var mark_choices:Array = range(1,13)
var type_keys:Array = TYPE_KEYS
var type_labels:Array = TYPE_LABELS
var catalog
var service
var shop_mode := false
var working_deck: Dictionary = {}
var selected_id := ""
var card_ids: Array[String] = []
var _shell
var _filter_accordion: Node
var _inventory_browser: CardBrowserController
var _deck_browser: CardBrowserController
var _identity
var _name_edit: LineEdit
var _deck_picker: DeckPickerButton
var _deck_records: Array[Dictionary] = []
var _count: Label
var _inventory_title: Label
var _inventory_count: Label
var _owned: Label
var _buy: PanelContainer
var _sell: PanelContainer
var _buy_cost: Label
var _sell_cost: Label
var _upgrade_tab: Button
var _upgrade_label: Label
var _shop_upgrade_scope := false
var _buy_tab: Button
var _sell_tab: Button
var _upgrade: PanelContainer
var _upgrade_cost: Label
var _ownership := "all"
var _ownership_buttons: Dictionary = {}
var _stacked_button: Button
var _code_edit: LineEdit
var _save: Button
var _status: Label
var _shop_status: Label
var _stat_filter: OptionButton
var _stat_min: SpinBox
var _stat_max: SpinBox
var _search: LineEdit
var _type_buttons: Array[Button] = []
var _element_buttons: Array[Button] = []
var _group_button: Button
var _upgraded_button: Button
var _all_shop_cards_button: Button
var _type := ""
var _element := -1
var _upgraded_only := false
var _show_all_shop_cards := false
var _shop_buy_scope := true
var _deck_section: VBoxContainer
var _shop_section: VBoxContainer
var _config_popup: Control
var _header_picture: TextureRect
var _header_name: Label
var _controls: VBoxContainer
var _detail: CardDetailCreaturePanel
var _edit_button: ShopEditorToggle
var _preview: Control
var _mod_editor: Control
var _dirty := false
var _core_deck_id := ""
var _profile_scope := ""
var _bar: ProfileBar
var _definitions: Dictionary = {}
var _detail_presentation_key := ""

func configure(source_catalog, is_shop: bool = false, supplied_service = null) -> void:
	catalog = source_catalog
	if not "gear" in type_keys and catalog.cards.values().any(func(card:Dictionary)->bool:return card.get("kind","")=="gear"):
		type_keys=type_keys.duplicate();type_keys.append("gear")
		type_labels=type_labels.duplicate();type_labels.append("GEAR")
	if catalog.has_method("load_deck_customizations"):catalog.load_deck_customizations()
	shop_mode = is_shop
	_ownership = "all" if is_shop else "owned"
	service = supplied_service
	if service == null:
		service = Collection.new()
		service.configure(catalog)
	working_deck = service.active_deck()
	_profile_scope = ProfileMgr.get_profile_dir()
	_rebuild_definitions()

func _rebuild_definitions() -> void:
	_definitions = service.menu_definition_snapshot()

func _definition(id:String)->CardDefinition:
	if not _definitions.has(id):_definitions[id]=service.card_definition(id,false,true)
	return _definitions[id]

func _ready() -> void:
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,closed.emit)
	await gate.painted()
	if not is_inside_tree() or is_queued_for_deletion():return
	DevTools.button_visible_changed.connect(func(_v):_update_actions())
	DevTools.deck_editor_enabled_changed.connect(func(_v):_update_actions())
	DevTools.card_editor_enabled_changed.connect(func(_v):_update_actions())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_shell = Shell.new()
	add_child(_shell)
	_shell.set_responsive_catalogue_enabled(true)
	_build_inventory()
	await _build_filters()
	if not is_inside_tree() or is_queued_for_deletion(): return
	var phase_started := Time.get_ticks_usec()
	_build_controls()
	if not await FrameWorkBudget.checkpoint(self, phase_started): return
	phase_started = Time.get_ticks_usec()
	_build_deck_section()
	if not await FrameWorkBudget.checkpoint(self, phase_started): return
	phase_started = Time.get_ticks_usec()
	_build_shop_section()
	if not await FrameWorkBudget.checkpoint(self, phase_started): return
	_shell.detail_wrap.expansion_changed.connect(func(expanded: bool) -> void:
		if _deck_browser != null:
			_deck_browser.set_target_columns(8 if expanded else 4, 2.0 if expanded else 1.0))
	phase_started = Time.get_ticks_usec()
	_bar = _make_profile_bar()
	_bar.exit_action = _request_close
	_bar.escape_enabled = false
	_bar.game_context = DevCheats.Game.ICONIC_ELEMENTS
	_bar.shop_navigation_enabled = false
	_bar.deck_button_action = _switch_mode.bind(false)
	_bar.shop_button_action = _switch_mode.bind(true)
	add_child(_bar)
	if not await FrameWorkBudget.checkpoint(self, phase_started): return
	CurrencyMgr.currency_changed.connect(func(currency_id: String, _value: int) -> void:
		if currency_id == self.currency_id: _update_actions())
	ProfileMgr.profile_switched.connect(func(_id: String, _username: String) -> void: _profile_changed())
	ProfileMgr.profile_created.connect(func(_id: String) -> void: _profile_changed())
	ProfileMgr.profile_deleted.connect(func() -> void: _profile_changed())
	DevTools.button_visible_changed.connect(_on_dev_tools_changed)
	DevTools.deck_editor_enabled_changed.connect(_on_dev_tools_changed)
	DevTools.card_editor_enabled_changed.connect(_on_dev_tools_changed)
	_inventory_browser.begin_update()
	if _deck_browser != null:
		_deck_browser.begin_update()
	_load_working_deck(working_deck, false)
	_restore_draft()
	await _prime_visible_definitions()
	if not is_inside_tree() or is_queued_for_deletion(): return
	_switch_mode(shop_mode)
	_inventory_browser.end_update()
	if _deck_browser != null:
		_deck_browser.end_update()
	if not service.error.is_empty():
		_status.text = service.error
	gate.finish()

func _browser(parent: Node, deck: bool = false) -> CardBrowserController:
	var browser: CardBrowserController = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	browser.set_card_source([])
	browser.set_builtin_filters_enabled(false)
	browser.set_filter_bar_visible(false)
	browser.set_count_label_visible(false)
	browser.set_owns_hover_preview(false)
	browser.tile_factory = func() -> HandCard: return MenuTile.create(shop_mode and not deck, browser.is_stacked())
	browser.set_presentation_provider(func(card: CardDefinition) -> Variant:
		return Adapter.presentation(catalog.cards.get(str(card.id), {}), false))
	browser.copy_count_provider = func(card: CardDefinition) -> int:
		return working_deck.cards.count(str(card.id)) if deck else maxi(1, service.owned_count(str(card.id)))
	# Deck building always exposes physical copies. The Bazaar starts with one tile per identity.
	browser.set_grouped(false if deck else shop_mode)
	# Both inventories sort by element; physical-copy grouping remains an independent setting.
	browser.set_sort("guild")
	browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	browser.card_selected.connect(func(card: CardDefinition) -> void:
		_select_card(str(card.id))
		if _deck_browser != null:
			_inventory_browser.set_selection_active(not deck)
			_deck_browser.set_selection_active(deck))
	browser.card_right_clicked.connect(func(card: CardDefinition) -> void:
		_show_card_preview(card))
	parent.add_child(browser)
	if deck:
		browser.set_target_columns(4)
	else:
		# Catalogue cards keep readable internal bands at small widths by shedding columns. The
		# current-deck pane retains its exact four/eight-column analysis contract above.
		browser.set_responsive_target_columns(4, 168.0)
	return browser

func _build_inventory() -> void:
	var header := HBoxContainer.new()
	_shell.inventory_column.add_child(header)
	_inventory_title = Style.label(header, "Inventory", 16)
	_inventory_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inventory_count = Style.label(header, "", 14, Style.MUTED)
	_inventory_browser = _browser(_shell.inventory_column)
	_inventory_browser.card_double_clicked.connect(func(card: CardDefinition) -> void:
		_select_card(str(card.id))
		if shop_mode:
			if _shop_upgrade_scope:
				_upgrade_selected()
			elif _shop_buy_scope:
				_buy_selected()
			else:
				_sell_requested()
		else:
			_add_selected())
	_inventory_browser.grid_refreshed.connect(func(count: int) -> void:
		var shown_count := _inventory_browser._slots.size() if shop_mode and not _shop_buy_scope else count
		_inventory_count.text = "(%d cards)" % shown_count)

func _build_filters() -> void:
	_filter_accordion=preload("res://shared/ui/design/filter_accordion.gd").new()
	add_child(_filter_accordion)
	var column := Style.column(_shell.filter_scroll, 10)
	_search = LineEdit.new()
	_search.context_menu_enabled = false
	_search.placeholder_text = "Search cards…"
	_search.add_theme_font_size_override("font_size", 16)
	_search.custom_minimum_size.y = 36
	_search.text_changed.connect(func(_text: String) -> void: _filter_cards())
	column.add_child(_search)
	var elements: Array = FilterChips.create_section(column, "Elements", func() -> void: set_filter("element", -1), 3)
	var element_grid: GridContainer = elements[1]
	# Chroma is neutral; the twelve elements keep a three-by-four layout.
	var neutral_row := HBoxContainer.new()
	var element_section := element_grid.get_parent()
	element_section.add_child(neutral_row)
	element_section.move_child(neutral_row, element_grid.get_index())
	var filter_started := Time.get_ticks_usec()
	for element: int in range(13):
		var button := FilterChips.create_button(neutral_row if element == 0 else element_grid, "CHROMA" if element == 0 else "", set_filter.bind("element", element))
		button.icon = Adapter.pip_texture(element)
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if element == 0 else HORIZONTAL_ALIGNMENT_CENTER
		if element == 0:
			button.add_theme_font_size_override("font_size", 20)
		button.custom_minimum_size.y = UITouch.button_height(ELEMENT_FILTER_HEIGHT)
		button.add_theme_constant_override("icon_max_width", 40)
		button.tooltip_text = Catalog.ELEMENTS[element]
		FilterChips.tint(button, Adapter.element_text_color(element))
		_element_buttons.append(button)
		FrameWorkBudget.charge(filter_started)
		if FrameWorkBudget.remaining_us() == 0:
			await get_tree().process_frame
			if not is_inside_tree() or is_queued_for_deletion(): return
		filter_started = Time.get_ticks_usec()
	var types: Array = FilterChips.create_section(column, "Types", func() -> void: set_filter("kind", ""), 2)
	var type_grid: GridContainer = types[1]
	for index: int in type_keys.size():
		_type_buttons.append(FilterChips.create_button(type_grid, type_labels[index], set_filter.bind("kind", type_keys[index])))
	if not await FrameWorkBudget.checkpoint(self, filter_started): return
	filter_started = Time.get_ticks_usec()
	var stat_section := VBoxContainer.new()
	column.add_child(stat_section)
	Style.label(stat_section, "Stats", 18, Style.MUTED)
	_stat_filter = ThemedDropdown.new()
	for label: String in ["ALL STATS", "QUANTA COST", "ATTACK", "HEALTH", "SHIELD BLOCK", "ABILITY COST"]:
		_stat_filter.add_item(label)
	_stat_filter.fit_to_longest_item = false
	_stat_filter.custom_minimum_size.y = 36
	_stat_filter.add_theme_font_size_override("font_size", 14)
	stat_section.add_child(_stat_filter)
	var range_row := HBoxContainer.new()
	range_row.add_theme_constant_override("separation", 4)
	stat_section.add_child(range_row)
	_stat_min = SpinBox.new()
	_stat_max = SpinBox.new()
	for input: SpinBox in [_stat_min, _stat_max]:
		input.min_value = -99
		input.max_value = 99
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.custom_minimum_size = Vector2(0, 32)
		input.get_line_edit().context_menu_enabled = false
		input.get_line_edit().add_theme_font_size_override("font_size", 14)
		range_row.add_child(input)
	_stat_min.value = -99
	_stat_max.value = 99
	for input: SpinBox in [_stat_min, _stat_max]:
		input.editable = false
		input.value_changed.connect(func(_value: float) -> void: _filter_cards())
	_stat_filter.item_selected.connect(func(_index: int) -> void:
		_stat_min.editable = _stat_filter.selected > 0
		_stat_max.editable = _stat_filter.selected > 0
		_filter_cards())
	if not await FrameWorkBudget.checkpoint(self, filter_started): return
	filter_started = Time.get_ticks_usec()
	var ownership := VBoxContainer.new()
	column.add_child(ownership)
	for key in ["all", "owned", "not_owned"]:
		var label: String = {"all": "ALL OWNERSHIP", "owned": "OWNED", "not_owned": "NOT OWNED"}[key]
		_ownership_buttons[key] = FilterChips.create_button(ownership, label, func() -> void:
			_ownership = key
			_filter_cards())
	_stacked_button = FilterChips.create_button(ownership, "STACKED", func() -> void:
		_set_stacked(not _inventory_browser.is_stacked())
		FilterChips.set_active(_stacked_button, _inventory_browser.is_stacked()))
	_stacked_button.tooltip_text = "Overlap rows while keeping every card name visible. Does not change copy counts."
	if not await FrameWorkBudget.checkpoint(self, filter_started): return
	filter_started = Time.get_ticks_usec()
	var display_section := VBoxContainer.new()
	column.add_child(display_section)
	var toggles := GridContainer.new()
	display_section.add_child(toggles)
	_group_button = FilterChips.create_button(toggles, "GROUP", func() -> void:
		_inventory_browser.set_grouped(not _inventory_browser.is_grouped())
		FilterChips.set_active(_group_button, _inventory_browser.is_grouped()))
	_group_button.tooltip_text = "Group identical copies"
	FilterChips.set_active(_group_button, true)
	_upgraded_button = FilterChips.create_button(toggles, "UPGRADED", func() -> void:
		_upgraded_only = not _upgraded_only
		FilterChips.set_active(_upgraded_button, _upgraded_only)
		_filter_cards())
	_upgraded_button.tooltip_text = "Show only upgraded cards"
	_all_shop_cards_button = Button.new()
	_all_shop_cards_button.text = "ALL CARDS"
	_all_shop_cards_button.tooltip_text = "Dev Tools: show every Original card. Cards outside normal Bazaar offers remain unavailable to buy."
	MenuStyle.style_menu_button(_all_shop_cards_button, 12, 0, 34)
	MenuStyle.style_dev_tool_button(_all_shop_cards_button)
	_all_shop_cards_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_all_shop_cards_button.pressed.connect(func() -> void:
		_show_all_shop_cards = not _show_all_shop_cards
		FilterChips.set_active(_all_shop_cards_button, _show_all_shop_cards)
		_filter_cards())
	toggles.add_child(_all_shop_cards_button)
	preload("res://shared/ui/design/filter_grid.gd").attach(toggles,12,_inventory_browser._sort_row)
	for button in [_group_button,_upgraded_button]:
		preload("res://shared/ui/design/filter_choice.gd").apply(button,button==_group_button,Color(0.45,0.45,0.6))
	preload("res://shared/ui/design/filter_choice.gd").apply(_all_shop_cards_button,false,Color("#ff8800"))
	for grid in [element_grid,type_grid]:
		preload("res://shared/ui/design/filter_grid.gd").attach(grid)
		for button in grid.get_children():preload("res://shared/ui/design/filter_grid.gd").chip(button)
	_filter_accordion.add_section(element_section,"Elements",_accordion_summary.bind("Elements"),elements[0])
	_filter_accordion.add_section(type_grid.get_parent(),"Types",_accordion_summary.bind("Types"),types[0])
	_filter_accordion.add_section(stat_section,"Stats",_accordion_summary.bind("Stats"))
	_filter_accordion.add_section(ownership,"Ownership",_accordion_summary.bind("Ownership"))
	_filter_accordion.add_section(display_section,"Display",_accordion_summary.bind("Display"))
	_group_button.pressed.connect(_filter_accordion.refresh)
	_stacked_button.pressed.connect(_filter_accordion.refresh)
	_filter_accordion.mount.call_deferred()

func _accordion_summary(section: String) -> String:
	match section:
		"Elements":return "All elements" if _element<0 else str(Catalog.ELEMENTS[_element])
		"Types":return "All types" if _type.is_empty() else _type.capitalize()
		"Stats":return "All stats" if _stat_filter.selected==0 else "%s: %d–%d"%[_stat_filter.get_item_text(_stat_filter.selected),_stat_min.value,_stat_max.value]
		"Ownership":return _ownership.replace("_"," ").capitalize()+(" · stacked" if _inventory_browser.is_stacked() else "")
		"Display":return ("Grouped" if _inventory_browser.is_grouped() else "Every copy")+(" · upgraded" if _upgraded_only else "")+(" · all shop cards" if _show_all_shop_cards else "")
	return "All"

func _build_controls() -> void:
	_controls = Style.column(_shell.controls_host, 8)
	_name_edit = LineEdit.new()
	_name_edit.context_menu_enabled = false
	_name_edit.placeholder_text = "Custom Deck"
	_name_edit.add_theme_font_size_override("font_size", 16)
	_name_edit.text_changed.connect(func(value: String) -> void:
		working_deck.name = value
		_dirty = true
		_update_actions())
	_controls.add_child(_name_edit)
	_save = _control_button("Save Deck", _save_deck)
	_control_button("Rename Deck", _rename_deck)
	_control_button("Choose Saved Deck", _open_saved_config)
	_control_button("New Deck", _new_deck)
	var clear := _control_button("Clear All", func() -> void:
		working_deck.cards.clear()
		working_deck.portrait_card_id = ""
		_dirty = true
		_refresh_deck())
	MenuStyle.apply_button_palette(clear, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	_control_button("Add Selected Card", _add_selected)
	_control_button("Remove Selected Card", _remove_selected)
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "Paste Elements deck code"
	_code_edit.tooltip_text = "Wiki/Flash card codes or compact Original codes. Wiki codes keep the selected mark."
	_controls.add_child(_code_edit)
	_control_button("Import Deck Code", _import_code)
	_control_button("Copy Deck Code", func() -> void:
		_copy_code())

func _control_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 18, 0, 48)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.pressed.connect(func() -> void:
		if text != "Choose Saved Deck": _close_deck_config()
		action.call())
	_controls.add_child(button)
	return button

func _build_deck_section() -> void:
	_deck_section = Style.column(_shell.detail_column, 4)
	_deck_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status = Style.label(_deck_section, "", 12, Style.MUTED)
	_status.custom_minimum_size.y = 26
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not shop_mode:
		_ensure_deck_content()

var _pinned_deck_header: Button

func _ensure_deck_content() -> void:
	if _deck_browser != null:
		return
	var header_panel = preload("res://shared/ui/unified_deck_bar.gd").new()
	_pinned_deck_header=header_panel
	header_panel.pressed.connect(_open_deck_config)
	_deck_section.add_child(header_panel)
	_deck_picker = DeckPickerButton.new()
	_deck_picker.custom_minimum_size.y = 64
	_deck_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_picker.catalog_label = "EtG"
	_deck_picker.catalog_filters_visible = false
	_deck_picker.item_selected.connect(_player_deck_selected)
	_shell.controls_host.add_child(_deck_picker)
	_deck_picker.hide()
	_identity = ElementHeader.new()
	_identity.portrait_size = 96
	_identity.mark_selected.connect(_change_mark)
	_identity.portrait_selected.connect(_change_portrait)
	_shell.controls_host.add_child(_identity)
	_identity.hide()
	_deck_browser = _browser(_deck_section, true)
	_inventory_browser.resized.connect(_deck_browser._relayout_grid)
	_deck_browser.set_stacked(_inventory_browser.is_stacked())
	_deck_browser.card_double_clicked.connect(func(card: CardDefinition) -> void: _remove_card(str(card.id)))
	var count_panel := PanelContainer.new()
	var count_style := StyleBoxFlat.new()
	count_style.bg_color = Color(0, 0, 0, 0.65)
	count_style.set_content_margin_all(8)
	count_panel.add_theme_stylebox_override("panel", count_style)
	_deck_section.add_child(count_panel)
	_count = Style.label(count_panel, "", 22, Style.MUTED)
	_count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deck_section.move_child(_status, _deck_section.get_child_count() - 1)

func _build_shop_section() -> void:
	_shop_section = Style.column(_shell.detail_column, 8)
	_shop_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_shop_section.add_child(tabs)
	_buy_tab = _shop_scope_tab(tabs, "BUY", true)
	_sell_tab = _shop_scope_tab(tabs, "SELL", false)
	_upgrade_tab = Button.new()
	_upgrade_tab.text = "UPGRADE"
	_upgrade_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.style_menu_button_colored(_upgrade_tab, Color("d87a21"), 18, 0, 42)
	_upgrade_tab.pressed.connect(_set_upgrade_scope)
	tabs.add_child(_upgrade_tab)
	var preview_wrap := Control.new()
	preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_section.add_child(preview_wrap)
	var aspect := AspectRatioContainer.new()
	aspect.ratio = 5.0 / 7.0
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_wrap.add_child(aspect)
	_detail = Detail.new()
	_detail.defer_artwork = true
	aspect.add_child(_detail)
	_edit_button = ShopEditorToggle.new()
	_edit_button.pressed.connect(_open_card_editor)
	preview_wrap.add_child(_edit_button)
	var position_gear := func() -> void:
		_edit_button.position = aspect.position + _detail.position + Vector2(_detail.size.x - _edit_button.size.x - 8, 8)
	_detail.resized.connect(position_gear)
	preview_wrap.resized.connect(position_gear)
	_edit_button.resized.connect(position_gear)
	_owned = Style.label(_shop_section, "Owned: 0", 16)
	_owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	_shop_section.add_child(buttons)
	var buy: Array = Shell.make_shop_action("BUY", BUY_COLOR, _buy_selected, CurrencyMgr.get_currency_definition(Collection.CURRENCY_ID))
	_buy = buy[0]
	_buy_cost = buy[1]
	buttons.add_child(_buy)
	var sell: Array = Shell.make_shop_action("SELL", SELL_COLOR, _sell_requested,
		CurrencyMgr.get_currency_definition(Collection.CURRENCY_ID), _explain_sell_unavailable)
	_sell = sell[0]
	_sell_cost = sell[1]
	buttons.add_child(_sell)
	var upgrade: Array = Shell.make_shop_action("UPGRADE", Color("d87a21"), _upgrade_selected, CurrencyMgr.get_currency_definition(Collection.CURRENCY_ID))
	_upgrade = upgrade[0]
	_upgrade_cost = upgrade[1]
	_upgrade_label = _upgrade.get_child(0).get_child(0) as Label
	_upgrade_cost.text = "1,500"
	buttons.add_child(_upgrade)
	_shop_status = Style.label(_shop_section, "", 12, Style.MUTED)
	_shop_status.custom_minimum_size.y = 26
	_shop_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _shop_scope_tab(parent: Control, title: String, buy_scope: bool) -> Button:
	var button := Button.new()
	button.text = title
	button.focus_mode = Control.FOCUS_NONE
	var color := BUY_COLOR if buy_scope else SELL_COLOR
	MenuStyle.style_menu_button_colored(button, color, 18, 0, 42)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_set_shop_scope.bind(buy_scope))
	parent.add_child(button)
	return button

func set_filter(key: String, value: Variant) -> void:
	if key == "kind": _type = str(value)
	if key == "element": _element = int(value)
	_filter_cards()

# Initial model preparation is phased; subsequent filter changes reuse these
# scene-owned definitions and still commit their selection atomically.
func _prime_visible_definitions() -> void:
	var started := Time.get_ticks_usec()
	for id: String in _filtered_card_ids():
		_definition(id)
		FrameWorkBudget.charge(started)
		if FrameWorkBudget.remaining_us() == 0:
			await get_tree().process_frame
			if not is_inside_tree() or is_queued_for_deletion(): return
		started = Time.get_ticks_usec()

func _filtered_card_ids() -> Array[String]:
	var result: Array[String] = []
	var term := _search.text.strip_edges().to_lower()
	var stat_key: String = ["", "cost", "attack", "hp", "block", "cast_cost"][_stat_filter.selected]
	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		# SHOP is an offer catalogue, not the complete library. Upgrade-only,
		# generated, rare and otherwise blocked identities remain available in the
		# collection/deck views but never appear as misleading Bazaar offers.
		if shop_mode:
			if _shop_buy_scope and not _show_all_shop_cards and not service.can_purchase(id):
				continue
			if not _shop_buy_scope and service.owned_count(id) == 0:
				continue
		if _ownership == "owned" and service.owned_count(id) == 0 or _ownership == "not_owned" and service.owned_count(id) > 0:
			continue
		if _upgraded_only and not bool(card.get("upgraded", false)):
			continue
		if not term.is_empty() and not term in (id + " " + str(card.name)).to_lower():
			continue
		if _element >= 0 and int(card.element) != _element:
			continue
		var kind := _filter_kind(card)
		if not kind in type_keys or not _type.is_empty() and kind != _type:
			continue
		if not stat_key.is_empty():
			if stat_key in ["attack", "hp"] and card.kind != "creature" and not (stat_key == "attack" and card.kind == "weapon"):
				continue
			if stat_key == "block" and card.kind != "shield" or stat_key == "cast_cost" and not Adapter.has_cast(card):
				continue
			if int(card.get(stat_key, 0)) < _stat_min.value or int(card.get(stat_key, 0)) > _stat_max.value:
				continue
		result.append(id)
	return result

func _filter_cards() -> void:
	if is_instance_valid(_filter_accordion):_filter_accordion.refresh()
	if _stat_filter == null or _detail == null:
		return
	card_ids = _filtered_card_ids()
	var definitions: Array = []
	for id: String in card_ids: definitions.append(_definition(id))
	for index: int in _type_buttons.size():
		_inventory_browser.set_filter_button_active(_type_buttons[index], _type == type_keys[index])
	for element: int in _element_buttons.size():
		_inventory_browser.set_filter_button_active(_element_buttons[element], _element == element)
	_inventory_browser.set_filter_button_active(_upgraded_button, _upgraded_only)
	for key in _ownership_buttons: FilterChips.set_active(_ownership_buttons[key], _ownership == key)
	_inventory_browser.set_card_source(definitions)
	if selected_id not in card_ids and not card_ids.is_empty():
		_select_card(card_ids[0])

func _select_card(id: String) -> void:
	if not catalog.cards.has(id):
		return
	selected_id = id
	var card: Dictionary = _selected_detail_card()
	# Selection signals can repeat while filters, ownership, currency, or the deck refresh.
	# Keep the action controls live, but avoid rebuilding the unchanged detail tree. The
	# profile theme is part of the visible input because it owns colors and custom marks.
	var presentation_key := JSON.stringify([_profile_scope, card, FactionTheme.load_profile()])
	if presentation_key != _detail_presentation_key:
		_detail_presentation_key = presentation_key
		ArtworkService.shared().cancel(_detail_art_subscription)
		_detail.update_presentation(Adapter.presentation(card, false))
		_detail_art_subscription = ArtworkService.shared().subscribe(Adapter.artwork_reference(card), self,
			_apply_detail_art.bind(presentation_key), 20)
		if _detail_art_subscription < 0:
			get_tree().process_frame.connect(_retry_detail_art, CONNECT_ONE_SHOT)
	_update_actions()

func _selected_detail_card() -> Dictionary:
	var card: Dictionary = catalog.cards.get(selected_id, {})
	if shop_mode and _shop_upgrade_scope and not card.is_empty() and not bool(card.get("upgraded", false)):
		return catalog.cards.get("etg_v_%d" % (int(card.code)+2000),card)
	return card

func _apply_detail_art(texture: Texture2D, key: String) -> void:
	if key == _detail_presentation_key and is_instance_valid(_detail):
		_detail.apply_browser_artwork(texture)

func _retry_detail_art() -> void:
	if _detail_art_subscription < 0 and catalog.cards.has(selected_id):
		_detail_art_subscription = ArtworkService.shared().subscribe(Adapter.artwork_reference(_selected_detail_card()), self,
			_apply_detail_art.bind(_detail_presentation_key), 20)
		if _detail_art_subscription < 0:
			get_tree().process_frame.connect(_retry_detail_art, CONNECT_ONE_SHOT)

func _refresh_picker() -> void:
	if _deck_picker == null or shop_mode:
		return
	_deck_records = service.saved_decks()
	_deck_picker.clear()
	var entries: Array = service.deck_entries()
	for index: int in entries.size():
		_deck_picker.add_item(str(entries[index].label))
		_deck_picker.set_item_deck(index, entries[index].deck)
		for key: String in ["group_key", "group_label", "accent"]:
			_deck_picker.set_item_metadata(index, {key: entries[index][key]})
		if _deck_records[index].id == working_deck.id:
			_deck_picker.select(index)
	if str(working_deck.id).is_empty():
		_deck_picker.text = str(working_deck.name)

func _player_deck_selected(index: int) -> void:
	_confirm_discard(func() -> void:
		if service.set_active_deck(str(_deck_records[index].id)) == OK:
			_load_working_deck(service.active_deck()))

func _load_working_deck(deck: Dictionary, refresh: bool = true) -> void:
	_core_deck_id=""
	working_deck = deck.duplicate(true)
	if not working_deck.is_empty():working_deck.portrait_card_id=str(working_deck.get("portrait_card_id",""))
	if working_deck.is_empty():
		working_deck = {"id": "", "name": "New Elements Deck", "cards": [], "mark": 6, "portrait_card_id": ""}
	_name_edit.text = str(working_deck.name)
	_dirty = false
	if refresh:
		_refresh_picker()
		_refresh_deck()
		_filter_cards()
	var shortfall: String = service.ownership_shortfall_summary(working_deck)
	_status.text = shortfall

func _refresh_deck() -> void:
	if _deck_browser == null or shop_mode:
		return
	_identity.refresh_elements(working_deck, catalog.cards)
	var missing_total := 0
	for count: Variant in service.missing_cards(working_deck).values():
		missing_total += int(count)
	_count.text = "%d cards · 30–60 required" % working_deck.cards.size()
	if not _core_deck_id.is_empty():_count.text="CORE · %s · %d cards"%[_core_deck_id,working_deck.cards.size()]
	_count.add_theme_color_override("font_color", Color("67d47a") if working_deck.cards.size() >= 30 and working_deck.cards.size() <= 60 else Color("e5484d"))
	if is_instance_valid(_pinned_deck_header):
		_pinned_deck_header.display(str(working_deck.name),_identity._portrait.texture,Adapter.element_text_color(int(working_deck.mark)))
	if missing_total > 0 and _core_deck_id.is_empty():
		_count.text += " · %d missing" % missing_total
	var definitions: Array = []
	var counts: Dictionary = Collection.count_cards(working_deck.cards)
	for id: String in counts:
		definitions.append(_definition(id))
	_deck_browser.set_card_source(definitions)
	_update_actions()

func _update_actions() -> void:
	if _buy == null or _save == null:
		return
	if shop_mode:
		var id := selected_id
		_owned.text = "Owned: %d" % service.owned_count(id) if not id.is_empty() else ""
		var price: int = service.card_price(id)
		_buy_cost.text = str(price) if service.can_purchase(id) else "—"
		_sell_cost.text = str(service.sell_price(id))
		_buy.set_meta("enabled", service.can_purchase(id) and CurrencyMgr.get_currency(currency_id) >= price)
		_sell.set_meta("enabled", service.sellable_count(id) > 0)
		Shell.paint_shop_action(_buy, false)
		Shell.paint_shop_action(_sell, false)
		var card: Dictionary = catalog.cards.get(id, {})
		var already := bool(card.get("upgraded", false))
		_upgrade_label.text = "ALREADY UPGRADED" if already else "UPGRADE"
		_upgrade_label.add_theme_font_size_override("font_size", 20 if already else Shell.SHOP_ACTION_FONT_SIZE)
		_upgrade_cost.get_parent().visible = not already
		_upgrade.set_meta("enabled", supports_upgrades and not (card.is_empty() or bool(card.get("upgraded", false)) or bool(card.get("token", false)) or service.owned_count(id) == 0 or not service.level_unlocked(6) or CurrencyMgr.get_currency(currency_id) < Collection.Economy.UPGRADE_COST))
		Shell.paint_shop_action(_upgrade, false)
		_upgrade.tooltip_text = "Upgrade one owned copy. Saved decks replace the converted copy if needed." if service.level_unlocked(6) else "Complete all seven quests to unlock upgrades."
	var structural_error: String = service.validate_deck(working_deck, false) if _core_deck_id.is_empty() else catalog.validate_core_deck(_core_deck_id,working_deck)
	_save.text="Save Core Override" if not _core_deck_id.is_empty() else "Save Deck"
	_save.disabled = not structural_error.is_empty() or (not _core_deck_id.is_empty() and not DevTools.is_dev_tools_enabled())
	_save.tooltip_text = structural_error if not structural_error.is_empty() else service.ownership_shortfall_summary(working_deck)
	if not _core_deck_id.is_empty() and structural_error.is_empty():_save.tooltip_text="Save a profile-local core override; player decks and ownership are unchanged."

func _add_selected() -> void:
	if not _core_deck_id.is_empty():
		if not DevTools.is_dev_tools_enabled() or selected_id.is_empty() or working_deck.cards.size()>=256:return
		working_deck.cards.append(selected_id);_dirty=true;_refresh_deck();return
	if selected_id.is_empty() or working_deck.cards.count(selected_id) >= service.owned_count(selected_id) or working_deck.cards.size() >= Collection.MAX_CARDS:
		return
	var proposed: Array = working_deck.cards.duplicate()
	proposed.append(selected_id)
	var reason := Collection.Rules.validate_cards(catalog.cards, proposed, false)
	if not reason.is_empty():
		_status.text = reason
		return
	working_deck.cards.append(selected_id)
	if str(working_deck.portrait_card_id).is_empty():
		working_deck.portrait_card_id = selected_id
	_dirty = true
	_refresh_deck()

func _remove_selected() -> void:
	_remove_card(selected_id)

func _remove_card(id: String) -> void:
	if not id in working_deck.cards:
		return
	working_deck.cards.erase(id)
	if str(working_deck.portrait_card_id) == id and not id in working_deck.cards:
		working_deck.portrait_card_id = str(working_deck.cards[0]) if not working_deck.cards.is_empty() else ""
	_dirty = true
	_refresh_deck()

func _buy_selected() -> void:
	if service.purchase(selected_id) == OK:
		_shop_status.text = "Added %s to your EtG collection." % catalog.cards[selected_id].name
	else:
		_shop_status.text = service.error
	_update_actions()
	_inventory_browser.refresh_visibility()

func _sell_requested() -> void:
	var warning: String = service.sell_warning(selected_id)
	if warning.is_empty():
		_sell_selected(selected_id)
		return
	var card_id := selected_id
	var popup := StyledConfirmDialog.new()
	popup.setup("CONFIRM SALE", warning, "CONFIRM", "CANCEL")
	add_child(popup)
	popup.confirmed.connect(func() -> void:
		popup.queue_free()
		_sell_selected(card_id))
	popup.canceled.connect(popup.queue_free)
	popup.popup()

func _sell_selected(card_id: String = selected_id) -> void:
	if service.sell(card_id) == OK:
		_shop_status.text = "Sold %s." % catalog.cards[card_id].name
	else:
		_shop_status.text = service.error
	_refresh_picker()
	_filter_cards()
	_update_actions()

func _explain_sell_unavailable() -> void:
	var reason: String = service.sell_unavailable_reason(selected_id)
	if reason.is_empty():
		reason = "This card cannot be sold right now."
	_shop_status.text = reason
	ElementsPopup.information(self, "CANNOT SELL", reason)

func _save_deck() -> void:
	if not _core_deck_id.is_empty():
		var result:int=catalog.save_core_deck(_core_deck_id,working_deck)
		if result==OK:
			working_deck=catalog.deck_definition(_core_deck_id);_dirty=false
			_status.text="Core override saved for this profile. Player decks are unchanged."
			_refresh_deck()
		else:_status.text="Core override was not saved (error %d)."%result
		return
	if service.save_deck(working_deck) == OK:
		working_deck = service.active_deck()
		_dirty = false
		var path := ProfileMgr.get_profile_path(DRAFT_FILE)
		if FileAccess.file_exists(path): preload("res://shared/util/profile_json.gd").write(path, {"version": 1, "pending": false})
		_status.text = "Deck saved."
		_refresh_picker()
		_refresh_deck()
	else:
		_status.text = service.error

func _change_mark(element: int) -> void:
	working_deck.mark = element
	_save_identity()

func _change_portrait(id: StringName) -> void:
	working_deck.portrait_card_id = str(id)
	_save_identity()

func _save_identity() -> void:
	if not _core_deck_id.is_empty():
		_dirty=true;_refresh_deck();_status.text="Core identity changed in draft. Save Core Override to persist.";return
	var saved := false
	if not str(working_deck.id).is_empty():
		saved = service.set_identity(working_deck.id, working_deck.mark, working_deck.portrait_card_id) == OK
	if saved:
		_status.text = "Deck element and portrait saved."
		_refresh_picker()
	else:
		_dirty = true
		_status.text = "Save this deck to keep its element and portrait."
	_refresh_deck()

func _open_card_editor() -> void:
	if not allow_rule_editing:return
	if selected_id.is_empty() or is_instance_valid(_mod_editor):
		return
	_show_card_editor()


func _show_card_editor() -> void:
	_close_mod_editor()
	var editor := SettingsEditor.new()
	editor.configure(catalog, selected_id)
	editor.saved.connect(func() -> void:
		_rebuild_definitions()
		_select_card(selected_id)
		_filter_cards()
		_refresh_deck())
	editor.faction_editor_requested.connect(_show_faction_editor)
	editor.particle_editor_requested.connect(_open_particle_editor)
	editor.closed.connect(_close_mod_editor)
	_mod_editor = editor
	add_child(_mod_editor)


func _show_faction_editor() -> void:
	if not allow_rule_editing:return
	_close_mod_editor()
	var editor := FactionEditor.new()
	editor.card_editor_requested.connect(_show_card_editor)
	editor.particle_editor_requested.connect(_open_particle_editor)
	editor.closed.connect(_close_mod_editor)
	_mod_editor = editor
	add_child(_mod_editor)

func _open_particle_editor() -> void:
	var definitions:Array=[]
	for id:String in catalog.cards:definitions.append(_definition(id))
	var editor: GDScript = load("res://shared/ui/particle_editor/particle_editor.gd") as GDScript
	if editor != null:
		editor.open_for(self, &"iconic_elements", definitions,
			func() -> HandCard: return HandTile.new(), Callable(),
			_make_particle_card_preview, _particle_color_texture)

func _make_particle_card_preview(definition: CardDefinition) -> Control:
	var tile := FieldTile.new()
	tile.configure(definition.get_meta("iconic_elements", {}))
	return tile

func _particle_color_texture(element: int) -> Texture2D:
	return Adapter.element_icon(element)


func _close_mod_editor() -> void:
	if is_instance_valid(_mod_editor):
		if _mod_editor.get_parent() == self:
			remove_child(_mod_editor)
		_mod_editor.queue_free()
	_mod_editor = null

func _new_deck() -> void:
	_confirm_discard(func() -> void:
		_load_working_deck({})
		_prompt_deck_name("NEW DECK", "New Elements Deck"))

func _rename_deck() -> void:
	_prompt_deck_name("RENAME DECK", str(working_deck.get("name", "")))

func _prompt_deck_name(title: String, initial: String) -> void:
	var prompt := StyledPromptDialog.new()
	prompt.setup(title, "Enter a name for this deck.", "APPLY", "Deck name", initial)
	prompt.validator = func(value: String) -> String:
		return "Enter a deck name." if value.strip_edges().is_empty() else ""
	prompt.submitted.connect(func(value: String) -> void:
		working_deck.name = value
		_name_edit.text = value
		_dirty = true
		_refresh_picker()
		_update_actions()
		prompt.queue_free())
	prompt.canceled.connect(prompt.queue_free)
	add_child(prompt)
	prompt.popup()

func _request_close() -> void:
	if _autosave_deck(): closed.emit()

func _confirm_discard(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	var popup := StyledConfirmDialog.new()
	popup.setup("UNSAVED DECK", "Discard the unsaved deck changes?", "DISCARD", "KEEP EDITING")
	add_child(popup)
	popup.confirmed.connect(func() -> void:
		popup.queue_free()
		action.call())
	popup.canceled.connect(popup.queue_free)
	popup.popup()

func _profile_changed() -> void:
	if _profile_scope != ProfileMgr.get_profile_dir():
		# Hosts may detach this entire tree; shared ProfileBars still need the current dispatch.
		closed.emit.call_deferred()

func _switch_mode(is_shop: bool) -> void:
	_inventory_browser.begin_update()
	if _deck_browser != null:
		_deck_browser.begin_update()
	shop_mode = is_shop
	if shop_mode:
		_shop_buy_scope = true
		_shop_upgrade_scope = false
	_apply_shop_scope()
	if not shop_mode:
		_ensure_deck_content()
		if not _dirty: _restore_draft()
		_deck_browser.set_grouped(false)
		_refresh_picker()
		_refresh_deck()
	_sync_dev_shop_filter()
	if shop_mode:
		_upgraded_only = false
	_inventory_browser.set_filter_button_active(_group_button, shop_mode)
	_inventory_browser.refresh_visibility()
	if _deck_browser != null:
		_deck_browser.refresh_visibility()
	_shell.detail_wrap.set_expanded(false)
	_shell.set_mode(shop_mode)
	_deck_section.visible = not shop_mode
	_shop_section.visible = shop_mode
	_controls.visible = not shop_mode
	_shell.set_controls_available(false)
	if _deck_browser != null:
		_deck_browser.set_selection_active(false)
	_inventory_browser.set_selection_active(true)
	_filter_cards()
	_update_actions()
	_inventory_browser.end_update()
	if _deck_browser != null:
		_deck_browser.end_update()

func _set_shop_scope(buy_scope: bool) -> void:
	if not shop_mode:
		return
	_inventory_browser.begin_update()
	_shop_buy_scope = buy_scope
	_shop_upgrade_scope = false
	_upgraded_only = false
	_show_all_shop_cards = false
	_shop_status.text = ""
	_apply_shop_scope()
	_sync_dev_shop_filter()
	_filter_cards()
	_update_actions()
	_inventory_browser.end_update()

func _set_upgrade_scope() -> void:
	_set_shop_scope(false)
	_shop_upgrade_scope = true
	_apply_shop_scope()
	_select_card(selected_id)
	_update_actions()

func _apply_shop_scope() -> void:
	var buying := shop_mode and _shop_buy_scope
	_inventory_browser.set_tile_factory(func() -> HandCard: return MenuTile.create(buying, _inventory_browser.is_stacked()))
	_inventory_browser.set_sort("guild")
	_inventory_browser.set_grouped(buying)
	_group_button.visible = buying
	_upgraded_button.visible = not buying
	_inventory_title.text = "" if buying else "Inventory"
	if _buy != null:
		_buy.visible = buying
		_sell.visible = shop_mode and not buying and not _shop_upgrade_scope
		_upgrade.visible = shop_mode and _shop_upgrade_scope
		_upgrade_tab.visible = supports_upgrades and shop_mode
		MenuStyle.style_tab_state(_upgrade_tab, shop_mode and _shop_upgrade_scope)
		_buy_tab.visible = shop_mode
		_sell_tab.visible = shop_mode
		MenuStyle.style_tab_state(_buy_tab, buying)
		MenuStyle.style_tab_state(_sell_tab, shop_mode and not buying and not _shop_upgrade_scope)

func _on_dev_tools_changed(_enabled: bool) -> void:
	_sync_dev_shop_filter()
	_filter_cards()

func _sync_dev_shop_filter() -> void:
	if _all_shop_cards_button == null:
		return
	var enabled := DevTools.is_dev_tools_enabled()
	_all_shop_cards_button.visible = shop_mode and _shop_buy_scope and enabled
	if not enabled:
		_show_all_shop_cards = false
	FilterChips.set_active(_all_shop_cards_button, _show_all_shop_cards)

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_config_popup) or is_instance_valid(_mod_editor) or (_identity != null and _identity.is_tray_open()) or (_deck_picker != null and _deck_picker.is_picker_open()):
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if is_instance_valid(_preview) and _preview.is_preview_visible():
			_preview.hide_preview()
		elif _shell.detail_wrap.is_expanded():
			_shell.detail_wrap.set_expanded(false)
		else:
			_request_close()
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is SpinBox or focus is OptionButton:
		return
	var browser := _deck_browser if _deck_browser != null and _deck_browser.is_selection_active() and not shop_mode else _inventory_browser
	for entry: Array in [["ui_left", -1, 0], ["ui_right", 1, 0], ["ui_up", 0, -1], ["ui_down", 0, 1]]:
		if event.is_action_pressed(entry[0]):
			browser.move_selection_by(entry[1], entry[2])
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_accept"):
		var selected := browser.get_selected_card_def()
		if selected != null:
			browser.card_double_clicked.emit(selected)
			get_viewport().set_input_as_handled()

func _upgrade_selected() -> void:
	if not supports_upgrades:return
	if service.upgrade_card(selected_id) == OK:
		_shop_status.text = "Upgraded one %s." % catalog.cards[selected_id].name
		if service.owned_count(selected_id) == 0:
			selected_id = "etg_v_%d" % (int(catalog.cards[selected_id].code)+2000)
		if not _dirty:
			working_deck = service.active_deck()
			_refresh_deck()
		_filter_cards()
	else:
		_shop_status.text = service.error
	_update_actions()

func _import_code() -> void:
	var parsed := DeckCode.parse(catalog.cards, _code_edit.text, int(working_deck.get("mark", 1)))
	if not str(parsed.error).is_empty():
		_status.text = parsed.error
		return
	var proposed := working_deck.duplicate(true)
	proposed.cards = parsed.cards
	proposed.mark = parsed.mark
	proposed.portrait_card_id = str(parsed.cards[0]) if not parsed.cards.is_empty() else ""
	if str(proposed.get("name", "")).strip_edges().is_empty():
		proposed.name = "Imported Deck"
	var reason: String = service.validate_deck(proposed, false) if _core_deck_id.is_empty() else catalog.validate_core_deck(_core_deck_id,proposed)
	if not reason.is_empty():
		_status.text = reason
		return
	working_deck = proposed
	_dirty = true
	_refresh_deck()
	_name_edit.text = working_deck.name
	_status.text = "Deck imported. Save when ready."

func _set_stacked(enabled: bool) -> void:
	_inventory_browser.set_stacked(enabled)
	_inventory_browser.set_tile_factory(func() -> HandCard: return MenuTile.create(shop_mode and _shop_buy_scope, enabled))
	if _deck_browser != null:
		_deck_browser.set_stacked(enabled)
		_deck_browser.set_tile_factory(func() -> HandCard: return MenuTile.create(false, enabled))

func _open_deck_config() -> void:
	if is_instance_valid(_config_popup): return
	preload("res://mods/iconic_elements/scripts/semantic_av.gd").play_menu_click()
	_config_popup = preload("res://shared/ui/deck_config_popup.gd").new()
	add_child(_config_popup)
	_config_popup.closed.connect(_close_deck_config)
	Style.label(_config_popup.controls, "DECK & CONTROLS", 22, Style.GOLD)
	_controls.reparent(_config_popup.controls); _controls.show()
	_name_edit.custom_minimum_size.y = 48
	_code_edit.custom_minimum_size.y = 48
	Style.label(_config_popup.body, "SAVED DECKS", 22, Style.GOLD)
	var saved := Button.new(); saved.text = "Choose Saved Deck"
	MenuStyle.style_menu_button(saved, 18, 0, 48)
	saved.pressed.connect(_open_saved_config); _config_popup.body.add_child(saved)
	Style.label(_config_popup.body, "MARK", 22, Style.GOLD)
	var marks := HFlowContainer.new(); _config_popup.body.add_child(marks)
	for element in mark_choices:
		var mark := Button.new(); mark.text = Catalog.ELEMENTS[element]; mark.icon = Adapter.pip_texture(element)
		mark.expand_icon = true; mark.add_theme_constant_override("icon_max_width", 30)
		MenuStyle.style_menu_button(mark, 16, 160, 48)
		MenuStyle.style_navigation_button(mark, Adapter.element_text_color(element))
		mark.pressed.connect(func() -> void: _change_mark(element))
		marks.add_child(mark)
	if allow_portrait_editing:
		Style.label(_config_popup.body, "DECK PICTURE", 22, Style.GOLD)
		var portraits := HFlowContainer.new(); _config_popup.body.add_child(portraits)
		for id: StringName in _identity.icon_choices():
			var tile: Button = _identity._portrait_tile(id)
			portraits.add_child(tile)
	_name_edit.grab_focus.call_deferred()

func _close_deck_config() -> void:
	if not is_instance_valid(_config_popup): return
	_controls.reparent(_shell.controls_host)
	_config_popup.queue_free(); _config_popup = null

func _open_saved_config() -> void:
	if not is_instance_valid(_config_popup): _open_deck_config()
	var entries: Array=[]
	for entry: Dictionary in _deck_picker._catalog_entries():
		var saved=entry.duplicate();saved.is_core=false;entries.append(saved)
	for id in catalog.decks:
		var source: Dictionary=catalog.decks[id]
		var entry: Dictionary=service.deck_picker_entry(source)
		entry.key="core:"+str(id);entry.is_core=true;entry.source_record=source.duplicate(true)
		entries.append(entry)
	_config_popup.open_saved(entries,str(_deck_picker.selected),_select_config_deck,_edit_config_deck,"Elements")

func _select_config_deck(entry: Dictionary) -> void:
	if not bool(entry.get("is_core",false)):
		_close_deck_config();_player_deck_selected(int(entry.key));return
	_confirm_discard(func():
		_close_deck_config()
		var draft: Dictionary=entry.source_record.duplicate(true)
		draft.id="" # Core templates are immutable; explicit Save creates a player-owned copy.
		_load_working_deck(draft);_dirty=true)

func _edit_config_deck(entry: Dictionary) -> void:
	if not DevTools.is_dev_tools_enabled():return
	if not bool(entry.get("is_core",false)):_select_config_deck(entry);return
	_confirm_discard(func():
		_close_deck_config()
		var id:String=str(entry.key).trim_prefix("core:")
		_load_working_deck(catalog.deck_definition(id))
		_core_deck_id=id;_ownership="all";_filter_cards();_refresh_deck()
		_status.text="Editing CORE · %s. Changes persist only with Save Core Override."%id)


func _show_card_preview(card: CardDefinition) -> void:
	if not is_instance_valid(_preview):
		_preview = Preview.new()
		add_child(_preview)
	_preview.show_presentation(Adapter.presentation(catalog.cards[str(card.id)]), get_global_mouse_position())


const DRAFT_FILE := "iconic_elements_deck_draft.json"
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		_autosave_deck()

func _autosave_deck() -> bool:
	if not _dirty or working_deck.is_empty() or not _core_deck_id.is_empty(): return true
	if service == null or _profile_scope != ProfileMgr.get_profile_dir(): return false
	var json_store = preload("res://shared/util/profile_json.gd")
	var path := ProfileMgr.get_profile_path(DRAFT_FILE)
	if service.validate_deck(working_deck, false).is_empty():
		if service.save_deck(working_deck) != OK:
			if is_instance_valid(_status): _status.text = service.error
			return false
		working_deck = service.active_deck()
		_dirty = false
		if FileAccess.file_exists(path): return json_store.write(path, {"version": 1, "pending": false}) == OK
		return true
	var draft := {"version": 1, "pending": true, "deck": working_deck}
	var existing: Dictionary = json_store.read(path)
	if existing.error == OK and existing.data == draft: return true
	var status: int = json_store.write(path, draft)
	if status != OK and is_instance_valid(_status): _status.text = "Deck draft could not be saved. Retry before leaving."
	return status == OK

func _restore_draft() -> void:
	if shop_mode: return
	var loaded := preload("res://shared/util/profile_json.gd").read(ProfileMgr.get_profile_path(DRAFT_FILE))
	if loaded.error != OK or loaded.data.get("version") != 1 or not loaded.data.get("pending", false): return
	var draft: Variant = loaded.data.get("deck")
	if not draft is Dictionary or not service._valid_saved_deck(draft): return
	for id in draft.cards:
		if not id is String or not catalog.cards.has(id): return
	_load_working_deck(draft, false)
	_dirty = true

func _make_profile_bar() -> ProfileBar:
	return ProfileBar.new()
func _filter_kind(card:Dictionary)->String:
	return "permanent" if card.kind=="pillar" else str(card.kind)
func _copy_code()->void:
	var code:=DeckCode.export_wiki(catalog.cards,working_deck.cards)
	_code_edit.text=code;DisplayServer.clipboard_set(code)
	_status.text="Deck code copied. Wiki codes do not include your mark."
