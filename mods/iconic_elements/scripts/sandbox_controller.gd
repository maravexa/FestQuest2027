extends RefCounted
## In-match developer sandbox for Iconic Elements. UI edits are submitted to Match.sandbox_edit so
## the native engine remains the only authoritative state, even after arbitrary board mutations.

const ModPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const QuantaPip = preload("res://mods/iconic_elements/scripts/quanta_pip.gd")
const QuantaProgressBorder = preload("res://mods/iconic_elements/scripts/quanta_progress_border.gd")
const HandTile = preload("res://mods/iconic_elements/scripts/hand_card.gd")
const CardBrowserScene = preload("res://icons_tcg/ui/card_browser.tscn")
const ATTACK_RED := Color("ff7373")
const HEALTH_GREEN := Color("67df89")

var view: Control
var sandbox_mode := false
var debug_menu_open := false
var _popup: Control

func _init(p_view: Control) -> void:
	view = p_view

func toggle_sandbox_mode() -> void:
	if not DevTools.is_button_visible():
		view._notice("DEBUG: sandbox requires Dev Tools to be enabled (Mods → Dev Tools)", "error")
		return
	if view.multiplayer_mode:
		view._notice("DEBUG: sandbox is unavailable in multiplayer matches", "error")
		return
	sandbox_mode = not sandbox_mode
	if sandbox_mode:
		view.engine.set_meta("iconic_elements_sandbox_used", true)
		view._notice("DEBUG: Sandbox ON — Ctrl+Click quanta, hands, equipment, field cards, field cells, permanents, or a player square.", "warning")
	else:
		close_debug_menu()
		view._notice("DEBUG: Sandbox OFF", "warning")

func handles_ctrl_click() -> bool:
	return sandbox_mode and Input.is_key_pressed(KEY_CTRL)

func close_debug_menu() -> void:
	debug_menu_open = false
	if is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null

func open_quanta_editor(side: int) -> void:
	var column := _column()
	column.add_child(_hint("Edit all twelve quanta pools. Each enlarged meter uses the same Original 75-quanta scale as the board."))
	var fields: Array[SpinBox] = []
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	column.add_child(grid)
	for element in range(1, 13):
		var field := _spin(int(view.engine.players[side].quanta.get(element, 0)), 0, 75)
		grid.add_child(_quanta_editor_cell(element, field))
		fields.append(field)
	var apply := _action(column, "APPLY QUANTA")
	var popup := _show("SANDBOX · %s QUANTA" % view._player_name(side).to_upper(), column, Vector2(980, 760))
	apply.pressed.connect(func() -> void:
		for index in fields.size():
			if not _submit({"operation": "quanta", "side": side, "element": index + 1, "value": int(fields[index].value)}, false):
				return
		_finish_edit(popup))

func open_hand_editor(side: int) -> void:
	var column := _column()
	column.add_child(_hint("Use the yellow gear to edit a live card, the red X to remove it, or open the card grid to add any Original card."))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 500
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	column.add_child(scroll)
	for card: Dictionary in view.engine.players[side].get("hand_cards", []):
		grid.add_child(_hand_card_preview(side, card))
	if grid.get_child_count() == 0:
		grid.add_child(_hint("This hand is empty."))
	var add := _action(column, "OPEN CARD PICKER · ADD TO HAND")
	add.name = "AddCardPickerButton"
	var popup := _show("SANDBOX · %s HAND" % view._player_name(side).to_upper(), column, Vector2(1120, 780))
	add.pressed.connect(func() -> void:
		if is_instance_valid(popup):
			popup.queue_free()
		open_card_picker(side, "hand"))

