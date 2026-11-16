## ModLoader — scans user://mods/ for mod folders, loads their cards and art,
## and registers them with CardDatabase.
extends Node
const ContentValidation = preload("res://shared/util/mod_content_validation.gd")
const Hierarchy = preload("res://shared/util/mod_hierarchy.gd")
var content_revision := 0
var _content_errors: Dictionary = {}

func get_content_errors(mod_id: String) -> Array[String]:
	var out: Array[String] = []
	out.assign(_content_errors.get(mod_id, []))
	return out

func _content_error(mod_id: String, message: String) -> void:
	if not _content_errors.has(mod_id): _content_errors[mod_id] = []
	_content_errors[mod_id].append(message)
	mod_error.emit(mod_id, message)
	push_warning("ModLoader: %s: %s" % [mod_id, message])

func report_content_issue(mod_id: String, message: String) -> void:
	if message in _content_errors.get(mod_id,[]):return
	_content_error(mod_id,message)
	var mod: Variant=_get_mod_by_id(mod_id)
	if mod!=null:mod["content_errors"]=get_content_errors(mod_id)
	mod_list_changed.emit.call_deferred()

func _raw_valid(kind: String, data: Dictionary, mod_id: String) -> bool:
	var issues: Array[String] = ContentValidation.raw_errors(kind, data)
	if not issues.is_empty():
		_content_error(mod_id, kind + ": " + "; ".join(issues))
	return issues.is_empty()

func _definition_valid(kind: String, definition: Resource, mod_id: String) -> bool:
	var issues: Array[String] = ContentValidation.errors(kind, definition)
	if not issues.is_empty(): _content_error(mod_id, kind + ": " + "; ".join(issues))
	return issues.is_empty()

func _targets(games: Array[String], game_id: String) -> bool:
	return games.is_empty() or game_id in games


const MODS_DIR := "user://mods/"
const DISABLED_DIR := "user://mods/_disabled/"

## LEGACY install-wide mod toggles. Mod state is PER-PROFILE now (see _profile_prefs_path), so this
## file is no longer the source of truth — it is kept as the migration SEED for any profile that has
## not been opened since the upgrade, and as the fallback store when no profile is active at all
## (first run, or a headless tool). It is never deleted: a player with several profiles needs it to
## still be there when the second and third are opened for the first time.
const LEGACY_MOD_PREFS_PATH := "user://settings/mods.json"

## Filename holding ONE profile's mod toggles, inside that profile's own directory. Mod state
## belongs to the profile for the same reason custom cards do (see CUSTOM_MOD_ID): two accounts on
## one machine should not share a content set.
const PROFILE_MOD_PREFS_FILE := "mods.json"

## Read-only mods bundled in the project (the shipped example/starter packs). Scanned alongside
## user://mods/ so the modding pipeline can be tested end-to-end without a manual install. These can
## never be disabled (res:// is read-only); they always load and are flagged builtin in get_loaded_mods.
const RES_MODS_DIR := "res://mods/"

## Mod id of the Card Editor's custom-card collection. Custom cards are per-profile:
## they live under the active profile directory (ProfileMgr.get_custom_cards_dir())
## rather than user://mods/, so each account has its own custom cards.
const CUSTOM_MOD_ID := "_custom_cards"

var _loaded_mods: Array[Dictionary] = []
var _mod_textures: Dictionary = {}  # Compatibility for explicitly supplied runtime textures.
var _mod_art_owners: Dictionary = {}
var _mod_art_paths: Dictionary = {}  # StringName → path; discovery never decodes images.
const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")

## mod_id (String) → true for every mod the player has toggled OFF (mirrors the active profile's
## PROFILE_MOD_PREFS_FILE, or LEGACY_MOD_PREFS_PATH when no profile is active).
var _disabled_ids: Dictionary = {}

## Set by the --no-mods command-line switch: nothing is scanned or registered for the whole
## session. Read it rather than inferring "no mods" from an empty list, which is also what a
## machine with none installed looks like.
var mods_disabled: bool = false

signal mods_loaded
signal mod_error(mod_id: String, error: String)
## Emitted by set_mod_enabled after a mod is toggled on/off live — the DevTools pattern:
## consumers re-read through the registries (or is_mod_enabled) in their handler.
signal mod_enabled_changed(mod_id: StringName, enabled: bool)
## A pack was created or deleted, so open Mods screens should rebuild their list. Distinct from
## mod_enabled_changed, which is about a pack that exists either way.
signal mod_list_changed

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
	"NONE": Constants.ElementType.NONE,
	"SPELL": Constants.ElementType.MAGIC,
}

const ATTACK_TYPE_MAP := {
	"MELEE": Constants.AttackType.MELEE,
	"RANGED": Constants.AttackType.RANGED,
	"SPELL": Constants.AttackType.SPELL,
}

## Unified projectile-shape names → ProjectileShape.Kind ints (see shared/vfx/projectile_shape.gd).
## Mods may also give projectile_shape as a raw int; _parse_projectile_shape() handles both.
const PROJECTILE_SHAPE_MAP := {
	"AUTO": 0, "BALL": 1, "BOLT": 2, "CONE": 3, "BEAM": 4, "BURST": 5, "NONE": 6,
}

## Empire Icon resource kinds (mirrors EILibrary.ResourceKind) for parsing string-keyed cost dicts in
## ei_buildings.json / ei_ships.json. A cost may use either the name ("WOOD") or the int id ("1").
const EI_RESOURCE_MAP := {
	"FOOD": 0, "WOOD": 1, "STONE": 2, "METAL": 3,
}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	# Headless balance tooling shares the developer's real user:// profile, so without this a sweep
	# silently measures whatever mods and Card Editor cards happen to be installed on that machine —
	# and a seeded A/B diff cannot see it, because both runs load the same wrong cards.
	if OS.get_cmdline_user_args().has("--no-mods"):
		mods_disabled = true
		return
	_ensure_dirs_exist()
	_load_mod_prefs()
	load_all_mods()


func _ensure_dirs_exist() -> void:
	DirAccess.make_dir_recursive_absolute(MODS_DIR)
	DirAccess.make_dir_recursive_absolute(DISABLED_DIR)

# ---------------------------------------------------------------------------
# Scan and load all mods
# ---------------------------------------------------------------------------

func load_all_mods() -> void:
	if mods_disabled:
		return
	# Remove prior registrations before rebuilding discovery and ownership tables.
	for mod: Dictionary in _loaded_mods:
		_unregister_mod_content(str(mod.mod_id))
	_loaded_mods.clear()
	_mod_textures.clear()
	for path: String in _mod_art_paths.values():
		ArtworkService.shared().invalidate_path(path)
	_mod_art_paths.clear()
	_mod_art_owners.clear()

	# Bundled packs shipped in the repo (read-only), then user-installed mods. Target export filters
	# decide which built-in packs are present; user-installed packs remain available in both products.
	if BuildProfile.allow_builtin_modpacks():
		_scan_mods_dir(RES_MODS_DIR, true)
	_scan_mods_dir(MODS_DIR, false)

	content_revision += 1
	_reconcile_hierarchy()

	# Load the active profile's Card Editor custom cards (if any).
	reload_profile_custom_cards()

	push_warning("ModLoader: Loaded %d mods" % _loaded_mods.size())
	# The set of mod cards / art changed → drop the catalog's cached indices so the next editor/menu
	# query re-includes (or drops) them.
	AssetCatalog.invalidate()
	mods_loaded.emit()


## Scans one mods root (res:// or user://) for mod folders and loads each. A missing directory is a
## no-op (res://mods/ may be absent, user://mods/ is created at startup). `builtin` flags packs shipped
## in the repo so they're never moved/disabled (res:// is read-only).
func _scan_mods_dir(base: String, builtin: bool) -> void:
	var dir := DirAccess.open(base)
	if dir == null:
		return
	dir.list_dir_begin()
	var folder_name := dir.get_next()
	while folder_name != "":
		# _custom_cards is per-profile and loaded from the profile dir, never from a shared mods tree.
		if dir.current_is_dir() and folder_name != "_disabled" \
				and folder_name != CUSTOM_MOD_ID and not folder_name.begins_with("."):
			_load_mod(base + folder_name + "/", folder_name, builtin)
		folder_name = dir.get_next()
	dir.list_dir_end()


## Reloads the active profile's custom-card mod from ProfileMgr.get_custom_cards_dir().
## Unregisters any previously-loaded custom cards first. No-op (just clears) when no
## profile is active. Called at startup and by ProfileMgr on profile create/delete.
func reload_profile_custom_cards() -> void:
	if mods_disabled:
		return
	unregister_mod(CUSTOM_MOD_ID)
	var profile_mgr: Node = get_node_or_null("/root/ProfileMgr")
	if profile_mgr == null or not profile_mgr.has_profile():
		return
	var custom_path: String = profile_mgr.get_custom_cards_dir()
	if FileAccess.file_exists(custom_path + "mod.json"):
		_load_mod(custom_path, CUSTOM_MOD_ID)
	# Custom-card set changed → refresh the catalog's cached indices.
	AssetCatalog.invalidate()

# ---------------------------------------------------------------------------
# Load a single mod
# ---------------------------------------------------------------------------

