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
func save_game(slot: int) -> bool:
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"timestamp": Time.get_datetime_string_from_system(),
		"card_collection": CardCollectionMgr.serialize(),
		"currency": CurrencyMgr.serialize(),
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
	return true
