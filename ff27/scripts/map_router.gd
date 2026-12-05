## MapRouter — swaps the active overworld map at runtime while the shell persists.
##
## The shell (player, camera, HUD, managers, MapContext) lives above MapContainer and is
## reused across every map. load_map() tears down the current map subtree, instances the
## requested one under MapContainer, reseats the player at its spawn, and notifies MapContext
## so the seam re-resolves and shell systems (compass, zone tracking, build mode, day/night)
## refresh themselves off MapContext.map_changed. Terrain, scenery, gates, NPCs and build-mode
## placements all live inside the map, so freeing it cleans them up.
##
## Triggering: call load_map() from a portal, a zone gate, a debug action, or scripted events.
## It is API-only by design so map transitions stay an explicit gameplay decision.
class_name MapRouter
extends Node

signal map_load_started(map_id: StringName)
signal map_load_completed(map_id: StringName)

## Node3D the map instances are parented under.
@export var map_container_path: NodePath

## The shipped Overworld target is also prefetched by the loading screen.
const ROCHESTER_SCENE := "res://ff27/scenes/maps/map_fq_rochester.tscn"
const ROAD_LAB_ID := &"fq_road_lab"
const ROAD_LAB_SCENE := "res://ff27/scenes/maps/map_fq_road_lab.tscn"
const WorldPackStore := preload("res://ff27/scripts/world_packs/world_pack_store.gd")
var last_world_pack_error := ""

## map_id -> scene path. Author additional maps here, or call register_map_scene() at runtime.
@export var map_scenes: Dictionary = {
	&"festival": "res://ff27/scenes/maps/map_festival.tscn",
	&"plaza": "res://ff27/scenes/maps/map_plaza.tscn",
	&"fq_rochester": ROCHESTER_SCENE,
	&"fq_apartment": "res://ff27/scenes/maps/map_fq_apartment.tscn",
}

## Scene fallbacks for procedurally generated maps, keyed by id prefix (the token before the
## first "_"): any "procgen_<seed>" id loads the generic procedural overworld scene and any
## "dungeon_<seed>_<index>" id the generic dungeon scene. The generation seed travels inside
## the map id itself (see ProceduralMapRegistry), so these resolve after a process restart
## (e.g. FF27SaveManager re-routing a procgen save) with no runtime registration step.
const PROCEDURAL_SCENES: Dictionary = {
	&"procgen": "res://ff27/scenes/maps/map_procedural.tscn",
	&"dungeon": "res://ff27/scenes/maps/map_dungeon.tscn",
	&"blank": "res://ff27/scenes/maps/map_procedural.tscn",
	&"infinite": "res://ff27/scenes/maps/map_infinite.tscn",
	&"idungeon": "res://ff27/scenes/maps/map_dungeon.tscn",
	&"island": "res://ff27/scenes/maps/map_island.tscn",
	&"isldungeon": "res://ff27/scenes/maps/map_dungeon.tscn",
}

## Id of the map currently loaded under the container.
var current_map_id: StringName = &""

## Guards against a second veiled transition starting while one is already running (e.g. a player
## straddling two portals, or a portal firing again during the fade).
var _transitioning: bool = false

## Frames to wait for a finite/procedural map's deferred world build before revealing anyway, so a
## map that never reports built can't leave the veil stuck up (~10s at 60fps).
const MAX_BUILD_FRAMES: int = 600


func _ready() -> void:
	add_to_group("map_router")
	# Adopt whatever map the scene shipped with as the current one.
	var ctx: MapContext = MapContext.instance
	if ctx and ctx.active_map:
		current_map_id = ctx.active_map.map_id


## Registers (or overrides) a map_id -> scene path mapping at runtime.
func register_map_scene(map_id: StringName, scene_path: String) -> void:
	map_scenes[map_id] = scene_path


## Resolves a map_id to its scene path: authored ids first, then the procedural prefix
## fallback. Empty string when the id is unknown either way.
func _scene_path_for(map_id: StringName) -> String:
	if map_id==ROAD_LAB_ID:
		return ROAD_LAB_SCENE if can_author_road_lab() or world_pack_available() else ""
	if map_scenes.has(map_id):
		return map_scenes[map_id]
	var prefix: StringName = StringName(String(map_id).get_slice("_", 0))
	return PROCEDURAL_SCENES.get(prefix, "")


static func can_author_road_lab() -> bool:
	return OS.has_feature("editor") and DevTools.is_dev_tools_enabled()


