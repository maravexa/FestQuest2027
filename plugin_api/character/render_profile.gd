## RenderProfile — the diegetic high-vs-low-poly system, implemented as a RENDER PATH (not geometry
## reduction). The SAME high-fidelity character renders through a selectable profile:
##
##   • "native" — full fidelity: a normally-sized SubViewport, linear upscale, no retro shaders.
##   • "retro"  — a low-resolution SubViewport with nearest-neighbour upscale (the pixelation), plus the
##                PSX screen post-shader (retro_post: colour-depth cut + ordered dither). The per-material
##                vertex-snap / affine-UV shader (retro_psx) is applied on demand via set_geometry_psx().
##
## The in-fiction game context picks the profile: the player avatar is high fidelity in the cyberpunk
## present, and the SAME avatar reads as a chunky PSX character inside an "in-VR-game" fantasy-festival
## layer — without ever swapping meshes. This is intentional and diegetic (see the task brief).
##
## ORTHOGONAL to Godot's built-in automatic mesh LOD: leave `visibility_range_*` / import LODs ENABLED for
## performance. That is a distance-based triangle-count optimisation; the retro AESTHETIC is this render
## path. They compose — a retro character still benefits from LOD at distance. Genuinely chunky SILHOUETTES
## (rare) are a BUILD step, not a render path — see geometry_decimation.gd, never live decimation.
##
## Usage: instance RenderProfile (a SubViewportContainer), add it to a Control tree, populate its viewport
## via world_root() with a Camera3D + lighting + the assembled character, then toggle set_profile().
class_name RenderProfile
extends SubViewportContainer

enum Profile { NATIVE = 0, RETRO = 1 }

## Target vertical resolution of the retro viewport (px). The container downscales to roughly this via an
## integer `stretch_shrink`, then upscales back with nearest filtering — that round trip IS the pixelation.
const RETRO_HEIGHT: int = 240

const _POST_SHADER: Shader = preload("res://plugin_api/character/retro_post.gdshader")
const _PSX_SHADER: Shader = preload("res://plugin_api/character/retro_psx.gdshader")

var _viewport: SubViewport
var _profile: int = Profile.NATIVE
var _post_mat: ShaderMaterial
## mesh (MeshInstance3D) -> its pre-retro material_override, so set_geometry_psx(false) restores exactly.
var _saved_overrides: Dictionary = {}


func _init() -> void:
	# stretch=true lets the container drive the viewport resolution via stretch_shrink (the retro downscale).
	stretch = true
	stretch_shrink = 1
	_viewport = SubViewport.new()
	_viewport.name = "RenderViewport"
	_viewport.own_world_3d = true  # the character lives in this viewport's own 3D world.
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = _POST_SHADER
	resized.connect(_sync_shrink)


## The SubViewport the caller populates with a Camera3D, lighting, and the assembled character subtree.
func world_root() -> SubViewport:
	return _viewport


## The current profile.
func get_profile() -> int:
	return _profile


## Switches the render path at runtime. RETRO downscales the viewport (stretch_shrink) with nearest upscale
## and enables the post shader; NATIVE restores full-res linear with no post shader. Idempotent.
func set_profile(profile: int) -> void:
	_profile = profile
	if profile == Profile.RETRO:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		material = _post_mat
	else:
		texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
		material = null
	_sync_shrink()


## Tunes the retro post shader (colour levels / dither). Lets a context dial the look (see the report-back
## on best per-context settings). No-op values out of a sane range are clamped by the shader's hints.
func set_retro_params(color_levels: float, dither_strength: float) -> void:
	_post_mat.set_shader_parameter("color_levels", color_levels)
	_post_mat.set_shader_parameter("dither_strength", dither_strength)


## Applies (or removes) the per-material PSX vertex-snap / affine-UV shader on every mesh under `model_root`.
## This is the geometry half of the retro look; it is OPTIONAL because it replaces source materials (suits
## the flat-shaded bodies). Originals are saved and restored, so toggling is lossless.
func set_geometry_psx(model_root: Node3D, enabled: bool) -> void:
	if model_root == null:
		return
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null:
			continue
		if enabled:
			if not _saved_overrides.has(mi):
				_saved_overrides[mi] = mi.material_override
			var mat := ShaderMaterial.new()
			mat.shader = _PSX_SHADER
			mi.material_override = mat
		elif _saved_overrides.has(mi):
			mi.material_override = _saved_overrides[mi]
			_saved_overrides.erase(mi)


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## Keeps the integer downscale in step with the profile: 1 (full res) for NATIVE, and for RETRO the smallest
## shrink that brings the container height down to ~RETRO_HEIGHT (so the look is resolution-independent).
func _sync_shrink() -> void:
	if _profile != Profile.RETRO:
		stretch_shrink = 1
		return
	var h: float = size.y
	if h < 1.0:
		stretch_shrink = 1
		return
	stretch_shrink = maxi(1, int(round(h / float(RETRO_HEIGHT))))
