## SaveManager — serializes and restores the full game state across all managers.
## Uses FileAccess + JSON. Can be upgraded to binary format later.
extends Node

const SAVE_DIR: String = "user://saves/"
const SAVE_VERSION: int = 1

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)

# ---------------------------------------------------------------------------
# Path helpers
# ---------------------------------------------------------------------------

func get_save_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d.save" % slot

## Returns true if a save file exists for the given slot.
func has_save(slot: int) -> bool:
	return FileAccess.file_exists(get_save_path(slot))

# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------

## Serializes all manager state and writes to the given slot.
## Returns true on success.
## Note: GameLayerMgr layer stack is NOT saved — on load the player always starts fresh
## with the CyberGIRL closed. Only decryption_level persists.
func save_game(slot: int) -> bool:
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"timestamp": Time.get_datetime_string_from_system(),
		"card_collection": CardCollectionMgr.serialize(),
		"currency": CurrencyMgr.serialize(),
		"bracket_progress": _serialize_bracket_progress(),
		"game_layer_mgr": GameLayerMgr.get_save_data(),
		"shop_manager": ShopManager.serialize(),
		"festquest": _serialize_festquest(),
	}
	var json_string: String = JSON.stringify(data, "\t")
	var file: FileAccess = FileAccess.open(get_save_path(slot), FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager.save_game: failed to open '%s' for writing" % get_save_path(slot))
		return false
	file.store_string(json_string)
	file.close()
	return true

# ---------------------------------------------------------------------------
# Load
# ---------------------------------------------------------------------------

## Loads the save file for the given slot and restores all manager state.
## Returns true on success.
func load_game(slot: int) -> bool:
	if not has_save(slot):
		push_warning("SaveManager.load_game: no save in slot %d" % slot)
		return false
	var file: FileAccess = FileAccess.open(get_save_path(slot), FileAccess.READ)
	if file == null:
		push_warning("SaveManager.load_game: failed to open '%s' for reading" % get_save_path(slot))
		return false
	var json_string: String = file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(json_string)
	if parsed == null or not parsed is Dictionary:
		push_warning("SaveManager.load_game: invalid JSON in slot %d" % slot)
		return false
	var data: Dictionary = parsed as Dictionary
	if data.has("card_collection"):
		CardCollectionMgr.deserialize(data["card_collection"])
	if data.has("currency"):
		CurrencyMgr.deserialize(data["currency"])
	if data.has("bracket_progress"):
		_deserialize_bracket_progress(data["bracket_progress"])
	if data.has("game_layer_mgr"):
		GameLayerMgr.load_save_data(data["game_layer_mgr"])
	if data.has("shop_manager"):
		ShopManager.deserialize(data["shop_manager"])
	# FestQuest state is restored when the FestQuest layer is pushed;
	# store it so the layer context can read it on setup().
	if data.has("festquest"):
		_festquest_save_data = data["festquest"]
	return true

# ---------------------------------------------------------------------------
# Bracket progress helpers
# ---------------------------------------------------------------------------

## Serializes all registered BracketProgress instances, keyed by bracket_id.
func _serialize_bracket_progress() -> Dictionary:
	var result: Dictionary = {}
	var all_progress: Dictionary = BracketProgress.get_all_registered()
	for bracket_id: StringName in all_progress.keys():
		var bp: BracketProgress = all_progress[bracket_id]
		result[str(bracket_id)] = bp.serialize()
	return result

## Restores BracketProgress instances from save data.
## Clears the registry first so stale entries don't persist.
func _deserialize_bracket_progress(data: Dictionary) -> void:
	BracketProgress.clear_registry()
	for key: String in data.keys():
		BracketProgress.deserialize(data[key])

# ---------------------------------------------------------------------------
# FestQuest state
# ---------------------------------------------------------------------------

## Cached FestQuest save data — stored here so it can be passed to FestQuestManager
## via context when the layer is pushed.
var _festquest_save_data: Dictionary = {}

## Serializes the active FestQuest layer state if one is found.
func _serialize_festquest() -> Dictionary:
	var active: Node = GameLayerMgr.get_active_layer()
	if active != null and active.has_method("get_save_data"):
		var save_data: Dictionary = active.get_save_data()
		# Also save party runtime state for consistency
		if active.has_method("get_party_members"):
			var party_state: Array = []
			for member: JRPGPartyMember in active.get_party_members():
				party_state.append({
					"member_id": str(member.member_id),
					"current_hp": member.current_hp,
					"current_mp": member.current_mp,
				})
			save_data["party_state"] = party_state
		return save_data
	# Fall back to cached data if FestQuest is not active
	return _festquest_save_data

## Returns the cached FestQuest save data for use in layer context.
func get_festquest_save_data() -> Dictionary:
	return _festquest_save_data
