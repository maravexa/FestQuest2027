extends Node
## Drives production menu signals, MapRouter, save manager and CyberGIRL on a disposable profile.

var _failures: int = 0


func _ready() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		push_error("A disposable FQ_CONTRACT_USER_ROOT is required.")
		get_tree().quit(2)
		return
	process_mode = PROCESS_MODE_ALWAYS
	call_deferred("_exercise")


func _exercise() -> void:
	var tree := get_tree()
	# Keep this coordinator alive while the game swaps real scenes.
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	if not _press(tree.current_scene, "Enter the Overworld"):
		tree.quit(1)
		return
	await tree.scene_changed
	_check("fresh entry opens the character creator", tree.current_scene.scene_file_path.ends_with("/character_creator.tscn"))
	_check("hidden wardrobe does not start thumbnail renders at boot", tree.current_scene._outfit_thumbs == null)
	if not _press(tree.current_scene, "Start Game"):
		tree.quit(1)
		return
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	var controller := shell.get_node("OverworldController")
	if not await _wait_map(router, FestQuestMapLayer.START_MAP):
		tree.quit(1)
		return
	var player := MapContext.instance.player
	var chosen := PlayerCharacter.get_selected_id()
	var initial_wardrobe := EquipmentMgr.get_equipped()
	var initial_palettes := EquipmentMgr.get_palettes()
	_check("starter has visibly mounted everyday top, pants and shoes", _has_starter_clothes(player))
	var start_pos: Vector3 = player.global_position
	InventoryManager.add_item("gold_coin", 71)
	var inventory_before := _inventory_counts()
	_check("Overworld is the real-world context", SkillTreeLibrary.current_context() == SkillTreeLibrary.Context.FF27)
	_check("temporary boot map does not create a legacy autosave", not FF27SaveManager.has_save(FF27SaveManager.AUTO_SAVE_SLOT))
	for route: Array in [[FestQuestMapLayer.YOUNGER_SCROLLS_ENTRY, "The Younger Scrolls", SkillTreeLibrary.Context.FF25],
			[FestQuestMapLayer.VAMPIRATES_ENTRY, "Vampirates", SkillTreeLibrary.Context.FF26]]:
		controller._open_pause()
		if not _press(controller._pause_menu, route[1]):
			tree.quit(1)
			return
		if not await _wait_map(router, route[0]):
			tree.quit(1)
			return
		_check(route[1] + " inherits player node and selected identity", MapContext.instance.player == player and PlayerCharacter.get_selected_id() == chosen)
		_check(route[1] + " inherits visible wardrobe and palettes", _has_starter_clothes(player)
			and EquipmentMgr.get_equipped() == initial_wardrobe and EquipmentMgr.get_palettes() == initial_palettes)
		_check(route[1] + " selects its own skill context", SkillTreeLibrary.current_context() == route[2])
		_check("hosted VR cannot overwrite the Overworld checkpoint", not FF27SaveManager.save_game(FF27SaveManager.OVERWORLD_AUTO_SAVE_SLOT))
		_check("hosted VR cannot overwrite a regular or legacy save", not FF27SaveManager.save_game(FF27SaveManager.AUTO_SAVE_SLOT))
		InventoryManager.add_item("gold_coin", 168)
		controller._open_pause()
		if not _press(controller._pause_menu, "Return to Overworld"):
			tree.quit(1)
			return
		if not await _wait_map(router, FestQuestMapLayer.START_MAP):
			tree.quit(1)
			return
		_check("return restores Overworld inventory", _inventory_counts() == inventory_before)
		_check("return retains avatar and restores world anchor", MapContext.instance.player == player and player.global_position.distance_to(start_pos) < 2.5)
		_check("return keeps clothing visible", _has_starter_clothes(player))
		_check("return clears hosted state", not FF27SaveManager.is_hosted_vr())
	_check("Continue selects Overworld checkpoint", FF27SaveManager.preferred_continue_slot() == FF27SaveManager.OVERWORLD_AUTO_SAVE_SLOT)
	controller._open_cyber_girl()
	var mini_scene := "res://icons_td/scenes/td_main.tscn"
	GameLayerMgr.push_layer(mini_scene)
	_check("unchanged CyberGIRL path opens a real mini-game", GameLayerMgr.get_stack_depth() == 1 and GameLayerMgr.is_layer_active(mini_scene))
	GameLayerMgr.pop_layer()
	GameLayerMgr.close_cyber_girl()
	_check("mini-game return leaves Overworld and player intact", router.current_map_id == FestQuestMapLayer.START_MAP and MapContext.instance.player == player)
	tree.quit(0 if _failures == 0 else 1)


func _wait_map(router: MapRouter, map_id: StringName) -> bool:
	var deadline := Time.get_ticks_msec() + 70000
	while Time.get_ticks_msec() < deadline:
		if router.current_map_id == map_id and not router._transitioning:
			var controller := router.get_parent().get_node("OverworldController")
			if not controller._vr_transitioning and not controller.is_map_booting():
				return true
		await get_tree().process_frame
	_check("map transition completed: " + str(map_id), false)
	return false


func _press(root: Node, label: String) -> bool:
	for node: Node in root.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text == label and button.visible and not button.disabled:
			button.pressed.emit()
			return true
	_check("visible button: " + label, false)
	return false


func _has_starter_clothes(player: Node) -> bool:
	for slot: int in [EquipmentData.Slot.ARMOR, EquipmentData.Slot.LEGS, EquipmentData.Slot.FEET]:
		var item := EquipmentMgr.equipped_in_slot(slot)
		if item.is_empty():
			return false
		if player.find_children("%s%s_*" % [HumanoidOutfit.OUTFIT_PREFIX, item], "MeshInstance3D", true, false).is_empty():
			return false
	return true


func _inventory_counts() -> Dictionary:
	var inventory: Dictionary = InventoryManager.get_save_data().get("inventory", {})
	for key: Variant in inventory:
		inventory[key] = int(inventory[key])
	return inventory


func _check(label: String, result: bool) -> void:
	if not result:
		_failures += 1
	print("FQ_LAYER ", "PASS " if result else "FAIL ", label)
