## FF27SaveManager — handles save/load for the FF27 3D overworld layer.
## Persists player position, camera, zone progress, inventory, day/night,
## and world object states (chests, access points, gates, NPCs).
## Runs as an autoload alongside the existing cross-layer SaveManager.
extends Node

## Lazily-loaded WorldBuilder script, resolved on first save/load rather than named statically
## (see _world_builder).
static var _world_builder_script: GDScript = null


## The WorldBuilder script, loaded on demand, for the two world-seed statics this manager persists.
##
## Reached through a runtime load() instead of by name ON PURPOSE. This is an AUTOLOAD, so naming
## WorldBuilder here makes GDScript resolve that class while compiling this autoload at boot — and
## WorldBuilder carries 16 file-level preload() calls that pull the whole overworld prop / NPC /
## terminal scene set, two shaders and three materials. All of it was loading at boot of the
## standalone Icons TCG, which has no overworld to save. Deferring to first use keeps the overworld
## behaviour identical and costs the card game nothing, because it never saves an FF27 world.
func _world_builder() -> GDScript:
	# A disable_3d build can never parse this script — it names Node3D-derived classes — so the load
	# is guaranteed to fail. Failing is already handled (null below), but Godot logs the whole parse
	# failure to the console on the way, which on the web build meant 25 red errors in every player's
	# devtools. Ask only when the answer can be yes. See BuildProfile.has_3d().
	if not BuildProfile.has_3d():
		return null
	if _world_builder_script == null:
		_world_builder_script = load("res://ff27/scripts/world_builder.gd") as GDScript
	return _world_builder_script


signal save_completed(slot: String)
signal load_completed(slot: String)
signal save_failed(slot: String, error: String)
signal load_failed(slot: String, error: String)
## Emitted once the deferred scene-state apply has finished — i.e. the saved map has been swapped
## in (and its world built) and player / zone / world-object state restored onto it. load_completed
## fires earlier, when the file is parsed but before the deferred map swap. A loading veil awaits
## this to know the restore is truly done.
signal scene_state_applied()

const ProfileJson = preload("res://shared/util/profile_json.gd")

const SAVE_DIR: String = "user://saves/"
const SAVE_EXTENSION: String = ".save"
const AUTO_SAVE_SLOT: String = "autosave"
const OVERWORLD_AUTO_SAVE_SLOT: String = "overworld_autosave"
const AUTO_SAVE_INTERVAL: float = 60.0
const AUTO_SAVE_MIN_INTERVAL: float = 10.0

## Overworld scripts this manager touches, referenced by PATH rather than by class name.
##
## FF27SaveManager is an AUTOLOAD, so it is parsed at boot in every build — including the Icons TCG
## standalone, whose engine template is compiled with disable_3d=yes (see BuildProfile.has_3d).
## Naming MapContext / WorldBuilder / WorldDroppedItem here would resolve them, and the whole
## overworld prop, NPC and terrain chain behind them, while compiling this autoload — in a binary
## with no Node3D at all. Same reasoning, and the same shape, as OceanState._map_context().
const MAP_CONTEXT_PATH: String = "res://ff27/scripts/map_context.gd"
const WORLD_BUILDER_PATH: String = "res://ff27/scripts/world_builder.gd"
const WORLD_DROPPED_ITEM_PATH: String = "res://ff27/scripts/world_dropped_item.gd"

## Memoised MapContext script; null until an overworld save/load first asks for it.
static var _map_context_script: GDScript = null

var _play_time: float = 0.0
var _auto_save_timer: float = 0.0
var _auto_save_cooldown: float = 0.0
var _auto_save_enabled: bool = true

## A hosted VR game may never write the parent checkpoint or a normal save slot.
var _hosted_vr: bool = false


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)


