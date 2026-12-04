## One Rochester-scoped clock updates two reusable opaque facade materials.
## Windows retain occupancy at noon and across sunset. Emission is visual only:
## the building cannot create a per-window Light3D or change street lighting.
extends Node

const Panes = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const Massing = preload("res://ff27/scripts/rochester/rochester_massing.gd")
const DAY_STRENGTH := 0.34
const NIGHT_STRENGTH := 1.05
const UPDATE_EPSILON := 0.0004

var _clock: DayNightCycle
var last_strength := -1.0


static func strength_at(time_of_day: float) -> float:
	var night := 0.5 + cos(time_of_day * TAU) * 0.5
	return lerpf(DAY_STRENGTH, NIGHT_STRENGTH, smoothstep(0.10,0.86,night))


static func strength_at_solar_altitude(degrees: float) -> float:
	# A long civil-twilight fade, retaining a visible interior during the day.
	return lerpf(NIGHT_STRENGTH, DAY_STRENGTH, smoothstep(-11.0,15.0,degrees))


static func for_clock(clock: DayNightCycle) -> float:
	if clock.has_method("rochester_solar_elevation"):
		var degrees := float(clock.call("rochester_solar_elevation"))
		if is_finite(degrees):
			return strength_at_solar_altitude(degrees)
	return strength_at(clock.time_of_day)


func _ready() -> void:
	name = "RochesterWindowLightBus"
	sync_from_clock()


func _process(_delta: float) -> void:
	sync_from_clock()


func sync_from_clock() -> void:
	if not is_instance_valid(_clock):
		_clock = get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if not is_instance_valid(_clock):
		return
	var strength := for_clock(_clock)
	if absf(strength - last_strength) < UPDATE_EPSILON:
		return
	last_strength = strength
	Panes.set_emission_strength(strength)
	Massing.set_emission_strength(strength)
