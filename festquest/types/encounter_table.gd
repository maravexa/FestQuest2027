## EncounterTable — defines the pool of common enemies in a zone for random battles.
class_name EncounterTable
extends Resource

@export_group("Identity")
@export var zone_id: StringName = &""
@export var season: Constants.Season = Constants.Season.S25
@export var faction_affinity: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION

@export_group("Enemy Pool")
## Array of Dictionaries: {creature_tag: StringName, weight: float, living_type: int,
## display_name: String, hp: int, attack: int, defense: int, speed: int}
@export var minion_pool: Array[Dictionary] = []
@export var encounter_size_min: int = 2
@export var encounter_size_max: int = 4


## Randomly selects encounter_size enemies from minion_pool weighted by weight field.
## Returns an array of enemy data dictionaries.
func roll_encounter() -> Array[Dictionary]:
	if minion_pool.is_empty():
		push_warning("EncounterTable.roll_encounter: empty minion_pool for zone '%s'" % zone_id)
		return []

	var count: int = randi_range(encounter_size_min, encounter_size_max)
	var total_weight: float = 0.0
	for entry: Dictionary in minion_pool:
		total_weight += float(entry.get("weight", 1.0))

	var result: Array[Dictionary] = []
	for i: int in range(count):
		var roll: float = randf() * total_weight
		var accumulated: float = 0.0
		for entry: Dictionary in minion_pool:
			accumulated += float(entry.get("weight", 1.0))
			if roll <= accumulated:
				result.append(entry.duplicate())
				break
	return result