func _process(delta: float) -> void:
	_play_time += delta

	if _auto_save_cooldown > 0.0:
		_auto_save_cooldown -= delta

	# Only advance/fire the autosave while FF27 is the active layer. A full synchronous
	# serialize+write would otherwise hitch the game while a mini-game layer is open on top
	# (this autoload runs with PROCESS_MODE_ALWAYS). Pausing the timer also resumes it where it
	# left off when the player returns to FF27.
	if _auto_save_enabled and not _hosted_vr and _is_ff27_active():
		_auto_save_timer += delta
		if _auto_save_timer >= AUTO_SAVE_INTERVAL:
			_auto_save_timer = 0.0
			auto_save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game(AUTO_SAVE_SLOT)
		AudioMgr.request_quit()


# DEBUG — remove before release
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_F5:
				save_game("quicksave")
				push_warning("FF27SaveManager DEBUG: Quick-saved")
			KEY_F8:
				if has_save("quicksave"):
					load_game("quicksave")
					push_warning("FF27SaveManager DEBUG: Quick-loaded")
				else:
					push_warning("FF27SaveManager DEBUG: No quicksave found")
			KEY_F9:
				create_demo_save()
				push_warning("FF27SaveManager DEBUG: Festival demo save created")


## ---- SAVE ----

func save_game(slot: String) -> bool:
	var ctx := _map_context()
	if ctx != null and is_instance_valid(ctx.active_map) and ctx.active_map.has_method("allow_game_save") \
			and not ctx.active_map.call("allow_game_save"):
		save_failed.emit(slot, "Leave the Road Lab before saving your game. Road drafts save separately in Roads.")
		return false
	if _hosted_vr:
		save_failed.emit(slot, "Exit VR before saving your Overworld game.")
		return false
	var save_data: Dictionary = {}

	save_data["metadata"] = {
		"slot": slot,
		"timestamp": Time.get_datetime_string_from_system(),
		"play_time": _play_time,
		"version": "0.2.0",
	}

	save_data["inventory"] = _save_inventory()
	# Favorited item ids (quick-equip list) — its own key, since _save_inventory only stores the counts.
	save_data["favorites"] = InventoryManager.get_favorites()
	save_data["player"] = _save_player()
	save_data["zone_manager"] = _save_zone_manager()
	save_data["day_night"] = _save_day_night()
	save_data["world_objects"] = _save_world_objects()
	# Per-chunk interaction deltas for the streamed infinite map (harvested/destroyed scatter).
	save_data["chunk_state"] = ChunkStateStore.serialize()
	# Vegetation (Phase 4d): the deterministic world/succession seeds so a regen reproduces the buffer,
	# plus the sparse diff of player-modified BUFFERED plants so a felled one stays gone. Both are default
	# seeds + an empty diff under the shipped (empty) buffer flag.
	var wb_save: GDScript = _world_builder()
	save_data["world_seed"] = wb_save.pending_world_seed
	save_data["veg_seed"] = wb_save.pending_veg_seed
	save_data["vegetation_diff"] = VegetationDiffStore.serialize()
	save_data["map"] = _save_map()
	save_data["cooking"] = CookingManager.serialize()
	save_data["crafting"] = CraftingManager.serialize()
	save_data["script_forge"] = ScriptForge.serialize()
	save_data["vitals"] = PlayerVitals.serialize()
	save_data["equipment"] = EquipmentMgr.serialize()
	save_data["blacksmith"] = BlacksmithManager.serialize()
	# Per-instance ranged weapon state (loaded ammo + reload), keyed by instance id. After blacksmith so the
	# blueprints its instances alias exist on load; loaded before equipment so an equipped instance resolves.
	save_data["ranged_state"] = RangedStateStore.serialize()
	save_data["shipyard"] = ShipyardManager.serialize()
	# Character level / XP / spent skill points (the Character Level menu — P hotkey).
	save_data["progression"] = CharacterProgression.serialize()

	var path: String = SAVE_DIR + slot + SAVE_EXTENSION
	var result := ProfileJson.write(path, save_data)
	if result != OK:
		save_failed.emit(slot, "Could not save: %s" % error_string(result))
		return false

	save_completed.emit(slot)
	return true


