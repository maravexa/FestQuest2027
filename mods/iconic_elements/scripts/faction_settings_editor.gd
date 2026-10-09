extends PanelContainer
## Shop-shaped editor for profile-local element orbs and Mark-card themes.

signal closed
signal card_editor_requested
signal particle_editor_requested

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const ThemeData = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const Shell = preload("res://icons_tcg/ui/deck_shop_shell.gd")
const QUICK_COLORS := ["primary", "alt", "highlight", "lowlight", "white", "black"]

var _shell: Control
var _document: Dictionary = {}
var _initial: Dictionary = {}
var _element := 1
var _mark_preview := false
var _preview: TextureRect
var _preview_label: Label
var _whole_toggle: Button
var _element_toggle: Button
var _direction: OptionButton
var _crop_mode: OptionButton
var _custom_sigil_color: ColorPickerButton
var _orb_scale: HSlider
var _mark_scale: HSlider
var _scale_values: Dictionary = {}
var _color_buttons: Dictionary = {}
var _gradient_checks: Dictionary = {}
var _quick_buttons: Dictionary = {}
var _element_buttons: Array[Button] = []
var _status: Label
var _file_dialog: FileDialog
var _profile_scope := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_profile_scope = ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	_document = ThemeData.load_profile(true)
	_initial = _document.duplicate(true)
	_shell = Shell.new()
	add_child(_shell)
	_build_element_list()
	_build_preview()
	_build_form()
	var bar := ProfileBar.new()
	bar.game_context = DevCheats.Game.ICONIC_ELEMENTS
	bar.exit_action = _request_close
	bar.escape_enabled = false
	bar.shop_navigation_enabled = false
	bar.shop_button_action = _request_close
	add_child(bar)
	_load_element(1)


func _build_element_list() -> void:
	_shell.set_controls_available(false)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	_shell.filter_scroll.add_child(column)
	var title := EditorWidgets.section_header("ELEMENTS", MenuStyle.MOD_ORANGE)
	column.add_child(title)
	_whole_toggle = _editor_button("", _toggle_whole)
	column.add_child(_whole_toggle)
	for element in range(1, 13):
		var button := _editor_button(Catalog.ELEMENTS[element].to_upper(), _load_element.bind(element))
		button.icon = load(Adapter.pip_path(element)) as Texture2D
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 30)
		column.add_child(button)
		_element_buttons.append(button)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	var card_editor := _editor_button("CARD EDITOR", func() -> void: card_editor_requested.emit())
	MenuStyle.style_navigation_button(card_editor, Color("67d47a"))
	column.add_child(card_editor)
	var particles := _editor_button("PARTICLE EDITOR", func() -> void: particle_editor_requested.emit())
	MenuStyle.style_dev_tool_button(particles)
	column.add_child(particles)


