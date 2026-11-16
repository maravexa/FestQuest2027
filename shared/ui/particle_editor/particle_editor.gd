class_name ParticleEditor
extends Control
## Shared live particle authoring overlay for core Icons TCG and alternate card rulesets.

const ACCENT := Color("63d7ff")
const Preset = preload("res://shared/types/particle_preset.gd")
const PresetLibrary = preload("res://shared/util/particle_preset_library.gd")
const ColorMappings = preload("res://shared/util/particle_color_mapping_library.gd")
const ORIGINAL_NAMES := ["Entropy", "Death", "Gravity", "Earth", "Life", "Fire", "Water", "Light", "Air", "Time", "Darkness", "Aether"]
## Particle swatches use full chroma so dimmer Original UI colors do not produce muddy sparks.
## Light and Darkness remain achromatic because saturation has no meaningful hue for white/black.
const ORIGINAL_COLORS := [Color("d300b8"), Color("38006e"), Color("f06c00"), Color("682a00"),
	Color("006b29"), Color("ff1000"), Color("002491"), Color("ffffff"), Color("00d7ff"),
	Color("f2ba00"), Color("747474"), Color("008b9f")]
const RAINBOW_COLORS := [Color("d32fbe"), Color("ff3426"), Color("f2cc4d"),
	Color("b4ee43"), Color("55b8ff"), Color("48206e"), Color("71f5ff")]

var context: StringName = &"core"
var card_source: Array = []
var card_tile_factory: Callable
## Optional host-owned field-card renderer. This is distinct from card_tile_factory, which remains
## the CardPickerPopup's catalogue tile factory. The callable receives the selected CardDefinition.
var card_preview_factory: Callable
## Optional host-owned Original quanta-orb resolver. The callable receives element 1–12.
var quick_color_texture_factory: Callable
## Optional host-owned backing renderer. IconsTD supplies its production-coloured tower-square
## preview through this seam so this shared editor never acquires a compile-time TD dependency.
## The callable receives the selected CardDefinition (or null) and returns a Control.
var particle_backdrop_factory: Callable
var preset: Resource = Preset.new()
var _fields: Dictionary = {}
var _preset_choice: OptionButton
var _preset_name_edit: LineEdit
var _edit_name_button: Button
var _preset_entries: Array[Dictionary] = []
var _loaded_entry_index := -1
var _preview_stage: Control
var _preview_canvas: Control
var _preview_pan := Vector2.ZERO
var _preview_dragging := false
var _card_host: Control
var _particles: CPUParticles2D
var _particle_companion: Node2D
var _color_picker: ColorPickerButton
var _rainbow: Button
var _quick_entries: Array[Dictionary] = []
var _quick_buttons: Array[Button] = []
var _quick_grid: GridContainer
var _selected_quick_index := -1
var _save_color_mapping_button: Button
var _auto: CheckBox
var _backdrop_toggle: CheckBox
var _loop_timer: Timer
var _status: Label
var _picker: CardPickerPopup
var _selected_card: CardDefinition
var _syncing := false
var _dirty := false
var _guard_dialog: StyledConfirmDialog
var _top_bar: BoxContainer
var _editor_split: SplitContainer
var _preview_column: VBoxContainer
var _controls_scroll: ScrollContainer

static func open_for(host: Node, p_context: StringName, cards: Array = [], tile_factory: Callable = Callable(),
		backdrop_factory: Callable = Callable(), preview_factory: Callable = Callable(),
		color_texture_factory: Callable = Callable()) -> Control:
	var editor = load("res://shared/ui/particle_editor/particle_editor.gd").new()
	editor.name = "ParticleEditor"
	editor.context = p_context
	editor.card_source = cards
	editor.card_tile_factory = tile_factory
	editor.particle_backdrop_factory = backdrop_factory
	editor.card_preview_factory = preview_factory
	editor.quick_color_texture_factory = color_texture_factory
	editor.process_mode = Node.PROCESS_MODE_ALWAYS
	editor.z_index = 1100
	editor.set_meta(&"overlay_owner", weakref(host))
	host.get_viewport().add_child(editor)
	return editor

func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	resized.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	_reload_library()
	if not _preset_entries.is_empty():
		_load_entry(0)
	else:
		_sync_controls_from_preset()
	_rebuild_preview_subject()
	_refresh_preview()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 28
	frame.offset_top = 24
	frame.offset_right = -28
	frame.offset_bottom = -24
	MenuStyle.apply_popup_panel(frame, ACCENT)
	add_child(frame)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	frame.add_child(root)
	_build_top(root)
	root.add_child(HSeparator.new())
	_editor_split = SplitContainer.new()
	_editor_split.name = "ParticleEditorSplit"
	_editor_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Both panes own half of the available width. A fixed positive split offset made the preview
	# absorb nearly the entire editor on wide windows, so CENTER appeared to use the editor pane too.
	_editor_split.split_offset = 0
	root.add_child(_editor_split)
	_build_preview(_editor_split)
	_build_controls(_editor_split)
	root.add_child(HSeparator.new())
	_build_actions(root)

