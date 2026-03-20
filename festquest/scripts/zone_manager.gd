## ZoneManager — manages FestQuest zone progression.
## Zones unlock linearly: beat boss → level up → unlock next zone.
class_name ZoneManager
extends Node

signal zone_unlocked(zone_id: StringName)
signal party_leveled_up(new_level: int)

## All zone definitions keyed by zone_id.
var _zones: Dictionary = {}

## Currently active zone id.
var _current_zone_id: StringName = &""


## Registers a zone. Call at scene startup.
func register_zone(zone: ZoneDefinition) -> void:
	_zones[zone.zone_id] = zone


## Returns all registered zones sorted by required_level.
func get_all_zones() -> Array[ZoneDefinition]:
	var result: Array[ZoneDefinition] = []
	for zone: ZoneDefinition in _zones.values():
		result.append(zone)
	result.sort_custom(func(a: ZoneDefinition, b: ZoneDefinition) -> bool:
		return a.required_level < b.required_level
	)
	return result


## Returns the zone by id, or null.
func get_zone(zone_id: StringName) -> ZoneDefinition:
	return _zones.get(zone_id, null)


## Sets the current zone.
func set_current_zone(zone_id: StringName) -> void:
	_current_zone_id = zone_id


## Returns the current zone id.
func get_current_zone_id() -> StringName:
	return _current_zone_id


## Called when a zone boss is defeated. Unlocks next zone.
func on_boss_defeated(zone_id: StringName) -> void:
	_unlock_next_zones(zone_id)


func _unlock_next_zones(cleared_zone_id: StringName) -> void:
	for zone: ZoneDefinition in _zones.values():
		if zone.prerequisite_zone_id == cleared_zone_id:
			zone_unlocked.emit(zone.zone_id)
