extends RefCounted
const ProfileJSON = preload("res://shared/util/profile_json.gd")
## Immutable Original import with detached, per-profile mod customizations.
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
const ArtMapping = preload("res://mods/iconic_elements/scripts/art_mapping.gd")
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const CustomizationOverlay = preload("res://mods/iconic_elements/scripts/customization_overlay.gd")
const ELEMENTS = ["Chroma", "Entropy", "Death", "Gravity", "Earth", "Life", "Fire", "Water", "Light", "Air", "Time", "Darkness", "Aether"]
const KINDS = ["creature", "weapon", "shield", "permanent", "spell", "pillar"]
const DATA_PATH := "res://mods/iconic_elements/data/vanilla/catalog.json"
const REVISION := "1a86d6f81e020d781ad7c203cede320cced1ca64"
const SAVE_PATH := "user://iconic_elements/overrides.json"
static var _source_hash:=""
static var _source_data:Dictionary={}
static var _native_catalog_cache:Dictionary={}
var rules: Dictionary = {}
var overrides: Dictionary = {}
var customizations: Dictionary = {}
var customization_error := ""
var _customization_path := ""
var _profile_scope := ""
var cards: Dictionary = {}
var decks: Dictionary = {}
var _original_decks: Dictionary = {}
var deck_customization_error := ""
var _deck_profile_scope := ""
var error := ""
var read_only := false
var mode := "original"
var _original_cards: Dictionary = {}
var _descriptions: Dictionary = {}
var _abilities: Dictionary = {}
var _backend: RefCounted

func _init() -> void:
	var source:String=FileAccess.get_file_as_string(DATA_PATH)
	var signature:String=source.sha256_text()
	if signature!=_source_hash:
		var parsed:Variant=JSON.parse_string(source)
		_source_data=parsed if parsed is Dictionary else {}
		_source_hash=signature;_native_catalog_cache.clear()
	var data:Variant=_source_data
	if not data is Dictionary or data.get("revision") != REVISION or not data.get("cards") is Array or data.cards.size() != 478:
		error = "The pinned Original catalogue is missing or invalid. Include the IconicElements vanilla data files in this build."
		return
	for card: Dictionary in data.cards:
		var normalized: Dictionary = card.duplicate(true)
		for key: String in ["code", "element", "type", "rarity", "cost", "cost_element", "attack", "hp", "block", "cast_cost", "cast_element"]:
			normalized[key] = int(normalized.get(key, 0))
		for key: String in normalized.status:
			normalized.status[key] = int(normalized.status[key])
		normalized.passive.status = normalized.status.duplicate()
		for trigger: Dictionary in normalized.skills:
			if trigger.has("cost"):
				trigger.cost = int(trigger.cost)
				trigger.cost_element = int(trigger.cost_element)
			for skill: Dictionary in trigger.skills:
				for i: int in skill.args.size():
					if skill.args[i] is float:
						skill.args[i] = int(skill.args[i])
		_original_cards[str(card.id)] = normalized
	for deck: Dictionary in data.get("decks", []):
		var normalized: Dictionary = deck.duplicate(true)
		normalized.mark = int(normalized.mark)
		for key: String in ["codes", "missing_codes"]:
			for i: int in normalized[key].size():
				normalized[key][i] = int(normalized[key][i])
		decks[str(deck.id)] = normalized
	_apply_fidelity_card_overlays()
	_apply_fidelity_deck_overlays()
	_original_decks=decks.duplicate(true)
	rules = {"mode": mode, "set": "Original", "revision": REVISION}

func _apply_fidelity_card_overlays() -> void:
	# Elements 1.327 A(5157852):215 and A(5302444):215: both Gravity Nymphs cost 9.
	# Keep pinned import/raw fields intact; see audit/IMPLEMENTATION_1327.md G02.
	for id: String in ["etg_v_1320", "etg_v_3320"]:
		_original_cards[id]["cost"] = 9

func _apply_fidelity_deck_overlays() -> void:
	# Approved wiki correction; the imported Decks.json/catalog.json stay byte-for-byte pinned.
	# https://elementsthegame.fandom.com/wiki/Hecate (wiki half-deck is doubled by native setup).
	var hecate: Dictionary = decks.get("etg_deck_fg_13", {})
	if hecate.is_empty():
		return
	hecate["source_encoded"] = hecate.encoded
	for code: int in [4100, 4106]:
		hecate.codes.erase(code)
		hecate.cards.erase("etg_v_%d" % code)
	for _copy in 2:
		hecate.codes.append(4113)
		hecate.cards.append("etg_v_4113")
	hecate["encoded"] = "063gr0940401408024090140a0140b0440e0640g0340h018po"
	hecate["fidelity_source"] = "https://elementsthegame.fandom.com/wiki/Hecate"

