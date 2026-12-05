extends Node3D
## Run with XDG_DATA_HOME and FQ_CONTRACT_USER_ROOT pointed at disposable directories.
## Invoke twice with the same disposable root, adding "-- restart" on the second process.

const TOP := EquipmentData.Slot.ARMOR
const LEGS := EquipmentData.Slot.LEGS
const SHOES := EquipmentData.Slot.FEET
const OFFHAND := EquipmentData.Slot.OFFHAND
const TEST_LOOK: Dictionary = {TOP: "archmagetunic", OFFHAND: "shield"}

var _failures: int = 0


func _ready() -> void:
	var profile := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		push_error("A disposable FQ_CONTRACT_USER_ROOT is required.")
		get_tree().quit(2)
		return
	call_deferred("_exercise", profile)


func _exercise(profile: String) -> void:
	if OS.get_cmdline_user_args().has("restart"):
		EquipmentMgr.ensure_player_outfit()
		_check("standalone launch keeps chosen top and dye but not a save-local hand item",
			EquipmentMgr.get_equipped() == {TOP: TEST_LOOK[TOP]} and EquipmentMgr.get_palettes() == {TOP: "ice"})
		PlayerCharacter.set_selected_id(&"demontwink")
		EquipmentMgr.reset_player_outfit()
		_check("explicit empty Creator wardrobe survives a process restart", EquipmentMgr.get_equipped().is_empty())
		get_tree().quit(0 if _failures == 0 else 1)
		return

	_check("direct first boot uses the same rig as the Creator", PlayerCharacter.get_selected_id() == &"makehuman")
	EquipmentMgr.ensure_player_outfit()
	var starter := EquipmentMgr.get_equipped()
	_check("uninitialized player receives a top, bottoms and shoes", starter.has_all([TOP, LEGS, SHOES]))

	var model := Node3D.new()
	add_child(model)
	PlayerAvatar.build_player(model)
	PlayerAvatar.apply_loadout(model, starter)
	for slot: int in [TOP, LEGS, SHOES]:
		var item := str(starter.get(slot, ""))
		var pattern := "%s%s_*" % [HumanoidOutfit.OUTFIT_PREFIX, item]
		var pieces := model.find_children(pattern, "MeshInstance3D", true, false)
		_check("starter slot visibly mounts: " + item, not item.is_empty() and not pieces.is_empty())
	if OS.has_environment("FQ_WARDROBE_CAPTURE") and DisplayServer.get_name() != "headless" and _failures == 0:
		await _capture(model, profile)
		await _check_creator_thumbnails()

	var authored := EquipmentMgr.starter_wardrobe_for(&"villager_fem")
	_check("authored characters retain their garb and dyes", authored.equipped.get(TOP) == "archmagetunic"
		and authored.palettes.get(SHOES) == "storm")
	var inherited := EquipmentMgr.starter_wardrobe_for(&"demontwink")
	_check("unconfigured custom MakeHuman character inherits base daywear", inherited.equipped == starter)
	_check("legacy mannequin is not fitted with incompatible body_v1 meshes",
		EquipmentMgr.starter_wardrobe_for(&"hero").equipped.is_empty())

	EquipmentMgr.deserialize({"equipped": {"1": "shield", "8": "mh_culturalibre_male_boots"},
		"palettes": {"8": "storm"}})
	_check("legacy missing clothes recover without replacing gear or dyes",
		EquipmentMgr.equipped_in_slot(TOP) == starter[TOP] and EquipmentMgr.equipped_in_slot(LEGS) == starter[LEGS]
		and EquipmentMgr.equipped_in_slot(OFFHAND) == "shield"
		and EquipmentMgr.equipped_in_slot(SHOES) == "mh_culturalibre_male_boots"
		and EquipmentMgr.palette_in_slot(SHOES) == "storm")
	EquipmentMgr.deserialize({"3": "archmagetunic"})
	_check("legacy flat worn outfit remains exactly as chosen", EquipmentMgr.get_equipped() == {TOP: "archmagetunic"})

	EquipmentMgr.commit_creator_wardrobe(&"makehuman", TEST_LOOK, {TOP: "ice"})
	_check("Creator commits exact slot choices and palettes",
		EquipmentMgr.get_equipped() == TEST_LOOK and EquipmentMgr.get_palettes() == {TOP: "ice"})
	var explicit := EquipmentMgr.serialize()
	EquipmentMgr.deserialize(explicit)
	_check("explicit partial clothes are kept through a save round trip",
		EquipmentMgr.get_equipped() == TEST_LOOK and EquipmentMgr.get_palettes() == {TOP: "ice"})
	EquipmentMgr.commit_creator_wardrobe(&"demontwink", {}, {})
	var none := EquipmentMgr.serialize()
	PlayerCharacter.set_selected_id(&"makehuman")
	EquipmentMgr.deserialize(none)
	EquipmentMgr.ensure_player_outfit()
	_check("explicit empty save does not revert to older profile clothing", EquipmentMgr.get_equipped().is_empty())
	get_tree().quit(0 if _failures == 0 else 1)


func _capture(model: Node3D, profile: String) -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.20, 0.23, 0.30)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.82, 0.89, 1.0)
	environment.environment.ambient_light_energy = 0.55
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-30.0, 25.0, 0.0)
	add_child(light)
	var camera := Camera3D.new()
	camera.fov = 35.0
	add_child(camera)
	camera.position = Vector3(0.45, 0.0, 4.05)
	camera.look_at(Vector3.ZERO)
	camera.make_current()
	for i: int in range(4):
		await RenderingServer.frame_post_draw
	_check("native front capture", get_viewport().get_texture().get_image().save_png(profile + "/wardrobe-front.png") == OK)
	model.rotation.y = -2.65
	for i: int in range(4):
		await RenderingServer.frame_post_draw
	_check("native back capture", get_viewport().get_texture().get_image().save_png(profile + "/wardrobe-back.png") == OK)


func _check_creator_thumbnails() -> void:
	var creator := preload("res://ff27/scenes/character_creator.tscn").instantiate()
	add_child(creator)
	_check("Creator skips hidden Clothing thumbnails", creator._outfit_thumbs == null)
	creator._show_tab(false)
	var all_visible := false
	var deadline := Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < deadline:
		all_visible = true
		for slot: int in [TOP, LEGS, SHOES]:
			var thumbnail: TextureButton = creator._clothing_rows[slot].thumb
			all_visible = all_visible and thumbnail.texture_normal != null
		if all_visible:
			break
		await get_tree().process_frame
	_check("visible Clothing tab renders all three starter thumbnails", all_visible)
	creator.queue_free()


func _check(label: String, passed: bool) -> void:
	if not passed:
		_failures += 1
	print("FQ_WARDROBE ", "PASS " if passed else "FAIL ", label)
