## convert_cards.gd — Migrate S25 card JSON files to CardDefinition .tres resources.
##
## Run from Godot editor: File → Run Script
## Run headless: godot --headless --script res://shared/migrate/convert_cards.gd
##
## Input:  res://shared/migrate/*.json
## Output: res://shared/data/cards/s25/<id>.tres
##
## Idempotent: running twice produces identical output.
extends EditorScript

# ---------------------------------------------------------------------------
# Output directory
# ---------------------------------------------------------------------------
const OUTPUT_DIR := "res://shared/data/cards/s25/"

# ---------------------------------------------------------------------------
# Mapping dictionaries
# ---------------------------------------------------------------------------
const GUILD_MAP := {
	"IMPERIAL_LEGION": Constants.GuildFaction.IMPERIAL_LEGION,
	"MAGES_GUILD":     Constants.GuildFaction.MAGES_GUILD,
	"TRASHFIGHTERS":   Constants.GuildFaction.TRASHFIGHTERS,
	"BARDS_COLLEGE":   Constants.GuildFaction.BARDS_COLLEGE,
	"GOURMET_GUILD":   Constants.GuildFaction.GOURMET_GUILD,
	"SHADOW_LEGION":   Constants.GuildFaction.SHADOW_LEGION,
}

const RARITY_MAP := {
	"COMMON": Constants.Rarity.COMMON,
	"ODD":    Constants.Rarity.ODD,
	"RARE":   Constants.Rarity.RARE,
	"EXOTIC": Constants.Rarity.EXOTIC,
}

const CLASS_MAP := {
	"ICON":    Constants.CardClass.ICON,
	"MINION":  Constants.CardClass.MINION,
	"GEAR":    Constants.CardClass.GEAR,
	"SPECIAL": Constants.CardClass.SPECIAL,
}

const LIFE_STATE_MAP := {
	"LIVING": Constants.LivingType.LIVING,
	"UNDEAD": Constants.LivingType.UNDEAD,
}

const ELEMENT_MAP := {
	"FIRE":     Constants.ElementType.FIRE,
	"STORM":    Constants.ElementType.STORM,
	"FROST":    Constants.ElementType.FROST,
	"POISON":   Constants.ElementType.POISON,
	"MAGIC":    Constants.ElementType.MAGIC,
	"PHYSICAL": Constants.ElementType.PHYSICAL,
	"HEAL":     Constants.ElementType.HEAL,
	"SANGUINE": Constants.ElementType.SANGUINE,
	"HEX":      Constants.ElementType.HEX,
	"SKEWER":   Constants.ElementType.SKEWER,
	"SPELL":    Constants.ElementType.MAGIC,   # JSON uses SPELL in some places — map to MAGIC
}

const ATTACK_TYPE_MAP := {
	"MELEE":  Constants.AttackType.MELEE,
	"RANGED": Constants.AttackType.RANGED,
	"SPELL":  Constants.AttackType.SPELL,
}

# ---------------------------------------------------------------------------
# Expected field sets for unmapped-field tracking
# ---------------------------------------------------------------------------

# Fields present in ALL card types (handled or intentionally ignored)
const KNOWN_COMMON_FIELDS := [
	"id", "name", "original_csv_id", "guild", "color", "card_class",
	"rarity", "subclass", "flavor_text",
]

# Fields present only in ICON/MINION cards
const KNOWN_CREATURE_FIELDS := [
	"base_health", "base_damage", "base_shield", "base_speed",
	"keywords", "default_life_state",
	"attack_ability", "defense_ability", "class_ability",
]

# Fields present only in GEAR cards (handled during conversion)
const KNOWN_GEAR_FIELDS := [
	"stat_modifiers", "gear_type", "effect",
	"grants_element", "grants_attack_type", "grants_keyword",
]

