## EIAbilityTargeter — the 3D ground reticle for a god ability armed via keys 1–8.
##
## Shows a flat ring sized to the ability's radius that follows the cursor on the terrain; the
## match controller calls confirm() to cast (EIGodAbilities.cast) or cancel() on right-click/Esc.
class_name EIAbilityTargeter
extends RefCounted

var armed_slot: int = -1
var armed_def: EIGodAbilityDef = null
var ground_pos: Vector3 = Vector3.ZERO

var _reticle: MeshInstance3D = null
var _world = null  # EIWorld


func is_armed() -> bool:
	return armed_slot >= 0


func arm(slot: int, def: EIGodAbilityDef, world) -> void:
	cancel()
	armed_slot = slot
	armed_def = def
	_world = world
	var torus := TorusMesh.new()
	torus.inner_radius = def.radius - 0.25
	torus.outer_radius = def.radius
	torus.rings = 24
	torus.ring_segments = 6
	_reticle = MeshInstance3D.new()
	_reticle.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = (Color(0.3, 1.0, 0.4) if def.is_heal else Color(1.0, 0.5, 0.2))
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reticle.material_override = mat
	world.add_child(_reticle)


func update(pos: Vector3) -> void:
	if not is_armed() or _reticle == null:
		return
	ground_pos = pos
	_reticle.global_position = Vector3(pos.x, _world.get_height_at(pos.x, pos.z) + 0.1, pos.z)


func cancel() -> void:
	armed_slot = -1
	armed_def = null
	if _reticle != null and is_instance_valid(_reticle):
		_reticle.queue_free()
	_reticle = null