static func world_pack_available() -> bool:
	var result:=WorldPackStore.new().enabled_ids_for(str(ROAD_LAB_ID))
	return result.ok and not result.pack_ids.is_empty()


## Swaps to map_id, seating the player at spawn_name (or the map's default spawn). Safe to
## call from gameplay. No-ops with a warning on a bad id or misconfiguration. The scene load
## here is SYNCHRONOUS (it blocks the calling frame) — this is the raw swap for callers that
## sequence their own readiness (the save loader, headless tests). Player-facing transitions
## go through transition_to(), which loads the scene on the ResourceLoader's background
## thread so the veil's spinner keeps animating.
func load_map(map_id: StringName, spawn_name: StringName = &"") -> void:
	var scene_path: String = _scene_path_for(map_id)
	if scene_path.is_empty():
		push_warning("MapRouter: unknown map_id '%s'" % map_id)
		return
	var scene: PackedScene = load(scene_path) as PackedScene
	if scene == null:
		push_warning("MapRouter: could not load scene for '%s'" % map_id)
		return
	_swap_map(scene, map_id, spawn_name)


## For callers which already own the veil (Continue). Unlike the raw loader,
## this keeps the PackedScene read and the optional paced spawn prep off a
## single visible frame. The caller still owns the final readiness/reveal.
func load_map_under_veil(map_id: StringName, spawn_name: StringName = &"") -> bool:
	var scene_path := _scene_path_for(map_id)
	if scene_path.is_empty():
		push_warning("MapRouter: unknown map_id '%s'" % map_id)
		return false
	var veil := _active_veil()
	if veil:
		veil.report_activity(_map_asset_activity(map_id))
	var scene := await ThreadedLoads.load_async(get_tree(),scene_path,"PackedScene") as PackedScene
	if scene == null:
		push_warning("MapRouter: could not load scene for '%s'" % map_id)
		return false
	return await _swap_map(scene,map_id,spawn_name,true)


## The swap itself: tears down the current map, instances `scene` under the container,
## reseats the player, and fans the map-changed refresh out to the shell. Shared by the
## synchronous load_map() and the veiled transition_to() (which background-loads `scene`
## first). Main-thread by nature — instantiate/add_child run the new map's _enter_tree
## and _ready synchronously below.
func _swap_map(scene: PackedScene, map_id: StringName, spawn_name: StringName,
		under_veil := false) -> bool:
	var container: Node = get_node_or_null(map_container_path)
	if container == null:
		push_warning("MapRouter: map_container_path is unset or invalid")
		return false
	if under_veil:
		var veil := _active_veil()
		if veil:
			veil.report_activity("Opening Rochester" if map_id == FestQuestMapLayer.ROCHESTER else "Opening the destination")
			await get_tree().process_frame
			if not is_inside_tree():
				return false
	var instance := scene.instantiate()
	var new_map := instance as OverworldMap
	if new_map == null:
		if instance!=null:
			instance.free()
		push_warning("MapRouter: '%s' is not an overworld map" % map_id)
		return false
	if map_id==ROAD_LAB_ID:
		last_world_pack_error=""
		if not can_author_road_lab() and (not world_pack_available() or not new_map.prepare_world_for_entry()):
			last_world_pack_error=str(new_map._pack_error)
			if last_world_pack_error.is_empty():
				last_world_pack_error="No readable World Pack is enabled for Road Lab."
			new_map.free()
			push_warning("MapRouter: "+last_world_pack_error)
			return false

	var ctx := MapContext.instance
	var previous: StringName = current_map_id
	var return_pose := ctx.player.global_transform if ctx and ctx.player else Transform3D.IDENTITY
	map_load_started.emit(map_id)

	# Tear down the current map. remove_child fires OverworldMap._exit_tree (clearing
	# MapContext), then queue_free deletes the subtree (terrain, scenery, placements, gates).
	for child: Node in container.get_children():
		if child.has_method("prepare_for_map_exit"):
			child.prepare_for_map_exit()
		container.remove_child(child)
		child.queue_free()

	# Instance the new map. add_child runs its _enter_tree (re-registering with MapContext)
	# and _ready (terrain build) synchronously, so the map is live below before we continue.
	# Generic procedural scenes ship with a blank map_id; stamp the requested id before the
	# map enters the tree so its _enter_tree can derive the generation seed from it.
	if new_map.map_id == &"":
		new_map.map_id = map_id
	var paced_content := under_veil and new_map.has_method("set_paced_initial_load")
	var boot_player := ctx.player if ctx else null
	var was_processing_physics := paced_content and is_instance_valid(boot_player) and boot_player.is_physics_processing()
	if was_processing_physics:
		boot_player.set_physics_process(false)
	if paced_content:
		new_map.set_paced_initial_load()
		# User travel freezes the player. Build mode may deliberately own its
		# own active input, in which case wait to move it until ground is ready.
		if ctx and is_instance_valid(ctx.player) and not ctx.player.is_input_enabled():
			new_map.initial_spawn_known.connect(_seat_player.bind(new_map,spawn_name),CONNECT_ONE_SHOT)
	container.add_child(new_map)
	if paced_content:
		var tree := get_tree()
		# The target map must be published complete or rolled back. Frame counts
		# correlate to neither CPU throughput nor refresh rate under the veil.
		var deadline := Time.get_ticks_msec()+90000
		while is_instance_valid(new_map) and not new_map.is_content_ready() \
				and not new_map.initial_load_failed() and Time.get_ticks_msec()<deadline:
			await tree.process_frame
			if not is_inside_tree():
				return false
		if not is_instance_valid(new_map) or not new_map.is_content_ready():
			push_warning("MapRouter: '%s' did not bring its spawn neighborhood up." % map_id)
			var fallback := previous if previous!=&"" and previous!=map_id else &"festival"
			if await load_map_under_veil(fallback):
				await await_map_ready()
				if ctx and ctx.player and fallback==previous:
					ctx.player.global_transform = return_pose
			if was_processing_physics and is_instance_valid(boot_player):
				boot_player.set_physics_process(true)
			return false
	current_map_id = map_id

	# Reseat the persistent player at the new map's spawn before notifying, so zone tracking
	# and the compass read the correct position when they refresh.
	_seat_player(new_map,spawn_name)
	if was_processing_physics and is_instance_valid(boot_player):
		boot_player.set_physics_process(true)

	# Allow production streaming to follow the newly seated actor, not the
	# previous map's position while the incoming map was still staging.
	if paced_content:
		new_map.activate_ready_map()
	# Re-resolve the seam and fan the refresh out to the shell systems.
	if ctx:
		ctx.notify_map_changed()

	map_load_completed.emit(map_id)
	return true