# Fields that appear but do not map to CardDefinition (logged as unmapped)
const KNOWN_UNMAPPED_FIELDS := [
	"color",           # Redundant — faction/guild covers this
	"seasonal_flavor", # No corresponding field in CardDefinition
	"gear_type",       # GEAR subtype metadata — subclass covers the label
]

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
func _run() -> void:
	print("=" .repeat(60))
	print("FestQuest 2027 — S25 Card Migration")
	print("=" .repeat(60))

	# Ensure output directory exists
	var abs_out := ProjectSettings.globalize_path(OUTPUT_DIR)
	if not DirAccess.dir_exists_absolute(abs_out):
		var mk_err := DirAccess.make_dir_recursive_absolute(abs_out)
		if mk_err != OK:
			push_error("Cannot create output directory '%s': error %d" % [OUTPUT_DIR, mk_err])
			return
		print("Created output directory: %s" % OUTPUT_DIR)

	# Collect JSON files
	var json_files := _collect_json_files("res://shared/migrate/")
	if json_files.is_empty():
		push_warning("No JSON files found in res://shared/migrate/")
		return
	print("JSON files found: %d" % json_files.size())
	for f in json_files:
		print("  %s" % f)
	print()

	# Parse all cards
	var all_cards: Array = []
	for path in json_files:
		var cards := _load_json_cards(path)
		print("  %s → %d cards" % [path.get_file(), cards.size()])
		all_cards.append_array(cards)

	print("\nTotal cards loaded: %d\n" % all_cards.size())

	# Convert and save
	var processed := 0
	var saved := 0
	var warnings: Array[String] = []
	var errors: Array[String] = []
	var unmapped_fields: Dictionary = {}   # field_name → count
	var seen_ids: Dictionary = {}

	for card_data in all_cards:
		if not card_data is Dictionary:
			continue

		var card_id: String = str(card_data.get("id", "")).strip_edges()
		if card_id.is_empty():
			errors.append("Card with no id skipped (original_csv_id: %s, name: %s)" % [
				card_data.get("original_csv_id", "?"),
				card_data.get("name", "?"),
			])
			continue

		if seen_ids.has(card_id):
			warnings.append("'%s': duplicate id — .tres will be overwritten" % card_id)
		seen_ids[card_id] = true
		processed += 1

		# Track fields not in any known set
		_track_unmapped_fields(card_data, card_id, unmapped_fields)

		var card := _convert_card(card_data, warnings)
		if _save_card(card):
			saved += 1
		else:
			errors.append("'%s': ResourceSaver failed" % card_id)

	# Print summary
	print("\n%s" % "=" .repeat(60))
	print("Summary:")
	print("  Cards processed : %d" % processed)
	print("  Cards saved     : %d" % saved)
	print("  Output          : %s" % OUTPUT_DIR)

	if warnings.is_empty() and errors.is_empty() and unmapped_fields.is_empty():
		print("\nAll cards converted cleanly.")
	else:
		if not warnings.is_empty():
			print("\nWarnings (%d):" % warnings.size())
			for w in warnings:
				print("  [WARN]  " + w)

		if not errors.is_empty():
			print("\nErrors (%d):" % errors.size())
			for e in errors:
				print("  [ERROR] " + e)

		if not unmapped_fields.is_empty():
			print("\nUnmapped JSON fields (present in source, not mapped to CardDefinition):")
			for field in unmapped_fields.keys():
				print("  '%s'  (%d cards)" % [field, unmapped_fields[field]])

	print("=" .repeat(60))

# ---------------------------------------------------------------------------
# File helpers
# ---------------------------------------------------------------------------

func _collect_json_files(dir_path: String) -> Array[String]:
	var results: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if not dir:
		push_warning("Cannot open directory: %s" % dir_path)
		return results
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".json"):
			results.append(dir_path.path_join(name))
		name = dir.get_next()
	dir.list_dir_end()
	results.sort()
	return results