func auto_save() -> void:
	if not _auto_save_enabled:
		return
	if _auto_save_cooldown > 0.0:
		return
	if _hosted_vr or not _is_ff27_active():
		return
	var controller := get_tree().get_first_node_in_group("overworld_controller")
	if controller != null and controller.is_map_booting():
		return
	var ctx: Object = _map_context()
	if ctx == null or ctx.active_map == null:
		return
	var main_world := FestQuestMapLayer.for_map(ctx.active_map.map_id) == FestQuestMapLayer.Kind.OVERWORLD
	if save_game(OVERWORLD_AUTO_SAVE_SLOT if main_world else AUTO_SAVE_SLOT):
		_auto_save_cooldown = AUTO_SAVE_MIN_INTERVAL


func preferred_continue_slot() -> String:
	if has_save(OVERWORLD_AUTO_SAVE_SLOT):
		return OVERWORLD_AUTO_SAVE_SLOT
	return AUTO_SAVE_SLOT if has_save(AUTO_SAVE_SLOT) else ""


func begin_hosted_vr() -> bool:
	var ctx: Object = _map_context()
	if _hosted_vr or ctx == null or ctx.active_map == null:
		return false
	if FestQuestMapLayer.for_map(ctx.active_map.map_id) != FestQuestMapLayer.Kind.OVERWORLD:
		return false
	if not save_game(OVERWORLD_AUTO_SAVE_SLOT):
		return false
	_hosted_vr = true
	return true


func is_hosted_vr() -> bool:
	return _hosted_vr


func end_hosted_vr() -> void:
	_hosted_vr = false


## True when FF27 is the active layer (no mini-game layer pushed on top of it).
## Falls back to true when the layer manager is unavailable (tests / standalone).
func _is_ff27_active() -> bool:
	var glm: Node = get_node_or_null("/root/GameLayerMgr")
	if glm == null or not glm.has_method("get_stack_depth"): 
		return true
	return glm.get_stack_depth() == 0


## ---- LOAD ----

func load_game(slot: String) -> bool:
	var path: String = SAVE_DIR + slot + SAVE_EXTENSION

	if not FileAccess.file_exists(path):
		load_failed.emit(slot, "Save file not found")
		return false

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		load_failed.emit(slot, "Could not open file")
		return false

	var json_string: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	var parse_result: int = json.parse(json_string)
	if parse_result != OK:
		load_failed.emit(slot, "JSON parse error: %s" % json.get_error_message())
		return false

	var save_data: Dictionary = json.data

	if "metadata" in save_data:
		_play_time = save_data.metadata.get("play_time", 0.0)

	if "inventory" in save_data:
		_load_inventory(save_data.inventory)
	# Favorites are restored AFTER the inventory (whose load clears them) so the saved list survives.
	if "favorites" in save_data:
		InventoryManager.set_favorites(save_data.favorites)

	# Restore chunk interaction deltas BEFORE the deferred map switch, so the infinite map's
	# chunks skip the removed scatter rows the first time they build.
	ChunkStateStore.deserialize(save_data.get("chunk_state", {}))

	# Restore the world seeds BEFORE the deferred map (re)build reads them, and the buffered-plant diff
	# BEFORE the map swap (mirroring the ChunkStateStore ordering above) so a regenerated buffer skips the
	# modified instances. No old saves exist, so a missing field simply falls back to the default.
	var wb_load: GDScript = _world_builder()
	wb_load.pending_world_seed = int(save_data.get("world_seed", wb_load.DEFAULT_WORLD_SEED))
	wb_load.pending_veg_seed = int(save_data.get("veg_seed", wb_load.DEFAULT_VEG_SEED))
	VegetationDiffStore.deserialize(save_data.get("vegetation_diff", {}))

	if "cooking" in save_data:
		CookingManager.deserialize(save_data.cooking)
	if "crafting" in save_data:
		CraftingManager.deserialize(save_data.crafting)
	if "script_forge" in save_data:
		ScriptForge.deserialize(save_data.script_forge)
	if "vitals" in save_data:
		PlayerVitals.deserialize(save_data.vitals)
	# Before equipment: re-register player-forged weapon blueprints so an equipped forged weapon resolves.
	if "blacksmith" in save_data:
		BlacksmithManager.deserialize(save_data.blacksmith)
	# Per-instance ranged weapon state — after blacksmith (so aliased blueprints exist) and before equipment
	# (so an equipped instance id resolves via the alias RangedStateStore re-registers).
	if "ranged_state" in save_data:
		RangedStateStore.deserialize(save_data.ranged_state)
	# Re-register the owned fleet so the dock can moor the player's ships on load.
	if "shipyard" in save_data:
		ShipyardManager.deserialize(save_data.shipyard)
	# Character level / XP / spent skill points.
	if "progression" in save_data:
		CharacterProgression.deserialize(save_data.progression)
	EquipmentMgr.deserialize(save_data.get("equipment", {}))

	call_deferred("_apply_scene_state", save_data)

	load_completed.emit(slot)
	push_warning("FF27SaveManager: Loaded slot '%s'" % slot)
	return true