func _random_training_deck(rng: RandomNumberGenerator) -> Dictionary:
	# Wiki establishes random cards and training HP, but not the generator's distribution.
	# Local distribution: 16 Quantum Pillars and 24 random base nonresource cards, including rares.
	var pool: Array[String] = []
	for id: String in _original_cards:
		var card: Dictionary = _original_cards[id]
		if not card.upgraded and not card.token and card.rarity != 15 and "pillar" not in card.flags:
			pool.append(id)
	var deck: Array = []
	for _copy in 16:
		deck.append("etg_v_1002")
	for _copy in 24:
		deck.append(pool[rng.randi_range(0, pool.size() - 1)])
	return {"id": "etg_random_training", "name": "Random Elemental", "cards": deck,
		"mark": rng.randi_range(1, 12), "valid": true, "group": "random"}

func load_overrides(_path: String = SAVE_PATH) -> bool:
	# Converted Icons mappings remain on disk for a future, separate mode.
	overrides.clear()
	return true

func save_overrides(_path: String = SAVE_PATH) -> Error:
	return ERR_UNAVAILABLE

func valid_override(_value: Variant) -> bool:
	return false

func rebuild(sources: Array) -> void:
	cards = _original_cards.duplicate(true)
	ArtMapping.assign(cards, sources)
	for id: String in customizations:
		Customization.apply(cards[id], customizations[id])
		cards[id]["mod_override"] = customizations[id].duplicate(true)
	enrich_descriptions()

func enrich_descriptions() -> bool:
	if _descriptions.is_empty() or not customizations.is_empty():
		if _backend == null:
			_backend = Backend.new()
		var native_overrides:Array=Customization.native_overrides(cards)
		var key:String=_source_hash+JSON.stringify(native_overrides).sha256_text()
		var response:Dictionary=_native_catalog_cache.get(key,{})
		if response.is_empty():
			response=_backend.request({"cmd":"catalog","overrides":native_overrides})
			if response.get("ok",false):
				if _native_catalog_cache.size()>=4:_native_catalog_cache.clear()
				_native_catalog_cache[key]=response.duplicate(true)
		if not response.get("ok", false):
			error = str(response.get("error", "The Original rules engine is unavailable."))
			return false
		for native: Dictionary in response.get("cards", []):
			_descriptions[int(native.code)] = str(native.get("description", native.get("text", "")))
			_abilities[int(native.code)] = native.get("abilities", []).duplicate(true)
	for id: String in cards:
		var code := int(cards[id].code)
		if _descriptions.has(code):
			cards[id]["description"] = _descriptions[code]
			cards[id]["skill_text"] = _descriptions[code]
			cards[id]["abilities"] = _abilities.get(code, []).duplicate(true)
	error = ""
	return true

func customization_path() -> String:
	return ProfileMgr.get_profile_path("iconic_elements_cards.json") if ProfileMgr.has_profile() else ""

func load_customizations(path: String = "") -> bool:
	if path.is_empty():load_deck_customizations()
	customizations.clear()
	_descriptions.clear()
	_abilities.clear()
	_customization_path = path if not path.is_empty() else customization_path()
	_profile_scope = ProfileMgr.get_profile_dir() if path.is_empty() else ""
	customization_error = ""
	if _customization_path.is_empty() or not FileAccess.file_exists(_customization_path):
		return true
	var parser := JSON.new()
	var parsed := parser.parse(FileAccess.get_file_as_string(_customization_path))
	var value: Variant = parser.data if parsed == OK else null
	if not value is Dictionary or value.get("version") != 1 or not value.get("cards") is Dictionary:
		customization_error = "Unable to read saved card edits. The saved file has been preserved."
		return false
	for id: Variant in value.cards:
		# Legacy presentation fields could reference core or profile-local art.
		# Discard them while retaining all valid Original card edits.
		if value.cards[id] is Dictionary:
			value.cards[id].erase("art_source_id")
			value.cards[id].erase("art_file")
		if not id is String or not _original_cards.has(id) or not Customization.valid(value.cards[id]):
			customization_error = "Invalid saved card edits. The saved file has been preserved."
			return false
	customizations = value.cards.duplicate(true)
	for changes: Dictionary in customizations.values():
		for key: String in changes:
			if Customization.RANGES.has(key):
				changes[key] = int(changes[key])
	return true

