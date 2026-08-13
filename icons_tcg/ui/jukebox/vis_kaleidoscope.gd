## VisKaleidoscope — a mirrored polar figure, and the one visualisation that draws on the GPU
## instead of the CPU.
##
## A real kaleidoscope is a wedge reflected in a ring of mirrors, which is a per-PIXEL operation:
## fold the angle into one wedge, mirror it, and read the spectrum along the radius. Done in _draw()
## that means stamping a polygon N times and living with polygon edges; done in a fragment shader it
## is three lines and every pixel of the figure is continuous.
##
## It owns a full-rect ColorRect child running kaleidoscope.gdshader and feeds it uniforms; its own
## `_draw()` is empty. That split is the point: everything a fragment shader is good at (per-pixel
## polar maths, smooth gradients, a figure that fills the stage) is free here and expensive in
## `_draw()`, while everything `_draw()` is good at (discrete shapes, per-object state) is awkward
## in a shader. This is the seam for anyone wanting the second kind.
##
## The spectrum crosses to the GPU as a 1-pixel-tall texture — x is the band, red is its energy —
## because a texture is a single upload where a uniform float array would be one call per element.
##
## PERFORMANCE: this is the only visualiser whose cost scales with the size of the stage rather than
## with the number of things drawn, which on the Compatibility renderer and an integrated GPU is the
## thing to watch. The shader is kept branch-free and loop-free for that reason. If it ever needs to
## grow, measure before and after — `tools/verify_audio.gd` is not a profiler.
extends JukeboxVisualizer

const SHADER_PATH: String = "res://icons_tcg/ui/jukebox/kaleidoscope.gdshader"

## Mirror count in the polar fold. Six is the classic three-mirror kaleidoscope.
const SEGMENTS: float = 6.0

## Smoothing applied to the band texture on the way to the GPU. The shader interpolates ACROSS
## bands, but nothing stops a band jumping frame to frame, and a shader magnifies that into a
## flicker over a large area — far more visible than the same jump on one thin bar.
const BAND_FALL: float = 0.86

var _rect: ColorRect = null
var _material: ShaderMaterial = null
var _texture: ImageTexture = null
var _image: Image = null
var _levels: PackedByteArray = PackedByteArray()
var _smoothed: PackedFloat32Array = PackedFloat32Array()
var _elapsed: float = 0.0


func _ready() -> void:
	var shader: Shader = load(SHADER_PATH) as Shader
	if shader == null:
		# A visualiser must never blank the tab: without the shader this simply draws nothing, and
		# the warning says why.
		push_warning("VisKaleidoscope: shader failed to load from %s" % SHADER_PATH)
		return
	_material = ShaderMaterial.new()
	_material.shader = shader

	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.color = Color(1.0, 1.0, 1.0, 1.0)
	_rect.material = _material
	add_child(_rect)


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	if _material != null:
		_elapsed += get_process_delta_time()
		_upload_bands(new_bands)
		_material.set_shader_parameter("accent", accent)
		_material.set_shader_parameter("accent_dim", accent_dim)
		# The hue-wheel ramp, resolved on the CPU into "start here, step by this much" — picking the
		# shorter way around the wheel is a decision, and a fragment shader is the wrong place to
		# make one a million times a frame.
		_material.set_shader_parameter("hue_wheel", 1.0 if palette_wheel else 0.0)
		_material.set_shader_parameter("hsv_from", Vector3(accent_dim.h, accent_dim.s, accent_dim.v))
		_material.set_shader_parameter("hsv_step", Vector3(
			fposmod(accent.h - accent_dim.h + 0.5, 1.0) - 0.5,
			accent.s - accent_dim.s,
			accent.v - accent_dim.v))
		_material.set_shader_parameter("elapsed", _elapsed)
		_material.set_shader_parameter("peak", new_peak)
		_material.set_shader_parameter("segments", SEGMENTS)
		_material.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
	super.push_analysis(new_bands, new_samples, new_peak)


## Writes the (smoothed) spectrum into the 1×N band texture the shader samples.
func _upload_bands(new_bands: PackedFloat32Array) -> void:
	var count: int = new_bands.size()
	if count <= 0:
		return
	if _smoothed.size() != count:
		_smoothed.resize(count)
		_smoothed.fill(0.0)
		_levels.resize(count * 4)
		_levels.fill(0)
		_image = Image.create_from_data(count, 1, false, Image.FORMAT_RGBA8, _levels)
		_texture = ImageTexture.create_from_image(_image)
		_material.set_shader_parameter("bands_tex", _texture)
	for i: int in count:
		_smoothed[i] = maxf(new_bands[i], _smoothed[i] * BAND_FALL)
		var level: int = int(clampf(_smoothed[i], 0.0, 1.0) * 255.0)
		# Only red is read by the shader; the rest of the pixel is padding for a format every
		# driver on the target hardware definitely supports.
		_levels[i * 4] = level
		_levels[i * 4 + 3] = 255
	_image = Image.create_from_data(count, 1, false, Image.FORMAT_RGBA8, _levels)
	_texture.update(_image)