func _build_preview() -> void:
	var header := HBoxContainer.new()
	_shell.inventory_column.add_child(header)
	var title := EditorWidgets.title_label("ICONIC ELEMENTS · FACTION EDITOR", MenuStyle.MOD_ORANGE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.inventory_column.add_child(spacer)
	var aspect := AspectRatioContainer.new()
	aspect.ratio = 1.0
	aspect.custom_minimum_size = Vector2(420, 420)
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.inventory_column.add_child(aspect)
	_preview = TextureRect.new()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aspect.add_child(_preview)
	_preview_label = EditorWidgets.section_header("", MenuStyle.POPUP_BORDER_GOLD)
	_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shell.inventory_column.add_child(_preview_label)
	var lower_spacer := Control.new()
	lower_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.inventory_column.add_child(lower_spacer)


func _build_form() -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.detail_column.add_child(scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 10)
	scroll.add_child(form)
	_element_toggle = _editor_button("", _toggle_element)
	form.add_child(_element_toggle)
	for entry: Array in [["primary", "PRIMARY"], ["alt", "ALT"], ["highlight", "HIGHLIGHT"], ["lowlight", "LOWLIGHT"]]:
		var controls := HBoxContainer.new()
		controls.add_theme_constant_override("separation", 8)
		var included := CheckBox.new()
		included.custom_minimum_size = Vector2(46, 48)
		included.tooltip_text = "Include %s in the gradient" % entry[1].to_lower()
		included.toggled.connect(_toggle_gradient_color.bind(entry[0]))
		_gradient_checks[entry[0]] = included
		controls.add_child(included)
		var picker := ColorPickerButton.new()
		picker.custom_minimum_size = Vector2(0, 48)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.color_changed.connect(_set_color.bind(entry[0]))
		_color_buttons[entry[0]] = picker
		controls.add_child(picker)
		form.add_child(EditorWidgets.labeled_row(entry[1], controls, 130))
	_direction = ThemedDropdown.make(&"tcg_menu")
	for direction: String in ThemeData.DIRECTIONS:
		_direction.add_item(direction.replace("_", " ").to_upper())
	_direction.item_selected.connect(func(index: int) -> void:
		_current()["gradient"] = ThemeData.DIRECTIONS[index]
		_refresh_preview())
	form.add_child(EditorWidgets.labeled_row("GRADIENT", _direction, 130))
	form.add_child(EditorWidgets.section_header("SIGIL", MenuStyle.POPUP_BORDER_GOLD))
	var upload := _editor_button("UPLOAD SVG OR PNG", _choose_sigil)
	MenuStyle.style_navigation_button(upload, MenuStyle.MOD_ORANGE)
	form.add_child(upload)
	var sigil_hint := EditorWidgets.mini_label("Quick colors tint an uploaded transparent sigil; the bundled fallback keeps its original colors.")
	sigil_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(sigil_hint)
	var quick_grid := GridContainer.new()
	quick_grid.columns = 3
	quick_grid.add_theme_constant_override("h_separation", 6)
	quick_grid.add_theme_constant_override("v_separation", 6)
	form.add_child(quick_grid)
	for choice: String in QUICK_COLORS:
		var button := _editor_button(choice.to_upper(), _choose_quick_color.bind(choice))
		button.toggle_mode = true
		quick_grid.add_child(button)
		_quick_buttons[choice] = button
	_custom_sigil_color = ColorPickerButton.new()
	_custom_sigil_color.custom_minimum_size.y = 48
	_custom_sigil_color.color_changed.connect(func(color: Color) -> void:
		_current()["custom_sigil_color"] = color.to_html(false)
		_current()["sigil_color"] = "custom"
		_refresh_quick_colors()
		_refresh_preview())
	form.add_child(EditorWidgets.labeled_row("CUSTOM", _custom_sigil_color, 130))
	_crop_mode = ThemedDropdown.make(&"tcg_menu")
	_crop_mode.add_item("QUANTA ORB · CIRCLE")
	_crop_mode.add_item("MARK CARD · RECT")
	_crop_mode.item_selected.connect(func(index: int) -> void:
		_mark_preview = index == 1
		_refresh_preview())
	form.add_child(EditorWidgets.labeled_row("CROP", _crop_mode, 130))
	_orb_scale = _scale_row(form, "ORB SCALE", "orb_scale")
	_mark_scale = _scale_row(form, "MARK SCALE", "mark_scale")
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	form.add_child(actions)
	var reset := _editor_button("RESET ELEMENT", _reset_element)
	actions.add_child(reset)
	var save := _editor_button("SAVE THEME", _save)
	MenuStyle.style_start_button(save)
	actions.add_child(save)
	_status = EditorWidgets.status_label()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(_status)


func _scale_row(form: Node, label_text: String, key: String) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = 0.2
	slider.max_value = 1.5
	slider.step = 0.05
	slider.custom_minimum_size.y = 42
	var value := Label.new()
	value.custom_minimum_size.x = 54
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UITextStandard.attach(value, UITextStandard.Role.BODY)
	_scale_values[key] = value
	slider.value_changed.connect(func(amount: float) -> void:
		_current()[key] = amount
		value.text = "%d%%" % roundi(amount * 100.0)
		_refresh_preview())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	row.add_child(value)
	form.add_child(EditorWidgets.labeled_row(label_text, row, 130))
	return slider


func _editor_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 18, 0, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	return button


func _current() -> Dictionary:
	return _document.elements[str(_element)]


func _load_element(element: int) -> void:
	_element = clampi(element, 1, 12)
	var config := _current()
	for key: String in ThemeData.COLOR_KEYS:
		(_color_buttons[key] as ColorPickerButton).color = Color.from_string(str(config[key]), Color.WHITE)
		(_gradient_checks[key] as CheckBox).set_pressed_no_signal(key in config.gradient_stops)
	_direction.select(ThemeData.DIRECTIONS.find(str(config.gradient)))
	_custom_sigil_color.color = Color.from_string(str(config.custom_sigil_color), Color.WHITE)
	_orb_scale.set_value_no_signal(float(config.orb_scale))
	_mark_scale.set_value_no_signal(float(config.mark_scale))
	(_scale_values.orb_scale as Label).text = "%d%%" % roundi(float(config.orb_scale) * 100.0)
	(_scale_values.mark_scale as Label).text = "%d%%" % roundi(float(config.mark_scale) * 100.0)
	_refresh_toggles()
	_refresh_quick_colors()
	_refresh_preview()


func _refresh_toggles() -> void:
	_whole_toggle.text = "ALL FACTIONS: %s" % ("ON" if bool(_document.enabled) else "OFF")
	_element_toggle.text = "%s ORB: %s" % [Catalog.ELEMENTS[_element].to_upper(), "ON" if bool(_current().enabled) else "OFF"]
	for index in _element_buttons.size():
		var button := _element_buttons[index]
		var active := index + 1 == _element
		MenuStyle.style_navigation_button(button, Adapter.element_text_color(index + 1) if active else Color("8997af"))


func _toggle_whole() -> void:
	_document.enabled = not bool(_document.enabled)
	_refresh_toggles()
	_refresh_preview()


func _toggle_element() -> void:
	_current().enabled = not bool(_current().enabled)
	_refresh_toggles()
	_refresh_preview()


func _set_color(color: Color, key: String) -> void:
	_current()[key] = color.to_html(false)
	_refresh_quick_colors()
	_refresh_preview()


func _toggle_gradient_color(enabled: bool, key: String) -> void:
	var stops: Array = _current().gradient_stops
	if enabled and key not in stops:
		stops.append(key)
	elif not enabled:
		stops.erase(key)
		if stops.is_empty():
			stops.append(key)
			(_gradient_checks[key] as CheckBox).set_pressed_no_signal(true)
			EditorWidgets.set_status(_status, "A gradient needs at least one selected color.", false)
	_current().gradient_stops = stops
	_refresh_preview()


func _choose_quick_color(choice: String) -> void:
	_current().sigil_color = choice
	_refresh_quick_colors()
	_refresh_preview()


func _refresh_quick_colors() -> void:
	for choice: String in QUICK_COLORS:
		var color := Color.WHITE if choice == "white" else Color.BLACK if choice == "black" \
			else Color.from_string(str(_current()[choice]), Color.WHITE)
		var button := _quick_buttons[choice] as Button
		# Black stays a black swatch, but uses a white keyline/text so the control
		# remains visible on the editor's black background.
		MenuStyle.style_navigation_button(button, Color.WHITE if choice == "black" else color)
		button.button_pressed = str(_current().sigil_color) == choice


func _refresh_preview() -> void:
	if _preview == null:
		return
	var fallback := load(Adapter.pip_path(_element)) as Texture2D
	_preview.texture = ThemeData.make_texture(_current(), _mark_preview, fallback)
	_preview_label.text = "%s · %s CROP" % [Catalog.ELEMENTS[_element].to_upper(), "RECT" if _mark_preview else "CIRCLE"]
	_preview.modulate = Color.WHITE if bool(_document.enabled) and bool(_current().enabled) else Color(0.62, 0.62, 0.62)
	_status.text = "Preview disabled until both enable switches are on." if not bool(_document.enabled) or not bool(_current().enabled) else ""


func _choose_sigil() -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.use_native_dialog = false
		_file_dialog.filters = PackedStringArray(["*.png ; PNG Images", "*.svg ; SVG Images"])
		_file_dialog.title = "Upload Element Sigil"
		_file_dialog.file_selected.connect(_import_sigil)
		add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.75)