func _seat_player(map: OverworldMap, spawn_name: StringName) -> void:
	var ctx := MapContext.instance
	if ctx==null or not is_instance_valid(ctx.player) or ctx.active_map!=map:
		return
	ctx.player.velocity = Vector3.ZERO
	ctx.player.global_transform = map.get_spawn(spawn_name)
	if spawn_name==&"" and map.has_method("get_default_camera_yaw"):
		ctx.player.camera_gimbal.rotation.y = map.call("get_default_camera_yaw")


## Swaps to map_id behind the full-screen loading veil: fade to black + spinning portal + LOADING,
## swap the map subtree behind the now-opaque veil, then wait (await_map_ready) while the new map's
## world streams in OFF the main thread — the infinite map's spawn ring on JobSystem's STREAMING
## lane, a finite map's WorldBuilder pass deferred + spread across frames — so the spinner keeps
## animating instead of freezing, then fade back in onto the loaded map. Use this for every
## player-facing transition (portals, the menu boot, the Map Maker); load_map() stays the raw swap
## (callers like the save loader sequence the readiness wait themselves via await_map_ready()).
##
## freeze_player disables the player's input for the duration so they don't walk or fall through
## not-yet-loaded ground during the blind load; pass false when the caller manages input itself
## (e.g. the Dev Menu's Map Maker, which travels with build mode engaged).
func transition_to(map_id: StringName, spawn_name: StringName = &"", freeze_player: bool = true) -> void:
	var veil: LoadingScreen = LoadingScreen.instance
	if veil == null:
		# No veil available (e.g. a headless test or a scene without the shell) — plain swap.
		load_map(map_id, spawn_name)
		return
	if _transitioning:
		return
	_transitioning = true

	var scene_path: String = _scene_path_for(map_id)
	if scene_path.is_empty():
		push_warning("MapRouter: unknown map_id '%s'" % map_id)
		_transitioning = false
		return

	var ctx: MapContext = MapContext.instance
	var player: CharacterBody3D = ctx.player if ctx else null
	var froze: bool = freeze_player and player != null and player.has_method("set_input_enabled")
	if froze:
		player.set_input_enabled(false)

	# Kick the scene load onto the ResourceLoader's background thread BEFORE the fade, so the
	# disk read + import overlaps the fade frames instead of following them.
	var requested: bool = ThreadedLoads.request(scene_path, "PackedScene")

	# 1) Fade to opaque black (the spinner animates over these frames).
	await veil.fade_in(_map_asset_activity(map_id))

	# 2) Finish the background scene load (the spinner keeps animating over the poll frames).
	# The old synchronous load() here froze the spinner for the whole read; only the
	# instantiate/add_child swap below remains on the main thread, behind the opaque veil.
	var scene: PackedScene = null
	if requested:
		scene = await ThreadedLoads.await_result(get_tree(), scene_path) as PackedScene
	if scene == null:
		push_warning("MapRouter: could not load scene for '%s'" % map_id)
		if ctx and ctx.active_map==null and await load_map_under_veil(&"festival"):
			await await_map_ready()
		veil.report_activity("Returning to the current world")
		await veil.fade_out()
		if froze and is_instance_valid(player):
			player.set_input_enabled(true)
		_transitioning = false
		return

	# Swap the map subtree behind the opaque veil. The heavy world build no longer happens here —
	# it streams in off the main thread during step 3 (the infinite map's spawn ring on the STREAMING
	# lane; a finite map's WorldBuilder pass deferred + spread across frames).
	await _swap_map(scene,map_id,spawn_name,true)

	# 3) Wait until the new map is ready to show (its world streams in off the main thread, so the
	# veil's spinner keeps animating throughout this wait).
	await await_map_ready()

	# 4) Reveal the loaded map and hand input back.
	await veil.fade_out()
	if froze and is_instance_valid(player):
		player.set_input_enabled(true)
	_transitioning = false


