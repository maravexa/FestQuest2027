## Scene-local authored false-infrared experiment. No full-screen pass or extra lights.
extends RefCounted
var strength := 0.0
var _variants: Dictionary = {}
var _bindings: Array[Dictionary] = []
const TONES := {"floor":0.36,"stone":0.82,"trim":0.65,"seat":0.13,"recess":0.045,"metal":0.10,"banner":0.19}
const KNOWN_SHADERS := ["res://ff27/shaders/toon.gdshader","res://plugin_api/character/skin_tattoo.gdshader","res://shared/3d/garment_tint.gdshader"]

func prepare(world: IAWorld) -> void:
	# Review only the stock arena's two scans, architecture classes and migrated body_v1.
	# Custom maps, characters, unknown surfaces and semantic VFX deliberately keep originals.
	if world._coliseum != null:
		for mesh: MeshInstance3D in world._coliseum.find_children("Coliseum_*","MeshInstance3D",false,false):
			var category := String(mesh.name).trim_prefix("Coliseum_")
			if TONES.has(category): _bind_override(mesh,TONES[category])
	for node: Node in world.get_children():
		if node is StaticBody3D and node.name.begins_with("Cover"):
			for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",false,false):
				if mesh.material_override == world._wall_material: _bind_override(mesh,TONES.stone)
	for pawn: IAPawn in world.all_pawns():
		if pawn._model == null or pawn._model.get_meta(&"body_version",&"") != CharacterStandard.BODY_VERSION: continue
		for mesh: MeshInstance3D in pawn._model.find_children("*","MeshInstance3D",true,false):
			if mesh.mesh == null: continue
			var skin: bool = BodyRegionMap.has_region_data(mesh.mesh) or mesh.get_meta(HumanoidBodyShape.MORPH_NS_META,"") == "face"
			var cloth := String(mesh.name).begins_with("CharOutfit_archmagetunic_") or String(mesh.name).begins_with("CharOutfit_leggings_highwaist_ankle_") or String(mesh.name).begins_with("CharOutfit_mh_culturalibre_male_boots_")
			if not skin and not cloth: continue
			for surface: int in mesh.mesh.get_surface_count():
				if skin and not HumanoidSkin._is_skin_surface(mesh,surface): continue
				var original := mesh.get_active_material(surface)
				var variant := _variant(original,0.95 if skin else 0.16)
				if variant == null: continue
				_bindings.append({"mesh":weakref(mesh),"surface":surface,"original":mesh.get_surface_override_material(surface),"variant":variant})
				mesh.set_surface_override_material(surface,variant)
	# Normal-strength variants warm in the existing scene while it is mounting, without a second render.
	set_strength(float(MiniGameSettings.video_index(&"arena",&"black_sun"))*0.5, true)

func _bind_override(mesh: MeshInstance3D, tone: float) -> void:
	var original := mesh.material_override
	var variant := _variant(original,tone)
	if variant == null: return
	_bindings.append({"mesh":weakref(mesh),"surface":-1,"original":original,"variant":variant})
	mesh.material_override = variant

func _variant(original: Material, tone: float) -> ShaderMaterial:
	if original == null: return null
	var key := "%d:%.3f"%[original.get_instance_id(),tone]
	if _variants.has(key): return _variants[key]
	var code := ""
	if original is StandardMaterial3D:
		var variant := _standard_variant(original,tone)
		_variants[key] = variant
		return variant
	elif original is ShaderMaterial and original.shader != null and original.shader.resource_path in KNOWN_SHADERS:
		code = original.shader.code
	else: return null
	var fragment := code.find("void fragment()")
	if fragment < 0: return null
	var opening := code.find("{",fragment)
	var closing := opening+1
	var depth := 1
	while closing < code.length() and depth > 0:
		if code[closing] == "{": depth += 1
		elif code[closing] == "}": depth -= 1
		closing += 1
	if depth != 0: return null
	# Tonal target is explicitly authored by material class. Visible luminance retains texture detail,
	# never estimates infrared reflectance. Existing normals, roughness, UVs and light code survive.
	code = code.insert(closing-1,"\nif (infrared_strength > 0.0) { float detail = dot(ALBEDO,vec3(0.2126,0.7152,0.0722)); ALBEDO = mix(ALBEDO,vec3(infrared_tone)*(0.82+detail*0.18),infrared_strength); }\n")
	code = code.replace("shader_type spatial;","shader_type spatial;\nuniform float infrared_strength = 0.0;\nuniform float infrared_tone = 0.5;")
	var shader := Shader.new()
	shader.code = code
	var variant := ShaderMaterial.new()
	variant.shader = shader
	for parameter: Dictionary in original.shader.get_shader_uniform_list():
		var value: Variant = original.get_shader_parameter(parameter.name)
		if value != null: variant.set_shader_parameter(parameter.name,value)

	variant.set_shader_parameter(&"infrared_tone",tone)
	_variants[key] = variant
	return variant

func _standard_variant(original: StandardMaterial3D, tone: float) -> ShaderMaterial:
	var variant := ShaderMaterial.new()
	variant.shader = preload("res://icon_arena/scripts/render/ia_false_infrared.gdshader")
	variant.set_shader_parameter(&"base_color",original.albedo_color)
	variant.set_shader_parameter(&"base_texture",original.albedo_texture)
	variant.set_shader_parameter(&"use_texture",original.albedo_texture != null)
	variant.set_shader_parameter(&"roughness_value",original.roughness)
	variant.set_shader_parameter(&"roughness_texture",original.roughness_texture)
	variant.set_shader_parameter(&"use_roughness",original.roughness_texture != null)
	variant.set_shader_parameter(&"normal_texture",original.normal_texture)
	variant.set_shader_parameter(&"use_normal",original.normal_enabled and original.normal_texture != null)
	variant.set_shader_parameter(&"normal_strength",original.normal_scale)
	variant.set_shader_parameter(&"world_triplanar",original.uv1_triplanar and original.uv1_world_triplanar)
	variant.set_shader_parameter(&"uv_scale",original.uv1_scale)
	variant.set_shader_parameter(&"infrared_tone",tone)
	return variant

func set_strength(value: float, warming := false) -> void:
	strength = clampf(value,0,1)
	for material: ShaderMaterial in _variants.values(): material.set_shader_parameter(&"infrared_strength",strength)
	for binding: Dictionary in _bindings:
		var mesh: MeshInstance3D = binding.mesh.get_ref()
		if mesh == null: continue
		var material: Material = binding.variant if strength > 0.0 or warming else binding.original
		if binding.surface < 0: mesh.material_override = material
		else: mesh.set_surface_override_material(binding.surface,material)

func apply_lighting(world: IAWorld) -> void:
	var sky: ShaderMaterial = world.lighting.world_env.environment.sky.sky_material
	sky.set_shader_parameter(&"black_sun",strength)
	if strength <= 0.0: return
	world.lighting.sun_light.light_color = world.lighting.sun_light.light_color.lerp(Color.WHITE,strength)
	var env: Environment = world.lighting.world_env.environment
	var average := (env.ambient_light_color.r+env.ambient_light_color.g+env.ambient_light_color.b)/3.0
	env.ambient_light_color = env.ambient_light_color.lerp(Color(average,average,average),strength)
	env.fog_light_color = env.fog_light_color.lerp(Color(0.58,0.58,0.58),strength)
