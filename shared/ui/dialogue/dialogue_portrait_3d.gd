## DialoguePortrait3D — a small self-contained 3D portrait for the DialogueBox.
##
## Renders one model (.glb / .gltf / .tscn) into an isolated SubViewport with its own world, a
## framing camera and a key light, so a dialogue speaker can be a live 3D object instead of a flat
## texture. Kept intentionally small: it reuses GlbLibrary.merged_aabb() to frame the camera and
## does a gentle idle yaw so the portrait reads as "alive". Loading is fallback-safe — a missing or
## unloadable path simply leaves the frame empty (the DialogueBox shows its placeholder instead).
class_name DialoguePortrait3D
extends SubViewportContainer

## Degrees/second the model idly rotates. 0 disables the spin.
@export var idle_spin_speed: float = 18.0

var _viewport: SubViewport
var _world_root: Node3D
var _model_pivot: Node3D
var _camera: Camera3D
var _model: Node3D = null
var _loaded_path: String = ""


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_viewport()


func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Modest, fixed render size — these are thumbnails, not a budgeted game view.
	_viewport.size = Vector2i(256, 256)
	add_child(_viewport)

	_world_root = Node3D.new()
	_viewport.add_child(_world_root)

	_camera = Camera3D.new()
	_camera.fov = 35.0
	_camera.current = true
	_world_root.add_child(_camera)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35.0, -40.0, 0.0)
	key.light_energy = 1.2
	_world_root.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-10.0, 140.0, 0.0)
	fill.light_energy = 0.4
	_world_root.add_child(fill)

	_model_pivot = Node3D.new()
	_world_root.add_child(_model_pivot)


## Loads and frames a model from a res:// path. Returns false (and clears the frame) when the path
## is blank, missing, or doesn't instance to a Node3D — so callers can fall back gracefully.
func set_model(path: String) -> bool:
	if path == _loaded_path and _model != null:
		return true
	_clear_model()
	_loaded_path = path
	if path == "" or not ResourceLoader.exists(path):
		return false
	var packed: PackedScene = load(path) as PackedScene
	if packed == null:
		return false
	var inst: Node = packed.instantiate()
	if inst is Node3D:
		_model = inst as Node3D
		_model_pivot.add_child(_model)
		_frame_camera()
		return true
	# Not a 3D scene — discard.
	inst.queue_free()
	return false


func clear() -> void:
	_clear_model()
	_loaded_path = ""


## Hides the portrait and stops its viewport from rendering (and idle-spinning) while inactive, so a
## DialogueBox that's currently showing a 2D / no portrait pays nothing for a 3D frame it built earlier.
func set_rendering_enabled(enabled: bool) -> void:
	visible = enabled
	set_process(enabled)
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED


func _clear_model() -> void:
	if _model != null and is_instance_valid(_model):
		_model_pivot.remove_child(_model)
		_model.queue_free()
	_model = null
	if _model_pivot != null:
		_model_pivot.rotation = Vector3.ZERO


## Positions the camera so the model's bounding box fills the frame, centring the pivot on the box
## so the idle spin rotates about the model's middle rather than its origin.
func _frame_camera() -> void:
	if _model == null or _camera == null:
		return
	var bounds: AABB = GlbLibrary.merged_aabb(_model)
	if bounds.size == Vector3.ZERO:
		_camera.position = Vector3(0.0, 1.0, 3.0)
		_camera.look_at(Vector3.ZERO, Vector3.UP)
		return
	var center: Vector3 = bounds.position + bounds.size * 0.5
	# Re-centre the model under the pivot so it spins in place.
	_model.position = -center
	var radius: float = maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)) * 0.5
	var fov_rad: float = deg_to_rad(_camera.fov)
	var dist: float = (radius / maxf(sin(fov_rad * 0.5), 0.01)) * 1.35
	var dir: Vector3 = Vector3(0.0, 0.18, 1.0).normalized()
	_camera.position = dir * dist
	_camera.look_at(Vector3.ZERO, Vector3.UP)
	_camera.near = maxf(0.01, dist - radius * 2.0)
	_camera.far = dist + radius * 4.0


func _process(delta: float) -> void:
	if _model_pivot != null and _model != null and idle_spin_speed != 0.0:
		_model_pivot.rotate_y(deg_to_rad(idle_spin_speed) * delta)
