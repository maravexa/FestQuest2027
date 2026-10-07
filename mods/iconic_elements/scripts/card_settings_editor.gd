extends EditorShell
## Edits detached mod values; the native match receives them on its next start.
signal closed
signal saved
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const ModPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
const ArtPicker = preload("res://mods/iconic_elements/scripts/art_picker.gd")
var catalog
var card_id := ""
var draft: Dictionary = {}
var _initial: Dictionary = {}
var _fields: Dictionary = {}
var _preview: Control
var _status: Label
var _art_picker: Control

func configure(source, id: String) -> void:
	catalog = source
	card_id = id
	draft = catalog.cards[id].duplicate(true)
	_initial = draft.duplicate(true)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 100
	build_shell()
	_update_preview()

func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 22, 150, 48)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _build_top_bar_content(bar: HBoxContainer) -> void:
	var title := EditorWidgets.title_label("ICONIC ELEMENTS · CARD EDITOR", MenuStyle.MOD_ORANGE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	MenuStyle.style_exit_button(_button(bar, "CLOSE", _request_close))

func _build_body_content(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size.y = maxf(700.0, get_viewport_rect().size.y - 260.0)
	parent.add_child(row)
	var art := VBoxContainer.new()
	art.custom_minimum_size.x = 500
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.size_flags_stretch_ratio = 0.9
	row.add_child(art)
	var aspect := AspectRatioContainer.new()
	aspect.ratio = 5.0 / 7.0
	aspect.custom_minimum_size = Vector2(480, 672)
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.add_child(aspect)
	_preview = Detail.new()
	aspect.add_child(_preview)
	art.add_child(EditorWidgets.mini_label("Artwork is supplied by the Iconic Elements card-art pack."))
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.size_flags_stretch_ratio = 1.1
	form.custom_minimum_size.x = 560
	form.add_theme_constant_override("separation", 16)
	row.add_child(form)
	form.add_child(EditorWidgets.section_header(str(draft.name), MenuStyle.POPUP_BORDER_GOLD))
	_element(form, "element", "Element")
	if draft.kind in ["creature", "weapon"]:
		_number(form, "attack", "Attack")
	if draft.kind == "creature":
		_number(form, "hp", "Health")
	if draft.kind == "shield":
		_number(form, "block", "Damage blocked")
	_number(form, "cost", "Quanta cost")
	_element(form, "cost_element", "Cost element")
	if Adapter.has_cast(draft):
		_number(form, "cast_cost", "Ability cost")
		_element(form, "cast_element", "Ability element")
	var help := EditorWidgets.mini_label("Saved edits apply to new matches. In PVP, the host supplies the card settings.")
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(help)

func _number(form: Node, key: String, title: String) -> void:
	var field := SpinBox.new()
	field.min_value = Customization.RANGES[key][0]
	field.max_value = Customization.RANGES[key][1]
	field.step = 1
	field.value = int(draft[key])
	field.custom_minimum_size.y = 62
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field.get_line_edit().context_menu_enabled = false
	field.get_line_edit().add_theme_font_size_override("font_size", 24)
	field.value_changed.connect(func(value: float) -> void:
		draft[key] = int(value)
		if key == "block":
			draft.hp = int(value)
		_update_preview())
	_fields[key] = field
	var row := EditorWidgets.labeled_row(title, field, 210)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.add_child(row)

func _element(form: Node, key: String, title: String) -> void:
	var field := ThemedDropdown.make(&"tcg_menu")
	field.custom_minimum_size.y = 62
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for index in 13:
		field.add_icon_item(Adapter.pip_texture(index), catalog.ELEMENTS[index], index)
		field.set_item_text_color(index, Adapter.element_text_color(index))
	field.select(int(draft[key]))
	field.item_selected.connect(func(index: int) -> void:
		draft[key] = index
		_update_preview())
	_fields[key] = field
	var row := EditorWidgets.labeled_row(title, field, 210)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.add_child(row)

func _build_bottom_bar_content(bar: HBoxContainer) -> void:
	_button(bar, "RESET CARD", _reset)
	_status = EditorWidgets.status_label()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar.add_child(_status)
	MenuStyle.style_start_button(_button(bar, "SAVE TO MOD", _save))

func _update_preview() -> void:
	if _preview != null:
		_preview.update_card(Adapter.make_instance(draft))

func _choose_art() -> void:
	if str(draft.kind) == "pillar":
		return
	var picker := ArtPicker.new()
	picker.configure_upload(ProfileMgr.get_profile_path("mods/iconic_elements/art"), card_id,
		str(draft.get("art_path", "")))
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# ArtPicker owns the scrolling grid so its filter row stays pinned at the popup top.
	_art_picker = ModPopup.open_content(self, "CHOOSE CARD ART", picker, Vector2(1200, 650))
	_art_picker.z_index = 130
	picker.entry_selected.connect(func(entry: AssetEntry) -> void:
		draft.art_file = entry.path.get_file()
		draft.art_path = entry.path
		_update_preview()
		_art_picker.queue_free()
		_art_picker = null)
	picker.image_selected.connect(func(path: String) -> void:
		# CARD entries have no path and are handled by entry_selected. A non-empty path here is the
		# freshly imported profile-local image emitted by the shared upload workflow. Defer it because
		# clicking an existing uploaded thumbnail emits entry_selected immediately afterward.
		if not path.is_empty():
			_apply_uploaded_art.call_deferred(path))

func _apply_uploaded_art(path: String) -> void:
	if not is_instance_valid(_art_picker):
		return
	draft.art_file = path.get_file()
	draft.art_path = path
	_update_preview()
	_art_picker.queue_free()
	_art_picker = null

func changes() -> Dictionary:
	var result: Dictionary = {}
	for key: String in _fields:
		result[key] = int(draft[key])
	return result

func _save() -> void:
	_commit(changes(), "Card saved for new matches.")

func _reset() -> void:
	_commit({}, "Original stats and automatic artwork restored.")

func _commit(value: Dictionary, message: String) -> void:
	var result: Error = catalog.save_card(card_id, value)
	if result != OK:
		EditorWidgets.set_status(_status, "Could not save card: " + error_string(result), false)
		return
	draft = catalog.cards[card_id].duplicate(true)
	_initial = draft.duplicate(true)
	for key: String in _fields:
		if _fields[key] is SpinBox:
			_fields[key].set_value_no_signal(int(draft[key]))
		else:
			_fields[key].select(int(draft[key]))
	_update_preview()
	EditorWidgets.set_status(_status, message)
	saved.emit()

func _request_close() -> void:
	if draft == _initial:
		closed.emit()
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("UNSAVED CARD", "Discard the unsaved card changes?", "DISCARD", "KEEP EDITING")
	dialog.z_index = 150
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		closed.emit())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not is_instance_valid(_art_picker):
		get_viewport().set_input_as_handled()
		_request_close()