func _build_top(parent: VBoxContainer) -> void:
	_top_bar = BoxContainer.new()
	_top_bar.add_theme_constant_override("separation", 8)
	parent.add_child(_top_bar)
	_top_bar.add_child(EditorWidgets.title_label("PARTICLE EDITOR", ACCENT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_child(spacer)
	_preset_choice = ThemedDropdown.make(_dropdown_theme_context())
	_preset_choice.custom_minimum_size = Vector2(430, 46)
	_preset_choice.item_selected.connect(_request_load_entry)
	_top_bar.add_child(_preset_choice)
	_preset_name_edit = LineEdit.new()
	_preset_name_edit.custom_minimum_size = Vector2(430, 46)
	_preset_name_edit.visible = false
	_preset_name_edit.text_changed.connect(_name_changed)
	_preset_name_edit.text_submitted.connect(func(_value: String) -> void: _set_name_editing(false))
	_top_bar.add_child(_preset_name_edit)
	_edit_name_button = _button(_top_bar, "EDIT", _toggle_name_editing)
	_edit_name_button.name = "EditParticlePresetName"
	_style_yellow_black(_edit_name_button)

func _build_controls(parent: SplitContainer) -> void:
	_controls_scroll = ScrollContainer.new()
	_controls_scroll.custom_minimum_size.x = 470
	_controls_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(_controls_scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 7)
	_controls_scroll.add_child(form)
	form.add_child(EditorWidgets.section_header("IDENTITY", ACCENT))
	_fields.id = _line("new_particle")
	form.add_child(EditorWidgets.labeled_row("Preset ID", _fields.id))
	form.add_child(EditorWidgets.section_header("COLOR", ACCENT))
	_color_picker = ColorPickerButton.new()
	_color_picker.custom_minimum_size = Vector2(160, 38)
	_color_picker.color_changed.connect(_custom_color_changed)
	form.add_child(EditorWidgets.labeled_row("Custom color", _color_picker))
	_save_color_mapping_button = _button(form, "SAVE COLOR MAP TO CORE", _save_quick_color_mapping)
	_save_color_mapping_button.name = "SaveParticleColorMapping"
	_save_color_mapping_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_color_mapping_button.disabled = true
	_save_color_mapping_button.tooltip_text = "Select a quick color, tune Custom color, then save that default to core."
	MenuStyle.style_start_button(_save_color_mapping_button)
	_rainbow = Button.new()
	_rainbow.name = "ParticleRainbowPalette"
	_rainbow.text = "RAINBOW"
	_rainbow.toggle_mode = true
	_rainbow.custom_minimum_size.y = 48
	_rainbow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rainbow.pressed.connect(_choose_rainbow)
	_style_rainbow_button(_rainbow)
	form.add_child(_rainbow)
	_quick_grid = GridContainer.new()
	_quick_grid.name = "ParticleQuickColorGrid"
	_quick_grid.columns = 6
	_quick_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quick_entries = _make_quick_entries()
	for index in _quick_entries.size():
		var entry: Dictionary = _quick_entries[index]
		var swatch := Button.new()
		swatch.text = ""
		swatch.alignment = HORIZONTAL_ALIGNMENT_CENTER
		swatch.tooltip_text = str(entry.name)
		swatch.custom_minimum_size.y = 52
		swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if quick_color_texture_factory.is_valid():
			swatch.icon = quick_color_texture_factory.call(entry.source_id) as Texture2D
			swatch.expand_icon = true
			swatch.add_theme_constant_override("icon_max_width", 42)
			swatch.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_swatch(swatch, entry.color)
		swatch.pressed.connect(_choose_quick_color.bind(index))
		_quick_buttons.append(swatch)
		_quick_grid.add_child(swatch)
	form.add_child(_quick_grid)
	form.add_child(EditorWidgets.section_header("EMISSION", ACCENT))
	_add_spin(form, "amount", "Particle count", 1, 1000, 1)
	_add_spin(form, "lifetime", "Lifetime (seconds)", 0.05, 10, 0.01)
	_add_spin(form, "explosiveness", "Burst simultaneity", 0, 1, 0.01)
	var emission_shape := ThemedDropdown.make(_dropdown_theme_context())
	emission_shape.add_item("Rectangle — scattered area", Preset.EmissionShape.RECTANGLE)
	emission_shape.add_item("Circle — spell ball", Preset.EmissionShape.CIRCLE)
	emission_shape.add_item("Point — beam / bolt", Preset.EmissionShape.POINT)
	emission_shape.add_item("Ring — orbit / aura", Preset.EmissionShape.RING)
	emission_shape.item_selected.connect(func(_index: int) -> void: _controls_changed())
	_fields.emission_shape = emission_shape
	form.add_child(EditorWidgets.labeled_row("Emission shape", emission_shape))
	_add_spin(form, "emission_width", "Emission width (card)", 0.01, 3, 0.01)
	_add_spin(form, "emission_height", "Emission height (card)", 0.01, 3, 0.01)
	_add_spin(form, "emission_inner_ratio", "Ring inner radius", 0, 0.95, 0.01)
	_add_spin(form, "origin_y", "Origin Y (card)", -2, 2, 0.01)
	form.add_child(EditorWidgets.section_header("MOTION + SHAPE", ACCENT))
	_add_spin(form, "direction_degrees", "Direction degrees", -180, 180, 1)
	_add_spin(form, "spread", "Spread degrees", 0, 180, 1)
	_add_spin(form, "gravity_x", "Gravity X", -1000, 1000, 1)
	_add_spin(form, "gravity_y", "Gravity Y", -1000, 1000, 1)
	_add_spin(form, "velocity_min", "Velocity minimum", 0, 2000, 1)
	_add_spin(form, "velocity_max", "Velocity maximum", 0, 2000, 1)
	_add_spin(form, "linear_accel_min", "Linear acceleration minimum", -2000, 2000, 1)
	_add_spin(form, "linear_accel_max", "Linear acceleration maximum", -2000, 2000, 1)
	_add_spin(form, "radial_accel_min", "Radial acceleration minimum", -2000, 2000, 1)
	_add_spin(form, "radial_accel_max", "Radial acceleration maximum", -2000, 2000, 1)
	_add_spin(form, "tangential_accel_min", "Curve acceleration minimum", -2000, 2000, 1)
	_add_spin(form, "tangential_accel_max", "Curve acceleration maximum", -2000, 2000, 1)
	_add_spin(form, "damping_min", "Damping minimum", 0, 2000, 1)
	_add_spin(form, "damping_max", "Damping maximum", 0, 2000, 1)
	_add_spin(form, "orbit_velocity_min", "Orbit minimum (turns/sec)", -5, 5, 0.01)
	_add_spin(form, "orbit_velocity_max", "Orbit maximum (turns/sec)", -5, 5, 0.01)
	_add_spin(form, "angle_min", "Starting angle minimum", -360, 360, 1)
	_add_spin(form, "angle_max", "Starting angle maximum", -360, 360, 1)
	_add_spin(form, "angular_velocity_min", "Rotation minimum (deg/sec)", -2000, 2000, 1)
	_add_spin(form, "angular_velocity_max", "Rotation maximum (deg/sec)", -2000, 2000, 1)
	_add_spin(form, "reference_extent", "Reference card width (0 = legacy)", 0, 1000, 1)
	var path_style := ThemedDropdown.make(_dropdown_theme_context())
	for label: String in ["Legacy particles", "Core + orbiting beam", "Dense fire beam", "Crackling lightning beam", "Branched lightning bolt", "Center impact", "Physical arrow"]:
		path_style.add_item(label)
	path_style.item_selected.connect(func(_index: int) -> void: _controls_changed())
	_fields.beam_controls=preload("res://shared/ui/beam_parameter_editor.gd").new()
	form.add_child(_fields.beam_controls)
	_fields.beam_controls.parameters_changed.connect(func(_values):_controls_changed())
	_fields.path_style = path_style
	form.add_child(EditorWidgets.labeled_row("Path family", path_style))
	_add_spin(form, "scale_min", "Scale minimum", 0.01, 20, 0.01)
	_add_spin(form, "scale_max", "Scale maximum", 0.01, 20, 0.01)
	var scale_curve := ThemedDropdown.make(_dropdown_theme_context())
	scale_curve.add_item("Constant", Preset.ScaleCurve.CONSTANT)
	scale_curve.add_item("Grow", Preset.ScaleCurve.GROW)
	scale_curve.add_item("Shrink", Preset.ScaleCurve.SHRINK)
	scale_curve.add_item("Burst — grow then shrink", Preset.ScaleCurve.BURST)
	scale_curve.item_selected.connect(func(_index: int) -> void: _controls_changed())
	_fields.scale_curve = scale_curve
	form.add_child(EditorWidgets.labeled_row("Scale over lifetime", scale_curve))
	var texture_shape := ThemedDropdown.make(_dropdown_theme_context())
	texture_shape.add_item("Glow — soft orb", Preset.TextureShape.GLOW)
	texture_shape.add_item("Flame — soft teardrop", Preset.TextureShape.FLAME)
	texture_shape.add_item("Spark — radiant point", Preset.TextureShape.SPARK)
	texture_shape.add_item("Frost — crystal", Preset.TextureShape.FROST)
	texture_shape.add_item("Smoke — soft cloud", Preset.TextureShape.SMOKE)
	texture_shape.add_item("Shard — debris", Preset.TextureShape.SHARD)
	texture_shape.add_item("Droplet — water / blood", Preset.TextureShape.DROPLET)
	texture_shape.add_item("Leaf — nature", Preset.TextureShape.LEAF)
	texture_shape.add_item("Streak — rain / rays", Preset.TextureShape.STREAK)
	texture_shape.item_selected.connect(func(_index: int) -> void: _controls_changed())
	_fields.texture_shape = texture_shape
	form.add_child(EditorWidgets.labeled_row("Particle texture", texture_shape))
	_add_spin(form, "texture_size", "Texture pixels", 8, 64, 1)
	_add_spin(form, "glow_power", "Glow softness", 0.5, 5, 0.05)
	form.add_child(EditorWidgets.section_header("ELECTRIC VISUAL", ACCENT))
	var visual_mode := ThemedDropdown.make(_dropdown_theme_context())
	visual_mode.add_item("Particles only", Preset.VisualMode.PARTICLES)
	visual_mode.add_item("Animated lightning bolt", Preset.VisualMode.LIGHTNING_BOLT)
	visual_mode.add_item("Electric scatter", Preset.VisualMode.ELECTRIC_SCATTER)
	visual_mode.add_item("Electric spell ball", Preset.VisualMode.ELECTRIC_BALL)
	visual_mode.add_item("Center explosion", Preset.VisualMode.CENTER_EXPLOSION)
	visual_mode.item_selected.connect(func(_index: int) -> void: _controls_changed())
	_fields.visual_mode = visual_mode
	form.add_child(EditorWidgets.labeled_row("Visual mode", visual_mode))
	_add_spin(form, "bolt_length", "Reach / filament length", 0.05, 4, 0.01)
	_add_spin(form, "bolt_width", "Stroke core width", 0.5, 24, 0.5)
	_add_spin(form, "bolt_segments", "Stroke segments", 3, 48, 1)
	_add_spin(form, "bolt_jitter", "Electrical jitter (card)", 0, 0.5, 0.01)
	_add_spin(form, "bolt_arc", "Primary arc (card)", -1, 1, 0.01)
	_add_spin(form, "bolt_branches", "Forks / extra arcs", 0, 8, 1)
	_add_spin(form, "bolt_refresh_rate", "Dance updates per second", 1, 60, 1)
	form.add_child(EditorWidgets.section_header("COLOR + TIMING", ACCENT))
	_add_spin(form, "brightness", "Brightness", 0, 2, 0.01)
	_add_spin(form, "opacity", "Opacity", 0, 1, 0.01)
	_add_spin(form, "fade_in", "Fade-in point", 0, 0.49, 0.01)
	_add_spin(form, "fade_out", "Fade-out point", 0.51, 1, 0.01)
	var blend := ThemedDropdown.make(_dropdown_theme_context())
	blend.add_item("Mix — crisp color", Preset.Blend.MIX)
	blend.add_item("Add — luminous glow", Preset.Blend.ADD)
	blend.item_selected.connect(func(_index: int) -> void: _controls_changed())
	_fields.blend_mode = blend
	form.add_child(EditorWidgets.labeled_row("Blend", blend))

func _build_preview(parent: SplitContainer) -> void:
	_preview_column = VBoxContainer.new()
	_preview_column.custom_minimum_size.x = 560
	_preview_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_column.add_theme_constant_override("separation", 8)
	parent.add_child(_preview_column)
	var controls := HFlowContainer.new()
	_preview_column.add_child(controls)
	if particle_backdrop_factory.is_valid():
		_backdrop_toggle = CheckBox.new()
		_backdrop_toggle.name = "ParticleBackdropToggle"
		_backdrop_toggle.text = "TD tower squares"
		_backdrop_toggle.tooltip_text = "Preview the emitter over the IconsTD field and tower footprint."
		_backdrop_toggle.button_pressed = true
		_backdrop_toggle.toggled.connect(func(_on: bool) -> void:
			_rebuild_preview_subject()
			_refresh_preview())
		controls.add_child(_backdrop_toggle)
	_button(controls, "CHOOSE CARD…", _open_card_picker)
	_button(controls, "CLEAR CARD", _clear_card)
	_button(controls, "BURST", _burst)
	var reset_view := _button(controls, "CENTER", _reset_preview_pan)
	reset_view.tooltip_text = "Center the card and particles in the preview."
	_auto = CheckBox.new()
	_auto.text = "Auto preview"
	_auto.button_pressed = true
	controls.add_child(_auto)
	_preview_stage = Control.new()
	_preview_stage.custom_minimum_size = Vector2(560, 440)
	_preview_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_stage.clip_contents = true
	_preview_stage.resized.connect(_layout_preview_canvas)
	var preview_bg := ColorRect.new()
	preview_bg.color = Color("11141b")
	preview_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_stage.add_child(preview_bg)
	_preview_canvas = Control.new()
	_preview_canvas.name = "ParticlePreviewCanvas"
	_preview_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_stage.add_child(_preview_canvas)
	_card_host = Control.new()
	_card_host.position = Vector2(-150, -150)
	_card_host.size = Vector2(300, 300)
	_preview_canvas.add_child(_card_host)
	_particles = CPUParticles2D.new()
	_particles.z_index = 10
	_preview_canvas.add_child(_particles)
	var pan_surface := Control.new()
	pan_surface.name = "ParticlePreviewPanSurface"
	pan_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pan_surface.mouse_filter = Control.MOUSE_FILTER_STOP
	pan_surface.mouse_default_cursor_shape = Control.CURSOR_MOVE
	pan_surface.tooltip_text = "Drag to pan the card and particles."
	pan_surface.gui_input.connect(_on_preview_pan_input)
	_preview_stage.add_child(pan_surface)
	_preview_column.add_child(_preview_stage)
	_layout_preview_canvas.call_deferred()
	_loop_timer = Timer.new()
	_loop_timer.wait_time = 1.2
	_loop_timer.timeout.connect(func() -> void:
		if _auto.button_pressed:
			_burst())
	add_child(_loop_timer)
	_loop_timer.start()

func _layout_preview_canvas() -> void:
	if _preview_canvas == null or _preview_stage == null:
		return
	_preview_canvas.position = _preview_stage.size * 0.5 + _preview_pan
	var logical_extent := 360.0 if _uses_particle_backdrop() else 300.0
	var fit := clampf(minf(_preview_stage.size.x, _preview_stage.size.y) * .78 / logical_extent, .1, 1.0)
	_preview_canvas.scale = Vector2.ONE * fit

func _apply_responsive_layout() -> void:
	if _editor_split == null or _top_bar == null or _preview_stage == null:
		return
	var stacked := size.x < 1100.0
	_editor_split.vertical = stacked
	_editor_split.split_offset = 0
	_top_bar.vertical = size.x < 700.0
	if stacked:
		_preview_column.custom_minimum_size.x = 0.0
		_controls_scroll.custom_minimum_size.x = 0.0
		# Preserve the authored 560:440 canvas while reserving a useful tuning viewport on short
		# landscape windows. Portrait layouts have room to retain the larger authoring canvas.
		var preview_height := clampf(size.y - 440.0, 160.0, 314.0)
		_preview_stage.custom_minimum_size = Vector2(roundf(preview_height * 560.0 / 440.0), preview_height)
		_preview_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_preview_stage.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		_preview_column.custom_minimum_size.x = 560.0
		_controls_scroll.custom_minimum_size.x = 470.0
		_preview_stage.custom_minimum_size = Vector2(560, 440)
		_preview_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_preview_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_layout_preview_canvas.call_deferred()

func _reset_preview_pan() -> void:
	_preview_pan = Vector2.ZERO
	_layout_preview_canvas()

func _on_preview_pan_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_MIDDLE:
			_preview_dragging = event.pressed
			if event.double_click:
				_reset_preview_pan()
			accept_event()
	elif event is InputEventMouseMotion and _preview_dragging:
		_preview_pan += event.relative
		_layout_preview_canvas()
		accept_event()
	elif event is InputEventScreenTouch:
		_preview_dragging = event.pressed
		accept_event()
	elif event is InputEventScreenDrag and _preview_dragging:
		_preview_pan += event.relative
		_layout_preview_canvas()
		accept_event()

func _build_actions(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	parent.add_child(bar)
	var left := HBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(left)
	var new_button := _button(left, "NEW", _request_new_preset)
	new_button.name = "NewParticlePreset"
	MenuStyle.style_dev_tool_button(new_button)
	_status = EditorWidgets.status_label()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	left.add_child(_status)
	var save_text := "SAVE TO CORE" if context == &"core" else "SAVE TO MOD"
	var save := _button(bar, save_text, _save)
	save.name = "SaveParticlePreset"
	if context == &"core":
		MenuStyle.style_start_button(save)
	else:
		MenuStyle.style_mod_button(save)
	if context == &"core" and not BuildProfile.allow_save_to_core():
		save.disabled = true
		save.tooltip_text = "This build cannot write project resources."
	var right := HBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(right)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var close := _button(right, "CLOSE", _request_close)
	close.name = "CloseParticleEditor"
	MenuStyle.style_exit_button(close)

func _add_spin(parent: VBoxContainer, key: String, label: String, minimum: float, maximum: float, step: float) -> void:
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.custom_minimum_size = Vector2(180, 36)
	spin.value_changed.connect(func(_value: float) -> void: _controls_changed())
	_fields[key] = spin
	parent.add_child(EditorWidgets.labeled_row(label, spin))

func _line(value: String) -> LineEdit:
	var line := LineEdit.new()
	line.text = value
	line.text_changed.connect(func(_text: String) -> void: _controls_changed())
	return line

func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 16, 110, 38)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _style_swatch(button: Button, color: Color) -> void:
	for state in ["normal", "hover", "pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color.lightened(0.14) if state == "hover" else color
		style.border_color = Color.WHITE if state == "pressed" else color.lightened(0.3)
		style.set_border_width_all(2)
		style.set_corner_radius_all(4)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", ColorUtil.readable_on_dark(color))

func _style_rainbow_button(button: Button) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.17, 0.34, 0.51, 0.68, 0.84, 1.0])
	gradient.colors = PackedColorArray(RAINBOW_COLORS)
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	texture.width = 512
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxTexture.new()
		style.texture = texture
		style.modulate_color = Color(1.15, 1.15, 1.15) if state == "hover" else Color.WHITE
		style.set_content_margin_all(6)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color.BLACK)
	button.add_theme_color_override("font_hover_color", Color.BLACK)
	button.add_theme_color_override("font_pressed_color", Color.BLACK)
	button.add_theme_color_override("font_outline_color", Color.WHITE)
	button.add_theme_constant_override("outline_size", 2)