## Waits until the freshly-loaded map's world is ready to show, then a couple of frames so its first
## real frame is on-screen before the veil lifts. Both map kinds now build OFF the main thread, so
## the veil's spinner animates throughout this wait:
##   • Finite / procedural maps build their world deferred + spread across frames and report through
##     WorldBuilder.is_world_built().
##   • The infinite map streams its spawn ring on JobSystem's STREAMING lane and reports through
##     ChunkManager.is_preload_ready().
## Whichever reporter the map lacks is simply absent (null) and passes through. Capped at
## MAX_BUILD_FRAMES so a non-reporting build can't strand the veil. Public so the save loader's
## _ensure_map can reuse it after a raw load_map().
func await_map_ready() -> void:
	var tree := get_tree()
	if tree==null:
		return
	var frames := 0
	while is_inside_tree() and frames<MAX_BUILD_FRAMES:
		var waiting := _world_wait_status()
		if waiting.is_empty():
			break
		var veil := _active_veil()
		if veil:
			veil.report_activity(waiting)
		await tree.process_frame
		frames += 1
	if is_inside_tree() and _is_world_showable():
		var veil := _active_veil()
		if veil:
			veil.report_activity("Preparing the first view")
	# Keep a stable SceneTree across awaits; a rapid return to title can
	# detach this router before a pending readiness coroutine runs again.
	if is_inside_tree():
		await tree.process_frame
	if is_inside_tree():
		await tree.process_frame


func _active_veil() -> LoadingScreen:
	var veil := LoadingScreen.instance
	return veil if is_instance_valid(veil) and veil.is_active() else null


func _map_asset_activity(map_id: StringName) -> String:
	return "Loading Rochester map assets" if map_id == FestQuestMapLayer.ROCHESTER else "Loading destination map assets"


## Keep phase descriptions tied to the same checks that gate reveal.
func _is_world_showable() -> bool:
	return _world_wait_status().is_empty()


func _world_wait_status() -> String:
	# A finite terrain surface may need another cook when a save restores sculpted ground.
	var tg: TerrainGenerator = get_tree().get_first_node_in_group(&"terrain") as TerrainGenerator
	if tg != null and not tg.is_surface_current():
		return "Preparing terrain and collision"
	var wb: WorldBuilder = get_tree().get_first_node_in_group(&"world_builder") as WorldBuilder
	if wb != null and not wb.is_world_built():
		return "Building the world around your spawn"
	var cm: ChunkManager = get_tree().get_first_node_in_group(&"chunk_manager") as ChunkManager
	if cm != null and not cm.is_preload_ready():
		return "Streaming the spawn area"
	var map: OverworldMap = get_tree().get_first_node_in_group(&"overworld_map") as OverworldMap
	if map != null and not map.is_content_ready():
		return "Building local scenery"
	return ""
