## IAPlayerInput — translates raw keyboard, controller and shared touch actions into the local player pawn's movement, aim, and actions.
##
## A Node owned by the match controller, given the pawn + camera rig. It drives the pawn's shared
## CharacterMotor each physics frame (move dir from the aim yaw + the held sprint/crouch intents + a
## jump edge) and feeds mouse-look to the camera rig. Controls (old-school arena redesign — no reload):
##   LEFT-CLICK   → SHOOT (hold to auto-fire the active weapon at its fire rate until its ammo runs dry)
##   MOUSE        → look (yaw + pitch; pitch is non-inverted — mouse up looks up)
##   ABILITY       → swap the ACTIVE slot (attack ⇄ defense ability weapon)
##   SPRINT/CROUCH/JUMP/MOVE → the arena_* actions owned by MiniGameSettings.
## Dodge-roll uses the rebindable arena_roll action.
##
## Movement reads the project actions when present (the KeybindManager autoload seeds them before any
## scene loads) and falls back to physical keys otherwise, so the layer never has to edit the input map.
## Mouse-look only runs while the OS mouse is captured; the controller calls set_active(false) while paused.
class_name IAPlayerInput
extends Node

var pawn: IAPawn = null
var rig: IATPSCameraRig = null

## When false (paused / menu open) input is ignored and the mouse is released.
var _active: bool = true
var _wheel_handled := false
var _emulated_fire_down := false
var _real_fire_sources: Dictionary = {}
var _zoom_weapon: IAWeapon
var _zoom_steps: Dictionary = {}


func setup(pawn_ref: IAPawn, rig_ref: IATPSCameraRig) -> void:
	pawn = pawn_ref
	rig = rig_ref


## Suspension releases held actions. Touch devices keep the pointer visible.
func set_active(on: bool) -> void:
	_active = on
	if not on:
		_emulated_fire_down = false
		_real_fire_sources.clear()
		if rig != null: rig.set_zoom_fov(0.0)
	# Native capture requires focus (X11 otherwise reports NO GRAB). The owner handles pause/resume.
	if on and not DisplayServer.is_touchscreen_available() and is_inside_tree() and get_window().has_focus():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		for action: StringName in [&"arena_fire", &"arena_zoom", &"arena_zoom_in", &"arena_zoom_out", &"arena_sprint", &"arena_crouch", &"arena_jump", &"arena_ability", &"arena_roll", &"arena_move_left", &"arena_move_right", &"arena_move_forward", &"arena_move_backward", &"arena_look_left", &"arena_look_right", &"arena_look_up", &"arena_look_down"]:
			Input.action_release(action)


# ---------------------------------------------------------------------------
# Event input (mouse-look + click/key actions)
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _active or pawn == null:
		return
	_update_fire_source(event)
	if event is InputEventMouseButton and (event.is_action_pressed(&"arena_zoom_in") or event.is_action_pressed(&"arena_zoom_out")):
		_wheel_handled = true
		_adjust_zoom(1 if event.is_action_pressed(&"arena_zoom_in") else -1)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_look(event as InputEventMouseMotion)
		return



# ---------------------------------------------------------------------------
# Per-frame movement + fire (physics step)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _active or pawn == null or not pawn.is_alive():
		if rig != null: rig.set_zoom_fov(0.0)
		return

	if Input.is_action_just_pressed(&"arena_ability"): pawn.swap_weapon()

	if not _wheel_handled:
		if Input.is_action_just_pressed(&"arena_zoom_in"): _adjust_zoom(1)
		if Input.is_action_just_pressed(&"arena_zoom_out"): _adjust_zoom(-1)
	_wheel_handled = false
	_update_zoom()
	# Face where the camera looks, and aim shots so they CONVERGE on the crosshair (not merely parallel
	# to the camera): see _aim_at_crosshair.
	if rig != null:
		var look := Input.get_vector(&"arena_look_left", &"arena_look_right", &"arena_look_up", &"arena_look_down", 0.10 + 0.05 * MiniGameSettings.video_index(&"arena",&"stick_deadzone"))
		rig.add_look(look * delta * 600.0 * _sensitivity(&"stick_sensitivity"))
		pawn.set_aim_yaw(rig.get_yaw())
		_aim_at_crosshair()

	var move_dir: Vector3 = _world_move_dir()

	# Dodge roll on the shared keybind (default C, same as the overworld).
	if _action_just_pressed(&"arena_roll"):
		pawn.try_roll(move_dir)

	var sprint: bool = Input.is_action_pressed(&"arena_sprint")
	var crouch: bool = Input.is_action_pressed(&"arena_crouch")
	var jump: bool = _jump_just_pressed()
	pawn.step_locomotion(move_dir, sprint, crouch, jump, delta)

	# Continuous fire while LEFT is held (gated by the active weapon's fire rate + ammo in the pawn).
	if _fire_pressed():
		pawn.fire()