func _style_yellow_black(button: Button) -> void:
	const YELLOW := Color("f2cc4d")
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.bg_color = Color.BLACK
		style.border_color = YELLOW.lightened(0.2) if state == "hover" else YELLOW
		style.set_border_width_all(3)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", YELLOW)
	button.add_theme_color_override("font_hover_color", YELLOW.lightened(0.2))

func _dropdown_theme_context() -> StringName:
	return &"td_menu" if context == &"icons_td" else &"tcg_menu"

func _make_quick_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if context == &"core":
		for faction: int in Constants.GUILD_LOAD_ORDER:
			var id := str(faction)
			var fallback: Color = Constants.GUILD_FILL_COLORS.get(faction, Color.GRAY)
			entries.append({
				"id": id,
				"source_id": faction,
				"name": str(Constants.GUILD_DISPLAY_NAMES.get(faction, "Faction %d" % faction)),
				"color": ColorMappings.color_for(context, id, fallback),
			})
	else:
		for index in ORIGINAL_COLORS.size():
			var id := str(index + 1)
			entries.append({
				"id": id,
				"source_id": index + 1,
				"name": ORIGINAL_NAMES[index],
				"color": ColorMappings.color_for(context, id, ORIGINAL_COLORS[index]),
			})
	return entries

func _choose_quick_color(index: int) -> void:
	if index < 0 or index >= _quick_entries.size():
		return
	_selected_quick_index = index
	var entry: Dictionary = _quick_entries[index]
	preset.palette_mode = Preset.Palette.SINGLE
	preset.palette_colors = PackedColorArray()
	_color_picker.color = entry.color
	var mapped_blend := ColorMappings.blend_mode_for(context, str(entry.id), preset.blend_mode)
	_fields.blend_mode.select(clampi(mapped_blend, Preset.Blend.MIX, Preset.Blend.ADD))
	_rainbow.set_pressed_no_signal(false)
	_save_color_mapping_button.disabled = not BuildProfile.allow_save_to_core()
	_controls_changed()

