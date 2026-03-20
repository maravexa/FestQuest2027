## EncounterSpawner — creates enemy data arrays from EncounterTable and BossEncounter resources.
## Used by the JRPG battle engine to set up battles.
class_name EncounterSpawner
extends Node


## Rolls a random encounter from the given table.
## Returns an Array of enemy dictionaries ready for the battle engine.
static func spawn_random_encounter(table: EncounterTable) -> Array[Dictionary]:
	return table.roll_encounter()


## Prepares a boss encounter with optional minions.
## Returns {boss: Dictionary, minions: Array[Dictionary]} with all enemy data.
static func spawn_boss_encounter(boss: BossEncounter) -> Dictionary:
	var boss_data: Dictionary = {
		"creature_tag": boss.boss_id,
		"display_name": boss.boss_name,
		"living_type": int(boss.living_type),
		"hp": boss.hp,
		"attack": boss.attack,
		"defense": boss.defense,
		"speed": boss.speed,
		"is_boss": true,
		"abilities": boss.abilities,
		"dialogue_intro": boss.dialogue_intro,
		"dialogue_defeat": boss.dialogue_defeat,
	}
	var minion_list: Array[Dictionary] = []
	for minion: Dictionary in boss.minions:
		minion_list.append(minion.duplicate())
	return {"boss": boss_data, "minions": minion_list}
