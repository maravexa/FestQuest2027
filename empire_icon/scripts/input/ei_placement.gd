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
var _mat: StandardMaterial3D = null


func is_armed() -> bool:
	return armed_def != null


func arm(def: EIBuildingDef, world) -> void:
	cancel()
	armed_def = def
	_world = world
	var fill: Color = Constants.GUILD_FILL_COLORS.get(world.player_faction, Color(0.5, 0.5, 0.5))
	_ghost = UnitModelFactory.build_primitive(def.model_shape, fill, Color.WHITE, def.footprint * 1.2, def.footprint)
	# Make the body translucent and grab its material for tinting valid/invalid.
	for child in _ghost.get_children():
		if child is MeshInstance3D and child.name == "Body":
			_mat = child.material_override
			_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_mat.albedo_color.a = 0.5
	world.add_child(_ghost)


## Move the ghost to a ground point and recompute validity (in-bounds, no overlap, affordable).
## Also computes `reason` (a placement-site problem takes priority over affordability, so the text
## flips to "Insufficient resources" only once the cursor is over otherwise-buildable ground).
func update(pos: Vector3, can_afford: bool) -> void:
	if not is_armed() or _ghost == null:
		return
	ground_pos = pos
	_ghost.global_position = Vector3(pos.x, _world.get_height_at(pos.x, pos.z), pos.z)
	var site_reason: String = _world.placement_reason(pos, armed_def.footprint)
	if site_reason != "":
		reason = site_reason
	elif not can_afford:
		reason = "Insufficient resources"
	else:
		reason = ""
	valid = reason == ""
	if _mat != null:
		var c: Color = Color(0.3, 1.0, 0.3, 0.5) if valid else Color(1.0, 0.3, 0.3, 0.5)
		_mat.albedo_color = c


func cancel() -> void:
	armed_def = null
	valid = false
	reason = ""
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	_mat = null