func open_card_picker(side: int, zone: String, kinds: Array[String] = [], slot: int = -1) -> void:
	var all_definitions := _card_definitions(kinds)
	var browser: CardBrowserController = CardBrowserScene.instantiate()
	browser.name = "SandboxCardPicker"
	browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	browser.tile_factory = func() -> HandCard: return HandTile.new()
	browser.set_builtin_filters_enabled(false)
	browser.set_presentation_provider(func(definition: CardDefinition) -> Variant:
		return Adapter.presentation(definition.get_meta("iconic_elements", {}), false))
	browser.set_grouped(true)
	browser.set_sort("guild", true)
	browser.set_card_source(all_definitions)
	browser.set_compact_mode(true)
	browser.set_count_label_visible(true)
	browser.set_filter_bar_visible(false)
	browser.set_owns_hover_preview(false)
	browser.set_target_columns(6)
	var layout := HBoxContainer.new()
	layout.name = "SandboxPickerLayout"
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_theme_constant_override("separation", 14)
	var state := {"query": "", "element": -1, "kind": ""}
	layout.add_child(_picker_filters(browser, all_definitions, state))
	layout.add_child(browser)
	var preview: Control = load("res://mods/iconic_elements/scripts/preview_controller.gd").new()
	layout.add_child(preview)
	browser.presentation_hovered.connect(func(model: Variant, tile: HandCard) -> void:
		if model != null and not model.hidden:
			preview.queue_presentation(Adapter.presentation(model.payload), tile.global_position))
	browser.card_hover_exited.connect(preview.hide_preview)
	var popup := _show("SANDBOX · CHOOSE A CARD", layout, Vector2(1500, 900))
	browser.card_selected.connect(func(definition: CardDefinition) -> void:
		var data: Dictionary = definition.get_meta("iconic_elements", {})
		var change := {"operation": "spawn", "side": side, "zone": zone, "code": int(data.get("code", -1))}
		if slot >= 0:
			change["slot"] = slot
		if _submit(change):
			if is_instance_valid(popup):
				popup.queue_free()
			if zone == "hand":
				open_hand_editor(side))

func open_zone_editor(side: int, zone: String, slot: int = -1) -> void:
	var player: Dictionary = view.engine.players[side]
	var units: Array = player.get("creatures" if zone == "creature" else "pillars", [])
	if zone == "creature" and slot >= 0:
		for card: Dictionary in units:
			if int(card.get("slot", -1)) == slot:
				open_card_editor(side, int(card.uid))
				return
	var column := _column()
	column.add_child(_hint("Spawn a card into this %s area, or edit/remove an existing live card." % zone))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 300
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	column.add_child(scroll)
	for card: Dictionary in units:
		list.add_child(_card_row(side, card))
	var kinds: Array[String] = []
	if zone == "creature":
		kinds.append("creature")
	else:
		kinds.append("pillar")
		kinds.append("permanent")
	var spawn := _action(column, "OPEN CARD PICKER · SPAWN %s" % zone.to_upper())
	spawn.name = "OpenZoneCardPicker"
	var popup := _show("SANDBOX · %sS" % zone.to_upper(), column, Vector2(820, 680))
	spawn.pressed.connect(func() -> void:
		if is_instance_valid(popup):
			popup.queue_free()
		open_card_picker(side, zone, kinds, slot))

func open_equipment_editor(side: int, kind: String) -> void:
	var column := _column()
	var current: Dictionary = view.engine.players[side].get(kind, {})
	if not current.is_empty():
		column.add_child(_hint("Equipped: %s" % current.name))
		column.add_child(_card_row(side, current))
	else:
		column.add_child(_hint("No %s is currently equipped." % kind))
	var choice := _card_choice([kind])
	column.add_child(_labeled("Replace with", choice))
	var equip := _action(column, "EQUIP %s" % kind.to_upper())
	var popup := _show("SANDBOX · %s" % kind.to_upper(), column, Vector2(720, 480))
	equip.pressed.connect(func() -> void:
		if _submit({"operation": "spawn", "side": side, "zone": kind, "code": _selected_code(choice)}):
			_finish_edit(popup))

func open_mark_editor(side: int) -> void:
	var player: Dictionary = view.engine.players[side]
	var column := _column()
	var mark := ThemedDropdown.make(&"tcg_menu")
	for element in range(13):
		mark.add_icon_item(Adapter.pip_texture(element), Catalog.ELEMENTS[element], element)
	mark.select(int(player.get("mark", 0)))
	column.add_child(_labeled("Mark", mark))
	var power := _spin(int(player.get("mark_power", 1)), 0, 99)
	column.add_child(_labeled("Quanta per turn", power))
	var apply := _action(column, "APPLY MARK")
	var popup := _show("SANDBOX · MARK", column, Vector2(620, 400))
	apply.pressed.connect(func() -> void:
		if _submit(_player_change(side).merged({"mark": mark.selected, "mark_power": int(power.value)}, true)):
			_finish_edit(popup))

