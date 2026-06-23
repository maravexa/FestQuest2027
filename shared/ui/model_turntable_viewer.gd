## ModelTurntableViewer — a self-contained orbit / turntable 3D model preview pane.
##
## Renders a single Node3D into an off-screen SubViewport with an orbit camera and even lighting:
## drag to orbit, wheel to zoom, right-drag to pan, double-click to reframe, and an idle turntable
## spin. The card editor's Card3D preview, the Empire Icon Faction Editor viewer, and the shared
## Object Editor viewer were three near-identical copies of this; this is the extracted component
## (the card editor is the first consumer). Tuning is exported with the card editor's values so the
## other two can adopt it without changing their feel.
##
## The host owns the model (build it however — UnitModelFactory, a GLB instance, …) and hands it in
## via set_model(); the viewer frames and displays it. set_active() gates rendering + the turntable
## (so a hidden pane stops costing GPU), and `clicked` lets a host react to a plain left-click (the
## card editor uses it to select its 3D asset box).
class_name ModelTurntableViewer
extends Panel

## Emitted on a left-button press (before any drag) so a host can react (e.g. select this pane).
signal clicked

@export var orbit_sens: float = 0.01
@export var zoom_step: float = 0.9
@export var pan_sens: float = 0.0016
@export var pitch_min: float = -1.4
@export var pitch_max: float = 1.4
@export var turntable_speed: float = 0.35
@export var fov: float = 45.0
## Framing: camera distance / zoom limits are these multiples of the model's bounding diagonal.
@export var frame_distance_mul: float = 1.5
@export var frame_dist_min_mul: float = 0.15
@export var frame_dist_max_mul: float = 8.0
@export var bg_color: Color = Color(0.10, 0.11, 0.14)
@export var ambient_color: Color = Color(0.5, 0.52, 0.58)

var _viewport: SubViewport = null
var _cam: Camera3D = null
var _model_root: Node3D = null
var _model: Node3D = null

# Orbit state (initial values match a freshly framed small model until set_model() reframes).
var _yaw: float = 0.6
var _pitch: float = -0.32
var _distance: float = 4.0
var _dist_min: float = 0.5
var _dist_max: float = 40.0
var _focus: Vector3 = Vector3.ZERO
var _turntable: bool = true
var _active: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(0, 160)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true
	_build()


## Builds the SubViewport, its environment / lights / orbit camera and the model root. Idle until
## set_active(true) flips the viewport to UPDATE_ALWAYS.
func _build() -> void:
	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	svc.add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg_color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient_color
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45.0, 40.0, 0.0)
	key.light_energy = 1.15
	_viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -130.0, 0.0)
	fill.light_energy = 0.45
	_viewport.add_child(fill)

	_cam = Camera3D.new()
	_cam.fov = fov
	_cam.current = true
	_viewport.add_child(_cam)

	_model_root = Node3D.new()
	_model_root.name = "ModelRoot"
	_viewport.add_child(_model_root)
	_update_camera()
	set_process(false)


## Displays `model` (freeing any previous one) and frames the camera on its bounds. Pass null to clear.
func set_model(model: Node3D) -> void:
	if _model != null and is_instance_valid(_model):
		_model.queue_free()
	_model = model
	if _model_root == null:
		return
	if _model != null:
		_model_root.add_child(_model)
		_frame(GlbLibrary.merged_aabb(_model))


## Activates (UPDATE_ALWAYS + processing) or parks (UPDATE_DISABLED + stop) the pane. `spin` (default
## = active) gates the idle turntable rotation independently of rendering, so a host can keep the pane
## LIVE (rendering the current model) WITHOUT the auto-spin — e.g. the card editor's 3D box stays
## visible and up to date while the 2D crop box is the active selection, only spinning once the 3D box
## itself is selected. A one-arg call (active only) keeps the original render-and-spin behaviour.
func set_active(active: bool, spin: bool = active) -> void:
	_active = active
	_turntable = active and spin
	if _viewport != null:
		_viewport.render_target_update_mode = \
			SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	set_process(_turntable)


## Re-frames the camera on the current model (the double-click reset, exposed for hosts that add a
## "reset view" button).
func reframe() -> void:
	if _model != null:
		_frame(GlbLibrary.merged_aabb(_model))


func _frame(aabb: AABB) -> void:
	var diag: float = maxf(aabb.size.length(), 0.5)
	_focus = aabb.position + aabb.size * 0.5
	_distance = diag * frame_distance_mul
	_dist_min = diag * frame_dist_min_mul
	_dist_max = diag * frame_dist_max_mul
	_yaw = 0.6
	_pitch = -0.32
	_update_camera()


func _update_camera() -> void:
	if _cam == null:
		return
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_cam.position = _focus + basis * Vector3(0.0, 0.0, _distance)
	_cam.look_at(_focus, Vector3.UP)
	_cam.near = maxf(0.01, _distance * 0.01)
	_cam.far = _distance * 4.0 + 100.0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit()
		if mb.double_click:
			reframe()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = clampf(_distance * zoom_step, _dist_min, _dist_max)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = clampf(_distance / zoom_step, _dist_min, _dist_max)
			_update_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_turntable = false
			_yaw -= mm.relative.x * orbit_sens
			_pitch = clampf(_pitch - mm.relative.y * orbit_sens, pitch_min, pitch_max)
			_update_camera()
		elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
			_focus += basis * Vector3(-mm.relative.x, mm.relative.y, 0.0) * _distance * pan_sens
			_update_camera()


func _process(delta: float) -> void:
	if _turntable and _cam != null:
		_yaw += turntable_speed * delta
		_update_camera()
