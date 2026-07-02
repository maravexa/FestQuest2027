class_name PlayerCameraRig
extends RefCounted

## Camera MANAGEMENT logic extracted from PlayerController. The camera NODES themselves
## (CameraGimbal / CameraArm / Camera3D) remain scene children owned by the controller — the rig is
## constructed with references to them and operates on them, owning only the camera-management STATE:
## the view mode (third-person ORBIT / isometric RTS / map-locked BIRDS_EYE), the pitch/zoom targets the
## follow-arm eases toward, the remembered orbit framing, and the birds-eye orthographic span.
##
## Seam with PlayerController (behaviour-preserving): the controller delegates the self-contained camera
## operations here — mode cycling (toggle_mode), the per-frame follow-arm pitch/zoom + spring-arm
## collision (update_arm), the map-locked birds-eye park (apply_birds_eye), scroll zoom (adjust_zoom),
## and save/load state (get_state / set_state). It reads the current mode via mode()/is_orbit()/
## is_birds_eye() and pushes mouse-look pitch changes via set_target_pitch(). The WOVEN pieces
## (mouse-look, keyboard orbit, auto-center, lock-on) stay in the controller because they interleave
## with movement facing in _physics_process / _input; they read this rig's mode + push pitch to it.
##
## Constants below are copied from PlayerController's camera tuning (the controller keeps its own copies
## for the scene-node init in _ready and the mouse-look pitch clamp). Keep the two in sync if retuning.

enum CameraMode { ORBIT, RTS, BIRDS_EYE }

# Third-person orbit follow-cam tuning.
const CAMERA_START_PITCH: float = -25.0        # degrees, initial / resting camera angle
const CAMERA_DISTANCE: float = 8.0             # meters behind player (default orbit zoom)
const CAMERA_SHOULDER_OFFSET: float = 0.6      # over-the-shoulder lateral offset (camera local X)
const CAMERA_DISTANCE_MIN: float = 1.5         # closest orbit zoom
const CAMERA_DISTANCE_MAX: float = 48.0        # furthest orbit zoom
const CAMERA_ZOOM_STEP: float = 2.5            # meters per orbit scroll tick
const CAMERA_ZOOM_SMOOTH: float = 8.0          # lerp speed for zoom transition
const CAMERA_PITCH_SMOOTH: float = 10.0        # lerp speed for pitch transitions (mode switches)
const CAMERA_COLLISION_MASK: int = 1 << 0      # spring-arm collides with the world/terrain layer (1)
const CAMERA_COLLISION_MARGIN: float = 0.3     # keep the camera this far off the surface it would hit
const RANGED_AIM_DISTANCE: float = 3.2         # camera pull-in distance while zoom-aiming

# Isometric RTS mode.
const RTS_PITCH: float = -45.0                 # degrees, fixed isometric look-down angle
const RTS_DISTANCE: float = 24.0               # meters, default overhead pull-back on entering the mode
const RTS_DISTANCE_MIN: float = 1.0            # closest isometric zoom
const RTS_DISTANCE_MAX: float = 600.0          # furthest isometric zoom
const RTS_ZOOM_FACTOR: float = 1.25            # multiplicative distance change per scroll tick

# Birds-eye full-map orthographic mode.
const BIRDS_EYE_PITCH: float = -90.0           # degrees, straight down
const BIRDS_EYE_ALTITUDE: float = 1000.0       # meters above the ground plane, clear of peak terrain
const BIRDS_EYE_SIZE_MARGIN: float = 1.15      # ortho span = live world size × this
const BIRDS_EYE_SIZE_MIN: float = 10.0         # tightest ortho span
const BIRDS_EYE_ZOOM_FACTOR: float = 1.25      # multiplicative span change per scroll tick

# Camera-management state (owned by the rig).
var _mode: CameraMode = CameraMode.ORBIT
var _target_pitch: float = deg_to_rad(CAMERA_START_PITCH)     # pitch the arm lerps toward
var _target_distance: float = CAMERA_DISTANCE                 # zoom the arm eases toward
var _saved_orbit_pitch: float = deg_to_rad(CAMERA_START_PITCH)  # remembered when leaving ORBIT
var _saved_orbit_distance: float = CAMERA_DISTANCE            # remembered when leaving ORBIT
var _birds_eye_size: float = TerrainGenerator.DEFAULT_WORLD_SIZE * BIRDS_EYE_SIZE_MARGIN  # reframed on entry