func open_player_editor(side: int) -> void:
	var player: Dictionary = view.engine.players[side]
	var column := _column()
	column.add_child(_hint("Edit identity health and the live player-rule values used by the Original engine."))
	var hp := _spin(int(player.hp), -32767, 32767)
	var max_hp := _spin(int(player.max_hp), 1, 32767)
	var poison := _spin(int(player.get("poison", 0)), -999, 999)
	var mark := _spin(int(player.get("mark", 0)), 0, 12)
	var mark_power := _spin(int(player.get("mark_power", 1)), 0, 99)
	var draw_power := _spin(int(player.get("draw_power", 1)), 1, 8)
	for entry: Array in [["Current health", hp], ["Maximum health", max_hp], ["Poison (negative heals)", poison],
		["Mark element (0–12)", mark], ["Mark power", mark_power], ["Cards drawn per turn", draw_power]]:
		column.add_child(_labeled(entry[0], entry[1]))
	var turn := ThemedDropdown.make(&"tcg_menu")
	turn.add_item(view._player_name(0), 0)
	turn.add_item(view._player_name(1), 1)
	turn.select(int(view.engine.turn))
	column.add_child(_labeled("Active player", turn))
	var resume := CheckBox.new()
	resume.text = "Resume a finished match"
	column.add_child(resume)
	var apply := _action(column, "APPLY PLAYER + RULES")
	var popup := _show("SANDBOX · %s RULES" % view._player_name(side).to_upper(), column, Vector2(720, 700))
	apply.pressed.connect(func() -> void:
		var change := {"operation": "player", "side": side, "hp": int(hp.value), "max_hp": int(max_hp.value),
			"poison": int(poison.value), "mark": int(mark.value), "mark_power": int(mark_power.value),
			"draw_power": int(draw_power.value), "turn": turn.selected, "resume": resume.button_pressed}
		if _submit(change):
			_finish_edit(popup))

func open_card_editor(side: int, uid: int) -> void:
	var card: Dictionary = view.engine.find_unit(side, uid)
	if card.is_empty():
		view._notice("DEBUG: that card is no longer in an editable zone", "error")
		return
	var column := _column()
	column.add_child(_hint("Changes affect this live instance only. Ability replacement copies the complete trigger/ability set from another Original card."))
	var fields := {}
	for entry: Array in [["attack", "Attack", -999, 999], ["hp", "Health", -999, 999],
		["max_hp", "Maximum health", -999, 999], ["cost", "Play cost", 0, 255],
		["cast_cost", "Ability cost", 0, 255], ["charges", "Charges", 0, 999],
		["poison", "Poison", -999, 999], ["frozen", "Frozen turns", 0, 999],
		["delayed", "Delayed turns", 0, 999], ["casts", "Activations remaining", 0, 99]]:
		var value := int(card.get(entry[0], card.get("status", {}).get(entry[0], 0)))
		var emphasis: Color = ATTACK_RED if entry[0] == "attack" else HEALTH_GREEN if entry[0] in ["hp", "max_hp"] else Color.WHITE
		var field := _spin(value, entry[2], entry[3], emphasis)
		field.name = "Sandbox%sField" % str(entry[0]).to_pascal_case()
		fields[entry[0]] = field
		column.add_child(_labeled(entry[1], field, emphasis))
		if entry[0] == "cost":
			var play_element := _element_choice(int(card.get("cost_element", 0)))
			play_element.name = "SandboxPlayElement"
			fields["cost_element"] = play_element
			column.add_child(_labeled("Play element", play_element))
		if entry[0] == "cast_cost":
			var ability_element := _element_choice(int(card.get("cast_element", 0)))
			ability_element.name = "SandboxAbilityElement"
			fields["cast_element"] = ability_element
			column.add_child(_labeled("Ability element", ability_element))
	var abilities := _card_choice([], true)
	column.add_child(_labeled("Abilities", abilities))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	var remove := _destructive_action(buttons, "REMOVE CARD")
	remove.name = "SandboxRemoveCard"
	var apply := _action(buttons, "APPLY LIVE EDIT")
	var popup := _show("SANDBOX · %s" % str(card.name).to_upper(), column, Vector2(780, 820))
	remove.pressed.connect(func() -> void:
		if _submit({"operation": "remove", "uid": uid}):
			_finish_edit(popup))
	apply.pressed.connect(func() -> void:
		var change := {"operation": "edit_card", "uid": uid}
		for key: String in fields:
			change[key] = fields[key].get_selected_id() if fields[key] is OptionButton else int(fields[key].value)
		var code := _selected_code(abilities)
		if code >= 0:
			change["abilities_code"] = code
		if _submit(change):
			_finish_edit(popup))

