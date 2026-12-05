## Tap and hold arbitration for the Overworld's rebindable sprint action.
## Latching a pace is independent of holding sprint and of the motor's stamina gate.
extends RefCounted

const HOLD_MSEC := 225
const MPH_TO_MPS := 1609.344 / 3600.0
const WALK_MPS := 3.0 * MPH_TO_MPS
const JOG_MPS := 9.0 * MPH_TO_MPS
const SPRINT_MPS := 15.0 * MPH_TO_MPS

var jogging := false
var _pressed_at := -1


func begin(now_msec: int) -> void:
	if _pressed_at < 0:
		_pressed_at = now_msec


func finish(now_msec: int) -> void:
	if _pressed_at >= 0 and now_msec - _pressed_at < HOLD_MSEC:
		jogging = not jogging
	cancel_press()


## A modal, focus change, rebind, or another movement context owns this press now.
## Forget its edge without toggling the pace and don't re-arm while it stays down.
func cancel_press() -> void:
	_pressed_at = -1


func wants_sprint(now_msec: int) -> bool:
	return _pressed_at >= 0 and now_msec - _pressed_at >= HOLD_MSEC


func speed_mps() -> float:
	return JOG_MPS if jogging else WALK_MPS


func label(sprinting: bool) -> String:
	return "Sprint" if sprinting else ("Jog" if jogging else "Walk")
