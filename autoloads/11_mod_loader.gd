## ModLoader — scans user://mods/ for mod folders, loads their cards and art,
## and registers them with CardDatabase.
extends Node

const MODS_DIR := "user://mods/"
const DISABLED_DIR := "user://mods/_disabled/"

## Mod id of the Card Editor's custom-card collection. Custom cards are per-profile:
## they live under the active profile directory (ProfileMgr.get_custom_cards_dir())
## rather than user://mods/, so each account has its own custom cards.
const CUSTOM_MOD_ID := "_custom_cards"

var _loaded_mods: Array[Dictionary] = []
var _mod_textures: Dictionary = {}  # StringName → ImageTexture

signal mods_loaded
signal mod_error(mod_id: String, error: String)

# ---------------------------------------------------------------------------
# Enum conversion maps — reuses migration format
# ---------------------------------------------------------------------------

const GUILD_MAP := {
	"IMPERIAL_LEGION": Constants.GuildFaction.IMPERIAL_LEGION,
	"MAGES_GUILD": Constants.GuildFaction.MAGES_GUILD,
	"TRASHFIGHTERS": Constants.GuildFaction.TRASHFIGHTERS,
	"BARDS_COLLEGE": Constants.GuildFaction.BARDS_COLLEGE,
	"GOURMET_GUILD": Constants.GuildFaction.GOURMET_GUILD,
	"SHADOW_LEGION": Constants.GuildFaction.SHADOW_LEGION,
}

const RARITY_MAP := {
	"COMMON": Constants.Rarity.COMMON,
	"ODD": Constants.Rarity.ODD,
	"RARE": Constants.Rarity.RARE,
	"EXOTIC": Constants.Rarity.EXOTIC,
}

const CLASS_MAP := {
	"ICON": Constants.CardClass.ICON,
	"MINION": Constants.CardClass.MINION,
	"GEAR": Constants.CardClass.GEAR,
	"SPECIAL": Constants.CardClass.SPECIAL,
}

const LIFE_STATE_MAP := {
	"LIVING": Constants.LivingType.LIVING,
	"UNDEAD": Constants.LivingType.UNDEAD,
}

const ELEMENT_MAP := {
	"FIRE": Constants.ElementType.FIRE,
	"STORM": Constants.ElementType.STORM,
	"FROST": Constants.ElementType.FROST,
	"POISON": Constants.ElementType.POISON,
	"MAGIC": Constants.ElementType.MAGIC,
	"PHYSICAL": Constants.ElementType.PHYSICAL,
	"HEAL": Constants.ElementType.HEAL,
	"SANGUINE": Constants.ElementType.SANGUINE,
	"HEX": Constants.ElementType.HEX,
	"SHRED": Constants.ElementType.SHRED,
	"SPELL": Constants.ElementType.MAGIC,
}

const ATTACK_TYPE_MAP := {
	"MELEE": Constants.AttackType.MELEE,
	"RANGED": Constants.AttackType.RANGED,
	"SPELL": Constants.AttackType.SPELL,
}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	_ensure_dirs_exist()
	load_all_mods()


func _ensure_dirs_exist() -> void:
	DirAccess.make_dir_recursive_absolute(MODS_DIR)
	DirAccess.make_dir_recursive_absolute(DISABLED_DIR)

# ---------------------------------------------------------------------------
# Scan and load all mods
# ---------------------------------------------------------------------------

func load_all_mods() -> void:
	_loaded_mods.clear()
	_mod_textures.clear()

	var dir := DirAccess.open(MODS_DIR)
	if dir == null:
		push_warning("ModLoader: Cannot open mods directory")
		return

	dir.list_dir_begin()
	var folder_name := dir.get_next()
	while folder_name != "":
		# _custom_cards is per-profile now and loaded from the profile dir below, never
		# from the shared user://mods/ tree.
		if dir.current_is_dir() and folder_name != "_disabled" \
				and folder_name != CUSTOM_MOD_ID and not folder_name.begins_with("."):
			var mod_path := MODS_DIR + folder_name + "/"
			_load_mod(mod_path, folder_name)
		folder_name = dir.get_next()
	dir.list_dir_end()

	# Load the active profile's Card Editor custom cards (if any).
	reload_profile_custom_cards()

	push_warning("ModLoader: Loaded %d mods" % _loaded_mods.size())
	mods_loaded.emit()


