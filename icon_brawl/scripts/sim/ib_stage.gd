## IBStage — the 3D playfield for an Icon Brawl match, built from an IBStageDef.
##
## The action is constrained to the XY plane (2.5D): every platform is a thin StaticBody3D box laid out
## by its (center_x, center_y, half_w, half_h) on XY, centred on z=0 with a fixed shallow depth so the
## side camera (looking down -Z) reads it as a flat platformer. Solid platforms collide from every side;
## pass-through (soft) platforms are tagged on a separate collision layer so the fighter can choose to
## only collide with them when falling from above.
##
## It also exposes the blast bounds (is_out_of_bounds) and the top respawn point (respawn_point) the
## match controller / fighter query. Geometry is minimal (one box per platform) per the bootstrap budget.
class_name IBStage
extends Node3D

## Collision layer bits (1-based as Godot's inspector shows them; the mask uses 0-based shifts below).
## Solid platforms live on layer 1; pass-through (soft) platforms on layer 2 so a fighter can mask them
## out while jumping up and mask them in while falling. Fighters live on layer 3 and mask each other so
## two bodies can crowd but never occupy the exact same space (a little overlap is still allowed).
const LAYER_SOLID: int = 1 << 0
const LAYER_PASS_THROUGH: int = 1 << 1
const LAYER_FIGHTER: int = 1 << 2
## Fixed half-depth (Z) of every platform box — enough to read in 3D, thin enough to stay "2.5D".
const PLATFORM_HALF_DEPTH: float = 1.2
## Thickness floor for a platform box so a hand-authored zero-height platform still has a collidable body.
const MIN_HALF_HEIGHT: float = 0.15

var stage_def: IBStageDef = null
## Cached grabbable ledges (the top-left / top-right corners of every SOLID platform), each
## { pos: Vector3, dir: int } where dir is the open-air side (-1 = air to the left, +1 = to the right).
## Built once in build(); a falling fighter near one (from the air side) can grab it.
var _ledge_points: Array = []


## Build the platform bodies + cache the bounds from `def`. Safe to call once after add_child.
func build(def: IBStageDef) -> void:
	stage_def = def
	if def == null:
		return
	for i: int in def.platform_count():
		_build_platform(def.platforms[i], def.is_pass_through(i))
	_build_ledge_points()


## Cache the grabbable ledge corners: the two top corners of every SOLID platform (pass-through / soft
## platforms have no grabbable ledge, matching the Smash convention).
func _build_ledge_points() -> void:
	_ledge_points = []
	if stage_def == null:
		return
	for i: int in stage_def.platform_count():
		if stage_def.is_pass_through(i):
			continue
		var p: Vector4 = stage_def.platforms[i]  # (center_x, center_y, half_w, half_h)
		var top: float = p.y + p.w
		_ledge_points.append({"pos": Vector3(p.x - p.z, top, 0.0), "dir": -1})
		_ledge_points.append({"pos": Vector3(p.x + p.z, top, 0.0), "dir": 1})


## The cached grabbable ledges (see _ledge_points). Read by a fighter each frame while airborne.
func ledge_points() -> Array:
	return _ledge_points


func _build_platform(rect: Vector4, soft: bool) -> void:
	var half_w: float = maxf(rect.z, 0.2)
	var half_h: float = maxf(rect.w, MIN_HALF_HEIGHT)

	var body := StaticBody3D.new()
	body.position = Vector3(rect.x, rect.y, 0.0)
	body.collision_layer = LAYER_PASS_THROUGH if soft else LAYER_SOLID
	body.collision_mask = 0  # platforms don't scan for anything; fighters mask THEM.
	add_child(body)

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(half_w * 2.0, half_h * 2.0, PLATFORM_HALF_DEPTH * 2.0)
	shape.shape = box
	body.add_child(shape)

	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(half_w * 2.0, half_h * 2.0, PLATFORM_HALF_DEPTH * 2.0)
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	# Soft platforms read a touch lighter/translucent so the player can tell them apart.
	mat.albedo_color = Color(0.42, 0.46, 0.58) if soft else Color(0.26, 0.30, 0.40)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	body.add_child(mi)


## World position (XY plane, z=0) a KO'd fighter respawns at — just above the top platform's center.
func respawn_point() -> Vector3:
	if stage_def == null:
		return Vector3(0.0, 13.0, 0.0)
	return Vector3(stage_def.respawn_center.x, stage_def.respawn_center.y, 0.0)


## True when `pos` (a fighter's body position) has been knocked outside the blast rectangle on the XY
## plane → the fighter is KO'd and should respawn.
func is_out_of_bounds(pos: Vector3) -> bool:
	if stage_def == null:
		return false
	return pos.x < stage_def.blast_min.x or pos.x > stage_def.blast_max.x \
		or pos.y < stage_def.blast_min.y or pos.y > stage_def.blast_max.y


## The center of the main floor (first platform), used to frame the camera / place fighters at start.
func main_floor_top() -> Vector3:
	if stage_def == null or stage_def.platform_count() == 0:
		return Vector3.ZERO
	var p: Vector4 = stage_def.platforms[0]
	return Vector3(p.x, p.y + p.w, 0.0)


## Half-width of the main floor (first platform) — the AI uses it to tell when a fighter is off-stage.
func main_floor_half_width() -> float:
	if stage_def == null or stage_def.platform_count() == 0:
		return 8.0
	return maxf(stage_def.platforms[0].z, 1.0)
