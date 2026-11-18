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
const PLATFORM_SURFACE := preload("res://icon_brawl/scripts/render/ib_platform_surface.gdshader")

var stage_def: IBStageDef = null
var platform_bodies: Array[StaticBody3D] = []

## Preserve the authored solid top while thinning one-way slabs to exactly one third.
static func effective_rect(rect: Vector4, soft: bool) -> Vector4:
	var half_h := maxf(rect.w, MIN_HALF_HEIGHT)
	var top := rect.y + half_h
	if soft: half_h /= 3.0
	return Vector4(rect.x, top - half_h, maxf(rect.z, 0.2), half_h)

func platform_rect(index: int) -> Vector4:
	return effective_rect(stage_def.platforms[index], stage_def.is_pass_through(index))

func platform_index(body: Object) -> int:
	if body is StaticBody3D and body.get_parent() == self:
		return int(body.get_meta("ib_platform", -1))
	return -1

## A capsule must approach a one-way TOP from above; other fighters' masks are independent.
func update_one_way_collisions(fighter: CharacterBody3D, dropped: int) -> void:
	for i: int in platform_bodies.size():
		if not stage_def.is_pass_through(i): continue
		var rect := platform_rect(i)
		var eligible := i != dropped and fighter.velocity.y <= 0.0 and fighter.global_position.y >= rect.y + rect.w - 0.04
		if eligible: fighter.remove_collision_exception_with(platform_bodies[i])
		else: fighter.add_collision_exception_with(platform_bodies[i])

func clear_one_way_exceptions(fighter: CharacterBody3D) -> void:
	for body: StaticBody3D in platform_bodies:
		fighter.remove_collision_exception_with(body)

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
		_build_platform(effective_rect(def.platforms[i], def.is_pass_through(i)), def.is_pass_through(i))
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
		var p := platform_rect(i)
		for direction: int in [-1, 1]:
			var point := Vector3(p.x + direction * p.z, p.y + p.w, 0.0)
			# Both the hang capsule and getup capsule need free space. This rejects
			# wall/floor seams and corners hidden by adjacent overhangs.
			# The existing hang pose overlaps its supporting edge by 0.15. Test only
			# its open-air portion so aligned boxes sharing that edge don't hide it.
			var hang := Rect2(point.x if direction > 0 else point.x - 0.75, point.y - 1.2, 0.75, 1.8)
			var getup := Rect2(point.x - direction * 0.6 - 0.45, point.y + 0.05, 0.9, 1.8)
			var blocked := false
			for j: int in stage_def.platform_count():
				if j == i or stage_def.is_pass_through(j): continue
				var other := platform_rect(j)
				var area := Rect2(other.x - other.z, other.y - other.w, other.z * 2.0, other.w * 2.0)
				if area.intersects(hang) or area.intersects(getup):
					blocked = true
					break
			if blocked: continue
			var duplicate := false
			for existing: Dictionary in _ledge_points:
				if existing.pos.is_equal_approx(point) and existing.dir == direction: duplicate = true
			if not duplicate: _ledge_points.append({"pos": point, "dir": direction})


## The cached grabbable ledges (see _ledge_points). Read by a fighter each frame while airborne.
func ledge_points() -> Array:
	return _ledge_points


func _build_platform(rect: Vector4, soft: bool) -> void:
	var half_w: float = maxf(rect.z, 0.2)
	var half_h: float = rect.w

	var body := StaticBody3D.new()
	body.position = Vector3(rect.x, rect.y, 0.0)
	body.collision_layer = LAYER_PASS_THROUGH if soft else LAYER_SOLID
	body.collision_mask = 0  # platforms don't scan for anything; fighters mask THEM.
	body.set_meta("ib_platform", platform_bodies.size())
	add_child(body)
	platform_bodies.append(body)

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
	var surface := ShaderMaterial.new()
	surface.shader = PLATFORM_SURFACE
	surface.set_shader_parameter("slab_height", mesh.size.y)
	surface.set_shader_parameter("edge_color", Color("#ffec87") if soft else Color("#81f8f4"))
	surface.set_shader_parameter("stripe_color", Color("#e6a84c") if soft else Color("#4e73bf"))
	surface.set_shader_parameter("body_color", Color("#4c2849") if soft else Color("#172840"))
	mi.material_override = surface
	body.add_child(mi)


## World position (XY plane, z=0) a KO'd fighter respawns at; no shelf is required.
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
	var p := platform_rect(0)
	return Vector3(p.x, p.y + p.w, 0.0)


## Half-width of the main floor (first platform) — the AI uses it to tell when a fighter is off-stage.
func main_floor_half_width() -> float:
	if stage_def == null or stage_def.platform_count() == 0:
		return 8.0
	return maxf(stage_def.platforms[0].z, 1.0)