## Reloads the active profile's custom-card mod from ProfileMgr.get_custom_cards_dir().
## Unregisters any previously-loaded custom cards first. No-op (just clears) when no
## profile is active. Called at startup and by ProfileMgr on profile create/delete.
func reload_profile_custom_cards() -> void:
	unregister_mod(CUSTOM_MOD_ID)
	var profile_mgr: Node = get_node_or_null("/root/ProfileMgr")
	if profile_mgr == null or not profile_mgr.has_profile():
		return
	var custom_path: String = profile_mgr.get_custom_cards_dir()
	if FileAccess.file_exists(custom_path + "mod.json"):
		_load_mod(custom_path, CUSTOM_MOD_ID)

# ---------------------------------------------------------------------------
# Load a single mod
# ---------------------------------------------------------------------------

func _load_mod(mod_path: String, folder_name: String) -> void:
	var manifest_path := mod_path + "mod.json"
	if not FileAccess.file_exists(manifest_path):
		mod_error.emit(folder_name, "Missing mod.json")
		push_warning("ModLoader: Skipping '%s' — no mod.json" % folder_name)
		return

	var manifest: Variant = _read_json_file(manifest_path)
	if manifest == null or not manifest is Dictionary:
		mod_error.emit(folder_name, "Invalid mod.json")
		push_warning("ModLoader: Skipping '%s' — invalid mod.json" % folder_name)
		return

	var mod_id: String = manifest.get("mod_id", folder_name)

	# Load cards
	var card_count := 0
	var cards_path := mod_path + "cards.json"
	if FileAccess.file_exists(cards_path):
		var cards_json: Variant = _read_json_file(cards_path)
		if cards_json is Array:
			for card_data in cards_json:
				var card_def := _convert_mod_card(card_data, mod_id)
				if card_def:
					CardDatabase.register_mod_card(card_def)
					card_count += 1

	# Load characters (custom playable characters — presets over a built-in base rig)
	var character_count := _load_mod_characters(mod_path, mod_id)

	# Load outfits (custom skinned clothing — sets of glTF parts worn on the base rig)
	var outfit_count := _load_mod_outfits(mod_path, mod_id)

	# Load art
	var art_path := mod_path + "art/"
	if DirAccess.dir_exists_absolute(art_path):
		_load_mod_art(art_path, mod_id)

	_loaded_mods.append({
		"mod_id": mod_id,
		"name": manifest.get("name", mod_id),
		"author": manifest.get("author", "Unknown"),
		"version": manifest.get("version", "0.0.1"),
		"card_count": card_count,
		"character_count": character_count,
		"outfit_count": outfit_count,
		"path": mod_path,
	})

	push_warning("ModLoader: Loaded '%s' by %s (%d cards, %d characters, %d outfits)" % [
		manifest.get("name", mod_id),
		manifest.get("author", "Unknown"),
		card_count,
		character_count,
		outfit_count,
	])

	# Load mod hook if present — runs after primary content is confirmed valid.
	_load_mod_hook(mod_path, mod_id)

# ---------------------------------------------------------------------------
# Hook loading
# ---------------------------------------------------------------------------

