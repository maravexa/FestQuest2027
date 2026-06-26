## VegetationTintChannel — selects HOW a per-instance tint reaches a MultiMesh under the
## Compatibility renderer (Phase 2, inert). Three strategies mirror the Phase-1 A/B/C smoke test
## (ff27/dev/veg_mm_color_smoketest.gd); the developer confirms which actually renders on the
## target GPU and the harness can switch live.
##
## The smoke test has NOT been run/recorded yet, so DEFAULT_CHANNEL is a PREDICTION, not a verified
## result. STD_VERTEX (StandardMaterial3D vertex colour) is the most standard path and the safest
## predicted-pass; SHADER_CUSTOM is preferred IF it passes (INSTANCE_CUSTOM is a full vec4 — tint
## now, spare per-instance floats for growth/wind later).
##
## Nothing in the live pipeline references this. Used only by VegetationMultiMeshPool + the harness.
class_name VegetationTintChannel
extends RefCounted

enum Channel {
	STD_VERTEX,    ## A: StandardMaterial3D, vertex_color_use_as_albedo + use_colors + set_instance_color
	SHADER_COLOR,  ## B: shader ALBEDO = COLOR.rgb + use_colors + set_instance_color
	SHADER_CUSTOM, ## C: shader ALBEDO = INSTANCE_CUSTOM.rgb + use_custom_data + set_instance_custom_data
}

# DEFAULT_CHANNEL chosen BLIND (harness unavailable this sprint; overworld is alpha).
# STD_VERTEX = StandardMaterial3D + vertex_color_use_as_albedo + multimesh.use_colors:
#   the most battle-tested per-instance MultiMesh color path on the GL Compatibility
#   renderer, so it minimizes the catastrophic failure mode (all instances black /
#   white / one flat color). It does NOT guarantee look-fidelity.
# DEFERRED / accepted cosmetic risk until the harness can run:
#   - promotion-pop: dormant buffered plant (StandardMaterial tint) vs promoted
#     GLB-dressed node (textured GLB material) may visibly differ at the boundary.
#   - tinting trades the GLB texture for solid-color foliage.
# UPGRADE PATH (when harness is runnable, flip this one line after confirming):
#   - SHADER_CUSTOM (C): richer per-instance data (tint + spare floats).
#   - toon-shader-backed COLOR (B variant): best cel-shaded look match
#     (build on the existing toon.gdshader `use_vertex_color` branch).
const DEFAULT_CHANNEL: Channel = Channel.STD_VERTEX

## Unshaded so the per-instance tint reads unambiguously (same intent as the smoke test). Production
## would fold the tint into the lit toon shader (multiply against the GLB texture); that is Phase 3+.
const _COLOR_CODE: String = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() {\n\tALBEDO = COLOR.rgb;\n}\n"
const _CUSTOM_CODE: String = "shader_type spatial;\nrender_mode unshaded;\nvarying vec4 inst_custom;\nvoid vertex() {\n\tinst_custom = INSTANCE_CUSTOM;\n}\nvoid fragment() {\n\tALBEDO = inst_custom.rgb;\n}\n"

var channel: int


func _init(p_channel: int = DEFAULT_CHANNEL) -> void:
	channel = p_channel


## True when this channel writes through the custom-data buffer rather than the colour buffer.
func uses_custom_data() -> bool:
	return channel == Channel.SHADER_CUSTOM


## Enable the right per-instance buffer on a fresh MultiMesh. MUST be called BEFORE instance_count
## is assigned, or the buffer is not allocated.
func configure_multimesh(mm: MultiMesh) -> void:
	if channel == Channel.SHADER_CUSTOM:
		mm.use_custom_data = true
	else:
		mm.use_colors = true


## The material that drives ALBEDO from the per-instance tint for this channel. Applied by the pool
## as material_override on the bucket's MultiMeshInstance3D (so the tint is visible regardless of the
## baked GLB materials — a Phase-2 visualisation choice; production multiplies tint into the real
## material instead).
func make_material() -> Material:
	match channel:
		Channel.STD_VERTEX:
			var sm: StandardMaterial3D = StandardMaterial3D.new()
			sm.vertex_color_use_as_albedo = true
			sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			return sm
		Channel.SHADER_COLOR:
			return _shader_material(_COLOR_CODE)
		Channel.SHADER_CUSTOM:
			return _shader_material(_CUSTOM_CODE)
	return null


## Write a tint to one instance through the active channel.
func set_instance_tint(mm: MultiMesh, index: int, tint: Color) -> void:
	if channel == Channel.SHADER_CUSTOM:
		mm.set_instance_custom_data(index, tint)
	else:
		mm.set_instance_color(index, tint)


## Read a tint back (used by the pool's swap-remove to copy the moved instance's colour).
func get_instance_tint(mm: MultiMesh, index: int) -> Color:
	if channel == Channel.SHADER_CUSTOM:
		return mm.get_instance_custom_data(index)
	return mm.get_instance_color(index)


## Human-readable channel name for the harness label.
func channel_name() -> String:
	match channel:
		Channel.STD_VERTEX:
			return "A: STD_VERTEX (StandardMaterial3D + use_colors)"
		Channel.SHADER_COLOR:
			return "B: SHADER_COLOR (ALBEDO=COLOR + use_colors)"
		Channel.SHADER_CUSTOM:
			return "C: SHADER_CUSTOM (ALBEDO=INSTANCE_CUSTOM + use_custom_data)"
	return "?"


func _shader_material(code: String) -> ShaderMaterial:
	var sh: Shader = Shader.new()
	sh.code = code
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = sh
	return m