func _player_change(side: int) -> Dictionary:
	var player: Dictionary = view.engine.players[side]
	return {"operation": "player", "side": side, "hp": int(player.hp), "max_hp": int(player.max_hp),
		"poison": int(player.get("poison", 0)), "mark": int(player.get("mark", 0)),
		"mark_power": int(player.get("mark_power", 1)), "draw_power": int(player.get("draw_power", 1))}

func _quanta_editor_cell(element: int, field: SpinBox) -> Control:
	var panel := PanelContainer.new()
	panel.name = "QuantaEditorCell%d" % element
	panel.custom_minimum_size = Vector2(440, 82)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var color := Adapter.element_text_color(element)
	panel.add_theme_stylebox_override("panel", Adapter.panel_style(Color("171a22"), color.darkened(0.5), 0, 1))
	var layer := Control.new()
	layer.custom_minimum_size = Vector2(420, 68)
	panel.add_child(layer)
	var meter := QuantaProgressBorder.new()
	meter.name = "QuantaEditorMeter%d" % element
	meter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	meter.configure(int(field.value), color)
	layer.add_child(meter)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 12)
	layer.add_child(row)
	var pip := QuantaPip.new()
	pip.name = "QuantaEditorPip%d" % element
	pip.custom_minimum_size = Vector2(64, 64)
	pip.configure(element)
	row.add_child(pip)
	var label := _label(Catalog.ELEMENTS[element])
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	row.add_child(label)
	field.name = "QuantaEditorValue%d" % element
	field.custom_minimum_size = Vector2(112, 48)
	row.add_child(field)
	field.value_changed.connect(func(value: float) -> void: meter.configure(int(value), color))
	return panel

func _hand_card_preview(side: int, card: Dictionary) -> Control:
	var preview := Control.new()
	preview.name = "SandboxHandCard%d" % int(card.uid)
	preview.custom_minimum_size = Vector2(220, 310)
	var tile := HandTile.new()
	tile.name = "CardPreview"
	tile.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview.add_child(tile)
	var model: Variant = Adapter.presentation(card)
	tile.ready.connect(func() -> void: tile.setup_presentation(model, 0), CONNECT_ONE_SHOT)
	var edit := Button.new()
	edit.name = "EditCardGear"
	edit.text = "⚙"
	edit.tooltip_text = "Edit this live card"
	edit.custom_minimum_size = Vector2(46, 42)
	edit.position = Vector2(6, 6)
	edit.z_index = 5
	_style_corner_button(edit, Color("f0c744"), Color("211b08"))
	preview.add_child(edit)
	edit.pressed.connect(func() -> void: close_debug_menu(); open_card_editor(side, int(card.uid)))
	var remove := Button.new()
	remove.name = "RemoveCardX"
	remove.text = "X"
	remove.tooltip_text = "Remove this card from the hand"
	remove.custom_minimum_size = Vector2(46, 42)
	remove.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	remove.position = Vector2(-52, 6)
	remove.z_index = 5
	_style_corner_button(remove, Color("be3b42"), Color.WHITE)
	preview.add_child(remove)
	remove.pressed.connect(func() -> void:
		if _submit({"operation": "remove", "uid": int(card.uid)}):
			close_debug_menu()
			open_hand_editor(side))
	return preview

