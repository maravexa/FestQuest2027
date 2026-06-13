## NPCSpawner — reusable procedural NPC placement component.
##
## Drops one copy of every NPC into the zone it belongs to, at a random free spot anywhere
## inside that zone (rather than a hand-authored offset). This mirrors WorldBuilder's procedural
## vegetation / terrain-object scatter: a per-zone **spawn table** (NPCData.spawn_tables, itself
## overridable per-map via MapDefinition.npc_spawn_tables) defines WHICH villagers belong to a
## zone, and this component decides WHERE inside the zone each one stands — deterministically, so
## the layout is stable across launches (which keeps WorldBuilder's build-order ids stable).
##
## Unlike vegetation — which scatters many copies from a probability mask — every NPC instance is
## placed exactly **once** ("only 1 copy of each instance"): the spawn table is a set of unique
## villagers, each consumed a single time.
##
## Reusable across maps: it reads per-map zone geometry through the ZoneData façade and routes
## every placement through host-supplied Callables (ground anchoring + path-corridor test), so the
## same component populates any overworld map without modification and without coupling to the
## specific builder that owns the placement primitives.
class_name NPCSpawner
extends Node3D

## The generic villager scene used for any NPC without a bespoke scene.
const NPC_SCENE: PackedScene = preload("res://ff27/scenes/npc/npc.tscn")

## NPC ids that use a bespoke scene instead of the generic villager (e.g. quest givers). Keyed by
## npc_id; the value is the scene's res:// path.
const SPECIAL_SCENES: Dictionary = {
	&"imperial_clerk": "res://ff27/scenes/npc/quest_npc_dion.tscn",
}

## Half-width of the in-zone placement square, in base (unscaled) units. Matches WorldBuilder's
## prop scatter bound (cell_span/2 - margin) so NPCs stay inside their cell. Scaled by WORLD_SCALE.
const ZONE_HALF_EXTENT: float = 18.0

## How many random spots to try before falling back to the zone centre when every candidate keeps
## landing on a path corridor.
const PLACEMENT_ATTEMPTS: int = 24

## Seed for the dedicated RNG. Fixed so the NPC layout is deterministic across launches; chosen
## independently of WorldBuilder's other RNGs so the villager scatter never shifts when unrelated
## placement counts change (the same reasoning as WorldBuilder's _veg_rng).
const NPC_SEED: int = 5701

## Dedicated RNG so this component's randomness is self-contained and reproducible.
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Cache of loaded special scenes, keyed by res:// path.
var _scene_cache: Dictionary = {}


## Places one copy of every NPC into its zone as a child of `host`.
##
## `host` is the node the configured NPCs are parented under. `anchor_to_ground` and `is_blocked`
## are the host's placement primitives, passed as Callables so this component stays decoupled from
## any particular builder:
##   * anchor_to_ground(node: Node3D, world_pos: Vector3) -> void — seats `node` on the ground.
##   * is_blocked(world_pos: Vector3) -> bool — true if `world_pos` is on a path corridor.
##
## Each npc_id is spawned at most once even if it appears in the tables more than once.
func populate(host: Node3D, anchor_to_ground: Callable, is_blocked: Callable) -> void:
	_rng.seed = NPC_SEED
	var spawned: Dictionary = {}
	var tables: Dictionary = NPCData.spawn_tables()
	# Sorted zone order so the spawn (and therefore the build-order id) sequence is deterministic.
	var cell_ids: Array = tables.keys()
	cell_ids.sort()
	for cell_id: int in cell_ids:
		if not ZoneData.cells().has(cell_id):
			continue  # a table may reference a zone the active map doesn't have — skip it
		for npc_def: Dictionary in tables[cell_id]:
			var id: StringName = StringName(npc_def.get("id", &""))
			if id == &"" or spawned.has(id):
				continue  # only 1 copy of each instance
			spawned[id] = true
			_spawn_npc(host, cell_id, npc_def, anchor_to_ground, is_blocked)


## Instantiates, positions, configures and parents a single NPC inside `cell_id`.
func _spawn_npc(host: Node3D, cell_id: int, npc_def: Dictionary, anchor_to_ground: Callable, is_blocked: Callable) -> void:
	var scene: PackedScene = _resolve_scene(StringName(npc_def.get("id", &"")))
	if scene == null:
		return
	var npc: Node3D = scene.instantiate() as Node3D
	if npc == null:
		return

	var cell_center: Vector3 = ZoneData.get_cell_center(cell_id)
	var world_pos: Vector3 = _pick_zone_position(cell_center, is_blocked)
	anchor_to_ground.call(npc, world_pos)

	# Face the zone centre from wherever it landed, so randomly-placed villagers still look "placed".
	var to_center: Vector3 = cell_center - world_pos
	to_center.y = 0.0
	if to_center.length_squared() > 0.01:
		to_center = to_center.normalized()
		var mesh_root: Node3D = npc.get_node_or_null("MeshRoot")
		if mesh_root:
			mesh_root.rotation.y = atan2(to_center.x, to_center.z)

	npc.npc_id = String(npc_def.get("id", ""))
	npc.npc_name = String(npc_def.get("name", ""))
	npc.guild = npc_def.get("guild", ZoneData.Guild.SHADOW_LEGION)
	npc.barks = PackedStringArray(npc_def.get("barks", []))
	npc.dialogue_tree_id = String(npc_def.get("dialogue_tree_id", ""))
	npc.add_to_group(ProfilerGroups.NPCS)
	host.add_child(npc)

	# Generic villagers wander their zone aimlessly; special scenes (quest givers) stay put so they
	# don't roam away from where the player is sent to find them.
	if scene == NPC_SCENE:
		var mesh_root: Node3D = npc.get_node_or_null("MeshRoot") as Node3D
		WanderMover.attach(npc, mesh_root, 14.0, 1.1)


## A random spot anywhere inside the zone, avoiding path corridors. Falls back to the zone centre
## if no corridor-free spot is found within PLACEMENT_ATTEMPTS tries. Y is left at 0 — the caller's
## anchor primitive seats the NPC on the terrain.
func _pick_zone_position(cell_center: Vector3, is_blocked: Callable) -> Vector3:
	var half: float = ZONE_HALF_EXTENT * ZoneData.WORLD_SCALE
	for _i in range(PLACEMENT_ATTEMPTS):
		var dx: float = _rng.randf_range(-half, half)
		var dz: float = _rng.randf_range(-half, half)
		var candidate: Vector3 = Vector3(cell_center.x + dx, 0.0, cell_center.z + dz)
		if not bool(is_blocked.call(candidate)):
			return candidate
	return Vector3(cell_center.x, 0.0, cell_center.z)


## Resolves the scene for an npc_id: a bespoke SPECIAL_SCENES entry if one exists, otherwise the
## generic villager. Special scenes are cached after first load.
func _resolve_scene(npc_id: StringName) -> PackedScene:
	if not SPECIAL_SCENES.has(npc_id):
		return NPC_SCENE
	var path: String = SPECIAL_SCENES[npc_id]
	if _scene_cache.has(path):
		return _scene_cache[path]
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		push_warning("NPCSpawner: could not load special NPC scene " + path)
		return NPC_SCENE
	_scene_cache[path] = scene
	return scene
