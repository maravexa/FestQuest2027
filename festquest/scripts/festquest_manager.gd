## FestQuestManager — top-level state manager for the 2D JRPG layer.
## Attached to the FestQuest root scene, not a project autoload.
## Manages act state, zone progression, party level, and season filtering.
class_name FestQuestManager
extends Node

signal zone_changed(zone: ZoneDefinition)
signal party_leveled_up(level_info: Dictionary)
signal act2_unlocked_signal

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var current_act: Constants.Season = Constants.Season.S25
var current_zone_index: int = 0
var party_level: int = 1
var zone_unlocks: Array[bool] = [true, false, false]
var boss_clears: Array[bool] = [false, false, false]
var act2_unlocked: bool = false

# ---------------------------------------------------------------------------
# Loaded data
# ---------------------------------------------------------------------------

var _zones: Array[ZoneDefinition] = []
var _party: Array[JRPGPartyMember] = []
var _level_defs: Array[LevelDefinition] = []

const ACT1_PARTY_DIR: String = "res://festquest/data/act1/party/"
const ACT1_LEVELS_DIR: String = "res://festquest/data/act1/levels/"
const ACT1_ZONES_DIR: String = "res://festquest/data/act1/zones/"

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Called by GameLayerMgr via setup(context). Reads season_filter and loads save state.
func setup(context: Dictionary) -> void:
	if context.has("season_filter"):
		var filter: Array = context["season_filter"]
		if Constants.Season.S26 in filter:
			current_act = Constants.Season.S26
		else:
			current_act = Constants.Season.S25

	_load_act_data()

	if context.has("save_data"):
		load_save_data(context["save_data"])

	# Initialize party at current level
	for member: JRPGPartyMember in _party:
		member.initialize_at_level(party_level, _level_defs)


func _load_act_data() -> void:
	_party = _load_resources_from_dir(ACT1_PARTY_DIR)
	_level_defs = _load_resources_from_dir(ACT1_LEVELS_DIR)
	_zones = _load_resources_from_dir(ACT1_ZONES_DIR)
	# Sort zones by required_level for consistent ordering
	_zones.sort_custom(func(a: ZoneDefinition, b: ZoneDefinition) -> bool:
		return a.required_level < b.required_level
	)
	# Ensure zone_unlocks and boss_clears arrays match zone count
	while zone_unlocks.size() < _zones.size():
		zone_unlocks.append(false)
	while boss_clears.size() < _zones.size():
		boss_clears.append(false)
	zone_unlocks[0] = true


func _load_resources_from_dir(dir_path: String) -> Array:
	var results: Array = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		push_warning("FestQuestManager: could not open directory '%s'" % dir_path)
		return results
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tres"):
			var res: Resource = load(dir_path.path_join(file_name))
			if res != null:
				results.append(res)
		file_name = dir.get_next()
	dir.list_dir_end()
	return results

# ---------------------------------------------------------------------------
# Accessors
# ---------------------------------------------------------------------------

## Returns the current zone definition based on current_zone_index.
func get_current_zone() -> ZoneDefinition:
	if current_zone_index >= 0 and current_zone_index < _zones.size():
		return _zones[current_zone_index]
	return null


## Returns the current act's static party.
func get_party_members() -> Array[JRPGPartyMember]:
	return _party


## Returns the season filter array for the current act.
func get_season_filter() -> Array:
	if current_act == Constants.Season.S26:
		return [Constants.Season.S25, Constants.Season.S26]
	return [Constants.Season.S25]


## Returns all loaded zones.
func get_zones() -> Array[ZoneDefinition]:
	return _zones

# ---------------------------------------------------------------------------
# Zone progression
# ---------------------------------------------------------------------------

## Called after boss defeat. Unlocks the next zone.
func unlock_next_zone() -> void:
	boss_clears[current_zone_index] = true
	var next_index: int = current_zone_index + 1
	if next_index < _zones.size():
		zone_unlocks[next_index] = true

	# Check if all bosses cleared — unlock Act 2
	var all_cleared: bool = true
	for cleared: bool in boss_clears:
		if not cleared:
			all_cleared = false
			break
	if all_cleared and not act2_unlocked:
		act2_unlocked = true
		act2_unlocked_signal.emit()


## Applies the LevelDefinition for the current level to all party members.
## Returns a dictionary: {member_id: {stat_boosts: Dictionary, new_ability: JRPGAbility}}.
func level_up_party() -> Dictionary:
	party_level += 1
	var results: Dictionary = {}
	for member: JRPGPartyMember in _party:
		var member_def: LevelDefinition = _find_level_def(member.member_id, party_level)
		if member_def != null:
			member.apply_level_up(member_def)
			results[member.member_id] = {
				"stat_boosts": member_def.stat_boosts,
				"new_ability": member_def.new_ability,
			}
	party_leveled_up.emit(results)
	return results


func _find_level_def(mid: StringName, lvl: int) -> LevelDefinition:
	for def: LevelDefinition in _level_defs:
		if def.member_id == mid and def.level == lvl:
			return def
	return null

# ---------------------------------------------------------------------------
# Serialization
# ---------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	return {
		"current_act": int(current_act),
		"current_zone_index": current_zone_index,
		"party_level": party_level,
		"zone_unlocks": zone_unlocks.duplicate(),
		"boss_clears": boss_clears.duplicate(),
		"act2_unlocked": act2_unlocked,
	}


func load_save_data(data: Dictionary) -> void:
	current_act = data.get("current_act", 0) as Constants.Season
	current_zone_index = int(data.get("current_zone_index", 0))
	party_level = int(data.get("party_level", 1))
	zone_unlocks = data.get("zone_unlocks", [true, false, false])
	boss_clears = data.get("boss_clears", [false, false, false])
	act2_unlocked = bool(data.get("act2_unlocked", false))