func _card_definitions(kinds: Array[String]) -> Array:
	var cards: Array = view.engine.cards.values()
	cards.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	var definitions: Array = []
	for card: Dictionary in cards:
		if kinds.is_empty() or str(card.kind) in kinds:
			var definition: CardDefinition = Adapter.make_definition(card, false)
			# The shared browser's faction sort is the Bazaar ordering contract:
			# element first, then a case-insensitive card name.
			definition.faction = int(card.get("element", 0))
			definitions.append(definition)
	return definitions

func _picker_filters(browser: CardBrowserController, definitions: Array, state: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.name = "SandboxPickerFilters"
	panel.custom_minimum_size.x = 252
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", Adapter.panel_style(Color("151820"), Color("4d5360"), 8, 1))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 224
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)
	var search := LineEdit.new()
	search.name = "SandboxCardSearch"
	search.placeholder_text = "Search cards…"
	search.custom_minimum_size.y = 40
	column.add_child(search)
	search.text_changed.connect(func(value: String) -> void:
		state.query = value.strip_edges().to_lower()
		_refresh_picker_source(browser, definitions, state))
	column.add_child(_picker_heading("TYPE"))
	var type_group := ButtonGroup.new()
	for entry: Array in [["All", ""], ["Creatures", "creature"], ["Weapons", "weapon"],
			["Shields", "shield"], ["Spells", "spell"], ["Permanents", "permanent"]]:
		var selected_kind: String = str(entry[1])
		var button := _picker_filter_button(str(entry[0]), null, type_group)
		button.name = "SandboxType%s" % str(entry[0])
		button.button_pressed = selected_kind.is_empty()
		column.add_child(button)
		button.pressed.connect(func() -> void:
			state.kind = selected_kind
			_refresh_picker_source(browser, definitions, state))
	column.add_child(_picker_heading("ELEMENT"))
	var element_grid := GridContainer.new()
	element_grid.name = "SandboxElementFilters"
	element_grid.columns = 2
	element_grid.add_theme_constant_override("h_separation", 5)
	element_grid.add_theme_constant_override("v_separation", 5)
	column.add_child(element_grid)
	var element_group := ButtonGroup.new()
	for element in range(-1, 13):
		var selected_element: int = element
		var label: String = "All" if element < 0 else str(Catalog.ELEMENTS[element])
		var icon: Texture2D = null if element <= 0 else Adapter.pip_texture(element)
		var button := _picker_filter_button(label, icon, element_group)
		button.name = "SandboxElementAll" if element < 0 else "SandboxElement%d" % element
		button.tooltip_text = label
		button.button_pressed = element < 0
		element_grid.add_child(button)
		button.pressed.connect(func() -> void:
			state.element = selected_element
			_refresh_picker_source(browser, definitions, state))
	return panel

func _picker_heading(value: String) -> Label:
	var label := _label(value)
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color("f0c744"))
	return label

func _picker_filter_button(label: String, icon: Texture2D, group: ButtonGroup) -> Button:
	var button := Button.new()
	button.text = label
	button.icon = icon
	button.button_group = group
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(108, 38)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.expand_icon = true
	button.add_theme_font_size_override("font_size", 14)
	return button

func _refresh_picker_source(browser: CardBrowserController, definitions: Array, state: Dictionary) -> void:
	var filtered: Array = []
	var query := str(state.get("query", ""))
	var element := int(state.get("element", -1))
	var kind := str(state.get("kind", ""))
	for definition: CardDefinition in definitions:
		var card: Dictionary = definition.get_meta("iconic_elements", {})
		var card_kind := str(card.get("kind", ""))
		if element >= 0 and int(card.get("element", 0)) != element:
			continue
		if kind == "permanent" and card_kind not in ["pillar", "permanent"]:
			continue
		if not kind.is_empty() and kind != "permanent" and card_kind != kind:
			continue
		if not query.is_empty() and query not in str(card.get("name", "")).to_lower() \
				and query not in str(card.get("text", "")).to_lower():
			continue
		filtered.append(definition)
	browser.set_card_source(filtered)