func _choose_rainbow() -> void:
	_selected_quick_index = -1
	_save_color_mapping_button.disabled = true
	_rainbow.set_pressed_no_signal(true)
	_controls_changed()

func _custom_color_changed(_color: Color) -> void:
	if _syncing:
		return
	# A deliberate color choice replaces an authored multi-color palette. Other field edits preserve
	# that palette so tuning motion or count does not silently flatten a catalogue template.
	preset.palette_mode = Preset.Palette.SINGLE
	preset.palette_colors = PackedColorArray()
	_rainbow.set_pressed_no_signal(false)
	_controls_changed()

func _save_quick_color_mapping() -> void:
	if _selected_quick_index < 0 or _selected_quick_index >= _quick_entries.size():
		EditorWidgets.set_status(_status, "Select a quick color before saving its default.", false)
		return
	if not BuildProfile.allow_save_to_core():
		EditorWidgets.set_status(_status, "This build cannot write core color mappings.", false)
		return
	var entry: Dictionary = _quick_entries[_selected_quick_index]
	var error := ColorMappings.save_color(context, str(entry.id), _color_picker.color,
		_fields.blend_mode.get_selected_id())
	if error != OK:
		EditorWidgets.set_status(_status, "Color mapping save failed (error %d)." % error, false)
		return
	entry.color = _color_picker.color
	_quick_entries[_selected_quick_index] = entry
	_style_swatch(_quick_buttons[_selected_quick_index], _color_picker.color)
	EditorWidgets.set_status(_status, "Saved %s particle color and blend to core." % str(entry.name))