# The scene-owned camera nodes (references only — the controller still owns/parents them).
var _gimbal: Node3D = null
var _arm: Node3D = null
var _camera: Camera3D = null
var _body: CharacterBody3D = null    # the player body, for the spring-arm world/RID queries


func _init(gimbal: Node3D, arm: Node3D, cam: Camera3D, body: CharacterBody3D) -> void:
	_gimbal = gimbal
	_arm = arm
	_camera = cam
	_body = body


## The current camera view mode (see CameraMode).
func mode() -> int:
	return _mode


## True in the third-person over-the-shoulder orbit view (the normal-play camera).
func is_orbit() -> bool:
	return _mode == CameraMode.ORBIT


## True in the map-locked overhead birds-eye view.
func is_birds_eye() -> bool:
	return _mode == CameraMode.BIRDS_EYE


## Pushed by the controller's mouse-look each frame so a later mode switch animates from the new pitch.
func set_target_pitch(value: float) -> void:
	_target_pitch = value


## Cycles the camera through the V-key view playlist: third-person ORBIT → top-down isometric RTS →
## full-map BIRDS_EYE → back to ORBIT. Returns the mode just entered so the controller can drop its
## auto-center when leaving ORBIT (as the old inline _enter_rts / _enter_birds_eye did). The player's
## hand-tuned orbit angle/zoom is saved when leaving ORBIT and restored when the cycle wraps back.
func toggle_mode() -> int:
	match _mode:
		CameraMode.ORBIT:
			# Remember where the orbit camera was so the cycle can return to it.
			_saved_orbit_pitch = _target_pitch
			_saved_orbit_distance = _target_distance
			_enter_rts()
		CameraMode.RTS:
			_enter_birds_eye()
		_:  # BIRDS_EYE → wrap back to the third-person orbit view
			_enter_orbit()
	return _mode


## Enters the fixed top-down isometric RTS view. Only reached from ORBIT (always perspective), so the
## projection is already correct.
func _enter_rts() -> void:
	_mode = CameraMode.RTS
	_target_pitch = deg_to_rad(RTS_PITCH)
	_target_distance = RTS_DISTANCE


## Enters the full-map birds-eye view: switches the camera to orthographic and lets apply_birds_eye()
## (run each physics frame) park it over the map and set the span.
func _enter_birds_eye() -> void:
	_mode = CameraMode.BIRDS_EYE
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# Reframe to the active map's live extent (the island world is several times larger than the
	# festival default), so birds-eye always opens framing the whole current map.
	_birds_eye_size = _birds_eye_size_full()


## The orthographic span that frames the whole of the currently loaded map (its live world extent plus a
## margin). Computed from TerrainGenerator.WORLD_SIZE so it tracks per-map size changes.
static func _birds_eye_size_full() -> float:
	return TerrainGenerator.WORLD_SIZE * BIRDS_EYE_SIZE_MARGIN


## Returns to the third-person orbit view. Only reached from BIRDS_EYE, whose per-frame override leaves
## the camera node carrying a stale ortho/global transform — so restore perspective and reseat the
## camera on the follow rig before the pitch/zoom lerps resume.
func _enter_orbit() -> void:
	_mode = CameraMode.ORBIT
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.rotation = Vector3.ZERO
	_camera.position = Vector3(CAMERA_SHOULDER_OFFSET, 0.0, _saved_orbit_distance)
	_target_pitch = _saved_orbit_pitch
	_target_distance = _saved_orbit_distance


## Parks the camera straight above the centre of the world looking down, framing the whole terrain
## orthographically. Run every physics frame while in BIRDS_EYE so the map stays locked in view no
## matter where the player walks; the span (_birds_eye_size) is adjusted with the scroll wheel. The
## terrain spans x∈[0, WORLD_SIZE] and z∈[-WORLD_SIZE, 0], so its centre sits at (WORLD_SIZE/2, -WORLD_SIZE/2).
func apply_birds_eye() -> void:
	var half: float = TerrainGenerator.WORLD_SIZE * 0.5
	_camera.global_transform = Transform3D(
		Basis.from_euler(Vector3(deg_to_rad(BIRDS_EYE_PITCH), 0.0, 0.0)),
		Vector3(half, BIRDS_EYE_ALTITUDE, -half)
	)
	_camera.size = _birds_eye_size