func _card_row(side: int, card: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name := _label("%s · #%d" % [card.name, int(card.uid)])
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name)
	var edit := _action(row, "EDIT")
	edit.pressed.connect(func() -> void: close_debug_menu(); open_card_editor(side, int(card.uid)))
	var remove := _action(row, "REMOVE")
	remove.pressed.connect(func() -> void:
		if _submit({"operation": "remove", "uid": int(card.uid)}):
			close_debug_menu())
	return row

func _card_choice(kinds: Array[String], abilities := false) -> OptionButton:
	var choice := ThemedDropdown.make(&"tcg_menu")
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if abilities:
		choice.add_item("Keep current abilities")
		choice.set_item_metadata(0, -1)
		choice.add_item("Clear all abilities")
		choice.set_item_metadata(1, 0)
	var cards: Array = view.engine.cards.values()
	cards.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	for card: Dictionary in cards:
		if kinds.is_empty() or str(card.kind) in kinds:
			choice.add_item("%s · %s" % [card.name, str(card.kind).capitalize()])
			choice.set_item_metadata(choice.item_count - 1, int(card.code))
	return choice

func _selected_code(choice: OptionButton) -> int:
	return int(choice.get_item_metadata(choice.selected))

func _element_choice(selected_element: int) -> OptionButton:
	var choice := ThemedDropdown.make(&"tcg_menu")
	choice.custom_minimum_size = Vector2(240, 48)
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for element in range(13):
		choice.add_icon_item(Adapter.pip_texture(element), Catalog.ELEMENTS[element], element)
	choice.select(clampi(selected_element, 0, 12))
	return choice

func _submit(change: Dictionary, repaint := true) -> bool:
	if not view.engine.sandbox_edit(change):
		view._notice("DEBUG: %s" % view.engine.error, "error")
		return false
	if repaint:
		view.refresh()
	view._notice("DEBUG: sandbox state updated", "warning")
	return true

func _finish_edit(popup: Control) -> void:
	if is_instance_valid(popup):
		popup.queue_free()
	_popup = null
	debug_menu_open = false
	view.refresh()

func _show(title: String, content: Control, extent: Vector2) -> Control:
	close_debug_menu()
	debug_menu_open = true
	_popup = ModPopup.open_content(view, title, content, extent)
	var opened_popup: Control = _popup
	opened_popup.tree_exited.connect(func() -> void:
		if _popup == opened_popup:
			debug_menu_open = false
			_popup = null)
	return _popup

func _column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	return column

func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 20)
	return label

func _hint(text: String) -> Label:
	var label := _label(text)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("c8c8c8"))
	return label

func _spin(value: int, minimum: int, maximum: int, color: Color = Color.WHITE) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = 1
	field.value = value
	field.custom_minimum_size = Vector2(180, 44)
	field.get_line_edit().add_theme_color_override("font_color", color)
	return field

func _labeled(text: String, field: Control, color: Color = Color.WHITE) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var label := _label(text)
	label.name = "%sLabel" % text.replace(" ", "")
	label.custom_minimum_size.x = 250
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", color)
	row.add_child(label)
	row.add_child(field)
	return row

func _action(parent: Node, text: String) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 18, 120, 42)
	parent.add_child(button)
	return button

func _destructive_action(parent: Node, text: String) -> Button:
	var button := _action(parent, text)
	var base := Adapter.panel_style(Color("4b4d54"), Color("777a82"), 5, 1)
	var hover := base.duplicate()
	hover.bg_color = Color("5b5d65")
	button.add_theme_stylebox_override("normal", base)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_color_override("font_color", ATTACK_RED)
	button.add_theme_color_override("font_hover_color", Color("ff9999"))
	button.add_theme_color_override("font_pressed_color", ATTACK_RED)
	return button

func _style_corner_button(button: Button, fill: Color, text_color: Color) -> void:
	var normal := Adapter.panel_style(fill, fill.lightened(0.2), 6, 2)
	var hover := normal.duplicate()
	hover.bg_color = fill.lightened(0.12)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", normal)
	button.add_theme_color_override("font_color", text_color)
	button.add_theme_color_override("font_hover_color", text_color)
	button.add_theme_font_size_override("font_size", 24)