func save_card(id: String, changes: Dictionary) -> Error:
	if not _profile_scope.is_empty() and _profile_scope != ProfileMgr.get_profile_dir():
		return ERR_UNAUTHORIZED
	if not _original_cards.has(id) or not Customization.valid(changes):
		return ERR_INVALID_DATA
	if not customization_error.is_empty():
		return ERR_FILE_CORRUPT
	var path := _customization_path if not _customization_path.is_empty() else customization_path()
	if path.is_empty():
		return ERR_UNCONFIGURED
	# Separate editors may have saved other cards since this catalogue was opened.
	# Validate the current file before merging so stale state cannot erase those
	# edits or overwrite a file that became malformed after the initial load.
	var profile_scope := _profile_scope
	var loaded := load_customizations(path)
	_profile_scope = profile_scope
	if not loaded:
		return ERR_FILE_CORRUPT
	var candidate := customizations.duplicate(true)
	var delta: Dictionary = {}
	for key: String in changes:
		var original_value: Variant = _original_cards[id].get(key, null)
		if changes[key] != original_value:
			delta[key] = changes[key]
	if delta.is_empty():
		candidate.erase(id)
	else:
		candidate[id] = delta
	var status := ProfileJSON.write(path, {"version": 1, "cards": candidate})
	if status == OK:
		customizations = candidate
		_descriptions.clear()
		_abilities.clear()
		rebuild(CardDatabase.get_all_cards())
	return status

## Export only committed edits; the source resource and any open draft stay unchanged.
func export_customization_overlay() -> Dictionary:
	if not _profile_scope.is_empty() and _profile_scope != ProfileMgr.get_profile_dir():
		return {"error": ERR_UNAUTHORIZED, "message": "Reopen the editor for the current profile."}
	var path := _customization_path if not _customization_path.is_empty() else customization_path()
	if path.is_empty(): return {"error": ERR_UNCONFIGURED, "message": "Choose a profile first."}
	var loaded := _read_overlay_target(path)
	if int(loaded.error) != OK: return loaded
	return CustomizationOverlay.encode(loaded.cards, _original_cards, REVISION)

## Replace the listed cards' edits, retaining every unlisted card from the latest disk state.
## The caller captures profile scope when presenting import, never after confirmation.
func import_customization_overlay(text: String, expected_profile_scope: String) -> Dictionary:
	if read_only or expected_profile_scope.is_empty() or expected_profile_scope != ProfileMgr.get_profile_dir() \
			or not _profile_scope.is_empty() and _profile_scope != expected_profile_scope:
		return {"error": ERR_UNAUTHORIZED, "message": "The profile changed or this catalogue is read-only. Reopen the editor."}
	var checked := CustomizationOverlay.parse(text, _original_cards, REVISION)
	if int(checked.error) != OK: return checked
	var path := _customization_path if not _customization_path.is_empty() else customization_path()
	if path.is_empty(): return {"error": ERR_UNCONFIGURED, "message": "Choose a profile first."}
	var loaded := _read_overlay_target(path)
	if int(loaded.error) != OK: return loaded
	var candidate: Dictionary = loaded.cards.duplicate(true)
	for id: String in checked.cards:
		var delta: Dictionary = {}
		for key: String in checked.cards[id]:
			if checked.cards[id][key] != _original_cards[id].get(key, null):
				delta[key] = checked.cards[id][key]
		if delta.is_empty(): candidate.erase(id)
		else: candidate[id] = delta
	var status := ProfileJSON.write(path, {"version": 1, "cards": candidate})
	if status != OK: return {"error": status, "message": "Overlay could not be saved; existing edits were preserved."}
	customizations = candidate
	_descriptions.clear()
	_abilities.clear()
	customization_error = ""
	rebuild(CardDatabase.get_all_cards())
	return {"error": OK, "count": checked.cards.size(), "message": "Overlay imported for new matches."}

func _read_overlay_target(path: String) -> Dictionary:
	var loaded := ProfileJSON.read(path, {"version": 1, "cards": {}})
	if int(loaded.error) != OK or loaded.data.get("version") != 1 or not loaded.data.get("cards") is Dictionary:
		return {"error": ERR_FILE_CORRUPT, "message": "Existing card edits are unreadable or unsupported; the file was preserved."}
	var values: Dictionary = loaded.data.cards.duplicate(true)
	for id: Variant in values:
		if values[id] is Dictionary:
			values[id].erase("art_source_id")
			values[id].erase("art_file")
		if not id is String or not _original_cards.has(id) or not Customization.valid(values[id]):
			return {"error": ERR_FILE_CORRUPT, "message": "Existing card edits are invalid; the file was preserved."}
	return {"error": OK, "cards": values}

