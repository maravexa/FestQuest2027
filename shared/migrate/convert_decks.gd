## convert_decks.gd — EditorScript: converts starter deck JSON files to DeckDefinition .tres resources.
## Run from the Godot editor via Tools → Execute Script.
@tool
extends EditorScript

const DECK_MODE_MAP := {
	"STANDARD": Constants.DeckMode.STANDARD,
	"XL":       Constants.DeckMode.XL,
	"RAINBOW":  Constants.DeckMode.RAINBOW,
}

const GUILD_MAP := {
	"IMPERIAL_LEGION": Constants.GuildFaction.IMPERIAL_LEGION,
	"MAGES_GUILD":     Constants.GuildFaction.MAGES_GUILD,
	"TRASHFIGHTERS":   Constants.GuildFaction.TRASHFIGHTERS,
	"BARDS_COLLEGE":   Constants.GuildFaction.BARDS_COLLEGE,
	"GOURMET_GUILD":   Constants.GuildFaction.GOURMET_GUILD,
	"SHADOW_LEGION":   Constants.GuildFaction.SHADOW_LEGION,
}

const INPUT_DIR  := "res://shared/migrate/decks/"
const OUTPUT_DIR := "res://shared/data/decks/starter_decks/"

func _run() -> void:
	# Ensure output directory exists
	DirAccess.make_dir_recursive_absolute(OUTPUT_DIR)

	var json_files: PackedStringArray = _collect_json_files(INPUT_DIR)
	if json_files.is_empty():
		push_warning("convert_decks: no JSON files found in %s" % INPUT_DIR)
		return

	# Gather all deck data objects (supports single-deck files or array-of-decks files)
	var deck_data_list: Array = []
	for path: String in json_files:
		var parsed: Array = _load_deck_objects(path)
		deck_data_list.append_array(parsed)

	var processed: int = 0
	var saved: int = 0
	var warnings: Array[String] = []
	var saved_summaries: Array[String] = []

	for data: Dictionary in deck_data_list:
		processed += 1
		var result: Dictionary = _convert_deck(data, warnings)
		if result.is_empty():
			continue

		var deck: DeckDefinition = result["deck"]
		var filename: String = result["filename"]
		var mode: Constants.DeckMode = result["mode"]
		var save_path: String = OUTPUT_DIR + filename

		var err: int = ResourceSaver.save(deck, save_path)
		if err != OK:
			push_warning("convert_decks: failed to save '%s' (error %d)" % [save_path, err])
			continue

		saved += 1

		# Validate against mode
		var validation: Dictionary = deck.validate(mode, CardDatabase)
		var valid_str: String = "valid" if validation["valid"] else "INVALID"
		var errors: Array = validation["errors"]
		if not errors.is_empty():
			for e: String in errors:
				warnings.append("Validation error in '%s': %s" % [filename, e])

		saved_summaries.append("  - %s (%d cards, %s, %s)" % [
			filename, deck.card_ids.size(), Constants.DeckMode.keys()[mode], valid_str
		])

	# Print summary
	print("Deck Migration Complete:")
	print("- Decks processed: %d" % processed)
	print("- Decks saved: %d" % saved)
	for line: String in saved_summaries:
		print(line)
	if not warnings.is_empty():
		print("- Warnings:")
		for w: String in warnings:
			print("  - %s" % w)
	print("- Output directory: %s" % OUTPUT_DIR)


func _collect_json_files(dir_path: String) -> PackedStringArray:
	var result: PackedStringArray = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		push_warning("convert_decks: cannot open directory '%s'" % dir_path)
		return result
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			result.append(dir_path + fname)
		fname = dir.get_next()
	dir.list_dir_end()
	return result


func _load_deck_objects(path: String) -> Array:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("convert_decks: cannot read '%s'" % path)
		return []
	var text: String = file.get_as_text()
	file.close()

	var parser: JSON = JSON.new()
	var err: int = parser.parse(text)
	if err != OK:
		push_warning("convert_decks: JSON parse error in '%s': %s" % [path, parser.get_error_message()])
		return []

	var data = parser.get_data()
	if data is Array:
		return data
	elif data is Dictionary:
		return [data]
	else:
		push_warning("convert_decks: unexpected JSON root type in '%s'" % path)
		return []


func _convert_deck(data: Dictionary, warnings: Array[String]) -> Dictionary:
	var deck_name: String = data.get("name", "")
	if deck_name.is_empty():
		push_warning("convert_decks: deck entry missing 'name' field, skipping")
		return {}

	# Build card_ids — preserve duplicates for multi-copy cards
	var raw_cards: Array = data.get("cards", [])
	var card_ids: Array[StringName] = []
	for cid in raw_cards:
		var sn: StringName = StringName(str(cid))
		card_ids.append(sn)
		if CardDatabase.get_card(sn) == null:
			warnings.append("Card '%s' in '%s' not found in CardDatabase" % [sn, deck_name])

	var deck: DeckDefinition = DeckDefinition.new()
	deck.deck_name = deck_name
	deck.card_ids = card_ids

	# Resolve mode (default STANDARD)
	var mode_str: String = data.get("game_mode", "STANDARD")
	var mode: Constants.DeckMode = DECK_MODE_MAP.get(mode_str, Constants.DeckMode.STANDARD)

	# Generate filename: lowercase name, spaces → underscores
	var filename: String = deck_name.to_lower().replace(" ", "_") + ".tres"

	return {"deck": deck, "filename": filename, "mode": mode}
