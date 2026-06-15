## ThemeEditor — the single, context-aware Unified Theme Editor.
##
## One scene drives every themeable context. Open it with open(context_id); a dropdown
## at the top switches which context's UITheme is being edited (this is how button-less
## contexts like the profile bar are reached). Edits update an in-memory working copy and
## live-preview through UIThemeMgr.preview_theme(); "Save to Core" commits the working
## theme to res://shared/data/themes/<context>/<id>.tres (ResourceSaver), exactly like the
## Card/Deck editors, so it can be git-committed.
##
## Drop-in overlay: instantiate the scene, add it as a child of a high layer, then call
## open(context). It runs while the tree is paused (process_mode ALWAYS) so it works from
## a mini-game's pause screen. Emits `closed` when dismissed.
class_name ThemeEditor
extends Control

signal closed

var _context: StringName = &"main_title"
var _working: UITheme = null
var _context_ids: Array[StringName] = []

# Chrome references
var _context_dropdown: OptionButton
var _fields_container: VBoxContainer
var _status_label: Label

# Live preview widget references
var _pv_panel: PanelContainer
var _pv_vbox: VBoxContainer
var _pv_heading: Label
var _pv_body: Label
var _pv_btn_normal: Button
var _pv_btn_danger: Button
var _pv_cell: Panel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_context_ids = UIThemeMgr.get_context_ids()
	_build_ui()


## Public entry point — sets the context being edited and populates the editor.
func open(context_id: StringName) -> void:
	if context_id != &"":
		_context = context_id
	var idx := _context_ids.find(_context)
	if _context_dropdown != null and idx >= 0:
		_context_dropdown.select(idx)
	_load_working()
	_rebuild_fields()
	_refresh_preview()
	_set_status("Editing: %s" % UIThemeMgr.get_context_display_name(_context), false)


## Convenience: instantiate the editor into `host`'s viewport (so it overlays the same
## screen, viewport-correct) and open it at `context_id`. Returns the editor instance.
static func open_for(context_id: StringName, host: Node) -> ThemeEditor:
	var editor: ThemeEditor = (load("res://shared/ui/theme_editor/theme_editor.tscn") as PackedScene).instantiate() as ThemeEditor
	host.get_viewport().add_child(editor)
	editor.open(context_id)
	return editor


# ──────────────────────────────────────────────────────────────────────────
# UI construction
# ──────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Dimmed backdrop that swallows clicks behind the editor.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.6)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	# Inset framed panel.
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 40
	frame.offset_top = 40
	frame.offset_right = -40
	frame.offset_bottom = -40
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.06, 0.06, 0.08, 0.98)
	frame_style.border_color = Color(0.8, 0.6, 0.0, 0.85)
	frame_style.set_border_width_all(2)
	frame_style.set_corner_radius_all(10)
	frame_style.content_margin_left = 18
	frame_style.content_margin_right = 18
	frame_style.content_margin_top = 14
	frame_style.content_margin_bottom = 14
	frame.add_theme_stylebox_override("panel", frame_style)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	_build_top_bar(col)
	col.add_child(HSeparator.new())
	_build_body(col)
	col.add_child(HSeparator.new())
	_build_bottom_bar(col)


func _build_top_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	var title := Label.new()
	title.text = "THEME EDITOR"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	bar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var ctx_label := Label.new()
	ctx_label.text = "Context:"
	ctx_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	bar.add_child(ctx_label)

	_context_dropdown = OptionButton.new()
	_context_dropdown.custom_minimum_size = Vector2(260, 0)
	for ctx: StringName in _context_ids:
		_context_dropdown.add_item(UIThemeMgr.get_context_display_name(ctx))
	_context_dropdown.item_selected.connect(_on_context_selected)
	bar.add_child(_context_dropdown)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	MenuStyle.style_menu_button(close_btn, 16, 130, 36)
	close_btn.pressed.connect(_on_close_pressed)
	bar.add_child(close_btn)


