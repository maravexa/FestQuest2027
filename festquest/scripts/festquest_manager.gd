## FestQuestManager — top-level state manager for the 2D JRPG layer.
## Attached to the FestQuest root scene, not a project autoload.
## Manages act state, zone progression, party level, and season filtering.
## Wires together: overworld, battle engine, loot, results, level-up, shop, card table.
class_name FestQuestManager
extends Node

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
# Child node references (set in _ready)
# ---------------------------------------------------------------------------

var _overworld: OverworldController = null
var _battle_engine: JRPGBattleEngine = null
var _battle_ui: JRPGBattleController = null
var _battle_results: BattleResultsController = null
var _level_up_screen: LevelUpScreenController = null
var _shop_2d: Control = null
var _card_table: CardTableController = null
var _confirm_dialog: ConfirmationDialog = null
var _back_button: Button = null
var _hud_label: Label = null

## Tracks current encounter data for loot resolution after battle.
var _current_encounter_data: Dictionary = {}
var _in_battle: bool = false

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	# Create battle engine as a child node
	_battle_engine = JRPGBattleEngine.new()
	_battle_engine.name = "JRPGBattleEngine"
	$BattleEngine.add_child(_battle_engine)

	# Get UI references
	_overworld = $UILayer/Overworld
	_battle_ui = $UILayer/JRPGBattle
	_shop_2d = $UILayer/Shop2D
	_card_table = $UILayer/CardTable2D
	_battle_results = $OverlayLayer/BattleResults
	_level_up_screen = $OverlayLayer/LevelUpScreen
	_confirm_dialog = $ConfirmDialog
	_back_button = $HUD/BackButton
	_hud_label = $"HUD/HUDPanel/HUDLabel"

	# Wire signals
	_overworld.enter_battle.connect(_on_enter_battle)
	_overworld.enter_shop.connect(_on_enter_shop)
	_overworld.enter_card_table.connect(_on_enter_card_table)
	_overworld.request_back_to_cybergirl.connect(_on_back_to_cybergirl)
	_battle_engine.battle_ended.connect(_on_battle_ended)
	_battle_results.results_acknowledged.connect(_on_results_acknowledged)
	_battle_ui.setup(_battle_engine)
	_level_up_screen.level_up_acknowledged.connect(_on_level_up_acknowledged)
	_back_button.pressed.connect(_on_back_button_pressed)
	_confirm_dialog.confirmed.connect(_on_confirm_back)
	_shop_2d.closed.connect(_on_shop_closed)
	_card_table.closed.connect(_on_card_table_closed)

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

	# Recompute zone_unlocks from party_level (handles both fresh start and save load)
	_initialize_zone_unlocks()

	# Initialize party at current level
	for member: JRPGPartyMember in _party:
		member.initialize_at_level(party_level, _level_defs)

	# Update HUD
	if _hud_label != null:
		var act_name: String = "Act 1" if current_act == Constants.Season.S25 else "Act 2"
		_hud_label.text = "FestQuest - %s  (Lv%d)" % [act_name, party_level]

	# Setup overworld
	if _overworld != null:
		_overworld.setup(self, _battle_engine)
		_overworld.show_overworld()


func _load_act_data() -> void:
	# Load and type-filter each directory — zones/ contains EncounterTable and
	# BossEncounter .tres files alongside ZoneDefinition files, so we must check
	# the type of each resource before appending to a typed array.
	for r: Resource in _load_resources_from_dir(ACT1_PARTY_DIR):
		if r is JRPGPartyMember:
			_party.append(r)
	for r: Resource in _load_resources_from_dir(ACT1_LEVELS_DIR):
		if r is LevelDefinition:
			_level_defs.append(r)
	for r: Resource in _load_resources_from_dir(ACT1_ZONES_DIR):
		if r is ZoneDefinition:
			_zones.append(r)
	# Sort zones by required_level for consistent ordering
	_zones.sort_custom(func(a: ZoneDefinition, b: ZoneDefinition) -> bool:
		return a.required_level < b.required_level
	)
	# Size boss_clears to match zone count (zone_unlocks is computed separately)
	while boss_clears.size() < _zones.size():
		boss_clears.append(false)


