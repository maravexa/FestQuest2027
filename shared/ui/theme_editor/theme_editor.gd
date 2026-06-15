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

# Body layout references (the field list is hidden while the preview is fullscreen).
var _fields_scroll: ScrollContainer
var _preview_col: VBoxContainer

# Live "scene mock" preview. Rebuilds a representative, themed facsimile of the selected
# context's screen — a real menu layout whose buttons react to hover/press but do nothing — and
# restyles it from the working theme on every edit. A fullscreen toggle hides the field list so
# the mock fills the body between the top and bottom bars.
var _pv_frame: PanelContainer
var _pv_scene_root: Control
var _pv_bg: Panel
var _pv_widgets: Array[Control] = []
var _pv_fullscreen: bool = false
var _pv_fullscreen_btn: Button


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

	# Left: scrollable field list. Hidden while the preview is fullscreen.
	_fields_scroll = ScrollContainer.new()
	_fields_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fields_scroll.size_flags_stretch_ratio = 1.4
	body.add_child(_fields_scroll)

	_fields_container = VBoxContainer.new()
	_fields_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields_container.add_theme_constant_override("separation", 6)
	_fields_scroll.add_child(_fields_container)

	# Right: live preview. When the field list is hidden (fullscreen), this column keeps its
	# EXPAND_FILL and takes over the whole body, while the top and bottom bars stay put.
	_preview_col = VBoxContainer.new()
	_preview_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_col.size_flags_stretch_ratio = 1.0
	_preview_col.add_theme_constant_override("separation", 8)
	body.add_child(_preview_col)

	_build_preview_area(_preview_col)


func _build_preview_area(parent: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	parent.add_child(header)

	var pv_title := Label.new()
	pv_title.text = "PREVIEW"
	pv_title.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	header.add_child(pv_title)

	var hint := Label.new()
	hint.text = "live · buttons inert"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
	header.add_child(hint)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	_pv_fullscreen_btn = Button.new()
	_pv_fullscreen_btn.text = "⛶ Fullscreen"
	_pv_fullscreen_btn.focus_mode = Control.FOCUS_NONE
	MenuStyle.style_menu_button(_pv_fullscreen_btn, 14, 140, 32)
	_pv_fullscreen_btn.pressed.connect(_toggle_preview_fullscreen)
	header.add_child(_pv_fullscreen_btn)

	# The framed stage the mock screen is drawn into. Clips so an oversized mock never spills past
	# the preview area in the small (docked) state.
	_pv_frame = PanelContainer.new()
	_pv_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pv_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pv_frame.clip_contents = true
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.02, 0.02, 0.03, 1.0)
	frame_style.border_color = Color(0.3, 0.3, 0.35, 0.8)
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(6)
	_pv_frame.add_theme_stylebox_override("panel", frame_style)
	parent.add_child(_pv_frame)


## Fullscreen toggle: hides the field list so the preview column (which keeps its EXPAND_FILL)
## takes over the whole body. The top bar (title / context / close) and bottom bar (Save to Core /
## Reset / Revert) stay visible, so edits are still reachable while previewing big.
func _toggle_preview_fullscreen() -> void:
	_pv_fullscreen = not _pv_fullscreen
	if _fields_scroll != null:
		_fields_scroll.visible = not _pv_fullscreen
	_pv_fullscreen_btn.text = "⛶ Exit Fullscreen" if _pv_fullscreen else "⛶ Fullscreen"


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
	_restyle_preview()


## Rebuilds the mock for the current context, then restyles it. Called when the context (and so
## the mock's layout) changes; per-field edits call _restyle_preview() alone so the live mock —
## and any button the user is hovering — isn't torn down mid-interaction.
func _refresh_preview() -> void:
	if _working == null or _pv_frame == null:
		return
	_rebuild_preview_scene()
	_restyle_preview()


# ──────────────────────────────────────────────────────────────────────────
# Scene mock — a representative facsimile of the selected context's screen
# ──────────────────────────────────────────────────────────────────────────
# Laid out like the real menu so edits read in context. Every themeable widget is tagged with a
# "pv_role" meta and collected in _pv_widgets; _restyle_preview() walks that list and paints each
# from the working theme. Buttons are built enabled (so hover/press states show) but wired to
# nothing — pure dummies that demonstrate the styling without performing any action.

func _rebuild_preview_scene() -> void:
	_pv_widgets.clear()
	_pv_bg = null
	if _pv_scene_root != null and is_instance_valid(_pv_scene_root):
		_pv_frame.remove_child(_pv_scene_root)
		_pv_scene_root.queue_free()

	_pv_scene_root = Control.new()
	_pv_scene_root.clip_contents = true
	_pv_frame.add_child(_pv_scene_root)

	# Background fills the whole stage (themed to bg_solid in _restyle_preview).
	_pv_bg = Panel.new()
	_pv_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pv_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pv_scene_root.add_child(_pv_bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 24)
	_pv_scene_root.add_child(margin)

	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 14)
	margin.add_child(content)

	match _preview_family(_context):
		&"title": _build_pv_title(content)
		&"cybergirl": _build_pv_cybergirl(content)
		&"play": _build_pv_play(content)
		&"profile": _build_pv_profile(content)
		_: _build_pv_menu(content)


