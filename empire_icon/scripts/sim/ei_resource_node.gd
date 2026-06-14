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

## EILibrary.ResourceKind int.
var resource_type: int = EILibrary.ResourceKind.WOOD
var amount: float = 0.0

## Distance (world units) past which the prop stops rendering — keeps the much larger maps inside
## the Compatibility-renderer draw-call budget (only props near the camera draw).
const CULL_DISTANCE: float = 140.0

var _model: Node3D = null
## Visual config from the map biome: {scene, rock, mineral_color, scale}. Empty → primitive.
var _visual_cfg: Dictionary = {}
## Transient harvest-highlight ring (built lazily on first flash) + its fade tween.
var _highlight: MeshInstance3D = null
var _highlight_tween: Tween = null


## res = EILibrary.ResourceKind; total = starting amount; visual = biome prop config (optional).
func setup(res: int, total: int, visual: Dictionary = {}) -> void:
	resource_type = res
	amount = float(total)
	_visual_cfg = visual
	_build_visual()


func _build_visual() -> void:
	if _build_prop_visual():
		return
	_build_primitive_visual()


## Instantiates the biome's real overworld prop. Returns false (→ primitive fallback) if there is
## no scene configured or it can't be loaded.
func _build_prop_visual() -> bool:
	var scene_path: String = String(_visual_cfg.get("scene", ""))
	if scene_path.is_empty():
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

	var scale: float = float(_visual_cfg.get("scale", 1.0))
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


func has_amount() -> bool:
	return amount > 0.0


## Display name of this resource (for hover previews + harvest popups).
func resource_name() -> String:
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
	# Shrink the model to signal depletion, then remove.
	if _model != null:
		_model.scale *= 0.3
	queue_free()