func _import_sigil(source_path: String) -> void:
	if _profile_scope.is_empty() or _profile_scope != ProfileMgr.get_profile_dir():
		EditorWidgets.set_status(_status, "Your profile changed. Reopen the Faction Editor before importing.", false)
		return
	var image := Image.new()
	if image.load(source_path) != OK or image.is_empty():
		EditorWidgets.set_status(_status, "Could not load that SVG or PNG.", false)
		return
	var longest := maxi(image.get_width(), image.get_height())
	if longest > 1024:
		var ratio := 1024.0 / longest
		image.resize(maxi(1, roundi(image.get_width() * ratio)), maxi(1, roundi(image.get_height() * ratio)), Image.INTERPOLATE_LANCZOS)
	var directory := ProfileMgr.get_profile_path("mods/iconic_elements/sigils")
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		EditorWidgets.set_status(_status, "Could not create the sigil folder.", false)
		return
	var destination := directory.path_join("element_%d.png" % _element)
	if image.save_png(destination) != OK:
		EditorWidgets.set_status(_status, "Could not import that sigil.", false)
		return
	_current().sigil_path = destination
	EditorWidgets.set_status(_status, "Sigil imported. Save the theme to apply it in game.")
	_refresh_preview()


func _reset_element() -> void:
	_document.elements[str(_element)] = ThemeData.default_element(_element)
	_load_element(_element)


func _save() -> void:
	if _profile_scope.is_empty() or _profile_scope != ProfileMgr.get_profile_dir():
		EditorWidgets.set_status(_status, "Your profile changed. Reopen the Faction Editor before saving.", false)
		return
	var result := ThemeData.save_profile(_document, _profile_scope)
	if result != OK:
		EditorWidgets.set_status(_status, "Could not save theme: %s" % error_string(result), false)
		return
	_initial = _document.duplicate(true)
	EditorWidgets.set_status(_status, "Faction theme saved and applied.")


func _request_close() -> void:
	if _document == _initial:
		closed.emit()
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("UNSAVED FACTION THEME", "Discard the unsaved faction-theme changes?", "DISCARD", "KEEP EDITING")
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		closed.emit())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and (_file_dialog == null or not _file_dialog.visible):
		get_viewport().set_input_as_handled()
		_request_close()
