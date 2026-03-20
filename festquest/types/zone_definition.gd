## ZoneDefinition — a named exploration zone in the FestQuest world.
## Zones unlock linearly after defeating the previous zone's boss.
class_name ZoneDefinition
extends Resource

@export_group("Identity")
@export var zone_id: StringName = &""
@export var zone_name: String = ""
@export var act: Constants.Season = Constants.Season.S25

@export_group("Requirements")
@export var required_level: int = 1

@export_group("Content")
@export var encounter_table: EncounterTable = null
@export var boss_encounter: BossEncounter = null
@export var faction_affinity: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION
@export var has_card_table: bool = false
@export var has_shop: bool = false

@export_group("Unlock")
## Zone id that must be cleared before this zone unlocks. Empty = available from start.
@export var prerequisite_zone_id: StringName = &""