## Load and register a mod's hook.gd with ModRegistry if it exists.
## Uses source-code compilation because load() is unreliable for user:// GDScript.
func _load_mod_hook(mod_path: String, mod_id: String) -> void:
	var hook_path := mod_path.path_join("hook.gd")
	if not FileAccess.file_exists(hook_path):
		return  # No hook — totally normal, most mods won't have one

	var file := FileAccess.open(hook_path, FileAccess.READ)
	if file == null:
		push_warning("ModLoader: Cannot read hook.gd in mod '%s'" % mod_id)
		return
	var source := file.get_as_text()
	file.close()

	var hook_script := GDScript.new()
	hook_script.source_code = source
	var err := hook_script.reload()
	if err != OK:
		push_warning("ModLoader: Failed to compile hook.gd in mod '%s' (error %d)" % [mod_id, err])
		return

	var hook_instance: Variant = hook_script.new()

	# Validate it implements IModHook (check all three required methods).
	if not hook_instance.has_method("get_mod_id") \
			or not hook_instance.has_method("get_hook_names") \
			or not hook_instance.has_method("on_hook"):
		push_warning("ModLoader: hook.gd in '%s' does not implement IModHook interface" % mod_id)
		return

	ModRegistry.register_mod(hook_instance)
	push_warning("ModLoader: Registered hook for mod '%s'" % mod_id)

# ---------------------------------------------------------------------------
# Character loading (custom playable characters)
# ---------------------------------------------------------------------------

## Loads a mod's characters.json (an array of CharacterDef JSON entries) and registers each with
## CharacterRegistry. Returns the number of characters registered. A character is a preset over a
## built-in base rig (no GLB shipped), so loading is purely data — no runtime import needed.
func _load_mod_characters(mod_path: String, mod_id: String) -> int:
	var characters_path := mod_path + "characters.json"
	if not FileAccess.file_exists(characters_path):
		return 0
	var characters_json: Variant = _read_json_file(characters_path)
	if not (characters_json is Array):
		return 0
	var count := 0
	for character_data: Variant in characters_json:
		if not (character_data is Dictionary):
			continue
		var def: CharacterDef = CharacterRegistry.from_json(character_data, mod_id)
		if def != null:
			CharacterRegistry.register_mod_character(def)
			count += 1
	return count

# ---------------------------------------------------------------------------
# Outfit loading (custom skinned clothing)
# ---------------------------------------------------------------------------

## Loads a mod's outfits.json (an array of OutfitDefinition JSON entries) and registers each with
## OutfitRegistry. Returns the number registered. An outfit is a set of skinned glTF/glb parts (shipped
## in the mod folder or referenced by res:// path) worn on the shared base rig — see OutfitDefinition.
## Parts are loaded at runtime (GLTFDocument) when they're user:// files, so no import step is needed.
func _load_mod_outfits(mod_path: String, mod_id: String) -> int:
	var outfits_path := mod_path + "outfits.json"
	if not FileAccess.file_exists(outfits_path):
		return 0
	var outfits_json: Variant = _read_json_file(outfits_path)
	if not (outfits_json is Array):
		return 0
	var count := 0
	for outfit_data: Variant in outfits_json:
		if not (outfit_data is Dictionary):
			continue
		var def: OutfitDefinition = OutfitRegistry.from_json(outfit_data, mod_id, mod_path)
		if def != null:
			OutfitRegistry.register_mod_outfit(def)
			count += 1
	return count

# ---------------------------------------------------------------------------
# Card conversion
# ---------------------------------------------------------------------------