## Per-frame follow-arm update for the ORBIT / RTS views: eases the arm pitch toward the target, then
## applies the spring-arm collision + zoom smoothing to the camera's local Z. `aim_zoom_active` pulls the
## camera no further back than RANGED_AIM_DISTANCE (collision can still pull it closer). Runs even while
## the controller has input disabled so in-progress transitions finish cleanly.
func update_arm(delta: float, aim_zoom_active: bool) -> void:
	# Pitch lerp first so the arm transform is current for the collision ray below.
	_arm.rotation.x = lerp_angle(_arm.rotation.x, _target_pitch, CAMERA_PITCH_SMOOTH * delta)
	# Spring-arm collision: never let the camera sit further back than the first wall/terrain between it
	# and the player. Pull IN instantly (no clipping); ease back OUT toward the wanted zoom.
	var safe_dist: float = collision_distance()
	if aim_zoom_active:
		safe_dist = minf(safe_dist, RANGED_AIM_DISTANCE)
	if safe_dist < _camera.position.z:
		_camera.position.z = safe_dist
	else:
		_camera.position.z = lerpf(_camera.position.z, safe_dist, CAMERA_ZOOM_SMOOTH * delta)


## Manual spring-arm: the furthest the camera may sit behind the player without a wall/terrain between
## them. Casts from the shoulder pivot to the wanted camera spot (world layer 1); on a hit, clamps to
## just short of it. Returns the wanted zoom when the line of sight is clear.
func collision_distance() -> float:
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space == null:
		return _target_distance
	var arm: Transform3D = _arm.global_transform
	var origin: Vector3 = arm.origin + arm.basis.x * CAMERA_SHOULDER_OFFSET
	var desired: Vector3 = origin + arm.basis.z * _target_distance   # camera sits at +Z local of the arm
	var q := PhysicsRayQueryParameters3D.create(origin, desired, CAMERA_COLLISION_MASK)
	q.exclude = [_body.get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return _target_distance
	return clampf(origin.distance_to(hit["position"]) - CAMERA_COLLISION_MARGIN, CAMERA_DISTANCE_MIN, _target_distance)


## Adjusts the camera zoom by one scroll tick. `direction` is -1 to zoom in (closer) or +1 to zoom out
## (further). In ORBIT/RTS this changes the follow-cam distance; in BIRDS_EYE it tightens/widens the
## orthographic span over the map instead. The two overhead modes zoom multiplicatively against their own
## (much wider) clamps, so each tick stays meaningful from full-map framing down to a close-up.
func adjust_zoom(direction: int) -> void:
	if _mode == CameraMode.BIRDS_EYE:
		var span_factor: float = BIRDS_EYE_ZOOM_FACTOR if direction > 0 else 1.0 / BIRDS_EYE_ZOOM_FACTOR
		_birds_eye_size = clampf(
			_birds_eye_size * span_factor,
			BIRDS_EYE_SIZE_MIN,
			_birds_eye_size_full()
		)
		return
	if _mode == CameraMode.RTS:
		var dist_factor: float = RTS_ZOOM_FACTOR if direction > 0 else 1.0 / RTS_ZOOM_FACTOR
		_target_distance = clampf(
			_target_distance * dist_factor,
			RTS_DISTANCE_MIN,
			RTS_DISTANCE_MAX
		)
		return
	_target_distance = clampf(
		_target_distance + float(direction) * CAMERA_ZOOM_STEP,
		CAMERA_DISTANCE_MIN,
		CAMERA_DISTANCE_MAX
	)


## Returns camera state for save/load.
func get_state() -> Dictionary:
	return {
		"yaw": _gimbal.rotation.y,
		"pitch": _arm.rotation.x,
		"zoom": _target_distance,
		"mode": int(_mode),
		"birds_eye_size": _birds_eye_size,
	}


## Restores camera state from save data.
func set_state(data: Dictionary) -> void:
	if "yaw" in data:
		_gimbal.rotation.y = data.yaw
	if "pitch" in data:
		_arm.rotation.x = data.pitch
		_target_pitch = data.pitch
	if "zoom" in data:
		_target_distance = data.zoom
		_camera.position.z = data.zoom
	if "birds_eye_size" in data:
		_birds_eye_size = data.birds_eye_size
	if "mode" in data:
		# Restore the saved mode and put the camera projection back in the matching state.
		# When BIRDS_EYE is restored, apply_birds_eye re-parks the rig next frame.
		var saved_mode: int = int(data.mode)
		if saved_mode == int(CameraMode.BIRDS_EYE):
			_mode = CameraMode.BIRDS_EYE
			_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		elif saved_mode == int(CameraMode.RTS):
			_mode = CameraMode.RTS
			_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		else:
			_mode = CameraMode.ORBIT
			_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