func _fire_pressed() -> bool:
	return Input.is_action_pressed(&"arena_fire") and (not _emulated_fire_down or not _real_fire_sources.is_empty())


func _update_fire_source(event: InputEvent) -> void:
	if not event.is_action(&"arena_fire"): return
	var down := event.is_action_pressed(&"arena_fire")
	if event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
		# A first finger generates a left mouse event before the touch reaches the overlay.
		# Leave it available to the GUI, but it must not be a second source of weapon fire.
		_emulated_fire_down = down
		return
	var index := 0
	if event is InputEventMouseButton: index = event.button_index
	elif event is InputEventJoypadButton: index = event.button_index
	elif event is InputEventJoypadMotion: index = event.axis
	elif event is InputEventKey: index = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	var key := "%s:%d:%d" % [event.get_class(), event.device, index]
	if down: _real_fire_sources[key] = true
	else: _real_fire_sources.erase(key)


## Aim the pawn's shots at the world point under the centre crosshair. The rig raycasts from the CAMERA
## through the crosshair; we then aim from the MUZZLE to that point so the round lands on the crosshair
## regardless of the third-person camera/muzzle offset (the parallax that made third-person aim miss).
## In first-person the camera sits at the muzzle, so this reduces to the camera forward. Falls back to
## the raw camera forward when the physics space isn't available.
func _aim_at_crosshair() -> void:
	var reach: float = pawn.active_weapon.range if pawn.active_weapon != null else 80.0
	var world: World3D = pawn.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var muzzle: Vector3 = pawn.global_position + Vector3(0.0, 1.5, 0.0)
	var target: Vector3 = rig.get_aim_point(space, reach + rig.get_camera_position().distance_to(muzzle), [pawn.get_rid()])
	var to_target: Vector3 = target - muzzle
	if to_target.length_squared() > 0.0001:
		pawn.set_aim_dir(to_target.normalized())
	else:
		pawn.set_aim_dir(rig.get_aim_direction())


## The world-space horizontal move direction: WASD in the aim-yaw frame (so forward follows the camera).
func _world_move_dir() -> Vector3:
	var axis: Vector2 = _read_move_axis()
	if axis.length_squared() < 0.01:
		return Vector3.ZERO
	var yaw: float = rig.get_yaw() if rig != null else pawn.rotation.y
	var basis := Basis(Vector3.UP, yaw)
	var dir: Vector3 = basis * Vector3(axis.x, 0.0, -axis.y)  # axis.y = +forward → local -Z
	dir.y = 0.0
	return dir


## WASD → a Vector2 (x = strafe right, y = forward) via the shared move_* actions (physical fallback).
func _read_move_axis() -> Vector2:
	var axis := Input.get_vector(&"arena_move_left", &"arena_move_right", &"arena_move_forward", &"arena_move_backward")
	return Vector2(axis.x, -axis.y)

func _action_just_pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)


func _jump_just_pressed() -> bool:
	return Input.is_action_just_pressed(&"arena_jump")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: set_active(false)

func _adjust_zoom(step: int) -> void:
	if not _active or pawn == null or not pawn.is_alive() or not Input.is_action_pressed(&"arena_zoom"): return
	var weapon := pawn.active_weapon
	if weapon == null or weapon.zoom_levels().is_empty(): return
	_zoom_steps[weapon.ammo_type] = clampi(int(_zoom_steps.get(weapon.ammo_type, 0)) + step, 0, weapon.zoom_levels().size() - 1)
	_update_zoom()

func _update_zoom() -> void:
	if rig == null: return
	_zoom_weapon = pawn.active_weapon
	var levels: Array[float] = _zoom_weapon.zoom_levels() if _zoom_weapon != null else [] as Array[float]
	if not Input.is_action_pressed(&"arena_zoom") or levels.is_empty():
		rig.set_zoom_fov(0.0)
	else:
		rig.set_zoom_fov(levels[clampi(int(_zoom_steps.get(_zoom_weapon.ammo_type, 0)), 0, levels.size() - 1)])

## Independent mouse/stick speed, shared vertical inversion, game-scoped persisted settings.
func _sensitivity(key: StringName) -> Vector2:
	var values := [0.5,0.75,1.0,1.25,1.5,2.0]
	var sensitivity: float = values[MiniGameSettings.video_index(&"arena",key)]
	return Vector2(sensitivity,-sensitivity if MiniGameSettings.video_enabled(&"arena",&"invert_look") else sensitivity)

func _mouse_look(event: InputEventMouseMotion) -> void:
	if rig != null: rig.add_look(event.screen_relative * _sensitivity(&"mouse_sensitivity"))