func _apply_scene_state(save_data: Dictionary) -> void:
	# Suppress auto-save for the duration of the load: swapping to the saved map fans out a
	# map_changed (→ zone cell_changed → auto_save), which would otherwise clobber the very
	# slot being loaded with half-restored state.
	var prev_autosave: bool = _auto_save_enabled
	_auto_save_enabled = false

	await get_tree().process_frame

	# Switch to the saved map first (if different) so the right map's objects exist before we
	# restore positions and world-object state onto them.
	if "map" in save_data and (save_data.map as Dictionary).has("map_id"):
		await _ensure_map(StringName(str(save_data.map.get("map_id", ""))))

	var veil := LoadingScreen.instance
	if is_instance_valid(veil) and veil.is_active():
		veil.report_activity("Restoring your character and world")
		await get_tree().process_frame
	if "player" in save_data:
		_load_player(save_data.player)
	if "zone_manager" in save_data:
		_load_zone_manager(save_data.zone_manager)
	if "day_night" in save_data:
		_load_day_night(save_data.day_night)
	if "world_objects" in save_data:
		_load_world_objects(save_data.world_objects)

	if "map" in save_data:
		var mm_nodes: Array[Node] = get_tree().get_nodes_in_group("map_manager")
		if mm_nodes.size() > 0:
			mm_nodes[0].set_hud_mode(int(save_data.map.get("hud_mode", 0)))

	_auto_save_enabled = prev_autosave
	# The saved map is now swapped in and all state restored — let a loading veil lift.
	scene_state_applied.emit()


## Serialises the active map (id + HUD compass/minimap mode). The map_id lets a load return to
## the correct map before player/world state is restored onto it.
func _save_map() -> Dictionary:
	var data: Dictionary = {}
	var mm_nodes: Array[Node] = get_tree().get_nodes_in_group("map_manager")
	if mm_nodes.size() > 0:
		data["hud_mode"] = mm_nodes[0].current_hud_mode
	var ctx: Object = _map_context()
	if ctx and ctx.active_map:
		data["map_id"] = String(ctx.active_map.map_id)
	return data


## Ensures the saved map is the one loaded, swapping via MapRouter when it differs, then waiting for
## the map's world to be showable so its saveable objects exist before their state is restored. The
## wait runs even when already on the right map: at boot the shipped map is still finishing its
## (deferred + spread) build. No-ops only when no router is present.
func _ensure_map(map_id: StringName) -> void:
	if map_id == &"":
		return
	var routers: Array[Node] = get_tree().get_nodes_in_group("map_router")
	if routers.is_empty():
		return
	var router: Node = routers[0]
	var ctx: Object = _map_context()
	var already_on_it: bool = ctx != null and ctx.active_map != null and ctx.active_map.map_id == map_id
	if not already_on_it:
		if is_instance_valid(LoadingScreen.instance) and LoadingScreen.instance.is_active():
			await router.load_map_under_veil(map_id)
		else:
			router.load_map(map_id)
	# Wait for the map's world to be showable before returning — whether we just swapped it in or it's
	# the shipped map still finishing its build — so its saveable objects exist before their state is
	# restored. Finite/procedural maps build deferred + spread (WorldBuilder.is_world_built); the
	# infinite map streams its spawn ring on JobSystem (ChunkManager.is_preload_ready). MapRouter owns
	# the readiness logic for both kinds.
	await router.await_map_ready()


