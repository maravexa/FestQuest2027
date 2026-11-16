## Card persistence without UI controls. The controller supplies its synchronized working resource.
extends RefCounted

const CORE_FIELDS: Array[StringName] = [&"card_name", &"season", &"rarity", &"card_class",
	&"subclass", &"faction", &"living_type", &"hp", &"attack", &"defense", &"speed",
	&"flavor_text", &"creature_tag", &"art_focus", &"model_shape", &"model_scene", &"model_character_id", &"special_target_type", &"splash_radius", &"splash_decay", &"doubloon_cost", "spawn_point_cost", &"companion_partner_ids", &"unlock_source", &"original_csv_id"]
const ABILITY_FIELDS: Array[StringName] = [&"attack_ability", &"defense_ability",
	&"passive_ability", &"gear_ability", &"special_ability"]

static func card_id_from_name(card_name: String) -> String:
	var clean_id: String = ""
	for c: String in card_name.strip_edges().to_lower().replace(" ", "_"):
		if c.is_valid_identifier() or c == "_":
			clean_id += c
	return clean_id if clean_id != "" else "custom_%d" % Time.get_ticks_msec()

static func core_path(card_id: String, season: int, faction: int) -> String:
	return "res://shared/data/cards/%s/%s/%s.tres" % [Constants.Season.keys()[season].to_lower(),
		Constants.GuildFaction.keys()[faction].to_lower(), card_id]

## Omitted editor fields survive from the existing resource; working subresources are copied.
## Preparing or failing a save must not mutate the database's cached resource.
static func prepare_core_card(working: CardDefinition, existing: CardDefinition,
		card_id: String, empty_slots: Array[StringName]) -> CardDefinition:
	var card: CardDefinition = existing.duplicate(true) if existing != null else CardDefinition.new()
	card.id = StringName(card_id)
	for field: StringName in CORE_FIELDS:
		var value: Variant = working.get(field)
		card.set(field, value.duplicate(true) if value is ArtFocus or value is Array or value is Dictionary else value)
	for field: StringName in ABILITY_FIELDS:
		var ability: CardAbility = working.get(field)
		card.set(field, ability.duplicate(true) if ability != null and field not in empty_slots else null)
	var primary: StringName = &"attack_ability"
	if card.card_class == Constants.CardClass.GEAR:
		primary = &"gear_ability"
	elif card.card_class == Constants.CardClass.SPECIAL:
		primary = &"special_ability"
	if primary != &"attack_ability":
		card.defense_ability = null
		card.passive_ability = null
	var keywords: Array[StringName] = working.keywords.duplicate()
	for ability: CardAbility in [card.get(primary), card.defense_ability, card.passive_ability]:
		if ability != null and ability.keyword != &"" and ability.keyword not in keywords:
			keywords.append(ability.keyword)
	card.keywords = keywords
	return card

static func save_core(card: CardDefinition, path: String) -> Error:
	var cached: CardDefinition = load(path) as CardDefinition if ResourceLoader.exists(path) else null
	var error: Error = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		return error
	error = ResourceSaver.save(card, path)
	if error == OK and cached != null and cached != card:
		# Existing consumers may hold the cached definition: publish only after the write succeeds.
		for property: Dictionary in card.get_property_list():
			if int(property.usage) & PROPERTY_USAGE_STORAGE and property.name != "script":
				cached.set(property.name, card.get(property.name))
	return error

## Read failure is distinct from an empty pack: saving never discards malformed existing content.
static func load_mod_cards(dir: String) -> Dictionary:
	var path: String = dir.path_join("cards.json")
	if not FileAccess.file_exists(path):
		return {"error": OK, "cards": []}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": FileAccess.get_open_error(), "message": "Cannot read cards.json."}
	var parser := JSON.new()
	var error: Error = parser.parse(file.get_as_text())
	if error != OK or not parser.data is Array:
		return {"error": ERR_PARSE_ERROR, "message": "Existing cards.json is not a valid card array."}
	for entry: Variant in parser.data:
		if not entry is Dictionary:
			return {"error": ERR_INVALID_DATA, "message": "Existing cards.json contains a non-card entry."}
	return {"error": OK, "cards": parser.data}

static func save_mod(working: CardDefinition, art: Texture2D, mod_id: String, dir: String) -> Dictionary:
	if working.card_name.strip_edges().is_empty():
		return {"error": ERR_INVALID_DATA, "message": "Enter a card name before saving."}
	var invalid := CustomCardCodec.validate_authored_json(CustomCardCodec.definition_to_json(working, "draft"))
	if not invalid.is_empty(): return {"error": ERR_INVALID_DATA, "message": "; ".join(invalid)}
	var loaded: Dictionary = load_mod_cards(dir)
	if loaded.error != OK:
		return loaded
	var error: Error = DirAccess.make_dir_recursive_absolute(dir.path_join("art"))
	if error != OK:
		return {"error": error, "message": "Cannot create the modpack directory."}
	var card_id: String = card_id_from_name(working.card_name)
	if art != null:
		var image: Image = art.get_image()
		if image != null:
			error = image.save_png(dir.path_join("art").path_join(card_id + ".png"))
			if error != OK:
				return {"error": error, "message": "Cannot save card artwork."}
	var cards: Array = loaded.cards.filter(func(entry: Dictionary) -> bool: return entry.get("id", "") != card_id)
	cards.append(CustomCardCodec.definition_to_json(working, card_id))
	if not FileAccess.file_exists(dir.path_join("mod.json")):
		error = _write_json(dir.path_join("mod.json"), {"mod_id": mod_id,
			"name": "My Custom Cards" if mod_id == "_custom_cards" else mod_id,
			"author": "Player", "version": "1.0.0", "games": []})
		if error != OK:
			return {"error": error, "message": "Cannot save modpack manifest."}
	error = _write_json(dir.path_join("cards.json"), cards)
	return {"error": error, "card_id": card_id, "message": "Cannot save cards.json." if error != OK else ""}

static func _write_json(path: String, data: Variant) -> Error:
	var temporary: String = path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "  "))
	file.flush()
	var error: Error = file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(temporary, path)