func _convert_mod_card(json_data: Dictionary, mod_id: String) -> CardDefinition:
	var raw_id: String = json_data.get("id", "")
	if raw_id == "":
		push_warning("ModLoader: Card missing 'id' field in mod '%s'" % mod_id)
		return null

	var card := CardDefinition.new()
	card.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	card.card_name = json_data.get("name", raw_id)
	card.season = Constants.Season.MOD
	card.rarity = RARITY_MAP.get(json_data.get("rarity", "COMMON"), Constants.Rarity.COMMON)
	card.card_class = CLASS_MAP.get(json_data.get("card_class", "MINION"), Constants.CardClass.MINION)
	card.faction = GUILD_MAP.get(json_data.get("guild", "IMPERIAL_LEGION"), Constants.GuildFaction.IMPERIAL_LEGION)
	card.living_type = LIFE_STATE_MAP.get(json_data.get("default_life_state", "LIVING"), Constants.LivingType.LIVING)
	card.hp = json_data.get("base_health", 1)
	card.attack = json_data.get("base_damage", 1)
	card.defense = json_data.get("base_shield", 1)
	card.speed = json_data.get("base_speed", 1)
	card.subclass = json_data.get("subclass", "")
	card.flavor_text = json_data.get("flavor_text", "")

	# Keywords — validate against known list
	card.keywords = []
	for kw in json_data.get("keywords", []):
		var kw_name := StringName(kw)
		if Constants.is_keyword_known(kw_name):
			card.keywords.append(kw_name)
		else:
			push_warning("ModLoader: Unknown keyword '%s' on card '%s' in mod '%s'" % [kw, raw_id, mod_id])

	# Abilities
	if json_data.has("attack_ability") and json_data["attack_ability"] is Dictionary:
		card.attack_ability = _convert_ability(json_data["attack_ability"])
	if json_data.has("defense_ability") and json_data["defense_ability"] is Dictionary:
		card.defense_ability = _convert_ability(json_data["defense_ability"])
	if json_data.has("class_ability") and json_data["class_ability"] is Dictionary:
		card.class_ability = _convert_ability(json_data["class_ability"])
	if json_data.has("gear_ability") and json_data["gear_ability"] is Dictionary:
		card.gear_ability = _convert_ability(json_data["gear_ability"])
	if json_data.has("special_ability") and json_data["special_ability"] is Dictionary:
		card.special_ability = _convert_ability(json_data["special_ability"])

	card.creature_tag = StringName("mod_%s_%s" % [mod_id, raw_id])

	# Authored crop framing — only build an ArtFocus when the block is present.
	# Omitted/null leaves card.art_focus null (centered identity crop).
	if json_data.has("art_focus") and json_data["art_focus"] is Dictionary:
		card.art_focus = _convert_art_focus(json_data["art_focus"])

	# Optional 3D representation (consumed by Empire Icon and any future 3D layer via
	# UnitModelFactory). model_shape picks the placeholder primitive; model_scene names a res:// GLB /
	# PackedScene to load instead. Both are additive — omitted leaves the card on its primitive default.
	card.model_shape = int(json_data.get("model_shape", 0))
	var model_scene_path: String = json_data.get("model_scene", "")
	if model_scene_path != "" and ResourceLoader.exists(model_scene_path):
		card.model_scene = load(model_scene_path) as PackedScene
	# A saved-character mapping (Card3D "My Characters") — built at render time by UnitModelFactory's
	# character seam from this id; takes precedence over model_scene. Omitted == no character.
	var model_character: String = json_data.get("model_character_id", "")
	if model_character != "":
		card.model_character_id = StringName(model_character)

	return card


func _convert_art_focus(json_focus: Dictionary) -> ArtFocus:
	var focus := ArtFocus.new()
	var fp: Variant = json_focus.get("focal_point", [0.5, 0.5])
	if fp is Array and fp.size() >= 2:
		focus.focal_point = Vector2(float(fp[0]), float(fp[1]))
	focus.zoom = float(json_focus.get("zoom", 1.0))
	return focus


func _convert_ability(json_ability: Dictionary) -> CardAbility:
	var ability := CardAbility.new()
	ability.ability_name = json_ability.get("name", "")
	ability.description = json_ability.get("description", "")
	ability.keyword = StringName(json_ability.get("keyword", ""))
	ability.damage_modifier = json_ability.get("damage_modifier", 0)
	ability.shield_modifier = json_ability.get("shield_modifier", 0)
	ability.speed_modifier = json_ability.get("speed_modifier", 0)
	ability.health_modifier = json_ability.get("health_modifier", 0)
	ability.attack_type = ATTACK_TYPE_MAP.get(json_ability.get("attack_type", "MELEE"), Constants.AttackType.MELEE)
	ability.element = ELEMENT_MAP.get(json_ability.get("element", "PHYSICAL"), Constants.ElementType.PHYSICAL)
	ability.elemental_chance = json_ability.get("elemental_chance", 0)
	ability.stack_count = json_ability.get("stack_count", 1)
	# Standardized keyword parameter (0-100). Preferred over the legacy float fields, which are
	# still read for back-compat. -1 leaves it unset so the engine falls back to the floats.
	ability.keyword_value = json_ability.get("keyword_value", -1)
	ability.resist_percent = json_ability.get("resist_percent", 0.0)
	ability.stun_chance = json_ability.get("stun_chance", 0.0)
	ability.dodge_chance = json_ability.get("dodge_chance", 0.0)

	var resists: Array = json_ability.get("elemental_resistances", [])
	ability.elemental_resistances = []
	for r in resists:
		if ELEMENT_MAP.has(r):
			ability.elemental_resistances.append(ELEMENT_MAP[r])

	return ability