## ---- SLOT MANAGEMENT ----

func get_save_slots() -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(SAVE_DIR)
	if dir == null:
		return slots

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name.ends_with(SAVE_EXTENSION):
			var slot_name: String = file_name.trim_suffix(SAVE_EXTENSION)
			var metadata: Dictionary = _read_metadata(slot_name)
			if not metadata.is_empty():
				slots.append(metadata)
		file_name = dir.get_next()
	dir.list_dir_end()

	slots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.get("timestamp", "") > b.get("timestamp", "")
	)
	return slots


func _read_metadata(slot: String) -> Dictionary:
	var path: String = SAVE_DIR + slot + SAVE_EXTENSION
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json: JSON = JSON.new()
	var text: String = file.get_as_text()
	file.close()
	if json.parse(text) != OK:
		return {}
	var data: Variant = json.data
	if data is Dictionary and "metadata" in data:
		return data.metadata
	return {}


func delete_save(slot: String) -> bool:
	var path: String = SAVE_DIR + slot + SAVE_EXTENSION
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		return true
	return false


func has_save(slot: String) -> bool:
	return FileAccess.file_exists(SAVE_DIR + slot + SAVE_EXTENSION)


## ---- INDIVIDUAL SYSTEM SAVE/LOAD ----

func _save_inventory() -> Dictionary:
	var data: Dictionary = InventoryManager.get_save_data()
	return data.get("inventory", {})


func _load_inventory(data: Dictionary) -> void:
	InventoryManager.load_save_data({"inventory": data})


func _save_player() -> Dictionary:
	var player: Node = _find_player()
	if player == null:
		return {}

	var pos: Vector3 = player.global_position
	var data: Dictionary = {
		"position": {"x": pos.x, "y": pos.y, "z": pos.z},
	}

	if player.has_method("get_camera_state"):
		data["camera"] = player.get_camera_state()

	return data


func _load_player(data: Dictionary) -> void:
	var player: Node = _find_player()
	if player == null:
		return

	if "position" in data:
		var pos: Dictionary = data.position
		player.global_position = Vector3(pos.x, pos.y, pos.z)

	if "camera" in data:
		var cam: Dictionary = data.camera
		if player.has_method("set_camera_state"):
			player.set_camera_state(cam)


func _save_zone_manager() -> Dictionary:
	var zm: Node = _find_zone_manager()
	if zm == null:
		return {}
	return {
		"current_cell": zm.current_cell,
		"visited_cells": zm.visited_cells.duplicate(),
		"shortcut_unlocked": zm.shortcut_unlocked,
	}


func _load_zone_manager(data: Dictionary) -> void:
	var zm: Node = _find_zone_manager()
	if zm == null:
		return
	if "current_cell" in data:
		zm.current_cell = int(data.current_cell)
	if "visited_cells" in data:
		zm.visited_cells.clear()
		for cell: Variant in data.visited_cells:
			zm.visited_cells.append(int(cell))
	if "shortcut_unlocked" in data:
		zm.shortcut_unlocked = data.shortcut_unlocked


func _save_day_night() -> Dictionary:
	var dn: Node = _find_day_night()
	if dn == null:
		return {}
	return dn.day_night_save_state()


func _load_day_night(data: Dictionary, new_game: bool = false) -> void:
	var dn: Node = _find_day_night()
	if dn == null:
		return
	dn.restore_day_night_save_state(data, new_game)


