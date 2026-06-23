## IAPlayerInput — translates raw keyboard/mouse into the local player pawn's movement, aim, and actions.
##
## A Node owned by the match controller, given the pawn + camera rig. It reads WASD (physical keys, so it
## works regardless of the project input map, which this layer can't extend), drives the pawn's strafe/
## move + jump each physics frame, feeds mouse-look to the camera rig (and the pawn's aim yaw), and maps:
##   LEFT-CLICK  → ZOOM (aim-down-sights), DISABLED while dual-wielding
##   RIGHT-CLICK / fire key → FIRE the placeholder hitscan
##   R           → reload (discards the partial clip)
##   Q           → swap to the back-holstered weapon
##
## Mouse-look only runs while the OS mouse is captured; capture is toggled here so a paused match (or an
## open HUD overlay) releases the cursor. The controller calls set_active(false) while paused.
class_name IAPlayerInput
extends Node

var pawn: IAPawn = null
var rig: IATPSCameraRig = null

## When false (paused / menu open) input is ignored and the mouse is released.
var _active: bool = true
## Whether the player is currently holding the zoom (left mouse) — gated by can_zoom().
var _zoom_held: bool = false
## Buffered jump press, consumed on the next physics step.
var _jump_buffered: bool = false


func setup(pawn_ref: IAPawn, rig_ref: IATPSCameraRig) -> void:
	pawn = pawn_ref
	rig = rig_ref


## Enable/disable input. Disabling releases the mouse + drops any held zoom; enabling re-captures it.
func set_active(on: bool) -> void:
	_active = on
	if on:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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
			# LEFT-CLICK = zoom (aim-down-sights). Disabled while dual-wielding.
			_zoom_held = mb.pressed and pawn.can_zoom()
			_apply_zoom()
		MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				pawn.fire()


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_SPACE:
			_jump_buffered = true
		KEY_R:
			pawn.reload()
		KEY_Q:
			pawn.swap_weapon()
			# A swap may change whether zoom is available; re-evaluate the held zoom.
			if _zoom_held and not pawn.can_zoom():
				_zoom_held = false
			_apply_zoom()
		KEY_F:
			# Fire on F as well (keyboard fallback alongside right-click).
			pawn.fire()


## Push the current zoom state to the camera rig (the active weapon's zoom FOV, or hip when not zoomed).
func _apply_zoom() -> void:
	if rig == null:
		return
	if _zoom_held and pawn != null and pawn.can_zoom():
		rig.set_zoom_fov(pawn.active_weapon.zoom_fov)
	else:
		rig.set_zoom_fov(0.0)


# ---------------------------------------------------------------------------
# Per-frame movement (physics step)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _active or pawn == null:
		return
	# Face where the camera looks, then move in that frame.
	if rig != null:
		pawn.set_aim_yaw(rig.get_yaw())
	var move := _read_move_axis()
	pawn.step_movement(move, _jump_buffered, delta)
	_jump_buffered = false


## WASD → a Vector2 (x = strafe right, y = forward), read from physical keys so it works without the
## project input map (which this layer must not edit).
func _read_move_axis() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		v.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		v.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		v.x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		v.x -= 1.0
	return v
