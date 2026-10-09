class_name ParticleProfileButton
extends Button
## Square particle-preset profile with a bounded live preview.

const PREVIEW_PARTICLE_CAP := 48

var preset_id: StringName = &""
var preset: Resource
var display_name := ""
var _preview: Control
var _particles: CPUParticles2D
var _companion: Node2D
var _caption: Label
var _loop: Timer
var _selected := false
# Standalone profile buttons (for example the Elements card settings form) are live. A browser
# explicitly opts its many tiles out before they enter the tree, then activates only its budget.
var _preview_active := true

func _ready() -> void:
	clip_contents = true
	custom_minimum_size = Vector2(172, 172)
	_build()
	_refresh()

func configure(id: StringName, label: String, source: Resource, selected := false) -> void:
	preset_id = id
	display_name = label
	preset = source
	_selected = selected
	if is_node_ready():
		_refresh()

func set_selected(value: bool) -> void:
	_selected = value
	_apply_style()

func set_preview_active(value: bool) -> void:
	if _preview_active == value:
		return
	_preview_active = value
	_refresh()

func _build() -> void:
	text = ""
	_preview = Control.new()
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_preview.offset_bottom = -56
	add_child(_preview)
	_caption = Label.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_caption.offset_top = -56
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.max_lines_visible = 2
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_caption.add_theme_font_size_override("font_size", 16)
	_caption.add_theme_color_override("font_color", Color.WHITE)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 3)
	add_child(_caption)
	_loop = Timer.new()
	_loop.one_shot = false
	_loop.timeout.connect(_restart)
	add_child(_loop)
	resized.connect(_layout_preview)

func _refresh() -> void:
	if _caption == null:
		return
	_caption.text = display_name
	_clear_visual()
	_apply_style()
	if preset == null or not _preview_active:
		return
	var extent := maxf(72.0, minf(size.x, maxf(size.y - _caption_height(), 1.0)) * 0.72)
	_companion = preset.make_companion(extent)
	if _companion != null:
		_preview.add_child(_companion)
	else:
		_particles = CPUParticles2D.new()
		_preview.add_child(_particles)
		preset.apply_to(_particles, extent)
		_particles.amount = mini(_particles.amount, PREVIEW_PARTICLE_CAP)
		_particles.one_shot = false
		_particles.emitting = true
	_layout_preview()
	var cycle := maxf(0.45, float(preset.lifetime) + 0.12)
	_loop.start(cycle)
	_restart()

func _layout_preview() -> void:
	if _preview == null:
		return
	var caption_height := _caption_height()
	_preview.offset_bottom = -caption_height
	_caption.offset_top = -caption_height
	var center := Vector2(size.x * 0.5, maxf(1.0, size.y - caption_height) * 0.5)
	if _particles != null:
		_particles.position = center
	if _companion != null:
		_companion.position = center

func _caption_height() -> float:
	return maxf(56.0, _caption.get_theme_font("font").get_height(
		_caption.get_theme_font_size("font_size")) * 2.0 + 8.0)

func _restart() -> void:
	if _companion != null and _companion.has_method("restart"):
		_companion.call("restart")
	elif _particles != null:
		_particles.restart()
		_particles.emitting = true

func _clear_visual() -> void:
	if _loop != null:
		_loop.stop()
	if _particles != null:
		_particles.queue_free()
		_particles = null
	if _companion != null:
		_companion.queue_free()
		_companion = null

func _apply_style() -> void:
	for state: String in ["normal", "hover", "pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.075, 0.08, 0.11, 0.98).lightened(0.07 if state == "hover" else 0.0)
		style.border_color = Color("f2cc4d") if _selected else Color(0.36, 0.4, 0.5, 0.9)
		style.set_border_width_all(3 if _selected else 1)
		style.set_corner_radius_all(7)
		style.set_content_margin_all(5)
		add_theme_stylebox_override(state, style)
