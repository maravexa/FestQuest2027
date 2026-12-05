## Shared, deterministic MakeHuman presentation for the Rochester street population.
## Traffic/sidewalk simulation never depends on a render view. Driver meshes are baked
## once from this same source to avoid a skeleton or the player's gear under every car.
extends Node3D

const COVERAGE_SHADER := preload("res://ff27/shaders/rochester_street_character_skin.gdshader")
const DRIVER_ASSET := "res://ff27/data/rochester/rochester_driver.res"
const STYLES: Array[Dictionary] = [
	{"skin":"#b98363", "hair":&"parted", "hair_tone":"#30251c", "masc":0.60, "covered":BodyRegion.LEGS|BodyRegion.FEET,
	 "outfit":{EquipmentData.Slot.ARMOR:"mh_toigo_basic_tucked_t_shirt",
		EquipmentData.Slot.LEGS:"mh_cortu_cargo_pants",EquipmentData.Slot.FEET:"mh_toigo_ankle_boots_male"}},
	{"skin":"#67402c", "hair":&"mh_elvs_reverse_french_braid_bun", "hair_tone":"#2b2521", "masc":0.31, "covered":BodyRegion.LEGS|BodyRegion.FEET,
	 "outfit":{EquipmentData.Slot.ARMOR:"mh_namuhekam_male_polo_shirt",
		EquipmentData.Slot.LEGS:"leggings_highwaist_ankle",EquipmentData.Slot.FEET:"mh_toigo_ankle_boots_male"}},
	{"skin":"#d3a082", "hair":&"none", "hair_tone":"#6f4731", "masc":0.75,
	 "covered":BodyRegion.LEGS|BodyRegion.FEET,
	 "outfit":{EquipmentData.Slot.ARMOR:"mh_toigo_fisherman_sweater",
		EquipmentData.Slot.LEGS:"leggings_highwaist_ankle",EquipmentData.Slot.FEET:"mh_toigo_ankle_boots_male"}},
	{"skin":"#8c604c", "hair":&"mh_toigo_blunt_bob_with_bangs", "hair_tone":"#332820", "masc":0.42, "covered":BodyRegion.FEET,
	 "outfit":{EquipmentData.Slot.SUIT:"mh_toigo_shift_dress",
		EquipmentData.Slot.FEET:"mh_toigo_ankle_boots_male"}},
]

static var _gaits: AnimationLibrary = null
static var _driver: Mesh = null
var _animation: AnimationPlayer
var _previous_clip: StringName
var _animation_debt := 0.0
var _street_action_left := 0.0


static func driver_mesh() -> Mesh:
	if _driver == null and ResourceLoader.exists(DRIVER_ASSET):
		_driver = load(DRIVER_ASSET) as Mesh
	return _driver


static func style_of(appearance_seed: int) -> int:
	return posmod(appearance_seed, STYLES.size())


## Same real rig, morphs, hair and skinned wardrobe as the Creator. Feet at local y=0;
## view forward is -Z to agree with the road's travel heading.
func build_from_creator(style_index: int) -> bool:
	var style: Dictionary = STYLES[style_of(style_index)]
	var entry: Dictionary = CharacterRoster.get_builtin(&"makehuman").duplicate()
	if not ResourceLoader.exists(str(entry.get("glb",""))):
		return false
	entry["y_offset"] = 0.0
	entry["yaw_deg"] = 180.0
	var animator := PlayerAvatar.build_entry(self, entry, _gaits == null)
	if _gaits == null and animator != null:
		var library := AnimationLibrary.new()
		for clip_id: StringName in [&"idle",&"walk",&"sit", HumanoidClipMap.PUNCH_JAB,
				HumanoidClipMap.PUNCH_CROSS,HumanoidClipMap.HIT_CHEST,HumanoidClipMap.GET_UP]:
			var source := animator.clip_for(clip_id)
			if source.is_empty() or not animator.get_player().has_animation(source):
				continue
			library.add_animation(clip_id, animator.get_player().get_animation(source))
		if library.has_animation(&"walk") and library.has_animation(&"idle"):
			_gaits = library
		animator.get_player().free()
		animator.free()
	var appearance := CosmeticsCatalog.default_for(&"makehuman")
	appearance["skin_hex"] = style.skin
	appearance["hair"] = style.hair
	appearance["hair_color_hex"] = style.hair_tone
	appearance["body_masc"] = style.masc
	PlayerAvatar.apply_cosmetics(self, appearance)
	PlayerAvatar.apply_loadout(self, style.outfit)
	_apply_clothing_coverage(int(style.covered))
	if _gaits == null:
		return false
	_animation = AnimationPlayer.new()
	_animation.name = "StreetAnimation"
	add_child(_animation)
	_animation.root_node = NodePath("..")
	_animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_animation.add_animation_library(&"", _gaits)
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		# No per-pedestrian shadow map draw in this bounded ambient pass.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_meta(&"street_style", style_of(style_index))
	restart_pose(style_index)
	return true