func _build_body(parent: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(body)

	# Left: scrollable field list.
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.4
	body.add_child(scroll)

	_fields_container = VBoxContainer.new()
	_fields_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields_container.add_theme_constant_override("separation", 6)
	scroll.add_child(_fields_container)

	# Right: live preview.
	var preview_col := VBoxContainer.new()
	preview_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_col.size_flags_stretch_ratio = 1.0
	preview_col.add_theme_constant_override("separation", 8)
	body.add_child(preview_col)

	var pv_title := Label.new()
	pv_title.text = "PREVIEW"
	pv_title.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	preview_col.add_child(pv_title)

	_build_preview_widgets(preview_col)


func _build_preview_widgets(parent: VBoxContainer) -> void:
	_pv_panel = PanelContainer.new()
	parent.add_child(_pv_panel)

	_pv_vbox = VBoxContainer.new()
	_pv_panel.add_child(_pv_vbox)

	_pv_heading = Label.new()
	_pv_heading.text = "Heading Text"
	_pv_vbox.add_child(_pv_heading)

	_pv_body = Label.new()
	_pv_body.text = "Body copy and subtitle text reads in the dimmed tone."
	_pv_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pv_vbox.add_child(_pv_body)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	_pv_vbox.add_child(btn_row)

	_pv_btn_normal = Button.new()
	_pv_btn_normal.text = "Button"
	btn_row.add_child(_pv_btn_normal)

	_pv_btn_danger = Button.new()
	_pv_btn_danger.text = "Danger"
	btn_row.add_child(_pv_btn_danger)

	_pv_cell = Panel.new()
	_pv_cell.custom_minimum_size = Vector2(0, 40)
	_pv_vbox.add_child(_pv_cell)


func _build_bottom_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	var save_btn := Button.new()
	save_btn.text = "Save to Core"
	MenuStyle.style_menu_button(save_btn, 16, 150, 40)
	MenuStyle.style_start_button(save_btn)
	save_btn.pressed.connect(_on_save_pressed)
	bar.add_child(save_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Default"
	MenuStyle.style_menu_button(reset_btn, 16, 160, 40)
	reset_btn.pressed.connect(_on_reset_pressed)
	bar.add_child(reset_btn)

	var revert_btn := Button.new()
	revert_btn.text = "Revert"
	MenuStyle.style_menu_button(revert_btn, 16, 110, 40)
	revert_btn.pressed.connect(_on_revert_pressed)
	bar.add_child(revert_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	bar.add_child(_status_label)


# ──────────────────────────────────────────────────────────────────────────
# Field list (rebuilt whenever the working theme or context changes)
# ──────────────────────────────────────────────────────────────────────────

func _rebuild_fields() -> void:
	for child: Node in _fields_container.get_children():
		child.queue_free()

	_add_section("Background Colors")
	_add_color_field("Solid Background", _working.bg_solid, func(c: Color) -> void: _working.bg_solid = c)
	_add_color_field("Panel / Popup Fill", _working.bg_panel, func(c: Color) -> void: _working.bg_panel = c)
	_add_color_field("Cell / Button Fill", _working.bg_cell, func(c: Color) -> void: _working.bg_cell = c)
	_add_color_field("Hover Fill", _working.bg_hover, func(c: Color) -> void: _working.bg_hover = c)
	_add_color_field("Pressed Fill", _working.bg_pressed, func(c: Color) -> void: _working.bg_pressed = c)

	_add_section("Text Colors")
	_add_color_field("Primary Text", _working.text_primary, func(c: Color) -> void: _working.text_primary = c)
	_add_color_field("Dim Text", _working.text_dim, func(c: Color) -> void: _working.text_dim = c)
	_add_color_field("Faint Text", _working.text_faint, func(c: Color) -> void: _working.text_faint = c)
	_add_color_field("Hover Text", _working.text_hover, func(c: Color) -> void: _working.text_hover = c)
	_add_color_field("Disabled Text", _working.text_disabled, func(c: Color) -> void: _working.text_disabled = c)
	_add_color_field("Danger", _working.danger, func(c: Color) -> void: _working.danger = c)
	_add_color_field("Danger (dim)", _working.danger_dim, func(c: Color) -> void: _working.danger_dim = c)
	_add_color_field("Accent", _working.accent, func(c: Color) -> void: _working.accent = c)

	_add_section("Border Colors")
	_add_color_field("Border (normal)", _working.border_normal, func(c: Color) -> void: _working.border_normal = c)
	_add_color_field("Border (faint)", _working.border_faint, func(c: Color) -> void: _working.border_faint = c)
	_add_color_field("Border (accent)", _working.border_accent, func(c: Color) -> void: _working.border_accent = c)

	_add_section("Text / Fonts")
	_add_float_field("Font Weight (bold)", _working.font_weight, 0.0, 1.5, 0.05, func(v: float) -> void: _working.font_weight = v)
	_add_int_field("Heading Size", _working.heading_size, 8, 160, func(v: int) -> void: _working.heading_size = v)
	_add_int_field("Body Size", _working.body_size, 6, 96, func(v: int) -> void: _working.body_size = v)
	_add_int_field("Text Outline Size", _working.outline_size, 0, 16, func(v: int) -> void: _working.outline_size = v)
	_add_color_field("Text Outline Color", _working.outline_color, func(c: Color) -> void: _working.outline_color = c)

	_add_section("Borders")
	_add_int_field("Border Width (0 = off)", _working.border_width, 0, 16, func(v: int) -> void: _working.border_width = v)
	_add_int_field("Corner Radius (0 = square)", _working.corner_radius, 0, 40, func(v: int) -> void: _working.corner_radius = v)

	_add_section("Spacing")
	_add_int_field("Padding — Horizontal", _working.content_margin_h, 0, 80, func(v: int) -> void: _working.content_margin_h = v)
	_add_int_field("Padding — Vertical", _working.content_margin_v, 0, 80, func(v: int) -> void: _working.content_margin_v = v)
	_add_int_field("Item Separation", _working.separation, 0, 80, func(v: int) -> void: _working.separation = v)

	_add_text_overrides_section()


func _add_section(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title.to_upper()
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	_fields_container.add_child(lbl)


func _add_color_field(label_text: String, value: Color, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(140, 28)
	picker.color = value
	picker.edit_alpha = true
	picker.color_changed.connect(func(c: Color) -> void:
		setter.call(c)
		_on_field_changed()
	)
	row.add_child(picker)


func _add_int_field(label_text: String, value: int, min_v: int, max_v: int, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = 1
	spin.value = value
	spin.custom_minimum_size = Vector2(120, 0)
	spin.value_changed.connect(func(v: float) -> void:
		setter.call(int(round(v)))
		_on_field_changed()
	)
	row.add_child(spin)


func _add_float_field(label_text: String, value: float, min_v: float, max_v: float, step: float, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(120, 0)
	spin.value_changed.connect(func(v: float) -> void:
		setter.call(v)
		_on_field_changed()
	)
	row.add_child(spin)


func _make_field_row(label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(210, 0)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	row.add_child(lbl)
	_fields_container.add_child(row)
	return row


func _add_text_overrides_section() -> void:
	_add_section("Button / Label Text")
	var hint := Label.new()
	hint.text = "Override visible text for tagged widgets (theme_key → text)."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fields_container.add_child(hint)

	for key: StringName in _working.text_overrides.keys():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key_lbl := Label.new()
		key_lbl.text = String(key)
		key_lbl.custom_minimum_size = Vector2(180, 0)
		key_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
		row.add_child(key_lbl)
		var val_edit := LineEdit.new()
		val_edit.text = String(_working.text_overrides[key])
		val_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		val_edit.text_changed.connect(func(t: String) -> void:
			_working.text_overrides[key] = t
			_on_field_changed()
		)
		row.add_child(val_edit)
		var rm := Button.new()
		rm.text = "✕"
		rm.pressed.connect(func() -> void:
			_working.text_overrides.erase(key)
			_rebuild_fields()
			_on_field_changed()
		)
		row.add_child(rm)
		_fields_container.add_child(row)

	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 8)
	add_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var new_key := LineEdit.new()
	new_key.placeholder_text = "theme_key"
	new_key.custom_minimum_size = Vector2(180, 0)
	add_row.add_child(new_key)
	var new_val := LineEdit.new()
	new_val.placeholder_text = "text"
	new_val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_row.add_child(new_val)
	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.pressed.connect(func() -> void:
		var k := new_key.text.strip_edges()
		if k.is_empty():
			return
		_working.text_overrides[StringName(k)] = new_val.text
		_rebuild_fields()
		_on_field_changed()
	)
	add_row.add_child(add_btn)
	_fields_container.add_child(add_row)


# ──────────────────────────────────────────────────────────────────────────
# Live preview
# ──────────────────────────────────────────────────────────────────────────

func _on_field_changed() -> void:
	UIThemeMgr.preview_theme(_working)
	_refresh_preview()


func _refresh_preview() -> void:
	if _working == null or _pv_panel == null:
		return
	_pv_vbox.add_theme_constant_override("separation", _working.separation)
	_pv_panel.add_theme_stylebox_override("panel", _style_box(_working.bg_panel, _working.border_accent))

	_pv_heading.add_theme_color_override("font_color", _working.text_primary)
	_pv_heading.add_theme_font_size_override("font_size", _working.heading_size)
	_pv_heading.add_theme_constant_override("outline_size", _working.outline_size)
	_pv_heading.add_theme_color_override("font_outline_color", _working.outline_color)
	_apply_weight(_pv_heading, "font")

	_pv_body.add_theme_color_override("font_color", _working.text_dim)
	_pv_body.add_theme_font_size_override("font_size", _working.body_size)
	_apply_weight(_pv_body, "font")

	_style_button(_pv_btn_normal, _working.bg_cell)
	_style_button(_pv_btn_danger, _working.danger)

	_pv_cell.add_theme_stylebox_override("panel", _style_box(_working.bg_cell, _working.border_faint))


func _style_box(fill: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(_working.border_width)
	sb.set_corner_radius_all(_working.corner_radius)
	sb.content_margin_left = _working.content_margin_h
	sb.content_margin_right = _working.content_margin_h
	sb.content_margin_top = _working.content_margin_v
	sb.content_margin_bottom = _working.content_margin_v
	return sb


func _style_button(btn: Button, fill: Color) -> void:
	btn.add_theme_stylebox_override("normal", _style_box(fill, _working.border_normal))
	btn.add_theme_stylebox_override("hover", _style_box(_working.bg_hover, _working.border_normal))
	btn.add_theme_stylebox_override("pressed", _style_box(_working.bg_pressed, _working.border_normal))
	btn.add_theme_color_override("font_color", _working.text_primary)
	btn.add_theme_color_override("font_hover_color", _working.text_hover)
	_apply_weight(btn, "font")


func _apply_weight(ctrl: Control, font_key: String) -> void:
	if _working.font_weight > 0.0:
		var base: Font = ctrl.get_theme_font(font_key)
		if base == null:
			base = ThemeDB.fallback_font
		var fv := FontVariation.new()
		fv.base_font = base
		fv.variation_embolden = _working.font_weight
		ctrl.add_theme_font_override(font_key, fv)
	else:
		ctrl.remove_theme_font_override(font_key)


# ──────────────────────────────────────────────────────────────────────────
# Actions
# ──────────────────────────────────────────────────────────────────────────

func _load_working() -> void:
	_working = UIThemeMgr.get_theme(_context).clone()
	_working.context_id = _context
	if _working.theme_id == &"":
		_working.theme_id = &"default"


func _on_context_selected(index: int) -> void:
	if index < 0 or index >= _context_ids.size():
		return
	# Discard any uncommitted preview on the context we're leaving.
	UIThemeMgr.revert_to_committed(_context)
	_context = _context_ids[index]
	_load_working()
	_rebuild_fields()
	_refresh_preview()
	_set_status("Editing: %s" % UIThemeMgr.get_context_display_name(_context), false)


func _on_save_pressed() -> void:
	var err := UIThemeMgr.save_theme_to_core(_working)
	if err == OK:
		_set_status("Saved to core → %s" % _path_hint(), false)
		# Re-clone from the now-committed baseline so further edits stack cleanly.
		_working = UIThemeMgr.get_theme(_context).clone()
		_working.context_id = _context
	else:
		_set_status("Save to core failed (err %d). Project files may be read-only." % err, true)


func _on_reset_pressed() -> void:
	_working = UIThemeMgr.make_default_theme(_context)
	_working.context_id = _context
	UIThemeMgr.preview_theme(_working)
	_rebuild_fields()
	_refresh_preview()
	_set_status("Reset to built-in default (not yet saved).", false)


func _on_revert_pressed() -> void:
	UIThemeMgr.revert_to_committed(_context)
	_load_working()
	_rebuild_fields()
	_refresh_preview()
	_set_status("Reverted to last committed theme.", false)


func _on_close_pressed() -> void:
	# Drop any uncommitted preview so closing without saving doesn't leave it active.
	UIThemeMgr.revert_to_committed(_context)
	closed.emit()
	queue_free()


func _set_status(text: String, is_error: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override(
		"font_color", Color(0.95, 0.55, 0.35) if is_error else Color(0.7, 0.85, 0.7))


func _path_hint() -> String:
	return "res://shared/data/themes/%s/%s.tres" % [_context, _working.theme_id]


## Escape closes the editor. Handled at the _input phase (not _unhandled_input) and consumed,
## so it intercepts hosts that read Escape in their own _input (Icons TCG, Empire Icon) — the
## editor is the last-added node in the viewport, so its _input runs first.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close_pressed()