func _controls_changed() -> void:
	if _syncing or _fields.is_empty() or _particles == null:
		return
	_read_controls_into_preset()
	_dirty = true
	_refresh_preview()

func _read_controls_into_preset() -> void:
	preload("res://shared/vfx/beam_parameters.gd").apply(preset,_fields.beam_controls.values())
	preset.preset_id = str(_fields.id.text)
	preset.display_name = _preset_name_edit.text.strip_edges()
	for key in ["amount", "texture_size", "bolt_segments", "bolt_branches"]:
		preset.set(key, int(_fields[key].value))
	for key in ["reference_extent", "lifetime", "explosiveness", "emission_width", "emission_height", "emission_inner_ratio", "origin_y",
		"direction_degrees", "spread", "velocity_min", "velocity_max", "linear_accel_min", "linear_accel_max", "radial_accel_min",
		"radial_accel_max", "tangential_accel_min", "tangential_accel_max", "damping_min",
		"damping_max", "orbit_velocity_min", "orbit_velocity_max", "angle_min", "angle_max",
		"angular_velocity_min", "angular_velocity_max", "scale_min", "scale_max",
		"glow_power", "bolt_length", "bolt_width", "bolt_jitter", "bolt_arc", "bolt_refresh_rate",
		"brightness", "opacity", "fade_in", "fade_out"]:
		preset.set(key, float(_fields[key].value))
	preset.gravity = Vector2(float(_fields.gravity_x.value), float(_fields.gravity_y.value))
	preset.emission_shape = _fields.emission_shape.get_selected_id()
	preset.texture_shape = _fields.texture_shape.get_selected_id()
	preset.scale_curve = _fields.scale_curve.get_selected_id()
	preset.visual_mode = _fields.visual_mode.get_selected_id()
	preset.path_style = _fields.path_style.get_selected_id()
	preset.blend_mode = _fields.blend_mode.get_selected_id()
	preset.base_color = _color_picker.color
	if _rainbow.button_pressed:
		preset.palette_mode = Preset.Palette.RAINBOW
		preset.palette_colors = PackedColorArray(RAINBOW_COLORS)
	else:
		preset.palette_mode = Preset.Palette.SINGLE