## Raster coverage from body_v1's authored BodyRegionMap. No copied skin/blendshape
## geometry at first spawn. These whole regions are fully covered by the fixed outfits;
## necks and forearms remain untouched rather than risking holes at the garment edge.
func _apply_clothing_coverage(covered: int) -> void:
	var character: Node = get_node_or_null(NodePath(String(PlayerAvatar.CHARACTER_NODE)))
	if character == null:
		return
	for node: Node in character.find_children("*","MeshInstance3D",true,false):
		var mi := node as MeshInstance3D
		if not mi.mesh is ArrayMesh:
			continue
		for i in mi.mesh.get_surface_count():
			var original := mi.get_active_material(i) as BaseMaterial3D
			if original == null:
				continue
			var surface: String = (mi.mesh as ArrayMesh).surface_get_name(i)
			if not surface.to_lower().contains("skin") and not original.resource_name.to_lower().contains("skin"):
				continue
			var material := ShaderMaterial.new()
			material.shader = COVERAGE_SHADER
			material.set_shader_parameter("region_mask",covered)
			material.set_shader_parameter("body_tint",original.albedo_color)
			material.set_shader_parameter("body_roughness",original.roughness)
			material.set_shader_parameter("body_metallic",original.metallic)
			if original.albedo_texture != null:
				material.set_shader_parameter("body_albedo",original.albedo_texture)
			mi.set_surface_override_material(i,material)


func bind_copy() -> void:
	_animation = get_node_or_null("StreetAnimation") as AnimationPlayer


func restart_pose(salt: int) -> void:
	if _animation == null:
		return
	_previous_clip = &"idle"
	_animation_debt = 0.0
	_street_action_left = 0.0
	_animation.speed_scale = 1.0
	_animation.play(_previous_clip)
	var clip := _animation.get_animation(_previous_clip)
	_animation.seek(float(posmod(salt,120))*clip.length/120.0,true)


## Reuse the animator's resolved, retargeted clips, not an invented rig or
## per-person library. The attack telegraph and its animation use one duration.
func play_street_action(clip: StringName, duration: float) -> bool:
	if _animation==null or duration<=0.0 or not _animation.has_animation(clip):
		return false
	_street_action_left=duration
	_previous_clip=clip
	_animation_debt=0.0
	_animation.speed_scale=_animation.get_animation(clip).length/duration
	_animation.play(clip,0.05)
	return true


## Manual ticking bounds bone-pose work at distance; walking simulation remains full rate.
func update_gait(walking: bool, dt: float, distance_squared: float) -> void:
	if _animation == null:
		return
	if _street_action_left>0.0:
		_street_action_left=maxf(0.0,_street_action_left-dt)
		_animation.advance(dt)
		if _street_action_left>0.0:
			return
		_animation.speed_scale=1.0
	_animation_debt += dt
	var step := 1.0/30.0 if distance_squared < 24.0*24.0 else (1.0/15.0 if distance_squared < 56.0*56.0 else 1.0/8.0)
	var clip: StringName = &"walk" if walking else &"idle"
	if _animation_debt < step and _previous_clip == clip:
		return
	if _previous_clip != clip:
		_animation.play(clip,0.15)
		_previous_clip = clip
	_animation.advance(_animation_debt)
	_animation_debt = 0.0


func set_driver_pose() -> bool:
	if _animation == null or not _animation.has_animation(&"sit"):
		return false
	_animation.play(&"sit")
	_animation.seek(0.5,true)
	return true
