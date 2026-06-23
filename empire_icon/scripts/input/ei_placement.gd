## EIPlacement — building placement ghost. Manages a translucent preview model that follows the
## terrain under the cursor and reports whether the current spot is valid. The match controller
## owns the economy spend + actual placement; this class is just the ghost + validity.
## (Modeled on FF27's BuildModeController ghost flow.)
class_name EIPlacement
extends RefCounted

var armed_def: EIBuildingDef = null
var ground_pos: Vector3 = Vector3.ZERO
var valid: bool = false
## When invalid, a short reason why ("Insufficient resources", "Cannot build on water", …).
var reason: String = ""

var _ghost: Node3D = null
var _world = null  # EIWorld
## Every translucent surface material on the ghost (one for a primitive, several for a GLB), recolored
## green (valid) / red (invalid) in update().
var _ghost_mats: Array[StandardMaterial3D] = []
## Flat ground ring under the ghost showing the building's footprint + required buffer, so the player
## sees the keep-out space and never stacks buildings. Recolored green (valid) / red (invalid).
var _ring: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null


func is_armed() -> bool:
	return armed_def != null


func arm(def: EIBuildingDef, world) -> void:
	cancel()
	armed_def = def
	_world = world
	var fill: Color = EILibrary.faction_fill_color(world.player_faction)
	_ghost = _build_ghost_model(def, world.player_faction, fill)
	_build_buffer_ring(def)
	world.add_child(_ghost)


## The ghost model: the building's authored GLB (preview of the real level-1 art) when it has one, else
## the primitive placeholder. Every visible surface gets a translucent, tintable material collected into
## _ghost_mats so update() can flip the whole ghost green/red.
func _build_ghost_model(def: EIBuildingDef, faction: int, fill: Color) -> Node3D:
	var height: float = def.model_height if def.model_height > 0.0 else def.footprint * 1.2
	var path: String = EILibrary.building_model_path(def.id, faction, 1)
	var glb: Node3D = ModelMeshBuilder.build_fitted(path, height, 0.0, 1.0) if path != "" else null
	if glb != null:
		var holder := Node3D.new()
		holder.add_child(glb)
		for mi: MeshInstance3D in _collect_meshes(glb):
			var m: StandardMaterial3D = _ghost_material(fill)
			mi.material_override = m
			_ghost_mats.append(m)
		return holder
	# Fallback: the translucent primitive placeholder (its Body material is the one we tint).
	var prim: Node3D = UnitModelFactory.build_primitive(def.model_shape, fill, Color.WHITE, height, def.footprint)
	for child in prim.get_children():
		if child is MeshInstance3D and child.name == "Body":
			var bm: StandardMaterial3D = child.material_override as StandardMaterial3D
			if bm != null:
				bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				bm.albedo_color.a = 0.5
				_ghost_mats.append(bm)
	return prim


## A translucent, unshaded ghost material seeded with the faction fill colour.
static func _ghost_material(fill: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(fill.r, fill.g, fill.b, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


## Every MeshInstance3D at or below `node`.
static func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c: Node in node.get_children():
		out.append_array(_collect_meshes(c))
	return out


## A flat highlighted ring at the ghost's base marking the footprint + buffer keep-out radius.
func _build_buffer_ring(def: EIBuildingDef) -> void:
	var radius: float = def.footprint + EIWorld.PLACEMENT_BUFFER
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(radius - 0.18, 0.1)
	torus.outer_radius = radius + 0.06
	torus.rings = 24
	torus.ring_segments = 6
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.position = Vector3(0.0, 0.06, 0.0)
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(0.3, 1.0, 0.3, 0.75)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring.material_override = _ring_mat
	_ghost.add_child(_ring)


## Move the ghost to a ground point and recompute validity (in-bounds, no overlap, affordable).
## Also computes `reason` (a placement-site problem takes priority over affordability, so the text
## flips to "Insufficient resources" only once the cursor is over otherwise-buildable ground).
func update(pos: Vector3, can_afford: bool) -> void:
	if not is_armed() or _ghost == null:
		return
	ground_pos = pos
	# Seat a dock ghost where place_building seats the real dock — just above the waterline — so the
	# preview matches the placed building instead of showing it at water level. Everything else previews
	# on the sampled ground.
	var gy: float = (EITerrain.WATER_LEVEL + EITerrain.LAND_MARGIN) if armed_def.is_dock else _world.get_height_at(pos.x, pos.z)
	_ghost.global_position = Vector3(pos.x, gy, pos.z)
	var site_reason: String = _world.placement_reason(pos, armed_def.footprint, armed_def.requires_shoreline)
	if site_reason != "":
		reason = site_reason
	elif not can_afford:
		reason = "Insufficient resources"
	else:
		reason = ""
	valid = reason == ""
	var c: Color = Color(0.3, 1.0, 0.3, 0.5) if valid else Color(1.0, 0.3, 0.3, 0.5)
	for m: StandardMaterial3D in _ghost_mats:
		m.albedo_color = c
	if _ring_mat != null:
		_ring_mat.albedo_color = Color(0.3, 1.0, 0.3, 0.75) if valid else Color(1.0, 0.3, 0.3, 0.75)


func cancel() -> void:
	armed_def = null
	valid = false
	reason = ""
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()  # frees the buffer ring (a child) too
	_ghost = null
	_ghost_mats.clear()
	_ring = null
	_ring_mat = null