## Computes zone_unlocks from party_level. Any zone with required_level <= party_level
## is considered unlocked (since levels are gained only by defeating bosses).
## Run after _load_act_data() and again after load_save_data() so the array always
## reflects the current party_level.
func _initialize_zone_unlocks() -> void:
	zone_unlocks.clear()
	for zone: ZoneDefinition in _zones:
		zone_unlocks.append(zone.required_level <= party_level)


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
# Battle flow
# ---------------------------------------------------------------------------

func _on_enter_battle(enemies: Array[Dictionary], is_boss: bool, encounter_data: Dictionary) -> void:
	_in_battle = true
	_current_encounter_data = encounter_data
	_battle_ui.visible = true
	_battle_engine.start_battle(_party, enemies, is_boss)


func _on_battle_ended(result: String, _encounter_data: Dictionary) -> void:
	_in_battle = false
	if result == "victory":
		# Resolve loot then show overlay — battle UI stays visible beneath the overlay
		var loot: Dictionary = FQLootResolverPipeline.resolve_battle_loot(
			_current_encounter_data, get_season_filter()
		)
		_battle_results.setup(loot, _current_encounter_data.get("is_boss", false))
	else:
		# Defeat — hide battle UI, auto-heal and return to overworld
		_battle_ui.visible = false
		for member: JRPGPartyMember in _party:
			member.heal_full()
		_overworld.show_overworld()


func _on_results_acknowledged(was_boss: bool) -> void:
	_battle_ui.visible = false
	if was_boss:
		# Level up and show level-up screen
		var level_data: Dictionary = level_up_party()
		unlock_next_zone()
		_level_up_screen.setup(level_data, party_level, _party)
		# Update HUD
		if _hud_label != null:
			var act_name: String = "Act 1" if current_act == Constants.Season.S25 else "Act 2"
			_hud_label.text = "FestQuest - %s  (Lv%d)" % [act_name, party_level]
	else:
		# Auto-heal between encounters and return to zone options for the same zone
		for member: JRPGPartyMember in _party:
			member.heal_full()
		_overworld.show_zone_options()


func _on_level_up_acknowledged() -> void:
	# Auto-heal after level-up and return to overworld
	for member: JRPGPartyMember in _party:
		member.heal_full()
	_overworld.show_overworld()

# ---------------------------------------------------------------------------
# Shop / Card Table
# ---------------------------------------------------------------------------

func _on_enter_shop(season: Constants.Season) -> void:
	_shop_2d.visible = true
	if _shop_2d.has_method("setup"):
		_shop_2d.setup({"season": season})


func _on_enter_card_table(faction: Constants.GuildFaction, season_filter: Array) -> void:
	_card_table.visible = true
	if _card_table.has_method("setup"):
		_card_table.setup({"faction": faction, "season_filter": season_filter})


func _on_shop_closed() -> void:
	_shop_2d.visible = false
	_overworld.visible = true
	_overworld.show_zone_options()


func _on_card_table_closed() -> void:
	_card_table.visible = false
	_overworld.visible = true
	_overworld.show_zone_options()

# ---------------------------------------------------------------------------
# Back / Exit
# ---------------------------------------------------------------------------

func _on_back_button_pressed() -> void:
	if _in_battle:
		return
	if _shop_2d.visible or _card_table.visible:
		return
	# If the overworld zone options are open, let the overworld handle back navigation.
	# The overworld will emit request_back_to_cybergirl when at the top-level map.
	if _overworld.visible and _overworld.is_zone_options_visible():
		_overworld.back_to_map()
		return
	_confirm_dialog.popup_centered()


func _on_confirm_back() -> void:
	GameLayerMgr.pop_layer()


func _on_back_to_cybergirl() -> void:
	_confirm_dialog.popup_centered()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _in_battle:
		get_viewport().set_input_as_handled()
		return
	# Shop and card table handle their own Escape via _unhandled_input;
	# consume here only if they are somehow still visible and didn't handle it.
	if _shop_2d.visible or _card_table.visible:
		get_viewport().set_input_as_handled()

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
	# zone_unlocks is NOT loaded from save — it is recomputed from party_level in
	# _initialize_zone_unlocks(), called by setup() after this function returns.
	var saved_clears: Array = data.get("boss_clears", [])
	boss_clears.clear()
	for i: int in range(_zones.size()):
		boss_clears.append(saved_clears[i] if i < saved_clears.size() else false)
	act2_unlocked = bool(data.get("act2_unlocked", false))