# ---------------------------------------------------------------------------
# Art loading from user://
# ---------------------------------------------------------------------------

func _load_mod_art(art_path: String, mod_id: String) -> void:
	var dir := DirAccess.open(art_path)
	if dir == null:
		return

	dir.list_dir_begin()
	var filename := dir.get_next()
	while filename != "":
		if not dir.current_is_dir() and (filename.ends_with(".png") or filename.ends_with(".jpg")):
			var card_id_raw := filename.get_basename()
			var full_id := StringName("mod_%s_%s" % [mod_id, card_id_raw])

			var image := Image.new()
			var err := image.load(art_path + filename)
			if err == OK:
				var texture := ImageTexture.create_from_image(image)
				_mod_textures[full_id] = texture
			else:
				push_warning("ModLoader: Failed to load art '%s'" % filename)
		filename = dir.get_next()
	dir.list_dir_end()


func get_mod_texture(card_id: StringName) -> Texture2D:
	return _mod_textures.get(card_id, null)

# ---------------------------------------------------------------------------
# Enable / disable mods
# ---------------------------------------------------------------------------

func disable_mod(mod_id: String) -> void:
	var mod: Variant = _get_mod_by_id(mod_id)
	if mod == null:
		return
	var source: String = mod.path
	var dest := DISABLED_DIR + mod_id + "/"
	DirAccess.rename_absolute(source, dest)
	CardDatabase.unregister_mod_cards(mod_id)
	CharacterRegistry.unregister_mod(mod_id)
	OutfitRegistry.unregister_mod(mod_id)
	_remove_mod_textures(mod_id)
	_loaded_mods = _loaded_mods.filter(func(m: Dictionary) -> bool: return m.mod_id != mod_id)
	ModRegistry.unregister_mod(StringName(mod_id))


func enable_mod(mod_id: String) -> void:
	var source := DISABLED_DIR + mod_id + "/"
	var dest := MODS_DIR + mod_id + "/"
	DirAccess.rename_absolute(source, dest)
	_load_mod(dest, mod_id)


func unregister_mod(mod_id: String) -> void:
	CardDatabase.unregister_mod_cards(mod_id)
	CharacterRegistry.unregister_mod(mod_id)
	OutfitRegistry.unregister_mod(mod_id)
	_remove_mod_textures(mod_id)
	_loaded_mods = _loaded_mods.filter(func(m: Dictionary) -> bool: return m.mod_id != mod_id)
	ModRegistry.unregister_mod(StringName(mod_id))

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _get_mod_by_id(mod_id: String) -> Variant:
	for mod in _loaded_mods:
		if mod.mod_id == mod_id:
			return mod
	return null


func _remove_mod_textures(mod_id: String) -> void:
	var prefix := "mod_%s_" % mod_id
	var to_remove: Array = []
	for key in _mod_textures.keys():
		if str(key).begins_with(prefix):
			to_remove.append(key)
	for key in to_remove:
		_mod_textures.erase(key)


func get_loaded_mods() -> Array[Dictionary]:
	return _loaded_mods

# ---------------------------------------------------------------------------
# JSON file reader utility
# ---------------------------------------------------------------------------

func _read_json_file(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		push_warning("ModLoader: JSON parse error in '%s': %s" % [path, json.get_error_message()])
		return null
	return json.data
