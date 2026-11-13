## EIResourceNode — a harvestable resource cluster (food bush, tree, stone, or ore vein) in the
## world. Its visual is a REAL FF27 overworld prop (oak/pine/willow trees, plain bushes, faceted
## rocks, gold-ore mineral rocks) chosen from the map's biome, swapped in for the old tinted
## primitives. The sim role is unchanged — villagers chip away via harvest()/has_amount().
##
## Only script-free decorative prop scenes are used (the berry/thorn bushes carry FF27 harvest
## scripts that assume the overworld interaction system, so they're avoided here). If a prop scene
## can't be loaded (e.g. ff27/ removed) the node falls back to the original tinted primitive.
class_name EIResourceNode
extends Node3D

## Stable identity within the owned match; never a process instance ID.
var sim_id: int = 0
var world = null
## Detached metadata cache; native comparisons invalidate every mutable input.
var _recovery_cache: Dictionary = {}
var _recovery_metadata: Array = []

## EILibrary.ResourceKind int.
var resource_type: int = EILibrary.ResourceKind.WOOD
var amount: float = 0.0
## Flavor name for metal nodes ("Iron", "Copper", …); blank for the other kinds.
var ore_name: String = ""

## Distance (world units) past which a prop would stop rendering. Set to 0.0 to DISABLE the far cull:
## harvestable resources (bushes, rocks, ore) now stay visible across the whole field. The isometric
## RTS camera sees far, and players reported trees/rocks popping out in the distance, so they are no
## longer distance-culled. (0.0 is Godot's "no end-range check" sentinel for
## GeometryInstance3D.visibility_range_end — the _apply_culling pass sets it but it has no effect.)
const CULL_DISTANCE: float = 0.0
## Trees normally render through the batched MultiMesh forest (see EIForest), which is a handful of
## draw calls for the whole map regardless of distance — so they need no cull. This constant only
## affects the rare per-node fallback tree (forest unavailable / GLB failed to load); kept at 0.0
## (no cull) to match the other resources rather than reintroduce the reported far-distance pop-in.
const TREE_CULL_DISTANCE: float = 0.0

## Shared cached meshes/materials for the lightweight trees (one set for the whole match, not one
## per tree) so 12 000+ forest nodes stay cheap on memory.
static var _tree_trunk_mesh: Mesh = null
static var _tree_foliage_mesh: Mesh = null
static var _tree_trunk_mat: StandardMaterial3D = null
static var _tree_foliage_mats: Dictionary = {}  # foliage Color (as int rgba) → StandardMaterial3D

var _model: Node3D = null
## The batched tree forest (set by EIWorld before setup). When present, wood/tree nodes register their
## visual in the shared MultiMesh instead of building per-node meshes; null → self-build (fallback).
var forest: EIForest = null
## Handle into `forest` for this tree ({path, idx}), empty if not batched. Used to hide it on deplete.
var _forest_handle: Dictionary = {}
## True once the fog of war has revealed this (batched) tree, so set_fog_visible reveals it only once.
var _fog_revealed: bool = false
## Visual config from the map biome: {scene, rock, mineral_color, scale} or {tree, foliage_color}.
var _visual_cfg: Dictionary = {}
## Transient harvest-highlight ring (built lazily on first flash) + its fade tween.
var _highlight: MeshInstance3D = null
var _highlight_tween: Tween = null


## res = EILibrary.ResourceKind; total = starting amount; visual = biome prop config (optional).
func setup(res: int, total: int, visual: Dictionary = {}) -> void:
	resource_type = res
	amount = float(total)
	_visual_cfg = visual.duplicate(true)
	_recovery_cache = {}
	_recovery_metadata = []
	ore_name = String(visual.get("ore_name", ""))
	_build_visual()


func _build_visual() -> void:
	# Wood → lightweight built tree (sized by its yield); food/stone/metal → real prop; else primitive.
	if bool(_visual_cfg.get("tree", false)):
		_build_tree_visual()
		return
	if _build_prop_visual():
		return
	_build_primitive_visual()