func _load_json_cards(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_warning("Cannot open file: %s" % path)
		return []
	var content := file.get_as_text()
	file.close()

	var json := JSON.new()
	var err := json.parse(content)
	if err != OK:
		push_warning("JSON parse error in '%s' (line %d): %s" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return []

	var data = json.get_data()
	if data is Array:
		return data
	elif data is Dictionary:
		return [data]
	push_warning("Unexpected JSON structure in '%s' — expected Array or Dictionary" % path)
	return []

# ---------------------------------------------------------------------------
# Unmapped field tracking
# ---------------------------------------------------------------------------
func _track_unmapped_fields(card_data: Dictionary, card_id: String, unmapped: Dictionary) -> void:
	var card_class_str: String = str(card_data.get("card_class", ""))
	var is_gear := card_class_str == "GEAR"

	for field in card_data.keys():
		if field in KNOWN_COMMON_FIELDS:
			continue
		if not is_gear and field in KNOWN_CREATURE_FIELDS:
			continue
		if is_gear and field in KNOWN_GEAR_FIELDS:
			continue
		# Field is present but not in any known set
		if not unmapped.has(field):
			unmapped[field] = 0
		unmapped[field] += 1

# ---------------------------------------------------------------------------
# Card conversion
# ---------------------------------------------------------------------------
func _convert_card(json_data: Dictionary, warnings: Array[String]) -> CardDefinition:
	var card := CardDefinition.new()
	var card_id: String = str(json_data.get("id", "")).strip_edges()
	var card_class_str: String = str(json_data.get("card_class", "MINION"))
	var is_gear := card_class_str == "GEAR"

	# --- Identity ---
	card.id = StringName(card_id)

	card.card_name = str(json_data.get("name", "")).strip_edges()
	if card.card_name.is_empty():
		warnings.append("'%s': missing 'name', will save with empty card_name" % card_id)

	card.season = Constants.Season.S25   # Hardcoded — this is the S25 migration

	var rarity_str: String = str(json_data.get("rarity", "COMMON"))
	if not RARITY_MAP.has(rarity_str):
		warnings.append("'%s': unknown rarity '%s', defaulting to COMMON" % [card_id, rarity_str])
	card.rarity = RARITY_MAP.get(rarity_str, Constants.Rarity.COMMON)

	if not CLASS_MAP.has(card_class_str):
		warnings.append("'%s': unknown card_class '%s', defaulting to MINION" % [card_id, card_class_str])
	card.card_class = CLASS_MAP.get(card_class_str, Constants.CardClass.MINION)

	card.subclass = str(json_data.get("subclass", "")).strip_edges()

	var guild_str: String = str(json_data.get("guild", ""))
	if not GUILD_MAP.has(guild_str):
		warnings.append("'%s': unknown guild '%s', defaulting to IMPERIAL_LEGION" % [card_id, guild_str])
	card.faction = GUILD_MAP.get(guild_str, Constants.GuildFaction.IMPERIAL_LEGION)

	var life_str: String = str(json_data.get("default_life_state", "LIVING"))
	if not is_gear:
		if not LIFE_STATE_MAP.has(life_str):
			warnings.append("'%s': unknown default_life_state '%s', defaulting to LIVING" % [card_id, life_str])
		card.living_type = LIFE_STATE_MAP.get(life_str, Constants.LivingType.LIVING)
	# GEAR cards don't have default_life_state — leave at LIVING default

	# --- Stats ---
	if is_gear:
		# GEAR uses stat_modifiers dict; creature stats are 0
		var stat_mods: Dictionary = json_data.get("stat_modifiers", {})
		card.hp = int(stat_mods.get("health", 0))
		card.attack = int(stat_mods.get("damage", 0))
		card.defense = int(stat_mods.get("shield", 0))
		card.speed = 0
	else:
		card.hp = int(json_data.get("base_health", 1))
		card.attack = int(json_data.get("base_damage", 1))
		card.defense = int(json_data.get("base_shield", 1))
		card.speed = int(json_data.get("base_speed", 1))
		if card.hp < 0 or card.attack < 0 or card.defense < 0 or card.speed < 0:
			warnings.append("'%s': negative stat detected" % card_id)

	# --- Keywords ---
	var kw_array: Array = json_data.get("keywords", [])
	card.keywords = []
	for kw in kw_array:
		card.keywords.append(StringName(str(kw)))

	# --- Abilities ---
	if is_gear:
		# GEAR: build a single ability from the "effect" dict, enriched by grants_* fields
		var effect: Dictionary = json_data.get("effect", {})
		if not effect.is_empty():
			var ability := _convert_gear_effect(effect, json_data)
			card.attack_ability = ability
		# defense_ability and class_ability stay null for GEAR
	else:
		if json_data.has("attack_ability") and json_data["attack_ability"] is Dictionary:
			card.attack_ability = _convert_ability(json_data["attack_ability"], card_id, warnings)
		if json_data.has("defense_ability") and json_data["defense_ability"] is Dictionary:
			card.defense_ability = _convert_ability(json_data["defense_ability"], card_id, warnings)
		if json_data.has("class_ability") and json_data["class_ability"] is Dictionary:
			card.class_ability = _convert_ability(json_data["class_ability"], card_id, warnings)

	# --- Collection metadata ---
	if card.rarity == Constants.Rarity.EXOTIC:
		card.unlock_source = StringName(card_id)   # Exotic = unlocked by defeating their Icon

	card.creature_tag = StringName(card_id)

	# --- Flavor and reference ---
	card.flavor_text = str(json_data.get("flavor_text", "")).strip_edges()
	card.original_csv_id = str(json_data.get("original_csv_id", "")).strip_edges()

	# Art left null — convention-based loader handles assets/card_art/s25/{id}.png

	return card

func _convert_ability(json_ability: Dictionary, card_id: String, warnings: Array[String]) -> CardAbility:
	var ability := CardAbility.new()

	ability.ability_name = str(json_ability.get("name", "")).strip_edges()
	ability.description = str(json_ability.get("description", "")).strip_edges()
	ability.keyword = StringName(str(json_ability.get("keyword", "")).strip_edges())

	ability.damage_modifier = int(json_ability.get("damage_modifier", 0))
	ability.shield_modifier = int(json_ability.get("shield_modifier", 0))
	ability.speed_modifier  = int(json_ability.get("speed_modifier",  0))

	var atype_str: String = str(json_ability.get("attack_type", "MELEE"))
	if not ATTACK_TYPE_MAP.has(atype_str):
		warnings.append("'%s': unknown attack_type '%s', defaulting to MELEE" % [card_id, atype_str])
	ability.attack_type = ATTACK_TYPE_MAP.get(atype_str, Constants.AttackType.MELEE)

	var elem_str: String = str(json_ability.get("element", "PHYSICAL"))
	if not ELEMENT_MAP.has(elem_str):
		warnings.append("'%s': unknown element '%s', defaulting to PHYSICAL" % [card_id, elem_str])
	ability.element = ELEMENT_MAP.get(elem_str, Constants.ElementType.PHYSICAL)

	ability.elemental_chance = int(json_ability.get("elemental_chance", 0))

	var resist_array: Array = json_ability.get("elemental_resistances", [])
	ability.elemental_resistances = []
	for r in resist_array:
		var r_str := str(r)
		if ELEMENT_MAP.has(r_str):
			ability.elemental_resistances.append(ELEMENT_MAP[r_str])
		else:
			warnings.append("'%s': unknown elemental_resistance '%s', skipped" % [card_id, r_str])

	return ability

func _convert_gear_effect(effect: Dictionary, card_data: Dictionary) -> CardAbility:
	## Converts a GEAR card's "effect" dict into a CardAbility, enriched by grants_* fields.
	var ability := CardAbility.new()

	ability.ability_name = str(effect.get("name", "")).strip_edges()
	ability.description  = str(effect.get("description", "")).strip_edges()

	# grants_keyword → keyword
	var grants_kw: String = str(card_data.get("grants_keyword", "")).strip_edges()
	if not grants_kw.is_empty():
		ability.keyword = StringName(grants_kw)

	# grants_attack_type → attack_type
	var grants_atype: String = str(card_data.get("grants_attack_type", "")).strip_edges()
	if ATTACK_TYPE_MAP.has(grants_atype):
		ability.attack_type = ATTACK_TYPE_MAP[grants_atype]

	# grants_element → element
	var grants_elem: String = str(card_data.get("grants_element", "")).strip_edges()
	if ELEMENT_MAP.has(grants_elem):
		ability.element = ELEMENT_MAP[grants_elem]

	# Stat modifiers from stat_modifiers dict
	var stat_mods: Dictionary = card_data.get("stat_modifiers", {})
	ability.damage_modifier = int(stat_mods.get("damage", 0))
	ability.shield_modifier = int(stat_mods.get("shield", 0))
	# health modifier has no corresponding CardAbility field; it's already on card.hp

	return ability

# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------
func _save_card(card: CardDefinition) -> bool:
	var filename := str(card.id) + ".tres"
	var path := OUTPUT_DIR + filename
	var err := ResourceSaver.save(card, path)
	if err != OK:
		push_error("ResourceSaver failed for '%s': error %d" % [card.id, err])
		return false
	return true