func original_definitions() -> Dictionary:
	return _original_cards.duplicate(true)

func source_art_id(id: String) -> String:
	# Kept as a compatibility accessor for shared portrait callers. It now returns
	# the Original card identity, never a core TCG donor ID.
	return id if cards.has(id) else ""

func original_supported_id(id: String) -> bool:
	return _original_cards.has(id)

func deck_definitions(group: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for deck: Dictionary in decks.values():
		if group.is_empty() or deck.group == group:
			result.append(deck.duplicate(true))
	return result

func deck_definition(id: String) -> Dictionary:
	return decks.get(id, {}).duplicate(true)

func starter_definition(element: int) -> Dictionary:
	return deck_definition("etg_starter_%d" % element)

func starter_deck(element: int) -> Array:
	return starter_definition(element).get("cards", []).duplicate()

func level_definitions() -> Array[Dictionary]:
	return [
		{"id": 0, "name": "Level 0", "rarity": "Trainer", "description": "Training · random cards and half health.", "hp": 50, "mark_power": 1, "draw_power": 1, "available": true, "group": "starter"},
		{"id": 1, "name": "Level 1", "rarity": "Random", "description": "Random Elemental · random cards, including rares.", "hp": 100, "mark_power": 1, "draw_power": 1, "available": true, "group": "starter"},
		{"id": 2, "name": "Level 2", "rarity": "Normal", "description": "Original AI2 · twelve authored challenger decks.", "hp": 100, "mark_power": 1, "draw_power": 1, "available": true, "group": "ai2"},
		{"id": 3, "name": "Level 3", "rarity": "Elder", "description": "Original AI3 · thirteen authored challenger decks.", "hp": 100, "mark_power": 1, "draw_power": 1, "available": true, "group": "ai3"},
		{"id": 4, "name": "Level 4", "rarity": "Half-Blood", "description": "Halfblood · 64 cards, triple mark; draws twice with two or fewer cards in hand.", "hp": 150, "mark_power": 3, "draw_power": 2, "low_hand_draw": true, "deck_power": 1, "available": true, "group": "ai4"},
		{"id": 5, "name": "Top 50", "rarity": "ASCENDING", "description": "Unavailable · the pinned Original source has no ranking deck dataset.", "hp": 0, "mark_power": 1, "draw_power": 1, "available": false, "group": ""},
		{"id": 6, "name": "False God", "rarity": "False God", "description": "Original False Gods · doubled deck, triple mark and two draws.", "hp": 200, "mark_power": 3, "draw_power": 2, "deck_power": 2, "available": true, "group": "fg"},
	]

func opponent_definition(level_id: int, element: int, seed_value: int = -1) -> Dictionary:
	if level_id < 0 or level_id >= level_definitions().size():
		error = "Unknown challenger level."
		return {}
	var level: Dictionary = level_definitions()[level_id]
	if not level.available:
		error = str(level.description)
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = Time.get_ticks_usec() if seed_value < 0 else seed_value
	var opponent: Dictionary = {}
	if level_id <= 1:
		opponent = _random_training_deck(rng)
	elif level_id == 4:
		if _backend == null:
			_backend = Backend.new()
		element = rng.randi_range(1, 12)
		var e2 := rng.randi_range(1, 12)
		var response: Dictionary = _backend.request({"cmd": "generate_deck", "e1": element, "e2": e2, "seed": rng.randi()})
		if not response.get("ok", false):
			error = str(response.get("error", "The Original AI4 generator is unavailable."))
			return {}
		var deck: Array = []
		for code: Variant in response.get("codes", []):
			var id := "etg_v_%d" % int(code)
			if not original_supported_id(id):
				error = "The Original AI4 generator returned an unknown card: %d." % int(code)
				return {}
			deck.append(id)
		opponent = {"id": "etg_generated_ai4", "name": "%s / %s" % [ELEMENTS[element], ELEMENTS[e2]], "cards": deck, "mark": int(response.get("mark", element)), "valid": not deck.is_empty(), "group": "ai4"}
	else:
		var pool: Array[Dictionary] = []
		for deck: Dictionary in deck_definitions(str(level.group)):
			if deck.valid:
				pool.append(deck)
		if not pool.is_empty():
			opponent = pool[rng.randi_range(0, pool.size() - 1)]
	if opponent.is_empty() or not opponent.get("valid", false):
		error = "No valid Original deck is available for this challenger."
		return {}
	opponent["level"] = level.duplicate(true)
	# Keep the compact board caption at the challenge level. False Gods are the
	# named exception; the identity popup still exposes the full deck name for all levels.
	opponent.level["opponent_name"] = str(opponent.name) if level_id == 6 else str(level.name)
	opponent.level["deck_name"] = str(opponent.name)
	error = ""
	return opponent

func level_deck(level_id: int, element: int) -> Array:
	return opponent_definition(level_id, element).get("cards", [])

## Core authoring is a profile-local mod overlay, separate from owned/player decks.
func deck_customization_path() -> String:
	return ProfileMgr.get_profile_path("iconic_elements_core_decks.json") if ProfileMgr.has_profile() else ""

func validate_core_deck(id: String, draft: Dictionary) -> String:
	if not _original_decks.has(id):return "Unknown core deck."
	if not draft.get("name") is String or draft.name.strip_edges().is_empty() or draft.name.length()>120:return "Enter a deck name (up to 120 characters)."
	var mark:Variant=draft.get("mark")
	if not (mark is int or mark is float) or not is_finite(float(mark)) or float(mark)!=floorf(float(mark)) or mark<1 or mark>12:return "Select a valid Mark."
	if not draft.get("cards") is Array or draft.cards.is_empty() or draft.cards.size()>256:return "Core decks need 1–256 cards."
	for card in draft.cards:
		if not card is String or not _original_cards.has(card):return "Unknown card in core deck."
	var portrait:Variant=draft.get("portrait_card_id","")
	if not portrait is String or (not portrait.is_empty() and not portrait in draft.cards):return "Choose a portrait from this deck."
	return ""

func _read_deck_customizations() -> Dictionary:
	var path:=deck_customization_path()
	if path.is_empty():return {"error":ERR_UNCONFIGURED,"data":{}}
	var loaded:Dictionary=ProfileJSON.read(path,{"version":1,"decks":{}})
	if loaded.error!=OK:return loaded
	var value:Dictionary=loaded.data
	if value.get("version")!=1 or not value.get("decks") is Dictionary:return {"error":ERR_FILE_CORRUPT,"data":{}}
	for id in value.decks:
		if not id is String or not value.decks[id] is Dictionary or not validate_core_deck(id,value.decks[id]).is_empty():return {"error":ERR_FILE_CORRUPT,"data":{}}
	return loaded

func load_deck_customizations() -> bool:
	decks=_original_decks.duplicate(true)
	_deck_profile_scope=ProfileMgr.get_profile_dir()
	deck_customization_error=""
	if deck_customization_path().is_empty():return true
	var loaded:=_read_deck_customizations()
	if loaded.error!=OK:
		deck_customization_error="Core deck edits could not be read; the saved file was preserved."
		return false
	for id in loaded.data.decks:
		var changes:Dictionary=loaded.data.decks[id]
		for key in ["name","cards","mark","portrait_card_id"]:
			if changes.has(key):decks[id][key]=changes[key].duplicate(true) if changes[key] is Array else changes[key]
		decks[id].mark=int(decks[id].mark)
		decks[id].codes=[]
		for card in decks[id].cards:decks[id].codes.append(int(_original_cards[card].code))
		decks[id].source_encoded=decks[id].get("encoded","");decks[id].erase("encoded")
		decks[id].authored_wiki_code=preload("res://mods/iconic_elements/scripts/deck_code.gd").export_wiki(_original_cards,decks[id].cards)
		decks[id].valid=true;decks[id].missing_codes=[];decks[id].incomplete=false
		decks[id].mod_override=true
	return true

func save_core_deck(id: String, draft: Dictionary) -> Error:
	if not DevTools.is_dev_tools_enabled() or _deck_profile_scope!=ProfileMgr.get_profile_dir():return ERR_UNAUTHORIZED
	if not validate_core_deck(id,draft).is_empty():return ERR_INVALID_DATA
	var loaded:=_read_deck_customizations()
	if loaded.error!=OK:return loaded.error
	var changes:Dictionary={}
	for key in ["name","cards","mark","portrait_card_id"]:
		changes[key]=draft.get(key,"").duplicate(true) if draft.get(key) is Array else draft.get(key,"")
	loaded.data.decks[id]=changes
	var result:=ProfileJSON.write(deck_customization_path(),loaded.data)
	if result==OK:load_deck_customizations()
	return result

## Persisted ownership remains readable when the optional extension is switched off.
func inventory_definitions() -> Dictionary:
	var result:Dictionary=_original_cards.duplicate(true)
	var season=load("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").for_rewards(result)
	if season!=null and season.error.is_empty():result.merge(season.cards,false)
	return result
func enable_season_inventory() -> void:
	var season=load("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").for_rewards(_original_cards)
	if season!=null and season.error.is_empty():
		season.attach_checked_artwork();cards.merge(season.cards,false)