func _save_world_objects() -> Dictionary:
	var data: Dictionary = {
		"chests": {},
		"access_points": {},
		"gates": {},
		"npcs": {},
		"harvestables": {},
		"dropped_items": [],
	}

	for node: Node in get_tree().get_nodes_in_group("saveable_chest"):
		if node.has_method("get_save_id"):
			data.chests[node.get_save_id()] = {
				"is_opened": node._is_opened if "_is_opened" in node else false,
			}

	for node: Node in get_tree().get_nodes_in_group("saveable_access_point"):
		if node.has_method("get_save_id"):
			data.access_points[node.get_save_id()] = {
				"is_hacked": node._is_hacked if "_is_hacked" in node else false,
			}

	for node: Node in get_tree().get_nodes_in_group("saveable_gate"):
		if node.has_method("get_save_id"):
			data.gates[node.get_save_id()] = {
				"is_open": node.is_open if "is_open" in node else false,
			}

	for node: Node in get_tree().get_nodes_in_group("saveable_npc"):
		if node.has_method("get_save_id"):
			data.npcs[node.get_save_id()] = {
				"bark_index": node._bark_index if "_bark_index" in node else 0,
			}

	# Piece-based harvestables persist a minimal snapshot (seed / growth / state / harvested
	# flags); their geometry regenerates from the seed on load. See HarvestableStructure.
	for node: Node in get_tree().get_nodes_in_group("saveable_harvestable"):
		if node.has_method("get_save_id") and node.has_method("get_save_state"):
			data.harvestables[node.get_save_id()] = node.get_save_state()

	# Player-dropped weapons on the ground: a flat list of {item_id, pos}, respawned on load. Loaded ammo
	# lives in RangedStateStore (saved separately), so a dropped loaded gun survives save/load too.
	for node: Node in get_tree().get_nodes_in_group("saveable_dropped_item"):
		if node.has_method("get_drop_data"):
			data.dropped_items.append(node.get_drop_data())

	return data


func _load_world_objects(data: Dictionary) -> void:
	# STEP 1: Reset EVERYTHING to default closed/locked/unhacked state.
	for node: Node in get_tree().get_nodes_in_group("saveable_chest"):
		if node.has_method("force_closed"):
			node.force_closed()

	for node: Node in get_tree().get_nodes_in_group("saveable_access_point"):
		if node.has_method("force_reset"):
			node.force_reset()

	for node: Node in get_tree().get_nodes_in_group("saveable_gate"):
		if node.has_method("force_closed"):
			node.force_closed()

	for node: Node in get_tree().get_nodes_in_group("saveable_npc"):
		if "_bark_index" in node:
			node._bark_index = 0

	for node: Node in get_tree().get_nodes_in_group("saveable_harvestable"):
		if node.has_method("force_reset"):
			node.force_reset()

	# STEP 2: Now apply only the saved state on top of clean defaults.
	if "chests" in data:
		for node: Node in get_tree().get_nodes_in_group("saveable_chest"):
			if node.has_method("get_save_id"):
				var id: String = node.get_save_id()
				if id in data.chests and data.chests[id].get("is_opened", false):
					if node.has_method("force_open"):
						node.force_open()

	if "access_points" in data:
		for node: Node in get_tree().get_nodes_in_group("saveable_access_point"):
			if node.has_method("get_save_id"):
				var id: String = node.get_save_id()
				if id in data.access_points and data.access_points[id].get("is_hacked", false):
					if node.has_method("force_hacked"):
						node.force_hacked()

	if "gates" in data:
		for node: Node in get_tree().get_nodes_in_group("saveable_gate"):
			if node.has_method("get_save_id"):
				var id: String = node.get_save_id()
				if id in data.gates and data.gates[id].get("is_open", false):
					if node.has_method("force_open"):
						node.force_open()

	if "npcs" in data:
		for node: Node in get_tree().get_nodes_in_group("saveable_npc"):
			if node.has_method("get_save_id"):
				var id: String = node.get_save_id()
				if id in data.npcs:
					node._bark_index = int(data.npcs[id].get("bark_index", 0))

	if "harvestables" in data:
		for node: Node in get_tree().get_nodes_in_group("saveable_harvestable"):
			if node.has_method("get_save_id") and node.has_method("apply_save_state"):
				var id: String = node.get_save_id()
				if id in data.harvestables:
					node.apply_save_state(data.harvestables[id])

	# Player-dropped weapons are dynamic: clear any current ones, then respawn the saved list (so they are
	# spawned rather than reset-in-place like the map's fixed objects). New-game passes {} → cleared, none spawned.
	for node: Node in get_tree().get_nodes_in_group("saveable_dropped_item"):
		node.queue_free()
	if "dropped_items" in data:
		var parent: Node = _dropped_item_parent()
		if parent != null:
			for entry: Variant in data.dropped_items:
				if entry is Dictionary:
					_spawn_dropped_item(parent, entry)