func _sync_controls_from_preset() -> void:
	_syncing = true
	_fields.beam_controls.load_values(preset)
	_fields.id.text = preset.preset_id
	_preset_name_edit.text = preset.display_name
	for key in ["reference_extent", "amount", "lifetime", "explosiveness", "emission_width", "emission_height", "emission_inner_ratio", "origin_y",
		"direction_degrees", "spread", "velocity_min", "velocity_max", "linear_accel_min", "linear_accel_max", "radial_accel_min",
		"radial_accel_max", "tangential_accel_min", "tangential_accel_max", "damping_min",
		"damping_max", "orbit_velocity_min", "orbit_velocity_max", "angle_min", "angle_max",
		"angular_velocity_min", "angular_velocity_max", "scale_min", "scale_max",
		"texture_size", "glow_power", "bolt_length", "bolt_width", "bolt_segments", "bolt_jitter",
		"bolt_arc", "bolt_branches", "bolt_refresh_rate", "brightness", "opacity", "fade_in", "fade_out"]:
		_fields[key].set_value_no_signal(float(preset.get(key)))
	_fields.gravity_x.set_value_no_signal(preset.gravity.x)
	_fields.gravity_y.set_value_no_signal(preset.gravity.y)
	_fields.emission_shape.select(preset.emission_shape)
	_fields.texture_shape.select(preset.texture_shape)
	_fields.scale_curve.select(preset.scale_curve)
	_fields.visual_mode.select(preset.visual_mode)
	_fields.path_style.select(preset.path_style)
	_fields.blend_mode.select(preset.blend_mode)
	_color_picker.color = preset.base_color
	_rainbow.set_pressed_no_signal(preset.palette_mode == Preset.Palette.RAINBOW)
	_syncing = false

