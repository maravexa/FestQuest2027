## IAPlayerInput — translates raw keyboard/mouse into the local player pawn's movement, aim, and actions.
##
## A Node owned by the match controller, given the pawn + camera rig. It drives the pawn's shared
## CharacterMotor each physics frame (move dir from the aim yaw + the held sprint/crouch intents + a
## jump edge) and feeds mouse-look to the camera rig. Controls (remapped per the Icon Arena brief):
##   LEFT-CLICK   → SHOOT (hold to auto-fire the primary)
##   RIGHT-CLICK  → ZOOM (aim-down-sights), OR off-hand fire while DUAL-WIELDING (the sidearm)
##   MOUSE        → look (yaw + pitch; pitch is non-inverted — mouse up looks up)
##   R            → reload (discards the partial clip)        Q → swap to the back-holstered weapon
##   SPRINT/CROUCH/JUMP/MOVE → the SHARED project actions (sprint, crouch, jump, move_*), so the
##                  keybinds match the overworld by default (Shift / Ctrl / Space / WASD) and rebinding
##                  them in the overworld Controls panel rebinds them here too. Dodge-roll on `dodge_roll`.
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
## LEFT mouse held → auto-fire the primary weapon each frame (gated by the weapon's fire rate).
var _fire_held: bool = false
## RIGHT mouse held WHILE dual-wielding → auto-fire the off-hand weapon.
var _offhand_held: bool = false
## RIGHT mouse held while NOT dual-wielding → aim-down-sights zoom.
var _zoom_held: bool = false


func setup(pawn_ref: IAPawn, rig_ref: IATPSCameraRig) -> void:
	pawn = pawn_ref
	rig = rig_ref


## Enable/disable input. Disabling releases the mouse + drops held fire/zoom; enabling re-captures it.
func set_active(on: bool) -> void:
	_active = on
	if on:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_fire_held = false
		_offhand_held = false
		_zoom_held = false
		_apply_zoom()


# ---------------------------------------------------------------------------
# Event input (mouse-look + click/key actions)
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _active or pawn == null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if rig != null:
			rig.add_look((event as InputEventMouseMotion).relative)
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
		return
	if event is InputEventKey:
		_handle_key(event as InputEventKey)


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			# LEFT-CLICK = shoot (hold to keep firing).
			_fire_held = mb.pressed
		MOUSE_BUTTON_RIGHT:
			# RIGHT-CLICK = off-hand fire while dual-wielding, otherwise aim-down-sights zoom.
			if pawn.dual_wield:
				_offhand_held = mb.pressed
				_zoom_held = false
			else:
				_zoom_held = mb.pressed and pawn.can_zoom()
			_apply_zoom()


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_R:
			pawn.reload()
		KEY_Q:
			pawn.swap_weapon()
			# A swap can change whether zoom / dual-wield apply; re-evaluate the held states.
			if _zoom_held and not pawn.can_zoom():
				_zoom_held = false
			if _offhand_held and not pawn.dual_wield:
				_offhand_held = false
			_apply_zoom()


## Push the current zoom state to the camera rig (the active weapon's zoom FOV, or hip when not zoomed).
func _apply_zoom() -> void:
	if rig == null:
		return
	if _zoom_held and pawn != null and pawn.can_zoom():
		rig.set_zoom_fov(pawn.active_weapon.zoom_fov)
	else:
		rig.set_zoom_fov(0.0)


# ---------------------------------------------------------------------------
# Per-frame movement + fire (physics step)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _active or pawn == null or not pawn.is_alive():
		return

	# Face where the camera looks, and aim shots so they CONVERGE on the crosshair (not merely parallel
	# to the camera): see _aim_at_crosshair.
	if rig != null:
		pawn.set_aim_yaw(rig.get_yaw())
		_aim_at_crosshair()

	var move_dir: Vector3 = _world_move_dir()

	# Dodge roll on the shared keybind (default C, same as the overworld).
	if _action_just_pressed(&"dodge_roll"):
		pawn.try_roll(move_dir)

	var sprint: bool = _action_pressed(&"sprint", KEY_SHIFT)
	var crouch: bool = _action_pressed(&"crouch", KEY_CTRL)
	var jump: bool = _jump_just_pressed()
	pawn.step_locomotion(move_dir, sprint, crouch, jump, delta)

	# Continuous fire while the buttons are held (each gated by its own cooldown in the pawn).
	if _fire_held:
		pawn.fire()
	if _offhand_held and pawn.dual_wield:
		pawn.fire_offhand()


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
	var target: Vector3 = rig.get_aim_point(space, reach, [pawn.get_rid()])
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
	var v := Vector2.ZERO
	if _action_pressed(&"move_forward", KEY_W):
		v.y += 1.0
	if _action_pressed(&"move_backward", KEY_S):
		v.y -= 1.0
	if _action_pressed(&"move_right", KEY_D):
		v.x += 1.0
	if _action_pressed(&"move_left", KEY_A):
		v.x -= 1.0
	return v


## Prefer the shared project action (so keybinds match the overworld); fall back to the physical key
## when the action isn't registered (defensive — the KeybindManager autoload normally seeds them).
func _action_pressed(action: StringName, fallback_key: Key) -> bool:
	if InputMap.has_action(action):
		return Input.is_action_pressed(action)
	return Input.is_physical_key_pressed(fallback_key)


func _action_just_pressed(action: StringName) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)


func _jump_just_pressed() -> bool:
	if InputMap.has_action(&"jump"):
		return Input.is_action_just_pressed(&"jump")
	return false