## The world node player-dropped items parent under (the player's parent / level root), or null.
func _dropped_item_parent() -> Node:
	var player: Node = _find_player()
	return player.get_parent() if player != null else null


## Respawns one saved dropped item ({item_id, pos}) under `parent`.
func _spawn_dropped_item(parent: Node, entry: Dictionary) -> void:
	# Same rule as _world_builder(): the dropped-item script is a Node3D, so in a disable_3d build
	# the load can only fail loudly. There are no dropped items to respawn there either.
	if not BuildProfile.has_3d():
		return
	var item_script: GDScript = load(WORLD_DROPPED_ITEM_PATH) as GDScript
	if item_script == null:
		return
	var item: Node = item_script.new()
	item.setup(str(entry.get("item_id", "")))
	parent.add_child(item)
	var p: Variant = entry.get("pos", null)
	if p is Array and (p as Array).size() >= 3:
		item.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))


## ---- NEW GAME ----

func new_game() -> void:
	## Reset all systems to initial state — clear inventory, reset world, move to spawn.
	InventoryManager.clear_inventory()
	InventoryManager.add_item("gold_coin", 50)
	InventoryManager.add_item("health_potion", 3)
	# Starter wearable equipment, so the new gear can be equipped and previewed from a fresh start.
	for gear_id: String in EquipmentData.all_ids():
		InventoryManager.add_item(gear_id, 1)

	# Forget every recorded chunk interaction so a new game's infinite map regenerates whole.
	ChunkStateStore.clear()

	# Reset the world seeds to their defaults and forget every buffered-plant modification so a new game
	# regenerates the world identically to a fresh boot (seed-into-save must never drift the new-game world).
	# Routed through the accessor rather than loaded again here, so the has_3d guard covers this
	# call site too — a 3D-less build has no world seeds to reset.
	var world_builder: GDScript = _world_builder()
	if world_builder != null:
		world_builder.pending_world_seed = world_builder.DEFAULT_WORLD_SEED
		world_builder.pending_veg_seed = world_builder.DEFAULT_VEG_SEED
	VegetationDiffStore.clear()

	# Reset cooking/crafting knowledge to defaults and restore the player to full health.
	CookingManager.deserialize({})
	for id: StringName in RecipeDatabase.get_default_unlocked_cooking():
		CookingManager.unlock_recipe(id)
	CraftingManager.deserialize({})
	for id: StringName in RecipeDatabase.get_default_unlocked_crafting():
		CraftingManager.unlock_recipe(id)
	# Clear all owned code snippets and compiled scripts (Script Forge).
	ScriptForge.deserialize({})
	PlayerVitals.deserialize({})
	# Reset per-save gear; the selected character keeps the wardrobe picked in the Creator.
	EquipmentMgr.reset_player_outfit()
	# Forget any per-instance ranged weapon state (a new game has no forged ranged weapons).
	RangedStateStore.clear()
	# A new game starts with no ships — the player buys their first hull at the Shipyard.
	ShipyardManager.deserialize({})
	# Reset the character to level 1 with no XP and no skill points spent.
	CharacterProgression.reset_new_game()

	var spawn_cell: int = ZoneData.spawn_cell()
	_load_zone_manager({"current_cell": spawn_cell, "visited_cells": [spawn_cell], "shortcut_unlocked": false})
	_load_day_night({"time_of_day": 0.3, "paused": false}, true)
	_load_world_objects({})

	var player: Node = _find_player()
	if player:
		var spawn_pos: Vector3 = ZoneData.get_cell_center(spawn_cell)
		player.global_position = Vector3(spawn_pos.x, spawn_pos.y + 5.0, spawn_pos.z)

	_play_time = 0.0
	delete_save(AUTO_SAVE_SLOT)