func _load_mod(mod_path: String, folder_name: String, builtin: bool = false) -> void:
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

	# Reject clearly-malformed manifests (missing required identity fields) and warn on suspicious ones
	# (unknown top-level keys / unknown game targets) before any content is loaded.
	if not _validate_manifest(manifest, folder_name):
		mod_error.emit(folder_name, "Invalid manifest")
		return

	var mod_id: String = manifest.get("mod_id", folder_name)
	if _get_mod_by_id(mod_id) != null:
		_content_error(mod_id, "Duplicate manifest identity; existing pack retained")
		return
	_content_errors[mod_id] = []
	var games: Array[String] = []
	for game: Variant in manifest.get("games", []):
		games.append(String(game))

	# A mod the player has toggled OFF loads as a stub: the manifest is read so the Mods screens
	# can still list (and re-enable) it, but no content is registered and its hook never runs.
	var dependency := Hierarchy.dependency_error(manifest, _loaded_mods)
	if _disabled_ids.has(mod_id) or not dependency.is_empty():
		var blocked := _make_disabled_entry(manifest, mod_id, mod_path, builtin)
		blocked["dependency_error"] = dependency
		_loaded_mods.append(blocked)
		return

	if manifest.get("extension", {}).get("parent") == "iconic_elements":
		for filename: String in DirAccess.get_files_at(mod_path):
			if filename == "hook.gd" or filename.ends_with(".json") and filename not in ["mod.json", "elements_overlay.json"]:
				_content_error(mod_id, "Elements tuning supports only elements_overlay.json data: " + filename)
				var rejected := _make_disabled_entry(manifest, mod_id, mod_path, builtin)
				rejected["content_rejected"] = true
				_loaded_mods.append(rejected)
				return
	# Hook identity is registered before detached card conversion; supported transforms
	# cannot alter identities or geometry and are validated before content registration.
	_load_mod_hook(mod_path, mod_id)

	# Shared cards/characters remain cross-game data even when game-specific files are scoped.
	# Cards commit as one file: a malformed definition cannot leave a partial roster.
	var card_count := 0
	var cards_path := mod_path + "cards.json"
	if FileAccess.file_exists(cards_path):
		var cards_json: Variant = _read_json_file(cards_path)
		var staged_cards: Array[CardDefinition] = []
		var staged_ids: Dictionary = {}
		var valid_cards := cards_json is Array
		if cards_json is Array:
			for card_data: Variant in cards_json:
				if not card_data is Dictionary:
					_content_error(mod_id, "cards.json entries must be dictionaries")
					valid_cards = false
					break
				var card_def := _convert_mod_card(card_data, mod_id)
				if card_def == null:
					valid_cards = false
					break
				if staged_ids.has(card_def.id) or not CardDatabase.can_register_mod_card(card_def.id, mod_id) or (_mod_art_owners.has(card_def.id) and _mod_art_owners[card_def.id] != mod_id):
					_content_error(mod_id, "cards.json duplicate or conflicting ID: " + str(card_def.id))
					valid_cards = false
					break
				staged_ids[card_def.id] = true
				staged_cards.append(card_def)
		if valid_cards:
			for card: CardDefinition in staged_cards: CardDatabase.register_mod_card(card, mod_id)
			card_count = staged_cards.size()
		else:
			_content_error(mod_id, "cards.json rejected as a complete file")

	# Load characters (custom playable characters — presets over a built-in base rig)
	var character_count := _load_mod_characters(mod_path, mod_id)

	# Load outfits (custom skinned clothing — sets of glTF parts worn on the base rig)
	var outfit_count := _load_mod_outfits(mod_path, mod_id)

	# Load cosmetics (hairstyle / eyebrow dye variants — reuse a shipped base mesh, override its materials)
	var cosmetic_count := _load_mod_cosmetics(mod_path, mod_id)

	# Load clothing palettes (reusable garment colourways applied to any base item at equip time)
	var palette_count := _load_mod_palettes(mod_path, mod_id)

	# Load game-specific content (IconsTD maps; Empire Icon buildings / ships / faction overrides).
	# These register with the respective layer libraries, tagged by mod_id so they can be grouped and
	# dropped cleanly. A mod only ships the files for the mini-game(s) it targets.
	var td_level_count := _load_mod_td_levels(mod_path, mod_id) if _targets(games, "icons_td") else 0
	var ei_building_count := _load_mod_ei_buildings(mod_path, mod_id) if _targets(games, "empire_icon") else 0
	var ei_ship_count := _load_mod_ei_ships(mod_path, mod_id) if _targets(games, "empire_icon") else 0
	var ei_faction_count := _load_mod_ei_factions(mod_path, mod_id) if _targets(games, "empire_icon") else 0
	var arena_map_count := _load_mod_arena_maps(mod_path, mod_id) if _targets(games, "icon_arena") else 0
	var brawl_stage_count := _load_mod_brawl_stages(mod_path, mod_id) if _targets(games, "icon_brawl") else 0

	var td_special_count := _load_mod_td_specials(mod_path, mod_id) if _targets(games, "icons_td") else 0
	var brawl_move_count := _load_mod_brawl_moves(mod_path, mod_id) if _targets(games, "icon_brawl") else 0
	if _targets(games, "icons_td"):
		for card: CardDefinition in CardDatabase.get_all_cards():
			if str(card.id).begins_with("mod_%s_" % mod_id) and card.card_class == Constants.CardClass.SPECIAL and not TDSpecialCatalog.supports(card):
				_content_error(mod_id, "%s: %s" % [card.id, TDSpecialCatalog.support_error(card)])

	# Load overworld weapon/ship/ammo content (registers with the shared static registries, tagged by
	# mod_id so they can be dropped cleanly). Each file is optional — a mod ships only what it targets.
	var ammo_count := _load_mod_ammo(mod_path, mod_id)
	var ship_bp_count := _load_mod_ship_blueprints(mod_path, mod_id)
	var weapon_bp_count := _load_mod_weapon_blueprints(mod_path, mod_id)
	var weapon_comp_count := _load_mod_weapon_components(mod_path, mod_id)

	# Load art
	var art_path := mod_path + "art/"
	if DirAccess.dir_exists_absolute(art_path):
		_load_mod_art(art_path, mod_id)

	_loaded_mods.append({
		"mod_id": mod_id,
		"name": manifest.get("name", mod_id),
		"author": manifest.get("author", "Unknown"),
		"version": manifest.get("version", "0.0.1"),
		"games": games,
		"extension": manifest.get("extension", {}).duplicate(true),
		"content_contract": manifest.get("content_contract", {}).duplicate(true),
		"content_errors": get_content_errors(mod_id),
		"td_special_count": td_special_count,
		"brawl_move_count": brawl_move_count,
		"builtin": builtin,
		"enabled": true,
		"card_count": card_count,
		"character_count": character_count,
		"outfit_count": outfit_count,
		"cosmetic_count": cosmetic_count,
		"palette_count": palette_count,
		"td_level_count": td_level_count,
		"ei_building_count": ei_building_count,
		"ei_ship_count": ei_ship_count,
		"ei_faction_count": ei_faction_count,
		"arena_map_count": arena_map_count,
		"brawl_stage_count": brawl_stage_count,
		"ammo_count": ammo_count,
		"ship_bp_count": ship_bp_count,
		"weapon_bp_count": weapon_bp_count,
		"weapon_comp_count": weapon_comp_count,
		"path": mod_path,
	})

	push_warning("ModLoader: Loaded '%s' by %s (%d cards, %d characters, %d outfits, %d td-levels, %d ei-buildings, %d ei-ships, %d ei-factions, %d arena-maps, %d brawl-stages, %d ammo, %d ship-blueprints, %d weapon-blueprints, %d weapon-components)" % [
		manifest.get("name", mod_id),
		manifest.get("author", "Unknown"),
		card_count,
		character_count,
		outfit_count,
		td_level_count,
		ei_building_count,
		ei_ship_count,
		ei_faction_count,
		arena_map_count,
		brawl_stage_count,
		ammo_count,
		ship_bp_count,
		weapon_bp_count,
		weapon_comp_count,
	])


# ---------------------------------------------------------------------------
# Manifest validation
# ---------------------------------------------------------------------------

## Known top-level mod.json keys (everything _load_mod reads). Unknown keys are warned about but ignored.
const KNOWN_MANIFEST_KEYS := ["mod_id", "name", "author", "version", "games", "extension", "content_contract"]

## Known mini-game ids a pack may target in its "games" list (mirrors the registered plugin GAME_ IDs).
## Unknown values are warned about but tolerated (empty/absent games = applies to all games).
const KNOWN_GAME_IDS := ["icons_and_minions", "icons_td", "empire_icon", "icon_brawl", "icon_arena"]