# ---------------------------------------------------------------------------
# Lightweight tree (wood) — trunk + foliage built from shared cached meshes/materials. There are
# thousands of trees per map, so nothing here may allocate per-tree mesh data.
# ---------------------------------------------------------------------------

func _build_tree_visual() -> void:
	# Prefer registering in the batched forest (one MultiMesh per GLB sub-mesh for the whole map);
	# if that's unavailable, fall back to a real per-node Quaternius model, then the built trunk+foliage.
	if _register_in_forest():
		return
	if _build_tree_model_visual():
		return
	_build_fallback_tree_visual()


## Register this tree's transform in the shared MultiMesh forest. Returns true when the forest took
## it (no per-node visual needed); false → caller builds its own model/fallback.
func _register_in_forest() -> bool:
	if forest == null:
		return false
	var scene_path: String = String(_visual_cfg.get("tree_scene", ""))
	if scene_path.is_empty():
		return false
	# Bigger trees carry more wood: map the rolled amount onto a size range, with a little jitter.
	var t: float = clampf((amount - float(EILibrary.WOOD_PER_TREE_MIN))
		/ maxf(float(EILibrary.WOOD_PER_TREE_MAX - EILibrary.WOOD_PER_TREE_MIN), 1.0), 0.0, 1.0)
	var s: float = float(_visual_cfg.get("scale_override", lerpf(0.85, 1.5, t)))
	var basis := Basis(Vector3.UP, randf() * TAU).scaled(Vector3.ONE * s)
	_forest_handle = forest.add_tree(scene_path, Transform3D(basis, global_position))
	return not _forest_handle.is_empty()