## Generic mini-game menu: a heading over a centered button stack with a primary and a back/exit.
func _build_pv_menu(content: VBoxContainer) -> void:
	content.add_child(_pv_label(_preview_heading_text(_context), &"title"))
	content.add_child(_pv_label("— Main Menu —", &"faint"))
	content.add_child(_pv_spacer(6))
	var col := _pv_column()
	content.add_child(col)
	col.add_child(_pv_button("Play", &"btn_primary"))
	col.add_child(_pv_button("Deck Builder", &"btn_plain"))
	col.add_child(_pv_button("Collection", &"btn_plain"))
	col.add_child(_pv_button("Settings", &"btn_plain"))
	col.add_child(_pv_button("Back", &"btn_danger"))


## Title screen: the two-column layout (Overworld | Mini-Games), CyberGIRL included.
func _build_pv_title(content: VBoxContainer) -> void:
	content.add_child(_pv_label("FESTQUEST 2027", &"title"))
	content.add_child(_pv_spacer(8))
	var cols := HBoxContainer.new()
	cols.alignment = BoxContainer.ALIGNMENT_CENTER
	cols.add_theme_constant_override("separation", 36)
	content.add_child(cols)

	var left := _pv_column()
	cols.add_child(left)
	left.add_child(_pv_label("— Overworld —", &"heading"))
	left.add_child(_pv_button("Continue", &"btn_plain"))
	left.add_child(_pv_button("Enter the Overworld", &"btn_primary"))
	left.add_child(_pv_button("Quit", &"btn_danger"))

	var right := _pv_column()
	cols.add_child(right)
	right.add_child(_pv_label("— Mini-Games —", &"heading"))
	right.add_child(_pv_button("Icons & Minions", &"btn_plain"))
	right.add_child(_pv_button("Empire Icon", &"btn_plain"))
	right.add_child(_pv_button("CyberGIRL", &"btn_plain"))


## CyberGIRL: the diegetic triptych of layer options over an Open / Power Off row.
func _build_pv_cybergirl(content: VBoxContainer) -> void:
	content.add_child(_pv_label("CYBERGIRL", &"title"))
	content.add_child(_pv_label("Gameplay Inventory Reality Link", &"faint"))
	content.add_child(_pv_spacer(8))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	content.add_child(row)
	for opt: String in ["Icons TCG", "FestQuest", "Datashards"]:
		row.add_child(_pv_option_cell(opt))
	content.add_child(_pv_spacer(8))
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 12)
	content.add_child(btns)
	btns.add_child(_pv_button("Open", &"btn_primary"))
	btns.add_child(_pv_button("Power Off", &"btn_danger"))


## In-match HUD: a stretched top bar with readouts over a centered action row.
func _build_pv_play(content: VBoxContainer) -> void:
	var top := _pv_panel(&"panel")
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	top.add_child(top_row)
	top_row.add_child(_pv_label(_preview_heading_text(_context), &"heading"))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(sp)
	top_row.add_child(_pv_label("HP 100    ◆ 250", &"body"))
	content.add_child(top)
	content.add_child(_pv_spacer(6))
	content.add_child(_pv_label("— In-Match HUD —", &"faint"))
	content.add_child(_pv_spacer(6))
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	actions.add_child(_pv_button("Attack", &"btn_primary"))
	actions.add_child(_pv_button("Ability", &"btn_plain"))
	actions.add_child(_pv_button("End Turn", &"btn_plain"))
	actions.add_child(_pv_button("Forfeit", &"btn_danger"))


## Profile bar: a stretched bar of cell chips with a trailing menu button.
func _build_pv_profile(content: VBoxContainer) -> void:
	content.add_child(_pv_label(_preview_heading_text(_context), &"heading"))
	content.add_child(_pv_label("Profile Bar", &"faint"))
	content.add_child(_pv_spacer(8))
	var bar := _pv_panel(&"panel")
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)
	row.add_child(_pv_label("Player One", &"body"))
	for chip: String in ["Shop", "Decks", "Console"]:
		row.add_child(_pv_chip(chip))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	row.add_child(_pv_button("Menu", &"btn_plain"))
	content.add_child(bar)


# ── Mock element factories (each tags + registers a themeable widget) ──────

func _pv_label(text: String, role: StringName) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.set_meta("pv_role", role)
	_pv_widgets.append(l)
	return l


func _pv_button(text: String, role: StringName) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE   # inert dummy: shows hover/press, never holds focus or acts
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size = Vector2(210, 42)
	b.set_meta("pv_role", role)
	_pv_widgets.append(b)
	return b


func _pv_panel(role: StringName) -> PanelContainer:
	var p := PanelContainer.new()
	p.set_meta("pv_role", role)
	_pv_widgets.append(p)
	return p