## Light pre-load validation of a parsed mod.json. Requires the identity fields (mod_id, name, version)
## to be present and non-empty — returns false to SKIP a mod whose manifest is clearly malformed. Unknown
## top-level keys and unknown "games" values only warn (returns true) so the mod still loads. Does not
## touch how a valid manifest is interpreted — the defaults in _load_mod still apply to optional fields.
func _validate_manifest(data: Dictionary, folder_name: String) -> bool:
	for key: String in ["mod_id", "name", "version"]:
		var value: Variant = data.get(key, "")
		if not (value is String) or String(value).strip_edges() == "":
			push_warning("ModLoader: Skipping '%s' — mod.json missing required '%s'" % [folder_name, key])
			return false

	var hierarchy_errors := Hierarchy.errors(data)
	if not hierarchy_errors.is_empty():
		push_warning("ModLoader: " + "; ".join(hierarchy_errors))
		return false

	for key: Variant in data.keys():
		if not KNOWN_MANIFEST_KEYS.has(String(key)):
			push_warning("ModLoader: Unknown mod.json key '%s' in mod '%s' (ignored)" % [String(key), folder_name])

	var games: Variant = data.get("games", [])
	if games is Array:
		for g: Variant in games:
			if not KNOWN_GAME_IDS.has(String(g)) and str(g) != str(data.get("extension", {}).get("parent", "")):
				push_warning("ModLoader: Unknown game target '%s' in mod '%s'" % [String(g), folder_name])
	elif data.has("games"):
		push_warning("ModLoader: mod.json 'games' should be an array in mod '%s'" % folder_name)
		return false

	if not ContentValidation.raw_errors("manifest", {"id": data.mod_id}).is_empty():
		push_warning("ModLoader: manifest mod_id must be a safe identifier")
		return false
	return true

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

	if not hook_instance is IModHook or hook_instance.get_mod_id() != StringName(mod_id):
		_content_error(mod_id, "hook.gd must implement IModHook with the manifest mod_id")
		return
	ModRegistry.register_mod(hook_instance)
	for name: StringName in hook_instance.get_hook_names():
		if name not in ModRegistry.SUPPORTED_HOOKS:
			_content_error(mod_id, "Unsupported hook: " + str(name))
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
		# Always register an OutfitDefinition so the FF27 item/equip system sees the id as a skinned,
		# equippable, listable outfit (raw-parts render path / inventory entry).
		var def: OutfitDefinition = OutfitRegistry.from_json(outfit_data, mod_id, mod_path)
		if def != null:
			OutfitRegistry.register_mod_outfit(def)
			count += 1
		# When the mod pre-baked the garment ("conforming": true — its glb carries the morph-id
		# blendshapes), ALSO register a matching OutfitItem so PlayerAvatar/CharacterAssembler render it
		# through the conforming Phase-2 path (HumanoidOutfit + morph-driven cloth) instead of raw parts.
		if bool((outfit_data as Dictionary).get("conforming", false)):
			var item: OutfitItem = OutfitItem.from_json(outfit_data, mod_id, mod_path)
			if item != null:
				OutfitItemRegistry.register_mod_item(item, mod_id)
	return count

# ---------------------------------------------------------------------------
# Cosmetic loading (custom hairstyle / eyebrow dye variants)
# ---------------------------------------------------------------------------

## Loads a mod's cosmetics.json (an array of CosmeticItem JSON entries) and registers each with
## CosmeticsCatalog so it lists in the creator's hair / brow cyclers and renders its dye. Returns the
## number registered. A cosmetic dye variant reuses a SHIPPED base hair/brow glb (named by `file`) and
## only overrides its materials (material_maps), so loading is pure data — no mesh import needed.
func _load_mod_cosmetics(mod_path: String, mod_id: String) -> int:
	var cosmetics_path := mod_path + "cosmetics.json"
	if not FileAccess.file_exists(cosmetics_path):
		return 0
	var cosmetics_json: Variant = _read_json_file(cosmetics_path)
	if not (cosmetics_json is Array):
		return 0
	var count := 0
	for cosmetic_data: Variant in cosmetics_json:
		if not (cosmetic_data is Dictionary):
			continue
		var ci: CosmeticItem = CosmeticItem.from_json(cosmetic_data, mod_id)
		if ci != null:
			CosmeticsCatalog.register_mod_cosmetic(ci, mod_id)
			count += 1
	return count


## Loads a mod's palettes.json (an array of ClothingPalette JSON entries — garment colourways) and
## registers each with ClothingPaletteRegistry. Returns the number registered. A palette is pure colour
## data applied to any base garment at equip time, so loading is data-only.
func _load_mod_palettes(mod_path: String, mod_id: String) -> int:
	var palettes_path := mod_path + "palettes.json"
	if not FileAccess.file_exists(palettes_path):
		return 0
	var palettes_json: Variant = _read_json_file(palettes_path)
	if not (palettes_json is Array):
		return 0
	var count := 0
	for palette_data: Variant in palettes_json:
		if not (palette_data is Dictionary):
			continue
		var p: ClothingPalette = ClothingPalette.from_json(palette_data, mod_id)
		if p != null:
			ClothingPaletteRegistry.register_mod_palette(p, mod_id)
			count += 1
	return count

# ---------------------------------------------------------------------------
# Game-specific content loading (IconsTD maps; Empire Icon buildings / ships / factions)
# ---------------------------------------------------------------------------

## Loads td_levels.json (array of TDMapDef JSON) and registers each with TDLevelLibrary. Returns the
## count registered. The level id is prefixed "mod_<mod_id>_" so packs never collide with the campaign.
func _load_mod_td_levels(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "td_levels.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	if data.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "td_levels.json exceeds 128 definitions")
		return 0
	var staged: Array[TDMapDef] = []
	var total_spawns := 0
	for entry: Variant in data:
		if not (entry is Dictionary):
			_content_error(mod_id, "td_levels.json entries must be dictionaries")
			return 0
		var def := _convert_td_level(entry, mod_id)
		if def == null: return 0
		staged.append(def)
		for wave: Dictionary in def.waves:
			var groups: Array = wave.get("groups", [wave])
			for group: Dictionary in groups: total_spawns += int(group.get("count", 1))
		if total_spawns > 65536:
			_content_error(mod_id, "td_levels.json exceeds aggregate 65536 authored spawns")
			return 0
	for def: TDMapDef in staged: TDLevelLibrary.register_mod_level(def, mod_id)
	return staged.size()


## Optional data-only TD Special profiles. Registrations are staged per file.
func _load_mod_td_specials(mod_path: String, mod_id: String) -> int:
	var file := mod_path.path_join("td_specials.json")
	if not FileAccess.file_exists(file): return 0
	var rows: Variant = _read_json_file(file)
	if not rows is Array or rows.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "td_specials.json needs an array of at most 128 profiles")
		return 0
	var staged: Array[Dictionary] = []
	for row: Variant in rows:
		if not row is Dictionary or not row.get("card_id", null) is String or not row.get("profile", null) is Dictionary:
			_content_error(mod_id, "TD profile needs card_id and profile")
			return 0
		var id := StringName("mod_%s_%s" % [mod_id, row.card_id])
		if str(row.card_id).begins_with("mod_"): id = StringName(row.card_id)
		var card: CardDefinition = CardDatabase.get_card(id)
		var issues: Array[String] = TDSpecialCatalog.profile_errors(row.profile)
		if card == null or card.season != Constants.Season.MOD or card.card_class != Constants.CardClass.SPECIAL or not str(id).begins_with("mod_%s_" % mod_id) or not issues.is_empty():
			_content_error(mod_id, "Unsupported TD profile %s: %s" % [id, "; ".join(issues)])
			return 0
		staged.append({"card": card, "profile": row.profile})
	for row: Dictionary in staged: TDSpecialCatalog.register_profile(row.card, row.profile, StringName(mod_id))
	return staged.size()

func _load_mod_brawl_moves(mod_path: String, mod_id: String) -> int:
	var file := mod_path.path_join("brawl_moves.json")
	if not FileAccess.file_exists(file): return 0
	var rows: Variant = _read_json_file(file)
	if not rows is Array or rows.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "brawl_moves.json needs an array of at most 128 moves")
		return 0
	var staged: Array[Dictionary] = []
	for row: Variant in rows:
		if not row is Dictionary or not _raw_valid("brawl_move", row, mod_id) or not row.get("card_id", null) is String:
			_content_error(mod_id, "Brawl move needs a safe id and card_id")
			return 0
		var id := StringName(str(row.card_id))
		if not str(id).begins_with("mod_") and CardDatabase.get_card(id) == null: id = StringName("mod_%s_%s" % [mod_id, id])
		var target: CardDefinition = CardDatabase.get_card(id)
		if target == null or target.card_class != Constants.CardClass.ICON:
			_content_error(mod_id, "Brawl move requires an available Icon: " + str(id))
			return 0
		var move := IBAttackDef.new()
		move.id = StringName("mod_%s_%s" % [mod_id, row.id])
		for field: String in ["kind", "startup", "active", "recovery", "damage_mult", "knockback_scale", "priority", "reach", "radius", "chargeable", "charge_bonus"]:
			if row.has(field): move.set(field, row[field])
		var issues: Array[String] = IBMoveLibrary.validation_errors(move)
		if not issues.is_empty():
			_content_error(mod_id, "Brawl move %s: %s" % [move.id, "; ".join(issues)])
			return 0
		staged.append({"card_id": id, "move": move})
	for row: Dictionary in staged: IBMoveLibrary.register_card_move(row.card_id, row.move, StringName(mod_id))
	return staged.size()