## Instantiate the biome's real tree GLB, scaled by the node's wood yield, distance-culled.
## Returns false (→ fallback built tree) if no scene is configured or it can't be loaded.
func _build_tree_model_visual() -> bool:
	var scene_path: String = String(_visual_cfg.get("tree_scene", ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return false
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		return false
	var inst: Node3D = packed.instantiate() as Node3D
	if inst == null:
		return false
	# Bigger trees carry more wood: map the rolled amount onto a size range, with a little jitter.
	var t: float = clampf((amount - float(EILibrary.WOOD_PER_TREE_MIN))
		/ maxf(float(EILibrary.WOOD_PER_TREE_MAX - EILibrary.WOOD_PER_TREE_MIN), 1.0), 0.0, 1.0)
	inst.scale = Vector3.ONE * float(_visual_cfg.get("scale_override", lerpf(0.85, 1.5, t)))
	inst.rotation.y = randf() * TAU
	add_child(inst)
	_apply_tree_culling(inst)
	_model = inst
	return true


## Distance-cull every GeometryInstance3D under a tree model so distant trees don't draw (the many
## trees per map would otherwise blow the draw-call budget).
func _apply_tree_culling(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visibility_range_end = TREE_CULL_DISTANCE
		(node as GeometryInstance3D).visibility_range_end_margin = 8.0
	for child: Node in node.get_children():
		_apply_tree_culling(child)


## The original lightweight built tree (trunk + foliage), kept as a graceful fallback when the GLB
## model is unavailable (e.g. ff27/ removed). Uses shared cached meshes so it stays cheap en masse.
func _build_fallback_tree_visual() -> void:
	var root := Node3D.new()
	var trunk := MeshInstance3D.new()
	trunk.mesh = _shared_trunk_mesh()
	trunk.material_override = _shared_trunk_mat()
	trunk.position = Vector3(0.0, 1.1, 0.0)
	trunk.visibility_range_end = TREE_CULL_DISTANCE
	trunk.visibility_range_end_margin = 8.0
	root.add_child(trunk)

	var foliage := MeshInstance3D.new()
	foliage.mesh = _shared_foliage_mesh()
	foliage.material_override = _shared_foliage_mat(_visual_cfg.get("foliage_color", Color("#3E8F45")))
	foliage.position = Vector3(0.0, 2.6, 0.0)
	foliage.visibility_range_end = TREE_CULL_DISTANCE
	foliage.visibility_range_end_margin = 8.0
	root.add_child(foliage)

	# Bigger trees carry more wood: map the rolled amount onto a size range, with a little jitter.
	var t: float = clampf((amount - float(EILibrary.WOOD_PER_TREE_MIN))
		/ maxf(float(EILibrary.WOOD_PER_TREE_MAX - EILibrary.WOOD_PER_TREE_MIN), 1.0), 0.0, 1.0)
	root.scale = Vector3.ONE * float(_visual_cfg.get("scale_override", lerpf(0.75, 1.5, t)))
	root.rotation.y = randf() * TAU
	add_child(root)
	_model = root


static func _shared_trunk_mesh() -> Mesh:
	if _tree_trunk_mesh == null:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.16
		cyl.bottom_radius = 0.28
		cyl.height = 2.2
		cyl.radial_segments = 6
		cyl.rings = 1
		_tree_trunk_mesh = cyl
	return _tree_trunk_mesh


static func _shared_foliage_mesh() -> Mesh:
	if _tree_foliage_mesh == null:
		var sph := SphereMesh.new()
		sph.radius = 1.25
		sph.height = 2.6
		sph.radial_segments = 8
		sph.rings = 4
		_tree_foliage_mesh = sph
	return _tree_foliage_mesh


static func _shared_trunk_mat() -> StandardMaterial3D:
	if _tree_trunk_mat == null:
		_tree_trunk_mat = StandardMaterial3D.new()
		_tree_trunk_mat.albedo_color = Color("#5A4026")
		_tree_trunk_mat.roughness = 1.0
	return _tree_trunk_mat


static func _shared_foliage_mat(color: Color) -> StandardMaterial3D:
	var key: int = color.to_rgba32()
	var mat: StandardMaterial3D = _tree_foliage_mats.get(key, null)
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 1.0
		_tree_foliage_mats[key] = mat
	return mat


## Instantiates the biome's real overworld prop. Returns false (→ primitive fallback) if there is
## no scene configured or it can't be loaded.
func _build_prop_visual() -> bool:
	var scene_path: String = String(_visual_cfg.get("scene", ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return false
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		return false
	var inst: Node3D = packed.instantiate() as Node3D
	if inst == null:
		return false

	# Rocks / ore veins ship with a placeholder body that RockMeshBuilder.dress swaps for a faceted
	# boulder (and tints the ore blobs from mineral_color). dress() only reads these three keys, so
	# we can hand it a config without going through SceneAssetRegistry.
	if bool(_visual_cfg.get("rock", false)):
		var entry: Dictionary = {RockMeshBuilder.ROCK_MESH_FLAG: true}
		if _visual_cfg.has("mineral_color"):
			entry["mineral_color"] = _visual_cfg["mineral_color"]
		var variant: int = absi(int(global_position.x * 31.0 + global_position.z * 17.0))
		RockMeshBuilder.dress(inst, entry, variant)

	var scale: float = float(_visual_cfg.get("scale_override", _visual_cfg.get("scale", 1.0)))
	inst.scale = Vector3.ONE * scale
	inst.rotation.y = randf() * TAU
	add_child(inst)
	_apply_culling(inst)
	_model = inst
	return true


## The original tinted primitive — kept as a graceful fallback when the prop scene is unavailable.
func _build_primitive_visual() -> void:
	var color: Color = EILibrary.RESOURCE_COLORS.get(resource_type, Color.GRAY)
	var mesh: Mesh
	match resource_type:
		EILibrary.ResourceKind.WOOD:
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.15
			cyl.bottom_radius = 0.35
			cyl.height = 2.4
			cyl.radial_segments = 8
			cyl.rings = 1
			mesh = cyl
		EILibrary.ResourceKind.FOOD:
			var sph := SphereMesh.new()
			sph.radius = 0.6
			sph.height = 1.0
			sph.radial_segments = 8
			sph.rings = 4
			mesh = sph
		_:  # STONE / METAL boulders
			var box := BoxMesh.new()
			box.size = Vector3(1.1, 0.9, 1.1)
			mesh = box
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var h: float = 1.2 if resource_type == EILibrary.ResourceKind.WOOD else 0.5
	mi.position = Vector3(0.0, h, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mi.material_override = mat
	mi.visibility_range_end = CULL_DISTANCE
	add_child(mi)
	_model = mi


## Sets distance culling on every GeometryInstance3D under the prop so distant nodes don't draw.
func _apply_culling(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visibility_range_end = CULL_DISTANCE
		(node as GeometryInstance3D).visibility_range_end_margin = 8.0
	for child: Node in node.get_children():
		_apply_culling(child)


## Fog-of-war visibility: a batched tree REVEALS its forest instance once explored (sticky — it stays as
## a map-memory snapshot, since explored is sticky), so toggling this node's own `visible` (which the
## batched tree's MultiMesh geometry doesn't follow) would never have hidden it. Non-batched props (rocks,
## food, the fallback per-node tree) toggle their own node visibility. Called every fog update from
## EIWorld._apply_fog_visibility.
func set_fog_visible(vis: bool) -> void:
	if not _forest_handle.is_empty() and forest != null:
		if vis and not _fog_revealed:
			_fog_revealed = true
			forest.reveal(_forest_handle)
		# Keep the node's own `visible` flag tracking fog state too. The batched forest geometry is
		# revealed once above (sticky), but the NODE's `visible` is what hover/target picks test — without
		# this it stays true from birth, so a tree under unexplored BLACK fog was still hoverable. Explored
		# is sticky, so a revealed tree is never re-hidden here.
		if visible != vis:
			visible = vis
		return
	if visible != vis:
		visible = vis


func has_amount() -> bool:
	return amount > 0.0


## Display name of this resource (for hover previews + harvest popups). Metal nodes read as their
## specific ore ("Iron Ore", "Copper Ore", …) even though they all deposit Metal.
func resource_name() -> String:
	if resource_type == EILibrary.ResourceKind.METAL and ore_name != "":
		return "%s Ore" % ore_name
	return String(EILibrary.RESOURCE_NAMES.get(resource_type, "Resource"))


## Whole units of resource left in the node (for hover previews).
func amount_left() -> int:
	return int(ceil(amount))


## Flash a highlight ring over the node — feedback when a villager is sent to harvest it.
func flash_highlight() -> void:
	_ensure_highlight()
	if _highlight == null:
		return
	if _highlight_tween != null and _highlight_tween.is_valid():
		_highlight_tween.kill()
	_highlight.visible = true
	var mat: StandardMaterial3D = _highlight.material_override
	if mat != null:
		mat.albedo_color.a = 0.95
		_highlight_tween = create_tween()
		_highlight_tween.tween_property(mat, "albedo_color:a", 0.0, 1.4)
		_highlight_tween.tween_callback(func() -> void:
			if is_instance_valid(_highlight):
				_highlight.visible = false)


func _ensure_highlight() -> void:
	if _highlight != null:
		return
	var torus := TorusMesh.new()
	torus.inner_radius = 1.1
	torus.outer_radius = 1.35
	torus.rings = 12
	torus.ring_segments = 6
	_highlight = MeshInstance3D.new()
	_highlight.mesh = torus
	_highlight.position = Vector3(0.0, 0.12, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.9, 0.25, 0.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight.material_override = mat
	add_child(_highlight)
	_highlight.visible = false


## Harvest up to `want` units; returns how many were actually taken (depletes the node).
## Returns a float so per-frame fractional gather accumulates correctly on the villager.
func harvest(want: float) -> float:
	var taken: float = minf(want, amount)
	amount -= taken
	if amount <= 0.0:
		amount = 0.0
		_deplete()
	return taken


func _deplete() -> void:
	amount = 0.0
	if world != null: world.remove_resource_node(self)
	# Hide the batched tree instance (if any), shrink a self-built model to signal depletion, then remove.
	if not _forest_handle.is_empty() and forest != null:
		forest.remove(_forest_handle)
	if _model != null:
		_model.scale *= 0.3
	queue_free()