func _pv_option_cell(title: String) -> PanelContainer:
	var panel := _pv_panel(&"panel")
	panel.custom_minimum_size = Vector2(150, 110)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	v.add_child(_pv_label(title, &"heading"))
	v.add_child(_pv_label("Select ▸", &"body"))
	return panel


func _pv_chip(text: String) -> PanelContainer:
	var chip := _pv_panel(&"cell")
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 4)
	m.add_theme_constant_override("margin_bottom", 4)
	chip.add_child(m)
	m.add_child(_pv_label(text, &"body"))
	return chip


func _pv_column() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 10)
	return col


func _pv_spacer(height: int) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, height)
	return s


## Which mock layout a context maps to.
func _preview_family(context: StringName) -> StringName:
	var s := String(context)
	if context == &"main_title":
		return &"title"
	if context == &"cybergirl":
		return &"cybergirl"
	if s.ends_with("_play"):
		return &"play"
	if s.ends_with("_profile"):
		return &"profile"
	return &"menu"


## The branded heading text shown in the mock for a context.
func _preview_heading_text(context: StringName) -> String:
	var s := String(context)
	if context == &"main_title":
		return "FESTQUEST 2027"
	if context == &"cybergirl":
		return "CYBERGIRL"
	if s.begins_with("tcg"):
		return "ICONS & MINIONS"
	if s.begins_with("td"):
		return "ICONS TD"
	if s.begins_with("empire"):
		return "EMPIRE ICON"
	if s.begins_with("fq"):
		return "FESTQUEST"
	return UIThemeMgr.get_context_display_name(context)


# ── Restyle: paint the mock from the working theme ─────────────────────────

func _restyle_preview() -> void:
	if _working == null or _pv_scene_root == null:
		return
	var t := _working
	if _pv_bg != null:
		MenuStyle.apply_themed_background(_pv_bg, t)
	for w: Control in _pv_widgets:
		if not is_instance_valid(w):
			continue
		var role: StringName = w.get_meta("pv_role", &"")
		match role:
			&"title":
				_skin_label(w as Label, t.accent, t.heading_size)
			&"heading":
				_skin_label(w as Label, t.text_primary, maxi(14, t.heading_size * 2 / 3))
			&"body":
				_skin_label(w as Label, t.text_dim, t.body_size)
			&"faint":
				_skin_label(w as Label, t.text_faint, t.body_size)
			&"btn_plain":
				MenuStyle.apply_button_theme(w as Button, t)
				_apply_weight(w, "font")
			&"btn_primary":
				_skin_accent_button(w as Button, t)
			&"btn_danger":
				_skin_danger_button(w as Button, t)
			&"panel":
				w.add_theme_stylebox_override("panel", MenuStyle.themed_box(t, t.bg_panel, t.border_accent))
			&"cell":
				w.add_theme_stylebox_override("panel", MenuStyle.themed_box(t, t.bg_cell, t.border_faint))


func _skin_label(lbl: Label, color: Color, size: int) -> void:
	if lbl == null:
		return
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_constant_override("outline_size", _working.outline_size)
	lbl.add_theme_color_override("font_outline_color", _working.outline_color)
	_apply_weight(lbl, "font")


## A "primary/start"-flavoured button: themed fill, but bordered and lettered in the accent so the
## accent token reads in a menu context — mirroring how the real menus mark their primary action.
func _skin_accent_button(btn: Button, t: UITheme) -> void:
	if btn == null:
		return
	btn.add_theme_stylebox_override("normal", MenuStyle.themed_box(t, t.bg_cell, t.accent))
	var hover := MenuStyle.themed_box(t, t.bg_hover, t.accent.lightened(0.25))
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("pressed", MenuStyle.themed_box(t, t.bg_pressed, t.accent))
	btn.add_theme_color_override("font_color", t.accent)
	btn.add_theme_color_override("font_hover_color", t.accent.lightened(0.3))
	btn.add_theme_color_override("font_pressed_color", t.text_dim)
	_apply_weight(btn, "font")


## A "danger/exit"-flavoured button: danger fill with primary-text lettering. Mirrors
## MenuStyle.style_exit_button but sourced from the theme's danger tokens.
func _skin_danger_button(btn: Button, t: UITheme) -> void:
	if btn == null:
		return
	btn.add_theme_stylebox_override("normal", MenuStyle.themed_box(t, t.danger, t.text_primary))
	btn.add_theme_stylebox_override("hover", MenuStyle.themed_box(t, t.danger.lightened(0.12), t.text_primary))
	btn.add_theme_stylebox_override("focus", MenuStyle.themed_box(t, t.danger.lightened(0.12), t.text_primary))
	btn.add_theme_stylebox_override("pressed", MenuStyle.themed_box(t, t.danger_dim, t.text_primary))
	btn.add_theme_color_override("font_color", t.text_primary)
	btn.add_theme_color_override("font_hover_color", t.text_hover)
	btn.add_theme_color_override("font_pressed_color", t.text_dim)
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