## Loads ei_buildings.json (array of EIBuildingDef JSON) and registers each with EILibrary.
func _load_mod_ei_buildings(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "ei_buildings.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	if data.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "ei_buildings.json exceeds 128 definitions")
		return 0
	var staged: Array[EIBuildingDef] = []
	for entry: Variant in data:
		if not (entry is Dictionary):
			_content_error(mod_id, "ei_buildings.json entries must be dictionaries")
			return 0
		var def := _convert_ei_building(entry, mod_id)
		if def == null: return 0
		staged.append(def)
	for def: EIBuildingDef in staged: EILibrary.register_mod_building(def, mod_id)
	return staged.size()


## Loads ei_ships.json (array of EIShipDef JSON) and registers each with EILibrary.
func _load_mod_ei_ships(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "ei_ships.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	if data.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "ei_ships.json exceeds 128 definitions")
		return 0
	var staged: Array[EIShipDef] = []
	for entry: Variant in data:
		if not (entry is Dictionary):
			_content_error(mod_id, "ei_ships.json entries must be dictionaries")
			return 0
		var def := _convert_ei_ship(entry, mod_id)
		if def == null: return 0
		staged.append(def)
	for def: EIShipDef in staged: EILibrary.register_mod_ship(def, mod_id)
	return staged.size()


## Loads ei_factions.json (array of EIFactionDef JSON) and registers each with EILibrary. A faction
## entry OVERRIDES one of the six S25 guilds' identity (colors, names) — it does not add a new guild.
func _load_mod_ei_factions(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "ei_factions.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	var count := 0
	for entry: Variant in data:
		if not (entry is Dictionary):
			continue
		var def := _convert_ei_faction(entry, mod_id)
		if def != null:
			EILibrary.register_mod_faction(def, mod_id)
			count += 1
	return count


## Loads arena_maps.json (array of IAMapDef JSON) and registers each with IAMapLibrary. Returns the
## count registered. The map id is prefixed "mod_<mod_id>_" so packs never collide with the built-ins.
func _load_mod_arena_maps(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "arena_maps.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	if data.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "arena_maps.json exceeds 128 definitions")
		return 0
	var staged: Array[IAMapDef] = []
	for entry: Variant in data:
		if not (entry is Dictionary):
			_content_error(mod_id, "arena_maps.json entries must be dictionaries")
			return 0
		var def := _convert_arena_map(entry, mod_id)
		if def == null: return 0
		staged.append(def)
	for def: IAMapDef in staged: IAMapLibrary.register_mod_map(def, mod_id)
	return staged.size()


## Loads brawl_stages.json (array of IBStageDef JSON) and registers each with IBStageLibrary. Returns the
## count registered. The stage id is prefixed "mod_<mod_id>_" so packs never collide with the built-ins.
func _load_mod_brawl_stages(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "brawl_stages.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	if data.size() > ContentValidation.MAX_ENTRIES:
		_content_error(mod_id, "brawl_stages.json exceeds 128 definitions")
		return 0
	var staged: Array[IBStageDef] = []
	for entry: Variant in data:
		if not (entry is Dictionary):
			_content_error(mod_id, "brawl_stages.json entries must be dictionaries")
			return 0
		var def := _convert_brawl_stage(entry, mod_id)
		if def == null: return 0
		staged.append(def)
	for def: IBStageDef in staged: IBStageLibrary.register_mod_stage(def, mod_id)
	return staged.size()


## Loads ammo.json (array of AmmoDefinition JSON) and registers each with AmmoRegistry. Returns the
## count registered. The ammo id is prefixed "mod_<mod_id>_" so packs never collide with core ammo.
func _load_mod_ammo(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "ammo.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	var count := 0
	for entry: Variant in data:
		if not (entry is Dictionary):
			continue
		var def := _convert_ammo(entry, mod_id)
		if def != null:
			AmmoRegistry.register_mod_ammo(def, mod_id)
			count += 1
	return count


## Loads ships.json (array of ShipBlueprint JSON) and registers each with ShipRegistry.
func _load_mod_ship_blueprints(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "ships.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	var count := 0
	for entry: Variant in data:
		if not (entry is Dictionary):
			continue
		var def := _convert_ship_blueprint(entry, mod_id)
		if def != null:
			ShipRegistry.register_mod_blueprint(def, mod_id)
			count += 1
	return count


## Loads weapon_blueprints.json (array of WeaponBlueprint JSON) and registers each with WeaponBlueprintRegistry.
func _load_mod_weapon_blueprints(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "weapon_blueprints.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	var count := 0
	for entry: Variant in data:
		if not (entry is Dictionary):
			continue
		var def := _convert_weapon_blueprint(entry, mod_id)
		if def != null:
			WeaponBlueprintRegistry.register_mod_blueprint(def, mod_id)
			count += 1
	return count


## Loads weapon_components.json (array of WeaponComponent JSON) and registers each with WeaponComponentRegistry.
func _load_mod_weapon_components(mod_path: String, mod_id: String) -> int:
	var p := mod_path + "weapon_components.json"
	if not FileAccess.file_exists(p):
		return 0
	var data: Variant = _read_json_file(p)
	if not (data is Array):
		return 0
	var count := 0
	for entry: Variant in data:
		if not (entry is Dictionary):
			continue
		var def := _convert_weapon_component(entry, mod_id)
		if def != null:
			WeaponComponentRegistry.register_mod_component(def, mod_id)
			count += 1
	return count


## Rarity tier from a JSON value that may be a name ("COMMON") or an int (0-3).
func _rarity_from_json(value: Variant) -> int:
	if value is String:
		return RARITY_MAP.get(value, Constants.Rarity.COMMON)
	return int(value)


## Resource-kind int from a JSON cost key, which may be a name ("WOOD") or an int string ("1").
func _ei_resource_kind(key: Variant) -> int:
	var s := String(key)
	if EI_RESOURCE_MAP.has(s):
		return int(EI_RESOURCE_MAP[s])
	return int(s) if s.is_valid_int() else 0


## Parses a JSON cost dict ({"WOOD": 100, "STONE": 50} or {"1": 100}) to {ResourceKind int → amount}.
func _ei_cost_from_json(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if raw is Dictionary:
		for k: Variant in raw:
			out[_ei_resource_kind(k)] = int(raw[k])
	return out


func _convert_td_level(data: Dictionary, mod_id: String) -> TDMapDef:
	if not _raw_valid("td_level", data, mod_id): return null
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: TD level missing 'id' in mod '%s'" % mod_id)
		return null
	var def := TDMapDef.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.tier = _rarity_from_json(data.get("tier", "COMMON"))
	def.cols = int(data.get("cols", 14))
	def.rows = int(data.get("rows", 9))

	var path: Array[Vector2i] = []
	for cell: Variant in data.get("path", []):
		if cell is Array and cell.size() >= 2:
			path.append(Vector2i(int(cell[0]), int(cell[1])))
	def.path = path

	def.base_hp = int(data.get("base_hp", 20))
	def.start_essence = int(data.get("start_essence", Constants.TD_START_ESSENCE))

	var waves: Array[Dictionary] = []
	for w: Variant in data.get("waves", []):
		if not (w is Dictionary):
			continue
		var wave: Dictionary = {
			"rarity": _rarity_from_json(w.get("rarity", "COMMON")),
			"count": int(w.get("count", 1)),
			"hp_mult": float(w.get("hp_mult", 1.0)),
			"interval": float(w.get("interval", 1.0)),
		}
		if w.has("boss"):
			wave["boss"] = bool(w["boss"])
		if w.has("reward"):
			wave["reward"] = int(w["reward"])
		if w.has("speed_mult"): wave.speed_mult = float(w.speed_mult)
		if w.has("groups"):
			var groups: Array[Dictionary] = []
			for group: Dictionary in w.groups:
				groups.append({"rarity": _rarity_from_json(group.get("rarity", "COMMON")), "count": int(group.get("count", 1)), "boss": bool(group.get("boss", false)), "speed": float(group.get("speed", 1.0 if group.get("boss", false) else 1.7))})
			wave.groups = groups
		waves.append(wave)
	def.waves = waves
	var validator: GDScript = load("res://icons_td/scripts/util/td_map_validation.gd") as GDScript
	var issues: Array[String] = validator.errors(def)
	if not issues.is_empty():
		_content_error(mod_id, "TD map %s: %s" % [def.id, "; ".join(issues)])
		return null
	return def


func _convert_ei_building(data: Dictionary, mod_id: String) -> EIBuildingDef:
	if not _raw_valid("ei_building", data, mod_id): return null
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: EI building missing 'id' in mod '%s'" % mod_id)
		return null
	var def := EIBuildingDef.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.cost = _ei_cost_from_json(data.get("cost", {}))
	def.build_cost = float(data.get("build_cost", 20.0))
	def.footprint = float(data.get("footprint", 2.0))
	def.hp = int(data.get("hp", 400))
	def.model_shape = int(data.get("model_shape", 2))
	def.model_height = float(data.get("model_height", 0.0))
	def.pop_provided = int(data.get("pop_provided", 0))
	def.max_level = int(data.get("max_level", 1))
	return def if _definition_valid("ei_building", def, mod_id) else null


func _convert_ei_ship(data: Dictionary, mod_id: String) -> EIShipDef:
	if not _raw_valid("ei_ship", data, mod_id): return null
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: EI ship missing 'id' in mod '%s'" % mod_id)
		return null
	var def := EIShipDef.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.cost = _ei_cost_from_json(data.get("cost", {}))
	def.build_time = float(data.get("build_time", 12.0))
	def.pop_cost = int(data.get("pop_cost", 2))
	def.hp = int(data.get("hp", 200))
	def.garrison_capacity = int(data.get("garrison_capacity", 3))
	def.attack_range = float(data.get("attack_range", 11.0))
	def.projectile_damage = int(data.get("projectile_damage", 8))
	def.fire_window = float(data.get("fire_window", 2.0))
	def.move_speed = float(data.get("move_speed", 5.0))
	def.model_shape = int(data.get("model_shape", 2))
	def.model_height = float(data.get("model_height", 0.7))
	def.model_radius = float(data.get("model_radius", 0.9))
	def.length_scale = float(data.get("length_scale", 1.7))
	return def if _definition_valid("ei_ship", def, mod_id) else null


func _convert_ei_faction(data: Dictionary, mod_id: String) -> EIFactionDef:
	if not _raw_valid("ei_faction", data, mod_id): return null
	var def := EIFactionDef.new()
	var raw_faction: Variant = data.get("faction", "")
	if raw_faction is String:
		def.faction = GUILD_MAP.get(raw_faction, Constants.GuildFaction.IMPERIAL_LEGION)
	else:
		def.faction = int(raw_faction)
	def.display_name = str(data.get("display_name", ""))
	def.fill_color = _color_from_json(data.get("fill_color", null), Color(0.5, 0.5, 0.55))
	def.secondary_color = _color_from_json(data.get("secondary_color", null), Color(0.7, 0.7, 0.72))
	def.edge_color = _color_from_json(data.get("edge_color", null), Color(0.1, 0.1, 0.12))
	def.art_code = str(data.get("art_code", "IL"))
	if data.get("building_names", null) is Dictionary:
		def.building_names = (data["building_names"] as Dictionary).duplicate()
	return def


func _convert_arena_map(data: Dictionary, mod_id: String) -> IAMapDef:
	if not _raw_valid("arena_map", data, mod_id): return null
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: Arena map missing 'id' in mod '%s'" % mod_id)
		return null
	var def := IAMapDef.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.ground_size = _vector2_from_json(data.get("ground_size", null), Vector2(60.0, 60.0))
	def.ground_color = _color_from_json(data.get("ground_color", null), Color(0.30, 0.34, 0.28))

	# obstacles: [{"pos": [x,y,z], "size": [x,y,z]}, ...]
	var obstacles: Array[Dictionary] = []
	for o: Variant in data.get("obstacles", []):
		if not (o is Dictionary):
			continue
		obstacles.append({
			"pos": _vector3_from_json(o.get("pos", null), Vector3.ZERO),
			"size": _vector3_from_json(o.get("size", null), Vector3.ONE),
		})
	def.obstacles = obstacles

	def.spawns = _vector3_array_from_json(data.get("spawns", []))
	def.command_posts = _vector3_array_from_json(data.get("command_posts", []))
	def.weapon_pickups = _vector3_array_from_json(data.get("weapon_pickups", []))
	def.flags = _vector3_array_from_json(data.get("flags", []))
	def.default_mode = StringName(str(data.get("default_mode", "deathmatch")))
	return def if _definition_valid("arena_map", def, mod_id) else null


func _convert_brawl_stage(data: Dictionary, mod_id: String) -> IBStageDef:
	if not _raw_valid("brawl_stage", data, mod_id): return null
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: Brawl stage missing 'id' in mod '%s'" % mod_id)
		return null
	var def := IBStageDef.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))

	# platforms: [[center_x, center_y, half_width, half_height], ...]
	var platforms: Array[Vector4] = []
	for pl: Variant in data.get("platforms", []):
		if pl is Array and pl.size() >= 4:
			platforms.append(Vector4(float(pl[0]), float(pl[1]), float(pl[2]), float(pl[3])))
	def.platforms = platforms

	# pass_through: parallel array of bools (defaults to all-solid when absent/short).
	var pass_through: Array[bool] = []
	for b: Variant in data.get("pass_through", []):
		pass_through.append(bool(b))
	while pass_through.size() < platforms.size(): pass_through.append(false)
	def.pass_through = pass_through

	def.blast_min = _vector2_from_json(data.get("blast_min", null), Vector2(-26.0, -16.0))
	def.blast_max = _vector2_from_json(data.get("blast_max", null), Vector2(26.0, 20.0))
	def.respawn_center = _vector2_from_json(data.get("respawn_center", null), Vector2(0.0, 12.0))
	return def if _definition_valid("brawl_stage", def, mod_id) else null


func _convert_ammo(data: Dictionary, mod_id: String) -> AmmoDefinition:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: Ammo missing 'id' in mod '%s'" % mod_id)
		return null
	var def := AmmoDefinition.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.ammo_family = StringName(str(data.get("ammo_family", "")))
	# item_id defaults to the ammo's own (prefixed) id — the inventory stack it consumes.
	var raw_item: String = str(data.get("item_id", "")).strip_edges()
	def.item_id = StringName("mod_%s_%s" % [mod_id, raw_item]) if raw_item != "" else def.id
	def.fouls_rifling = bool(data.get("fouls_rifling", false))
	def.base_magnitude = int(data.get("base_magnitude", 0))
	def.slash_pct = int(data.get("slash_pct", 0))
	def.pierce_pct = int(data.get("pierce_pct", 0))
	def.chop_pct = int(data.get("chop_pct", 0))
	def.blunt_pct = int(data.get("blunt_pct", 0))
	def.silver = bool(data.get("silver", false))
	def.vs_undead_mult = float(data.get("vs_undead_mult", 1.0))
	def.vs_living_mult = float(data.get("vs_living_mult", 1.0))
	def.burn_per_tick = float(data.get("burn_per_tick", 0.0))
	def.explode_radius = float(data.get("explode_radius", 0.0))
	def.explode_edge_falloff = float(data.get("explode_edge_falloff", 0.3))
	def.credit_cost = int(data.get("credit_cost", 0))
	def.recovery_chance = float(data.get("recovery_chance", 0.0))
	return def


func _convert_ship_blueprint(data: Dictionary, mod_id: String) -> ShipBlueprint:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: Ship blueprint missing 'id' in mod '%s'" % mod_id)
		return null
	var def := ShipBlueprint.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.hull_id = StringName(str(data.get("hull_id", "")))
	# parts: socket_id(String) -> part_id(String). Referenced ids pass through as authored.
	if data.get("parts", null) is Dictionary:
		def.parts = (data["parts"] as Dictionary).duplicate()
	def.tint_hull = bool(data.get("tint_hull", false))
	def.hull_color = _color_from_json(data.get("hull_color", null), Color(0.46, 0.33, 0.20))
	def.sail_color = _color_from_json(data.get("sail_color", null), Color(0.93, 0.90, 0.82))
	return def


func _convert_weapon_blueprint(data: Dictionary, mod_id: String) -> WeaponBlueprint:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: Weapon blueprint missing 'id' in mod '%s'" % mod_id)
		return null
	var def := WeaponBlueprint.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.weapon_type = StringName(str(data.get("weapon_type", "")))
	def.slot = int(data.get("slot", 0))
	def.attach = StringName(str(data.get("attach", "RightHand")))
	# components: class(String) -> component_id(String). Referenced ids pass through as authored.
	if data.get("components", null) is Dictionary:
		def.components = (data["components"] as Dictionary).duplicate()
	def.model_height = float(data.get("model_height", 0.8))
	def.model_pos = _vector3_from_json(data.get("model_pos", null), Vector3.ZERO)
	def.model_scale = float(data.get("model_scale", 1.0))
	def.attack_bonus = int(data.get("attack_bonus", 0))
	def.defense_bonus = int(data.get("defense_bonus", 0))
	return def


func _convert_weapon_component(data: Dictionary, mod_id: String) -> WeaponComponent:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("ModLoader: Weapon component missing 'id' in mod '%s'" % mod_id)
		return null
	var def := WeaponComponent.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.component_class = StringName(str(data.get("component_class", "")))
	var families: Array[StringName] = []
	for f: Variant in data.get("weapon_families", []):
		families.append(StringName(str(f)))
	def.weapon_families = families
	def.mesh_path = str(data.get("mesh_path", ""))
	def.procedural = StringName(str(data.get("procedural", "")))
	if data.get("material_maps", null) is Dictionary:
		def.material_maps = (data["material_maps"] as Dictionary).duplicate()
	def.offense = int(data.get("offense", 0))
	def.defense = int(data.get("defense", 0))
	def.speed = int(data.get("speed", 0))
	def.reach = int(data.get("reach", 0))
	def.durability = int(data.get("durability", 0))
	def.crit = int(data.get("crit", 0))
	def.weight = int(data.get("weight", 0))
	def.balance = int(data.get("balance", 0))
	def.slash_pct = int(data.get("slash_pct", 0))
	def.pierce_pct = int(data.get("pierce_pct", 0))
	def.chop_pct = int(data.get("chop_pct", 0))
	def.blunt_pct = int(data.get("blunt_pct", 0))
	def.composition = StringName(str(data.get("composition", "")))
	def.dmg_mult = float(data.get("dmg_mult", 1.0))
	def.crit_bonus = int(data.get("crit_bonus", 0))
	def.vs_living_mult = float(data.get("vs_living_mult", 1.0))
	def.vs_undead_mult = float(data.get("vs_undead_mult", 1.0))
	def.range_bonus = int(data.get("range_bonus", 0))
	def.reload_mod = int(data.get("reload_mod", 0))
	def.accuracy = int(data.get("accuracy", 0))
	def.spread = int(data.get("spread", 0))
	def.fit_scale = float(data.get("fit_scale", 1.0))
	return def


## A Color from a JSON value: a hex string ("#RRGGBB"), an [r,g,b(,a)] array (0-1), or `fallback`.
func _color_from_json(value: Variant, fallback: Color) -> Color:
	if value is String and value != "":
		return Color(value)
	if value is Array and value.size() >= 3:
		var a: float = float(value[3]) if value.size() >= 4 else 1.0
		return Color(float(value[0]), float(value[1]), float(value[2]), a)
	return fallback


## A Vector3 from a JSON [x,y,z] array, or `fallback` when absent/malformed.
func _vector3_from_json(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


## A Vector2 from a JSON [x,y] array, or `fallback` when absent/malformed.
func _vector2_from_json(value: Variant, fallback: Vector2) -> Vector2:
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return fallback


## A typed Array[Vector3] from a JSON array of [x,y,z] arrays (malformed entries skipped).
func _vector3_array_from_json(value: Variant) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if value is Array:
		for v: Variant in value:
			if v is Array and v.size() >= 3:
				out.append(Vector3(float(v[0]), float(v[1]), float(v[2])))
	return out

# ---------------------------------------------------------------------------
# Card conversion
# ---------------------------------------------------------------------------

func _convert_mod_card(json_data: Dictionary, mod_id: String) -> CardDefinition:
	if not _raw_valid("card", json_data, mod_id): return null
	if not CustomCardCodec.validate_authored_json(json_data).is_empty(): return null
	var raw_id: String = json_data.get("id", "")
	if raw_id == "":
		push_warning("ModLoader: Card missing 'id' field in mod '%s'" % mod_id)
		return null

	var card := CardDefinition.new()
	CustomCardCodec.apply_card_metadata(card, json_data)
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
			# Retired ids (Constants.KEYWORD_ALIASES) load under their replacement.
			var canon: StringName = Constants.canonical_keyword(kw_name)
			if canon not in card.keywords:
				card.keywords.append(canon)
		else:
			push_warning("ModLoader: Unknown keyword '%s' on card '%s' in mod '%s'" % [kw, raw_id, mod_id])

	# Abilities
	if json_data.has("attack_ability") and json_data["attack_ability"] is Dictionary:
		card.attack_ability = _convert_ability(json_data["attack_ability"])
	if json_data.has("defense_ability") and json_data["defense_ability"] is Dictionary:
		card.defense_ability = _convert_ability(json_data["defense_ability"])
	# "class_ability" is the pre-rename key — still read so mods (and custom cards already saved to
	# user://) authored before the PASSIVE rename keep loading. New writers emit "passive_ability".
	if json_data.has("passive_ability") and json_data["passive_ability"] is Dictionary:
		card.passive_ability = _convert_ability(json_data["passive_ability"])
	elif json_data.has("class_ability") and json_data["class_ability"] is Dictionary:
		card.passive_ability = _convert_ability(json_data["class_ability"])
	if json_data.has("gear_ability") and json_data["gear_ability"] is Dictionary:
		card.gear_ability = _convert_ability(json_data["gear_ability"])
	if json_data.has("special_ability") and json_data["special_ability"] is Dictionary:
		card.special_ability = _convert_ability(json_data["special_ability"])

	card.creature_tag = StringName(str(json_data.get("creature_tag", "mod_%s_%s" % [mod_id, raw_id])))

	# Authored crop framing — only build an ArtFocus when the block is present.
	# Omitted/null leaves card.art_focus null (centered identity crop).
	if json_data.has("art_focus") and json_data["art_focus"] is Dictionary:
		card.art_focus = _convert_art_focus(json_data["art_focus"])

	# Optional 3D representation (consumed by Empire Icon and any future 3D layer via
	# UnitModelFactory). model_shape picks the placeholder primitive; model_scene names a res:// GLB /
	# PackedScene to load instead. Both are additive — omitted leaves the card on its primitive default.
	card.model_shape = int(json_data.get("model_shape", 0))
	var model_scene_path: String = json_data.get("model_scene", "")
	if BuildProfile.has_3d() and model_scene_path != "" and ResourceLoader.exists(model_scene_path):
		card.model_scene = load(model_scene_path) as PackedScene
	# A saved-character mapping (Card3D "My Characters") — built at render time by UnitModelFactory's
	# character seam from this id; takes precedence over model_scene. Omitted == no character.
	var model_character: String = json_data.get("model_character_id", "")
	if model_character != "":
		card.model_character_id = StringName(model_character)

	var payload := ModRegistry.fire(&"card_loaded", {"api_version": 1, "mod_id": mod_id, "card_id": str(card.id),
		"stats": {"hp": card.hp, "attack": card.attack, "defense": card.defense, "speed": card.speed}})
	card.hp = int(payload.stats.hp)
	card.attack = int(payload.stats.attack)
	card.defense = int(payload.stats.defense)
	card.speed = int(payload.stats.speed)
	return card


## Accepts a projectile_shape from mod JSON as either a name ("BALL") or a raw int, clamped to the
## valid ProjectileShape.Kind range. Unknown values fall back to Auto (0).
func _parse_projectile_shape(raw: Variant) -> int:
	if raw is String or raw is StringName:
		return PROJECTILE_SHAPE_MAP.get(String(raw).to_upper(), 0)
	var v: int = int(raw)
	return v if v >= 0 and v <= 6 else 0


func _convert_art_focus(json_focus: Dictionary) -> ArtFocus:
	var focus := ArtFocus.new()
	var fp: Variant = json_focus.get("focal_point", [0.5, 0.5])
	if fp is Array and fp.size() >= 2:
		focus.focal_point = Vector2(float(fp[0]), float(fp[1]))
	focus.zoom = float(json_focus.get("zoom", 1.0))
	return focus


func _convert_ability(json_ability: Dictionary) -> CardAbility:
	var ability := CardAbility.new()
	ability.set_meta("editor_source_json", json_ability.duplicate(true))
	ability.overheals = bool(json_ability.get("overheals", false))
	ability.ability_name = json_ability.get("name", "")
	ability.description = json_ability.get("description", "")
	ability.keyword = Constants.canonical_keyword(StringName(json_ability.get("keyword", "")))
	ability.damage_modifier = json_ability.get("damage_modifier", 0)
	ability.shield_modifier = json_ability.get("shield_modifier", 0)
	ability.speed_modifier = json_ability.get("speed_modifier", 0)
	ability.health_modifier = json_ability.get("health_modifier", 0)
	ability.attack_type = ATTACK_TYPE_MAP.get(json_ability.get("attack_type", "MELEE"), Constants.AttackType.MELEE)
	ability.element = ELEMENT_MAP.get(json_ability.get("element", "PHYSICAL"), Constants.ElementType.PHYSICAL)
	ability.use_proc_standard = bool(json_ability.get("use_proc_standard", true))
	ability.elemental_chance_bonus = int(json_ability.get("elemental_chance_bonus", 0))
	ability.elemental_stack_immunity = bool(json_ability.get("elemental_stack_immunity", false))
	ability.elemental_chance = json_ability.get("elemental_chance", 0)
	ability.stack_count = json_ability.get("stack_count", 1)
	# Unified projectile VFX (cosmetic). Shape may be a name ("BALL") or a raw int; default Auto (0).
	ability.damage_pattern = clampi(int(json_ability.get("damage_pattern", 0)), 0, 3)
	ability.area_radius = clampi(int(json_ability.get("area_radius", 1)), 1, 8)
	ability.sweep_distance = clampi(int(json_ability.get("sweep_distance", 2)), 0, 8)
	ability.sweep_decay = clampi(int(json_ability.get("sweep_decay", 0)), 0, 99)
	ability.fan_width = clampi(int(json_ability.get("fan_width", 3)), 1, 9)
	ability.fan_width = 1 + 2 * int((ability.fan_width - 1) / 2)
	ability.projectile_shape = _parse_projectile_shape(json_ability.get("projectile_shape", 0))
	ability.vfx_scale = float(json_ability.get("vfx_scale", 1.0))
	ability.tracer_particle_id = StringName(str(json_ability.get("tracer_particle_id", "")))
	ability.impact_particle_id = StringName(str(json_ability.get("impact_particle_id", "")))
	ability.sound_effect_id = StringName(str(json_ability.get("sound_effect_id", "")))
	ability.cast_sound_id = StringName(str(json_ability.get("cast_sound_id", "")))
	ability.spawn_sound_id = StringName(str(json_ability.get("spawn_sound_id", "")))
	preload("res://shared/vfx/beam_parameters.gd").apply(ability,json_ability)
	# Standardized keyword parameter (0-100 / a count). The legacy 0.0-1.0 float keys are still
	# accepted from mod JSON and folded into keyword_value here — CardAbility no longer has fields
	# for them — so a mod authored before the parameter existed keeps its numbers.
	ability.keyword_value = int(json_ability.get("keyword_value", -1))
	if ability.keyword_value < 0:
		for legacy_key: String in ["dodge_chance", "stun_chance", "resist_percent"]:
			if json_ability.has(legacy_key):
				ability.keyword_value = int(round(float(json_ability[legacy_key]) * 100.0))
				break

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
		if not dir.current_is_dir() and (filename.ends_with(".png") or filename.ends_with(".jpg") or filename.ends_with(".jpeg")):
			var card_id_raw := filename.get_basename()
			var full_id := StringName("mod_%s_%s" % [mod_id, card_id_raw])

			if not CardDatabase.can_register_mod_card(full_id, mod_id) or (_mod_art_owners.has(full_id) and _mod_art_owners[full_id] != mod_id):
				_content_error(mod_id, "Artwork identity belongs to another pack: " + str(full_id))
				filename = dir.get_next()
				continue
			_mod_art_owners[full_id] = mod_id
			_mod_art_paths[full_id] = art_path.path_join(filename)
		filename = dir.get_next()
	dir.list_dir_end()


func get_mod_art_path(card_id: StringName) -> String:
	return str(_mod_art_paths.get(card_id, ""))

func get_mod_art_reference(card_id: StringName) -> Dictionary:
	if _mod_textures.has(card_id):
		return {"texture": _mod_textures[card_id]}
	var path := get_mod_art_path(card_id)
	return {"path": path} if not path.is_empty() else {}

func get_mod_runtime_textures() -> Dictionary:
	return _mod_textures.duplicate()

func get_mod_art_paths() -> Dictionary:
	return _mod_art_paths.duplicate()

func get_mod_texture(card_id: StringName) -> Texture2D:
	if _mod_textures.has(card_id):
		return _mod_textures[card_id]
	var path := get_mod_art_path(card_id)
	return ArtworkService.shared().load_now({"path": path}) as Texture2D if not path.is_empty() else null

## Legacy enumeration remains available to callers explicitly requesting textures. Asset discovery
## uses get_mod_art_paths instead, and therefore does not load a pack's entire image catalogue.
func get_mod_textures() -> Dictionary:
	var textures := _mod_textures.duplicate()
	for id: StringName in _mod_art_paths:
		textures[id] = get_mod_texture(id)
	return textures

# ---------------------------------------------------------------------------
# Enable / disable mods
# ---------------------------------------------------------------------------

## Whether a listed mod is currently enabled (its content registered). Unknown ids read false.
func is_mod_enabled(mod_id: String) -> bool:
	var mod: Variant = _get_mod_by_id(mod_id)
	return mod != null and bool(mod.get("enabled", true))


## Live-toggles a mod on or off — the DevTools pattern: no-op guard, mutate, persist, signal.
## Disabling unregisters the mod's content from every registry but keeps its list entry (so the
## Mods screens still show the row, now OFF). Enabling re-loads the mod's content from disk.
## Works for bundled res:// packs too — the flag lives in user://settings/mods.json, not in the
## mod's folder, so nothing on disk moves.
func set_mod_enabled(mod_id: String, enabled: bool) -> void:
	var mod: Variant = _get_mod_by_id(mod_id)
	if mod == null:
		return
	if bool(mod.get("enabled", true)) == enabled:
		return
	if enabled:
		_disabled_ids.erase(mod_id)
		# Drop the stub entry, then _load_mod re-registers the content and appends a fresh
		# enabled entry, which is moved back to the stub's position so the list order is stable.
		var idx: int = _loaded_mods.find(mod)
		_loaded_mods.remove_at(idx)
		_load_mod(String(mod.get("path", "")), mod_id, bool(mod.get("builtin", false)))
		var fresh: Variant = _get_mod_by_id(mod_id)
		if fresh != null:
			_loaded_mods.erase(fresh)
			_loaded_mods.insert(idx, fresh)
	else:
		_disabled_ids[mod_id] = true
		_unregister_mod_content(mod_id)
		mod["enabled"] = false
	content_revision += 1
	_reconcile_hierarchy()
	_save_mod_prefs()
	mod_enabled_changed.emit(StringName(mod_id), is_mod_enabled(mod_id))


## Reconcile only declared children. Effective dependency state never changes user prefs.
func _reconcile_hierarchy() -> void:
	for mod: Dictionary in _loaded_mods.duplicate():
		if mod.get("extension", {}).get("kind") != "tuning": continue
		var dependency := Hierarchy.dependency_error(mod, _loaded_mods)
		if not dependency.is_empty() and bool(mod.get("enabled", false)):
			_unregister_mod_content(str(mod.mod_id))
			mod.enabled = false
			mod["dependency_error"] = dependency
			mod_enabled_changed.emit(StringName(mod.mod_id), false)
		elif dependency.is_empty() and not bool(mod.get("enabled", false)) and not _disabled_ids.has(str(mod.mod_id)) and not mod.get("content_rejected", false):
			_loaded_mods.erase(mod)
			_load_mod(str(mod.path), str(mod.mod_id), bool(mod.builtin))
			mod_enabled_changed.emit(StringName(mod.mod_id), is_mod_enabled(str(mod.mod_id)))


## Unregisters one mod's content from every registry (cards, characters, outfits, layer
## libraries, weapon registries, art, hooks) WITHOUT touching its _loaded_mods entry. Shared by
## unregister_mod (which also drops the entry) and set_mod_enabled (which keeps it, flagged off).
func _unregister_mod_content(mod_id: String) -> void:
	CardDatabase.unregister_mod_cards(mod_id)
	CharacterRegistry.unregister_mod(mod_id)
	OutfitRegistry.unregister_mod(mod_id)
	OutfitItemRegistry.unregister_mod(mod_id)
	CosmeticsCatalog.unregister_mod_cosmetics(mod_id)
	ClothingPaletteRegistry.unregister_mod(mod_id)
	TDLevelLibrary.unregister_mod(mod_id)
	EILibrary.unregister_mod(mod_id)
	IAMapLibrary.unregister_mod(mod_id)
	IBStageLibrary.unregister_mod(mod_id)
	TDSpecialCatalog.unregister_mod(StringName(mod_id))
	IBMoveLibrary.unregister_mod(StringName(mod_id))
	AmmoRegistry.unregister_mod(mod_id)
	ShipRegistry.unregister_mod(mod_id)
	WeaponBlueprintRegistry.unregister_mod(mod_id)
	WeaponComponentRegistry.unregister_mod(mod_id)
	_remove_mod_textures(mod_id)
	ModRegistry.unregister_mod(StringName(mod_id))
	AssetCatalog.invalidate()


func unregister_mod(mod_id: String) -> void:
	_unregister_mod_content(mod_id)
	_loaded_mods = _loaded_mods.filter(func(m: Dictionary) -> bool: return m.mod_id != mod_id)
	content_revision += 1
	_reconcile_hierarchy()
	mod_list_changed.emit()


## Re-reads ONE pack from disk after something wrote into it (an editor's Save Mod), and tells the
## rest of the game.
##
## **The emit is the point.** Every editor used to do `unregister_mod()` + `_load_mod()` by hand —
## reaching a private method from outside, and, more importantly, emitting NOTHING. So a card saved
## into a pack was registered in CardDatabase but no open screen ever heard about it: the shop kept
## its stale catalogue and never rebuilt its Source row, which is why a pack's filter button did not
## appear until the game was restarted. `mods_loaded` is what CardBrowserController listens to, so
## routing single-pack reloads through here makes a save show up immediately.
##
## `path` may be omitted for a pack already in the list; it is required for a pack being registered
## for the first time (a fresh custom-content folder).
func reload_mod(mod_id: String, path: String = "") -> void:
	var resolved: String = path
	if resolved == "":
		var existing: Variant = _get_mod_by_id(mod_id)
		resolved = str(existing.get("path", "")) if existing != null else ""
	if resolved == "":
		push_warning("ModLoader.reload_mod: no path known for '%s'" % mod_id)
		return
	var builtin: bool = false
	var prior: Variant = _get_mod_by_id(mod_id)
	if prior != null:
		builtin = bool(prior.get("builtin", false))
	unregister_mod(mod_id)
	_load_mod(resolved, mod_id, builtin)
	content_revision += 1
	_reconcile_hierarchy()
	AssetCatalog.invalidate()
	mods_loaded.emit()

# ---------------------------------------------------------------------------
# Authoring: create / delete a modpack
# ---------------------------------------------------------------------------

## Characters a mod_id may contain. Anything else in a player-typed name is folded away, because the
## id becomes a DIRECTORY NAME and an id prefix on every content id the pack ships
## (`mod_<mod_id>_<thing>`), so a stray slash or space would break both.
const MOD_ID_ALLOWED: String = "abcdefghijklmnopqrstuvwxyz0123456789_"

## Turns a display name into a legal, collision-free mod_id: lowercased, non-alphanumerics folded to
## underscores, runs collapsed, trimmed. Returns "" when nothing legal survives (e.g. a name that was
## only punctuation), which callers must treat as "reject this name".
static func slugify_mod_id(display_name: String) -> String:
	var out: String = ""
	for ch: String in display_name.strip_edges().to_lower():
		out += ch if MOD_ID_ALLOWED.contains(ch) else "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	return out.strip_edges().lstrip("_").rstrip("_")


## Whether a pack with this id already exists on disk or in the loaded list.
func mod_id_taken(mod_id: String) -> bool:
	if mod_id == "" or mod_id == CUSTOM_MOD_ID:
		return true
	if _get_mod_by_id(mod_id) != null:
		return true
	return DirAccess.dir_exists_absolute(MODS_DIR + mod_id)


## Creates an empty user modpack at user://mods/<mod_id>/ with a valid mod.json, loads it, and
## reports it. Returns the mod_id on success or "" on failure (illegal or taken name, or the
## directory/manifest could not be written).
##
## The manifest carries only KNOWN_MANIFEST_KEYS — the editors' older `_custom_cards` manifests
## carry extras and log "Unknown mod.json key" on every load; a pack created here does not.
## `games` is left empty, which means "targets every mini-game", so the pack shows on every Mods
## screen until its author narrows it.
func create_modpack(display_name: String, scope: StringName = &"", kind: String = "tuning") -> String:
	var mod_id: String = slugify_mod_id(display_name)
	if mod_id == "" or mod_id_taken(mod_id):
		return ""
	var path: String = MODS_DIR + mod_id + "/"
	var manifest: Dictionary = {
		"mod_id": mod_id,
		"name": display_name.strip_edges(),
		"author": "Player",
		"version": "1.0.0",
		"games": [],
	}
	if scope != &"":
		manifest["extension"] = {"version": 1, "kind": kind, "parent": str(scope)}
		manifest.games = [str(scope)]
		if not Hierarchy.errors(manifest).is_empty(): return ""
	if not Hierarchy.dependency_error(manifest, _loaded_mods).is_empty(): return ""
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		push_warning("ModLoader: could not create modpack directory '%s'" % path)
		return ""
	DirAccess.make_dir_recursive_absolute(path + "art/")
	var file: FileAccess = FileAccess.open(path + "mod.json", FileAccess.WRITE)
	if file == null:
		push_warning("ModLoader: could not write mod.json for '%s'" % mod_id)
		return ""
	file.store_string(JSON.stringify(manifest, "\t"))
	file.close()
	_load_mod(path, mod_id, false)
	AssetCatalog.invalidate()
	mod_list_changed.emit()
	return mod_id


## Deletes a USER modpack: unregisters its content and removes its folder from disk. Refuses builtin
## (res://) packs — those ship inside the binary and cannot be removed — and refuses the per-profile
## custom-content pack, which the editors own and recreate. Returns true when the folder is gone.
func delete_modpack(mod_id: String) -> bool:
	var mod: Variant = _get_mod_by_id(mod_id)
	if mod_id == CUSTOM_MOD_ID:
		push_warning("ModLoader: refusing to delete the profile custom-content pack")
		return false
	if mod != null and bool(mod.get("builtin", false)):
		push_warning("ModLoader: '%s' is a bundled pack and cannot be deleted" % mod_id)
		return false
	var path: String = String(mod.get("path", "")) if mod != null else MODS_DIR + mod_id + "/"
	if not path.begins_with(MODS_DIR):
		push_warning("ModLoader: '%s' lives outside %s; refusing to delete" % [mod_id, MODS_DIR])
		return false
	unregister_mod(mod_id)
	_disabled_ids.erase(mod_id)
	_save_mod_prefs()
	if not _delete_dir_recursive(path):
		push_warning("ModLoader: could not fully remove '%s'" % path)
		return false
	AssetCatalog.invalidate()
	mod_list_changed.emit()
	return true


## Every user modpack that can be a SAVE TARGET, newest-listed-last: `{mod_id, name, path}`. Builtin
## res:// packs are excluded — res:// is read-only in an exported build, so offering one as a save
## destination would be offering a write that cannot happen.
func get_writable_modpacks(scope: StringName = &"") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mod: Dictionary in _loaded_mods:
		if not Hierarchy.visible_in(mod, scope): continue
		if bool(mod.get("builtin", false)):
			continue
		if str(mod.get("mod_id", "")) == CUSTOM_MOD_ID:
			continue
		out.append({
			"mod_id": str(mod.get("mod_id", "")),
			"name": str(mod.get("name", mod.get("mod_id", "Mod"))),
			"path": str(mod.get("path", "")),
		})
	return out


## Removes `path` and everything under it. DirAccess has no recursive delete, so this walks the tree
## depth-first; a failure at any level is reported rather than silently leaving a half-deleted pack.
func _delete_dir_recursive(path: String) -> bool:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return not DirAccess.dir_exists_absolute(path)
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	var ok: bool = true
	while entry != "":
		if entry != "." and entry != "..":
			var child: String = path.path_join(entry)
			if dir.current_is_dir():
				ok = _delete_dir_recursive(child + "/") and ok
			else:
				ok = DirAccess.remove_absolute(child) == OK and ok
		entry = dir.get_next()
	dir.list_dir_end()
	return DirAccess.remove_absolute(path) == OK and ok

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _get_mod_by_id(mod_id: String) -> Variant:
	for mod in _loaded_mods:
		if mod.mod_id == mod_id:
			return mod
	return null


## Builds the list entry for a mod that is present on disk but toggled OFF: identity fields from
## the manifest so the Mods screens can list (and re-enable) it, zero content counts.
func _make_disabled_entry(manifest: Dictionary, mod_id: String, mod_path: String, builtin: bool) -> Dictionary:
	var games: Array[String] = []
	for g: Variant in manifest.get("games", []):
		games.append(String(g))
	return {
		"mod_id": mod_id,
		"name": manifest.get("name", mod_id),
		"author": manifest.get("author", "Unknown"),
		"version": manifest.get("version", "0.0.1"),
		"games": games,
		"extension": manifest.get("extension", {}).duplicate(true),
		"content_contract": manifest.get("content_contract", {}).duplicate(true),
		"builtin": builtin,
		"enabled": false,
		"content_errors": get_content_errors(mod_id),
		"card_count": 0,
		"character_count": 0,
		"outfit_count": 0,
		"cosmetic_count": 0,
		"palette_count": 0,
		"td_level_count": 0,
		"ei_building_count": 0,
		"ei_ship_count": 0,
		"ei_faction_count": 0,
		"arena_map_count": 0,
		"brawl_stage_count": 0,
		"ammo_count": 0,
		"ship_bp_count": 0,
		"weapon_bp_count": 0,
		"weapon_comp_count": 0,
		"path": mod_path,
	}


## Absolute path to the ACTIVE profile's mod-toggle file, or "" when no profile is active.
## ProfileMgr is reached through /root/ rather than its global identifier for the same
## cyclic-autoload reason reload_profile_custom_cards documents.
func _profile_prefs_path() -> String:
	var profile_mgr: Node = get_node_or_null("/root/ProfileMgr")
	if profile_mgr == null or not profile_mgr.has_profile():
		return ""
	return profile_mgr.get_profile_path(PROFILE_MOD_PREFS_FILE)


## Reads one prefs file's OFF-list into _disabled_ids. Missing/invalid file adds nothing, so a
## corrupt or hand-edited file degrades to "everything on" rather than crashing the load.
func _read_prefs_into(path: String) -> void:
	if path == "" or not FileAccess.file_exists(path):
		return
	var data: Variant = _read_json_file(path)
	if data is Dictionary:
		for id: Variant in (data as Dictionary).get("disabled", []):
			_disabled_ids[String(id)] = true


## Loads the persisted OFF-toggles for the active profile. Missing/invalid file = everything on.
##
## MIGRATION: a profile with no file of its own is seeded from LEGACY_MOD_PREFS_PATH and then
## written out, so a player upgrading keeps exactly the mods they had switched off instead of
## having them all silently switch back on. The legacy file is deliberately left in place — it is
## still the seed for every OTHER profile that has not been opened since the upgrade.
func _load_mod_prefs() -> void:
	_disabled_ids.clear()
	var path: String = _profile_prefs_path()
	if path != "" and FileAccess.file_exists(path):
		_read_prefs_into(path)
		return
	_read_prefs_into(LEGACY_MOD_PREFS_PATH)
	if path != "":
		_save_mod_prefs()


func _save_mod_prefs() -> void:
	var path: String = _profile_prefs_path()
	if path == "":
		# No profile active (first run before one exists, or a headless tool): keep writing the
		# legacy install-wide file rather than dropping the player's choice on the floor.
		path = LEGACY_MOD_PREFS_PATH
		DirAccess.make_dir_recursive_absolute("user://settings")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("ModLoader: could not write %s" % path)
		return
	file.store_string(JSON.stringify({"disabled": _disabled_ids.keys()}, "\t"))
	file.close()


## Re-applies the ACTIVE profile's mod toggles after a profile switch/create/delete. Every change
## goes through set_mod_enabled, so the registries are actually loaded/unloaded and live Mods
## screens repaint off mod_enabled_changed — reassigning _disabled_ids directly would leave the
## flags and the registered content out of step.
##
## Called by ProfileMgr alongside reload_profile_custom_cards; the custom-card pack is skipped here
## because that call owns it.
func reload_profile_mod_prefs() -> void:
	if mods_disabled:
		return
	var wanted: Dictionary = {}
	var path: String = _profile_prefs_path()
	var source: String = path if (path != "" and FileAccess.file_exists(path)) else LEGACY_MOD_PREFS_PATH
	if FileAccess.file_exists(source):
		var data: Variant = _read_json_file(source)
		if data is Dictionary:
			for id: Variant in (data as Dictionary).get("disabled", []):
				wanted[String(id)] = true
	for mod: Dictionary in _loaded_mods.duplicate():
		var mod_id: String = String(mod.get("mod_id", ""))
		if mod_id == "" or mod_id == CUSTOM_MOD_ID:
			continue
		set_mod_enabled(mod_id, not wanted.has(mod_id))
	# A toggle for a mod that is not installed on THIS machine has to survive the round trip, or
	# switching away and back would silently re-enable it once the pack is reinstalled.
	for id: Variant in wanted.keys():
		if _get_mod_by_id(String(id)) == null:
			_disabled_ids[String(id)] = true
	_save_mod_prefs()


func _remove_mod_textures(mod_id: String) -> void:
	for key: StringName in _mod_art_owners.keys():
		if _mod_art_owners[key] != mod_id: continue
		if _mod_art_paths.has(key):
			ArtworkService.shared().invalidate_path(_mod_art_paths[key])
			_mod_art_paths.erase(key)
		_mod_textures.erase(key)
		_mod_art_owners.erase(key)


func get_loaded_mods() -> Array[Dictionary]:
	return _loaded_mods


## The loaded mods that target `game_id` (its mod.json "games" list contains it, or is empty = all),
## excluding the per-profile custom-cards pseudo-mod. Backs each mini-game's Mods screen list.
func get_mods_for_game(game_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mod: Dictionary in _loaded_mods:
		if str(mod.get("mod_id", "")) == CUSTOM_MOD_ID:
			continue
		if Hierarchy.visible_in(mod, game_id):
			out.append(mod)
	return out

# ---------------------------------------------------------------------------
# JSON file reader utility
# ---------------------------------------------------------------------------

func _read_json_file(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	if file.get_length() > ContentValidation.MAX_FILE_BYTES:
		push_warning("ModLoader: JSON file exceeds 2 MiB: " + path)
		return null
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		push_warning("ModLoader: JSON parse error in '%s': %s" % [path, json.get_error_message()])
		return null
	if json.data is Array and json.data.size() > 1024:
		push_warning("ModLoader: JSON catalogue exceeds 1024 entries: " + path)
		return null
	return json.data
