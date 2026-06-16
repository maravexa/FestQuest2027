## EIFireControl — the shared "banked shot" accumulator used by every Empire Icon auto-shooter: the
## garrisoned Outpost (EIBuilding) and the Ships (EIUnit) both fire at a rate that scales with their
## garrison, and both must avoid bursting after sitting idle. This was duplicated, near-identically, in
## ei_building.gd and ei_unit.gd; it now lives once here (Phase 3 of the EI refactor).
##
## Usage: keep one instance per shooter, call tick() each frame with the current shot rate, the fire
## window, and a `fire_one` Callable that does a single shot and returns true if it actually fired (a
## target was in range). A miss resets the bank so shots aren't hoarded while there is nothing to hit.
class_name EIFireControl
extends RefCounted

## Fractional shots banked (0..rate). One whole unit = one ready shot.
var _accum: float = 0.0


## Advance the accumulator by `rate` shots per `window` seconds, capped at one full volley (so an idle
## shooter can't burst), then fire whole banked shots via `fire_one` (bool: did it fire?). A miss clears
## the bank. No-op when `rate` or `window` is non-positive (e.g. an empty garrison, or no fire window).
func tick(delta: float, rate: float, window: float, fire_one: Callable) -> void:
	if rate <= 0.0 or window <= 0.0:
		return
	_accum += rate * delta / window
	_accum = minf(_accum, rate)
	while _accum >= 1.0:
		if not bool(fire_one.call()):
			_accum = 0.0  # no target in range — don't hoard shots
			break
		_accum -= 1.0