## ---- NODE FINDERS ----

## The live MapContext, or null when no overworld map is loaded. Resolved by path at run time — see
## MAP_CONTEXT_PATH for why this is not simply `MapContext.instance`.
func _map_context() -> Object:
	# A disable_3d build can never parse this script — it names Node3D-derived classes — so the load
	# is guaranteed to fail. Failing is already handled (null below), but Godot logs the whole parse
	# failure to the console on the way, which on the web build meant 25 red errors in every player's
	# devtools. Ask only when the answer can be yes. See BuildProfile.has_3d().
	if not BuildProfile.has_3d():
		return null
	if _map_context_script == null:
		_map_context_script = load(MAP_CONTEXT_PATH) as GDScript
	if _map_context_script == null:
		return null
	return _map_context_script.instance

## The overworld player, found by group. Returns Node rather than CharacterBody3D: this manager is an
## autoload, so it is parsed at boot in every build — including the Icons TCG standalone, whose engine
## template is compiled with disable_3d=yes and has no such class (see BuildProfile.has_3d). Every use
## site here is duck-typed (global_position, get_camera_state) and unaffected by the looser type.
func _find_player() -> Node:
	var players: Array[Node] = get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		return players[0]
	return null


func _find_zone_manager() -> Node:
	var nodes: Array[Node] = get_tree().get_nodes_in_group("zone_manager")
	if nodes.size() > 0:
		return nodes[0]
	return null


func _find_day_night() -> Node:
	var nodes: Array[Node] = get_tree().get_nodes_in_group("day_night")
	if nodes.size() > 0:
		return nodes[0]
	return null


## ---- FESTIVAL DEMO SAVE ----

func create_demo_save() -> void:
	## Creates a save file with mid-game progression for festival demo.
	var demo_pos: Vector3 = ZoneData.get_cell_center(5)
	var save_data: Dictionary = {
		"metadata": {
			"slot": "festival_demo",
			"timestamp": Time.get_datetime_string_from_system(),
			"play_time": 0.0,
			"version": "0.2.0",
		},
		"inventory": {
			"gold_coin": 100,
			"health_potion": 5,
			"datashard_fragment": 3,
			"iron_scrap": 10,
			"dried_herbs": 5,
		},
		"player": {
			"position": {
				"x": demo_pos.x,
				"y": demo_pos.y + 2.0,
				"z": demo_pos.z,
			},
			"camera": {"yaw": 0.0, "pitch": -0.4, "zoom": 8.0},
		},
		"zone_manager": {
			"current_cell": 5,
			"visited_cells": [6, 3, 2, 5],
			"shortcut_unlocked": false,
		},
		"day_night": {
			"time_of_day": 0.35,
			"paused": false,
		},
		"world_objects": {
			"chests": {
				"chest_cell2": {"is_opened": true},
				"chest_cell3": {"is_opened": true},
			},
			"access_points": {},
			"gates": {
				"gate_6_to_3": {"is_open": true},
				"gate_3_to_2": {"is_open": true},
				"gate_2_to_5": {"is_open": true},
			},
			"npcs": {},
		},
		"map": {"map_id": "festival", "hud_mode": 0},
	}

	var path: String = SAVE_DIR + "festival_demo" + SAVE_EXTENSION
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(save_data, "  "))
		file.close()
		push_warning("FF27SaveManager: Festival demo save created")
