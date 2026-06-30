class_name WorldHealthBar
extends Node3D

## A small floating health bar that hovers in world space above an NPC and always faces the
## camera (yaw-only, so it stays upright and readable). Two unshaded quads — a dark backing and a
## coloured fill that shrinks from the LEFT as health drops and tints green → yellow → red. Drawn
## with depth-test off so it reads through intervening geometry like a typical action-RPG nameplate.
##
## Reusable: any overworld actor with health (the target dummy today, future enemies later) can parent
## one of these above its head and call set_fraction() whenever its HP changes.

## Bar footprint in metres (world units) at unit scale.
const WIDTH: float = 1.1
const HEIGHT: float = 0.14
## Dark border thickness around the fill (the backing quad is this much larger on each side).
const BORDER: float = 0.02
## Hide the bar once the camera is past this many metres away (with a little hysteresis so it doesn't
## flicker right at the edge), so a half-chopped tree's bar fades out as you walk off and reappears when
## you return — it doesn't linger across the whole map. Generous enough to stay up while you fight a target.
const HIDE_DISTANCE: float = 22.0
const SHOW_DISTANCE: float = 20.0

var _fill: MeshInstance3D = null
var _fill_mat: StandardMaterial3D = null
var _bg_mat: StandardMaterial3D = null
var _fraction: float = 1.0


func _ready() -> void:
	# Backing quad (slightly larger than the fill, so it frames it like a border).
	var bg: MeshInstance3D = MeshInstance3D.new()
	var bg_quad: QuadMesh = QuadMesh.new()
	bg_quad.size = Vector2(WIDTH + BORDER * 2.0, HEIGHT + BORDER * 2.0)
	bg.mesh = bg_quad
	_bg_mat = _make_mat(Color(0.05, 0.05, 0.05, 0.85), 0)
	bg.material_override = _bg_mat
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bg)

	# Coloured fill, drawn just in front of the backing so it never z-fights.
	_fill = MeshInstance3D.new()
	var fill_quad: QuadMesh = QuadMesh.new()
	fill_quad.size = Vector2(WIDTH, HEIGHT)
	_fill.mesh = fill_quad
	_fill_mat = _make_mat(Color(0.2, 0.9, 0.2, 1.0), 1)
	_fill.material_override = _fill_mat
	_fill.position.z = 0.006
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fill)

	set_fraction(1.0)


## Builds an unshaded, always-on-top quad material. `priority` orders the fill over the backing.
func _make_mat(color: Color, priority: int) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	mat.render_priority = priority
	mat.disable_receive_shadows = true
	return mat


## Sets the bar fill to `f` in [0,1]: the fill shrinks toward the left edge and tints by health.
func set_fraction(f: float) -> void:
	_fraction = clampf(f, 0.0, 1.0)
	if _fill == null:
		return
	# Anchor the fill's left edge: shrink on X and slide left by half the lost width.
	_fill.scale.x = maxf(_fraction, 0.0001)
	_fill.position.x = -(WIDTH * 0.5) * (1.0 - _fraction)
	_fill_mat.albedo_color = _color_for(_fraction)


## Green at full, yellow at half, red when nearly dead.
func _color_for(f: float) -> Color:
	var green: Color = Color(0.2, 0.9, 0.2)
	var yellow: Color = Color(0.95, 0.85, 0.1)
	var red: Color = Color(0.9, 0.15, 0.15)
	if f >= 0.5:
		return yellow.lerp(green, (f - 0.5) * 2.0)
	return red.lerp(yellow, f * 2.0)


## Fades the whole bar (used while an actor dies). `a` in [0,1] scales both quads' alpha.
func set_alpha(a: float) -> void:
	if _bg_mat != null:
		_bg_mat.albedo_color.a = 0.85 * a
	if _fill_mat != null:
		_fill_mat.albedo_color.a = a


func _process(_delta: float) -> void:
	# Yaw-only billboard: turn to face the active camera horizontally so the bar stays upright.
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	# View-distance fade: drop the bar far from the camera (it reappears on approach). Hysteresis between
	# HIDE/SHOW keeps it from blinking at the boundary.
	var cam_dist: float = global_position.distance_to(cam.global_position)
	if visible and cam_dist > HIDE_DISTANCE:
		visible = false
	elif not visible and cam_dist < SHOW_DISTANCE:
		visible = true
	if not visible:
		return
	var to_bar: Vector3 = global_position - cam.global_position
	to_bar.y = 0.0
	if to_bar.length_squared() < 0.0001:
		return
	# look_at points -Z at the target; aim it AWAY from the camera so the quads' +Z faces the camera.
	look_at(global_position + to_bar, Vector3.UP)