func _refresh_preview() -> void:
	if _particles == null:
		return
	var extent := _preview_emission_extent()
	preset.apply_to(_particles, extent)
	var anchor_y := 0.5 if _uses_particle_backdrop() else 1.0
	var emitter_position := _card_host.position + _card_host.size * Vector2(0.5, anchor_y) + Vector2(0, extent * preset.origin_y)
	_particles.position = emitter_position
	if is_instance_valid(_particle_companion):
		_particle_companion.free()
	_particle_companion = preset.make_companion(extent)
	_particles.emitting = preset.path_style == Preset.PathStyle.LEGACY
	if _particle_companion != null:
		_particle_companion.position = emitter_position
		_particle_companion.z_index = 11
		_preview_canvas.add_child(_particle_companion)
	_loop_timer.wait_time = maxf(0.2, preset.lifetime + 0.18) if _loop_timer != null else 1.2
	_burst()

## Backdrop renderers can expose the logical emitting surface independently of their surrounding
## context. TD shows a 3×3 grid but tunes against the one center tower cell, not the whole board.
func _preview_emission_extent() -> float:
	var extent := minf(_card_host.size.x, _card_host.size.y)
	if _uses_particle_backdrop() and _card_host.get_child_count() > 0:
		var backdrop := _card_host.get_child(_card_host.get_child_count() - 1)
		if backdrop.has_method("particle_preview_extent"):
			return maxf(1.0, float(backdrop.call("particle_preview_extent")))
	return extent

func _burst() -> void:
	if _particles == null:
		return
	_particles.emitting = false
	if is_instance_valid(_particle_companion) and _particle_companion.has_method("restart"):
		_particle_companion.call("restart")
	else:
		_particles.restart()
		_particles.emitting = true

func _reload_library() -> void:
	_syncing = true
	_preset_entries = PresetLibrary.entries(context)
	_preset_choice.clear()
	for entry: Dictionary in _preset_entries:
		_preset_choice.add_item("%s  [%s]" % [entry.preset.display_name, str(entry.scope).to_upper()])
	_syncing = false

func _request_load_entry(index: int) -> void:
	if _syncing or index == _loaded_entry_index:
		return
	if _loaded_entry_index >= 0:
		_preset_choice.select(_loaded_entry_index)
	_request_guarded_transition(func() -> void: _load_entry(index))

func _load_entry(index: int) -> void:
	if index < 0 or index >= _preset_entries.size():
		return
	preset = (_preset_entries[index].preset as Resource).duplicate(true)
	_loaded_entry_index = index
	_preset_choice.select(index)
	_set_name_editing(false)
	_sync_controls_from_preset()
	_refresh_preview()
	_dirty = false
	EditorWidgets.set_status(_status, "Loaded %s" % _preset_entries[index].path)

func _request_new_preset() -> void:
	_request_guarded_transition(_new_preset)

