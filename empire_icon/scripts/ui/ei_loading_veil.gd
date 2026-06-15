## EILoadingVeil — the full-screen "fade to black + spinning ring + LOADING" veil shown while an
## Empire Icon match builds its world (terrain bake + the multi-thousand-node resource scatter). It
## mirrors the FF27 overworld's LoadingScreen so a match load reads as "the game is loading" rather
## than a frozen frame, but is self-contained (no ff27 dependency) so Empire Icon stays deletable.
##
## A CanvasLayer with PROCESS_MODE_ALWAYS so its spinner keeps animating even if the tree is paused
## and across the whole load. The match controller instantiates one, awaits fade_in(), builds the
## world (whose heavy work is amortized across frames), then awaits fade_out() and frees it.
class_name EILoadingVeil
extends CanvasLayer

const VEIL_LAYER: int = 130
const FADE_IN_TIME: float = 0.3
const FADE_OUT_TIME: float = 0.45
## Cyan-gold to match Empire Icon's title palette.
const RING_COLOR: Color = Color(0.25, 0.88, 0.72)

var _veil: ColorRect = null
var _content: CenterContainer = null
var _spinner: Control = null
var _alpha: float = 0.0


func _ready() -> void:
	layer = VEIL_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_set_alpha(0.0)


func _build_ui() -> void:
	# Black backdrop; STOP so clicks can't reach the match behind the veil.
	_veil = ColorRect.new()
	_veil.color = Color(0.0, 0.0, 0.0, 0.0)
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_veil)

	_content = CenterContainer.new()
	_content.set_anchors_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.modulate = Color(1.0, 1.0, 1.0, 0.0)
	add_child(_content)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 26)
	_content.add_child(column)

	_spinner = _RingSpinner.new()
	_spinner.custom_minimum_size = Vector2(120, 120)
	_spinner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	(_spinner as _RingSpinner).color = RING_COLOR
	column.add_child(_spinner)

	var label := Label.new()
	label.text = "LOADING"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", 40)
	label.add_theme_color_override("font_color", RING_COLOR)
	label.add_theme_constant_override("outline_size", 10)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	column.add_child(label)


## Fade the veil up to opaque black. Await before the heavy build so the spike is hidden.
func fade_in() -> void:
	visible = true
	await _tween_alpha(1.0, FADE_IN_TIME)
	# Guarantee one fully-opaque frame draws before the caller's first heavy batch.
	await get_tree().process_frame


## Fade the veil back out onto the loaded match.
func fade_out() -> void:
	await _tween_alpha(0.0, FADE_OUT_TIME)
	visible = false


func _tween_alpha(target: float, duration: float) -> void:
	if duration <= 0.0:
		_set_alpha(target)
		return
	var start_alpha: float = _alpha
	var start_ms: int = Time.get_ticks_msec()
	while true:
		var t: float = float(Time.get_ticks_msec() - start_ms) / (duration * 1000.0)
		if t >= 1.0:
			break
		_set_alpha(lerpf(start_alpha, target, t))
		await get_tree().process_frame
	_set_alpha(target)


func _set_alpha(a: float) -> void:
	_alpha = clampf(a, 0.0, 1.0)
	if _veil != null:
		_veil.color = Color(0.0, 0.0, 0.0, _alpha)
	if _content != null:
		_content.modulate = Color(1.0, 1.0, 1.0, _alpha)


## A code-drawn spinning ring (no texture asset): a dim full rim with a bright leading arc + bead.
class _RingSpinner extends Control:
	var color: Color = Color(0.25, 0.88, 0.72)
	var _angle: float = 0.0
	const SPIN_SPEED: float = 3.2

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_angle = fmod(_angle + SPIN_SPEED * delta, TAU)
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.42
		var w: float = maxf(4.0, r * 0.16)
		draw_arc(c, r, 0.0, TAU, 48, Color(color.r, color.g, color.b, 0.18), w, true)
		var sweep_end: float = _angle + TAU * 0.33
		draw_arc(c, r, _angle, sweep_end, 24, color, w, true)
		var head: Vector2 = c + Vector2(cos(sweep_end), sin(sweep_end)) * r
		draw_circle(head, w * 0.55, color)
