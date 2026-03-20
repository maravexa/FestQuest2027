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

## Registers all zones from data. Call at scene startup.
func register_zone(zone: ZoneDefinition) -> void:
	_zones[zone.zone_id] = zone

## Returns the zone by id, or null.
func get_zone(zone_id: StringName) -> ZoneDefinition:
	return _zones.get(zone_id, null)

## Called when a zone boss is defeated. Unlocks next zone and levels up the party.
func on_boss_defeated(zone_id: StringName, party: Array[JRPGPartyMember]) -> void:
	_level_up_party(party)
	_unlock_next_zones(zone_id)

func _level_up_party(party: Array[JRPGPartyMember]) -> void:
	var new_level: int = 0
	for member: JRPGPartyMember in party:
		member.level += 1
		new_level = member.level
	party_leveled_up.emit(new_level)

func _unlock_next_zones(cleared_zone_id: StringName) -> void:
	for zone: ZoneDefinition in _zones.values():
		if zone.prerequisite_zone_id == cleared_zone_id and not zone.unlocked:
			zone.unlocked = true
			zone_unlocked.emit(zone.zone_id)