func _new_preset() -> void:
	preset = Preset.new()
	_loaded_entry_index = -1
	_preset_choice.select(-1)
	_set_name_editing(false)
	_sync_controls_from_preset()
	_refresh_preview()
	_dirty = true
	EditorWidgets.set_status(_status, "New unsaved preset")

func _save() -> bool:
	_read_controls_into_preset()
	var id := PresetLibrary.sanitise_id(preset.preset_id)
	if id.is_empty():
		EditorWidgets.set_status(_status, "Preset ID must contain letters or numbers.", false)
		return false
	if preset.display_name.is_empty():
		EditorWidgets.set_status(_status, "Particle name cannot be empty.", false)
		return false
	preset.preset_id = id
	var to_core := context == &"core"
	var error := PresetLibrary.save(preset, context, to_core)
	if error != OK:
		EditorWidgets.set_status(_status, "Save failed (error %d)." % error, false)
		return false
	_reload_library()
	_loaded_entry_index = _find_saved_entry(id, "core" if to_core else "mod")
	if _loaded_entry_index >= 0:
		_preset_choice.select(_loaded_entry_index)
	_dirty = false
	EditorWidgets.set_status(_status, "Saved %s preset: %s" % ["core" if to_core else "mod", id])
	return true

func _find_saved_entry(id: String, scope: String) -> int:
	for index in _preset_entries.size():
		var entry: Dictionary = _preset_entries[index]
		if entry.scope == scope and entry.preset.preset_id == id:
			return index
	return -1

func _toggle_name_editing() -> void:
	_set_name_editing(_preset_choice.visible)

func _set_name_editing(editing: bool) -> void:
	_preset_choice.visible = not editing
	_preset_name_edit.visible = editing
	_edit_name_button.text = "DONE" if editing else "EDIT"
	if editing:
		_preset_name_edit.grab_focus.call_deferred()
		_preset_name_edit.select_all.call_deferred()

func _name_changed(value: String) -> void:
	if _syncing:
		return
	preset.display_name = value
	_dirty = true

func _request_close() -> void:
	_request_guarded_transition(queue_free)

func _request_guarded_transition(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	if is_instance_valid(_guard_dialog):
		return
	_guard_dialog = StyledConfirmDialog.new()
	_guard_dialog.setup("UNSAVED PARTICLE", "Save your particle changes before continuing?", "SAVE", "KEEP EDITING")
	_guard_dialog.setup_alt("DISCARD")
	_guard_dialog.set_confirm_destructive(false)
	_guard_dialog.z_index = 1600
	_guard_dialog.confirmed.connect(func() -> void:
		var dialog := _guard_dialog
		_guard_dialog = null
		dialog.queue_free()
		if _save():
			action.call())
	_guard_dialog.alt_chosen.connect(func() -> void:
		var dialog := _guard_dialog
		_guard_dialog = null
		dialog.queue_free()
		action.call())
	_guard_dialog.canceled.connect(func() -> void:
		var dialog := _guard_dialog
		_guard_dialog = null
		dialog.queue_free())
	add_child(_guard_dialog)
	_guard_dialog.popup()

func _open_card_picker() -> void:
	if card_source.is_empty():
		EditorWidgets.set_status(_status, "No card catalogue was supplied by this host.", false)
		return
	if _picker == null:
		_picker = CardPickerPopup.new()
		_picker.set_card_source(card_source)
		if card_tile_factory.is_valid():
			_picker.set_tile_factory(card_tile_factory)
		_picker.card_picked.connect(_set_card)
		_picker.dismissed.connect(func() -> void: _picker.close())
		add_child(_picker)
		await _picker.ready
		_picker.set_title("Layer Card Under Particles")
	_picker.open()

func _set_card(definition: CardDefinition) -> void:
	_selected_card = definition
	if _picker != null:
		_picker.close()
	_rebuild_preview_subject()
	_burst()

func _uses_particle_backdrop() -> bool:
	return _backdrop_toggle != null and _backdrop_toggle.button_pressed and particle_backdrop_factory.is_valid()

func _rebuild_preview_subject() -> void:
	for child in _card_host.get_children():
		child.queue_free()
	if _uses_particle_backdrop():
		_card_host.position = Vector2(-180, -180)
		_card_host.size = Vector2(360, 360)
		var backdrop: Control = particle_backdrop_factory.call(_selected_card) as Control
		if backdrop != null:
			backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_card_host.add_child(backdrop)
		return
	_card_host.position = Vector2(-150, -150)
	_card_host.size = Vector2(300, 300)
	if _selected_card == null:
		return
	var instance := TCGCardInstance.create_from_definition(_selected_card, true)
	var tile: Control
	if card_preview_factory.is_valid():
		tile = card_preview_factory.call(_selected_card) as Control
	else:
		var slot := CardSlot.new()
		tile = slot
		if slot.is_node_ready():
			slot.update_display(instance)
		else:
			slot.ready.connect(func() -> void: slot.update_display(instance), CONNECT_ONE_SHOT)
	if tile != null:
		tile.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_card_host.add_child(tile)

func _clear_card() -> void:
	_selected_card = null
	_rebuild_preview_subject()
	_refresh_preview()
