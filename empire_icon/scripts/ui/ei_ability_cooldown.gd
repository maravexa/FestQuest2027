## EIAbilityCooldown — a translucent overlay for an Empire Icon god-ability button. While the ability
## is on cooldown it GREYS OUT the button and draws a CIRCULAR (ring) progress bar that counts the
## cooldown down, with the remaining whole seconds in the centre of the ring. When the ability is ready
## it hides itself entirely so the card art reads clean.
##
## Self-contained (mirrors EIProgressButton): set `remaining_source` (a Callable returning the seconds
## of cooldown left) and `total` (the full cooldown length), add it as a full-rect, mouse-ignore child
## of the ability button, and it polls the getter each frame — showing only while a cooldown runs. The
## ring stays a true circle on a non-square (picture-left / text-right) button via shader aspect
## correction, sized to the button's height and centred.
class_name EIAbilityCooldown
extends Control

## () -> float : seconds of cooldown remaining (≤ 0 → ability ready, overlay hidden).
var remaining_source: Callable = Callable()
## Full cooldown length (seconds) the ring fraction is measured against.
var total: float = 120.0

## Blue sweep (matches the in-world research ring) over a dark track, plus a flat dark grey-out so the
## whole button reads as unavailable while the ring counts down.
const RING_FILL: Color = Color(0.55, 0.72, 1.0, 0.95)
const RING_TRACK: Color = Color(0.0, 0.0, 0.0, 0.55)
const DIM: Color = Color(0.0, 0.0, 0.0, 0.5)

var _dim: ColorRect = null
var _ring: ColorRect = null
var _ring_mat: ShaderMaterial = null
var _label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# Flat grey-out over the entire button.
	_dim = ColorRect.new()
	_dim.color = DIM
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	# The circular countdown ring (a canvas_item shader; aspect-corrected so it stays a true circle).
	_ring = ColorRect.new()
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ring_mat = _make_ring_material()
	_ring.material = _ring_mat
	add_child(_ring)

	# Remaining whole seconds, centred in the ring.
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_label.add_theme_constant_override("outline_size", 4)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)

	visible = false


func _process(_delta: float) -> void:
	if not remaining_source.is_valid():
		visible = false
		return
	var rem: float = float(remaining_source.call())
	if rem <= 0.05:
		visible = false
		return
	visible = true
	var frac: float = clampf(rem / maxf(total, 0.001), 0.0, 1.0)
	_ring_mat.set_shader_parameter("progress", frac)
	_ring_mat.set_shader_parameter("rect_size", size)
	_label.text = str(int(ceil(rem)))


func _make_ring_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("progress", 1.0)
	mat.set_shader_parameter("rect_size", Vector2(1.0, 1.0))
	mat.set_shader_parameter("fill_color", RING_FILL)
	mat.set_shader_parameter("track_color", RING_TRACK)
	return mat


# Centred donut ring whose filled arc shrinks clockwise from 12 o'clock as `progress` (the remaining
# fraction) drops to 0. `rect_size` keeps it a true circle (sized to the button height) on a wide button.
const _SHADER_CODE := """shader_type canvas_item;

uniform float progress = 0.0;
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform vec4 fill_color : source_color = vec4(0.55, 0.72, 1.0, 0.95);
uniform vec4 track_color : source_color = vec4(0.0, 0.0, 0.0, 0.55);

void fragment() {
	float aspect = rect_size.x / max(rect_size.y, 1.0);
	vec2 p = UV - vec2(0.5);
	p.x *= aspect;  // express both axes in half-height units so the ring is circular
	float r = length(p);
	if (r > 0.42 || r < 0.28) {
		COLOR.a = 0.0;
	} else {
		float ang = atan(p.x, -p.y) / (2.0 * PI);  // 0 at top, clockwise
		ang = fract(ang);
		if (ang <= progress) {
			COLOR = fill_color;
		} else {
			COLOR = track_color;
		}
	}
}
"""
