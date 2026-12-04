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

## map_id -> scene path. Author additional maps here, or call register_map_scene() at runtime.
@export var map_scenes: Dictionary = {
	&"festival": "res://ff27/scenes/maps/map_festival.tscn",
	&"plaza": "res://ff27/scenes/maps/map_plaza.tscn",
	&"fq_rochester": "res://ff27/scenes/maps/map_fq_rochester.tscn",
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
	if map_scenes.has(map_id):
		return map_scenes[map_id]
	var prefix: StringName = StringName(String(map_id).get_slice("_", 0))
	return PROCEDURAL_SCENES.get(prefix, "")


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


## The swap itself: tears down the current map, instances `scene` under the container,
## reseats the player, and fans the map-changed refresh out to the shell. Shared by the
## synchronous load_map() and the veiled transition_to() (which background-loads `scene`
## first). Main-thread by nature — instantiate/add_child run the new map's _enter_tree
## and _ready synchronously below.
func _swap_map(scene: PackedScene, map_id: StringName, spawn_name: StringName) -> void:
	var container: Node = get_node_or_null(map_container_path)
	if container == null:
		push_warning("MapRouter: map_container_path is unset or invalid")
		return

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
	var new_map: OverworldMap = scene.instantiate() as OverworldMap
	# Generic procedural scenes ship with a blank map_id; stamp the requested id before the
	# map enters the tree so its _enter_tree can derive the generation seed from it.
	if new_map.map_id == &"":
		new_map.map_id = map_id
	container.add_child(new_map)
	current_map_id = map_id

	# Reseat the persistent player at the new map's spawn before notifying, so zone tracking
	# and the compass read the correct position when they refresh.
	var ctx: MapContext = MapContext.instance
	if ctx and ctx.player and new_map:
		ctx.player.velocity = Vector3.ZERO
		ctx.player.global_transform = new_map.get_spawn(spawn_name)
		if spawn_name == &"" and new_map.has_method("get_default_camera_yaw"):
			ctx.player.camera_gimbal.rotation.y = new_map.call("get_default_camera_yaw")

	# Re-resolve the seam and fan the refresh out to the shell systems.
	if ctx:
		ctx.notify_map_changed()

	map_load_completed.emit(map_id)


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
	await veil.fade_in()

	# 2) Finish the background scene load (the spinner keeps animating over the poll frames).
	# The old synchronous load() here froze the spinner for the whole read; only the
	# instantiate/add_child swap below remains on the main thread, behind the opaque veil.
	var scene: PackedScene = null
	if requested:
		scene = await ThreadedLoads.await_result(get_tree(), scene_path) as PackedScene
	if scene == null:
		push_warning("MapRouter: could not load scene for '%s'" % map_id)
		if froze and is_instance_valid(player):
			player.set_input_enabled(true)
		await veil.fade_out()
		_transitioning = false
		return

	# Swap the map subtree behind the opaque veil. The heavy world build no longer happens here —
	# it streams in off the main thread during step 3 (the infinite map's spawn ring on the STREAMING
	# lane; a finite map's WorldBuilder pass deferred + spread across frames).
	_swap_map(scene, map_id, spawn_name)

	# 3) Wait until the new map is ready to show (its world streams in off the main thread, so the
	# veil's spinner keeps animating throughout this wait).
	await await_map_ready()

	# 4) Reveal the loaded map and hand input back.
	if froze and is_instance_valid(player):
		player.set_input_enabled(true)
	await veil.fade_out()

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
	var frames: int = 0
	while frames < MAX_BUILD_FRAMES and not _is_world_showable():
		await get_tree().process_frame
		frames += 1
	# A couple of extra frames so the new map's first frame renders (and the nearest chunks
	# finalize) before we lift the veil.
	await get_tree().process_frame
	await get_tree().process_frame


## True once the loaded map's world is showable. The reporters are resolved fresh from their groups
## each call (the swap already removed the old map, so these are the new map's, or null for a map
## kind that lacks one — which then passes). No awaits here, so the nodes can't be freed mid-check.
func _is_world_showable() -> bool:
	# The ground itself: a finite map's TerrainGenerator now builds off the main thread, and a
	# restored sculpt/paint layout can queue one more surface cook right after the initial
	# build — hold the veil until the drawn mesh matches the edit state. Streamed maps' chunk
	# terrain isn't a TerrainGenerator (the cast nulls out) and reports through ChunkManager.
	var tg: TerrainGenerator = get_tree().get_first_node_in_group(&"terrain") as TerrainGenerator
	if tg != null and not tg.is_surface_current():
		return false
	var wb: WorldBuilder = get_tree().get_first_node_in_group(&"world_builder") as WorldBuilder
	if wb != null and not wb.is_world_built():
		return false
	var cm: ChunkManager = get_tree().get_first_node_in_group(&"chunk_manager") as ChunkManager
	if cm != null and not cm.is_preload_ready():
		return false
	# The map's own deferred content (landmarks built across frames, an ocean's first depth bake) —
	# resolved fresh from the group so it's the new map's, or absent (passes) for a map without one.
	var map: OverworldMap = get_tree().get_first_node_in_group(&"overworld_map") as OverworldMap
	if map != null and not map.is_content_ready():
		return false
	return true
