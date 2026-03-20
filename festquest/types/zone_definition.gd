## ZoneDefinition — a named exploration zone in the FestQuest world.
## Zones unlock linearly after defeating the previous zone's boss.
class_name ZoneDefinition
extends Resource

@export_group("Identity")
@export var zone_id: StringName = &""
@export var zone_name: String = ""
@export var act: int = 1

@export_group("Content")
@export var encounter_table: EncounterTable = null
@export var boss_encounter: Resource = null  # BossEncounter
@export var shop_available: bool = false

@export_group("Unlock")
## Zone id that must be cleared before this zone unlocks. Empty = available from start.
@export var prerequisite_zone_id: StringName = &""
@export var unlocked: bool = false
