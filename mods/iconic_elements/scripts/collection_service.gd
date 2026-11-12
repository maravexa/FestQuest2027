extends RefCounted
## Original cards and player decks live outside the core TCG collection and DeckMgr.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const FILE_NAME := "iconic_elements_collection.json"
const MIN_CARDS := 30
const MAX_CARDS := 60
const SEASON := "EtG"
const Rules = preload("res://mods/iconic_elements/scripts/deck_rules.gd")
const Economy = preload("res://mods/iconic_elements/scripts/economy_policy.gd")
const Progression = preload("res://mods/iconic_elements/scripts/progression_policy.gd")
const DeckPicture = preload("res://icons_tcg/ui/deck_profile_picture.gd")
const CURRENCY_ID := Economy.CURRENCY_ID
const INCOMPLETE_GROUP_KEY := 13
const INCOMPLETE_GROUP_LABEL := "INCOMPLETE DECKS"
const INCOMPLETE_GROUP_COLOR := Color("#E07A5F")
static var _definition_scope:=""
static var _definition_templates:Dictionary={}
static var _definition_hits:=0
static var _definition_misses:=0
var catalog
var error := ""
var _scope := ""
var _state: Dictionary = {}
var _inventory_cards:Dictionary={}

func configure(source_catalog) -> void:
	catalog = source_catalog
	_inventory_cards = {}
	CurrencyMgr.register_currency(CURRENCY_ID, {"name": "Electrum", "symbol_overlay": "e"})
	_register_profile_providers()
	load_profile()
	_evaluate_collection_unlocks.call_deferred()

func _register_profile_providers() -> void:
	ProfileMgr.register_picture_provider("iconic_elements", _picture_entries, _picture_texture)
	ProfileMgr.register_banner_provider("iconic_elements", _profile_banners, _banner_unlocked)

## Re-advertises this retained, profile-scoped service to shared profile surfaces. Registration is
## idempotent: ProfileMgr replaces the provider with the same stable id.
func register_profile_providers() -> void:
	_register_profile_providers()

func load_profile() -> bool:
	if _inventory_cards.is_empty():
		_inventory_cards = catalog.inventory_definitions() if catalog.has_method("inventory_definitions") else catalog.cards
	_scope = ProfileMgr.get_profile_dir()
	error = ""
	_state = {}
	if not ProfileMgr.has_profile():
		error = "Choose a profile to manage your Elements collection."
		return false
	var pending := FileAccess.file_exists(_scope.path_join(ProfileJSON.JOURNAL))
	if ProfileJSON.recover(_scope) != OK:
		error = "A pending profile transaction could not be recovered. Saved files were preserved."
		return false
	if pending:
		CurrencyMgr.reload_from_disk()
		AchievementMgr.accept_profile_transaction()
	var path := ProfileMgr.get_profile_path(FILE_NAME)
	if not FileAccess.file_exists(path):
		_state = _initial_state()
		if not _merge_season_inventory(): return false
		_register_profile_providers()
		return true
	var parser := JSON.new()
	var parse_status := parser.parse(FileAccess.get_file_as_string(path))
	var value: Variant = parser.data if parse_status == OK else null
	if not _valid_state(value):
		error = "Unable to read your Elements collection. The saved file has been preserved."
		return false
	if int(value.version) == 1:
		value.version = 2
		value.starter_selected = true
		value.progression = Progression.initial()
		return _write(value) == OK
	_state = value
	if not _merge_season_inventory(): return false
	if not _state.has("progression"):
		_state.progression = Progression.initial()
	_register_profile_providers()
	return true

func _initial_state() -> Dictionary:
	return {"version": 2, "starter_selected": false, "owned": {}, "decks": [], "active": "", "progression": Progression.initial()}

func needs_starter() -> bool:
	return not _state.is_empty() and not bool(_state.get("starter_selected", false))

func choose_starter(element: int) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	if not needs_starter():
		return ERR_ALREADY_EXISTS
	if element < 1 or element > 12:
		return ERR_INVALID_PARAMETER
	var source: Dictionary = catalog.starter_definition(element)
	if source.is_empty() or not bool(source.get("valid", false)):
		return ERR_INVALID_DATA
	var candidate := _state.duplicate(true)
	var counts := count_cards(source.cards)
	for id: String in counts:
		candidate.owned[id] = int(candidate.owned.get(id, 0)) + int(counts[id])
	var id := "ie_player_starter_%d" % element
	var existing_ids: Array = candidate.decks.map(func(deck: Dictionary) -> String: return str(deck.id))
	while id in existing_ids:
		id += "_starter"
	candidate.decks.append({"id": id, "name": str(source.name), "mark": element, "cards": source.cards.duplicate(),
		"portrait_card_id": _default_portrait(source.cards), "valid": true, "group": "player"})
	candidate.active = id
	candidate.starter_selected = true
	candidate.version = 2
	return _write(candidate)

func _default_portrait(ids: Array) -> String:
	for id: String in ids:
		if str(catalog.cards.get(id, {}).get("kind", "")) == "creature":
			return id
	return str(ids[0]) if not ids.is_empty() else ""

static func count_cards(ids: Array) -> Dictionary:
	var counts: Dictionary = {}
	for id: String in ids:
		counts[id] = int(counts.get(id, 0)) + 1
	return counts

func owned_count(id: String) -> int:
	return int(_state.get("owned", {}).get(id, 0))

func owned_cards() -> Dictionary:
	return _state.get("owned", {}).duplicate()

func saved_decks() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for deck: Dictionary in _state.get("decks", []):
		var record := deck.duplicate(true)
		var structural_error := validate_deck(record, false)
		var missing := missing_cards(record)
		record.valid = structural_error.is_empty() and missing.is_empty()
		record.incomplete = structural_error.is_empty() and not missing.is_empty()
		result.append(record)
	return result

func active_deck() -> Dictionary:
	for deck: Dictionary in saved_decks():
		if deck.id == _state.get("active", ""):
			return deck
	return {}

func grant_cards(ids: Array) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	var candidate := _state.duplicate(true)
	for value: Variant in ids:
		if not value is String or not catalog.cards.has(value) or bool(catalog.cards[value].get("token", false)):
			error = "Only Original Elements cards can enter this collection."
			return ERR_INVALID_DATA
		candidate.owned[value] = int(candidate.owned.get(value, 0)) + 1
	return _write(candidate)

func card_price(id: String) -> int:
	return Economy.buy_price(catalog.cards.get(id, {}))

func can_purchase(id: String) -> bool:
	return Economy.purchasable(catalog.cards.get(id, {}))

func purchase(id: String, amount: int = 1) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	if not can_purchase(id) or amount < 1 or amount > MAX_CARDS:
		error = "This card is not for sale in the Bazaar."
		return ERR_INVALID_PARAMETER
	var price := card_price(id) * amount
	if CurrencyMgr.get_currency(CURRENCY_ID) < price:
		error = "Not enough Electrum."
		return ERR_UNAVAILABLE
	var candidate := _state.duplicate(true)
	candidate.owned[id] = int(candidate.owned.get(id, 0)) + amount
	candidate.progression.bought = true
	return _exchange(candidate, -price, "Purchase: %s ×%d" % [catalog.cards[id].name, amount])

func sell_price(id: String) -> int:
	return Economy.sell_price(catalog.cards.get(id, {}))

func sellable_count(id: String) -> int:
	if sell_price(id) <= 0:
		return 0
	return owned_count(id)

func sell_unavailable_reason(id: String) -> String:
	if not catalog.cards.has(id) or owned_count(id) < 1:
		return "You do not own a copy of this card."
	if sell_price(id) <= 0:
		return "This card has no Bazaar sale value."
	return ""

func sell_warning(id: String) -> String:
	if not sell_unavailable_reason(id).is_empty():
		return ""
	var remaining := owned_count(id) - 1
	var affected: Array[String] = []
	for deck: Dictionary in saved_decks():
		if deck.cards.count(id) > remaining:
			affected.append(str(deck.name))
	if affected.is_empty():
		return ""
	affected.sort_custom(func(left: String, right: String) -> bool:
		return left.naturalnocasecmp_to(right) < 0)
	return "Selling this copy will leave these saved decks without enough cards:\n\n• %s\n\nThey will be kept under INCOMPLETE DECKS so you can review and rebuild them." % "\n• ".join(affected)

func sell(id: String) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	var unavailable_reason := sell_unavailable_reason(id)
	if not unavailable_reason.is_empty():
		error = unavailable_reason
		return ERR_UNAVAILABLE
	var candidate := _state.duplicate(true)
	candidate.owned[id] = owned_count(id) - 1
	candidate.progression.sold = true
	return _exchange(candidate, sell_price(id), "Sale: " + str(catalog.cards[id].name))

func _exchange(candidate: Dictionary, amount: int, reason: String = "Collection transaction") -> Error:
	var identity := "iconic_elements:collection:%s" % Crypto.new().generate_random_bytes(16).hex_encode()
	var result: Error = CurrencyMgr.apply_currency_transaction(CURRENCY_ID, identity, amount, {FILE_NAME: candidate}, str(ProfileMgr.get_profile_id()), false, reason)
	if result == OK:
		_state = candidate
		error = ""
		_register_profile_providers()
		_evaluate_collection_unlocks()
	else:
		error = "Collection transaction could not finish (%s). Reopen the collection to recover it." % error_string(result)
	return result

func validate_deck(deck: Dictionary, require_owned: bool = true) -> String:
	if not deck.get("cards") is Array:
		return "Choose cards for this deck."
	if deck.cards.size() < MIN_CARDS or deck.cards.size() > MAX_CARDS:
		return "Elements decks need 30–60 cards."
	if int(deck.get("mark", 0)) < 0 or int(deck.get("mark", 0)) > 12:
		return "Choose a deck mark."
	if str(deck.get("name", "")).strip_edges().is_empty():
		return "Give this deck a name."
	for id: Variant in deck.cards:
		if not id is String or not catalog.cards.has(id):
			return "This deck contains a card outside the EtG season."
	var legality := Rules.validate_cards(catalog.cards, deck.cards)
	if not legality.is_empty():
		return legality
	if require_owned:
		var missing := missing_cards(deck)
		if not missing.is_empty():
			var id: String = missing.keys()[0]
			return "You need %d more %s." % [int(missing[id]), catalog.cards[id].name]
	if not str(deck.get("portrait_card_id", "")).is_empty() and not str(deck.portrait_card_id) in deck.cards:
		return "Choose a portrait from a card in this deck."
	return ""

func save_deck(deck: Dictionary) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	# Structurally legal target lists remain saveable even when the collection does not yet own
	# every copy. Their derived `incomplete` state keeps them out of matches without losing the list.
	error = validate_deck(deck, false)
	if not error.is_empty():
		return ERR_INVALID_DATA
	var record := {"id": str(deck.get("id", "")), "name": str(deck.name).strip_edges(), "mark": int(deck.mark),
		"cards": deck.cards.duplicate(), "portrait_card_id": str(deck.get("portrait_card_id", "")), "valid": true, "group": "player"}
	if record.id.is_empty():
		record.id = "ie_player_%d_%d" % [Time.get_unix_time_from_system(), Time.get_ticks_usec()]
	if record.portrait_card_id.is_empty():
		record.portrait_card_id = _default_portrait(record.cards)
	var candidate := _state.duplicate(true)
	var found := false
	for index: int in candidate.decks.size():
		if candidate.decks[index].id == record.id:
			candidate.decks[index] = record
			found = true
			break
	if not found:
		candidate.decks.append(record)
	candidate.active = record.id
	if record.cards.size() < 40:
		candidate.progression.deck_improved = true
	return _write(candidate)

func set_active_deck(id: String) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	if not saved_decks().any(func(deck: Dictionary) -> bool: return deck.id == id):
		return ERR_DOES_NOT_EXIST
	var candidate := _state.duplicate(true)
	candidate.active = id
	return _write(candidate)

func set_identity(id: String, mark: int, portrait_card_id: String) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	var candidate := _state.duplicate(true)
	for deck: Dictionary in candidate.decks:
		if deck.id != id:
			continue
		if mark < 1 or mark > 12 or not portrait_card_id in deck.cards:
			return ERR_INVALID_DATA
		deck.mark = mark
		deck.portrait_card_id = portrait_card_id
		return _write(candidate)
	return ERR_DOES_NOT_EXIST

# One active authored snapshot; menu resources are shared read-only, never player drafts.
static var _menu_scope := ""
static var _menu_cards: Dictionary = {}
static var _menu_definitions: Dictionary = {}
func menu_definition_snapshot() -> Dictionary:
	var scope := ProfileMgr.get_profile_dir()
	# Compare authored data once per view/rebuild, rather than hashing every visible definition
	# on every open. Deep equality also detects direct in-memory customization edits.
	if scope != _menu_scope or _menu_cards != catalog.cards:
		_menu_scope = scope
		_menu_cards = catalog.cards.duplicate(true)
		_menu_definitions = {}
	return _menu_definitions

func card_definition(id: String, include_art := true, read_only_menu := false) -> CardDefinition:
	if not catalog.cards.has(id):
		return null
	var card: Dictionary = catalog.cards[id]
	var definition:CardDefinition
	if include_art:
		definition=Adapter.make_definition(card,true)
	else:
		var scope:String=ProfileMgr.get_profile_dir()
		if _definition_scope!=scope:_definition_scope=scope;_definition_templates.clear()
		var revision:String=JSON.stringify(card).sha256_text()
		var cached:Dictionary=_definition_templates.get(id,{})
		if str(cached.get("revision",""))==revision:
			_definition_hits+=1
			if read_only_menu: return cached.definition
			definition=cached.definition.duplicate(true)
		else:
			_definition_misses+=1
			definition=Adapter.make_definition(card,false)
			_definition_templates[id]={"revision":revision,"definition":definition if read_only_menu else definition.duplicate(true)}
	definition.id = StringName(id)
	# The shared browser's grouped ordering uses this numeric field. In the
	# Elements-only collection it represents the card's element, not a core guild.
	definition.faction = int(card.get("element", 0))
	definition.set_meta("season_label", SEASON)
	if not include_art:
		_definition_templates[id].definition.id = definition.id
		_definition_templates[id].definition.faction = definition.faction
		_definition_templates[id].definition.set_meta("season_label", SEASON)
	return definition

## Converts one Original deck record into the shared picker-entry contract. The display resource
## retains Original IDs while its resolved square portrait stays mod-owned and database-independent.
func deck_picker_entry(source: Dictionary, label: String = "") -> Dictionary:
	var deck := DeckDefinition.new()
	deck.deck_name = str(source.get("name", "Elements Deck"))
	deck.set_meta("use_local_portrait", true)
	deck.set_meta("allow_any_portrait", true)
	for id: String in source.get("cards", []):
		deck.card_ids.append(StringName(id))
	deck.profile_card_id = StringName(str(source.get("portrait_card_id", "")))
	var element := int(source.get("mark", 0))
	var card: Dictionary = catalog.cards.get(str(deck.profile_card_id), {})
	var portrait: Texture2D = Adapter.focused_card_art(card)
	if portrait == null:
		portrait = Adapter.pip_texture(element)
	DeckPicture.configure(deck, portrait, element)
	var incomplete := bool(source.get("incomplete", false))
	return {"key": str(source.get("id", "")), "deck": deck, "xl": false,
		"label": deck.deck_name if label.is_empty() else label,
		"guild": element,
		"group_key": INCOMPLETE_GROUP_KEY if incomplete else element,
		"group_label": INCOMPLETE_GROUP_LABEL if incomplete else Catalog.ELEMENTS[element],
		"accent": INCOMPLETE_GROUP_COLOR if incomplete else Adapter.element_text_color(element),
		"wire_deck_ids": (source.get("cards", []) as Array).duplicate(),
		"wire_guild": element,
		"playable": bool(source.get("valid", false)) and not incomplete}


func deck_entries() -> Array:
	var entries: Array = []
	for source: Dictionary in saved_decks():
		entries.append(deck_picker_entry(source))
	return entries

func missing_cards(deck: Dictionary) -> Dictionary:
	var missing: Dictionary = {}
	if not deck.get("cards") is Array:
		return missing
	var required := count_cards(deck.cards)
	for id: String in required:
		var shortage := int(required[id]) - owned_count(id)
		if shortage > 0:
			missing[id] = shortage
	return missing

func ownership_shortfall_summary(deck: Dictionary) -> String:
	var missing := missing_cards(deck)
	if missing.is_empty():
		return ""
	var parts: Array[String] = []
	for id: String in missing:
		parts.append("%d × %s" % [int(missing[id]), str(catalog.cards.get(id, {}).get("name", id))])
	parts.sort_custom(func(left: String, right: String) -> bool:
		return left.naturalnocasecmp_to(right) < 0)
	return "Incomplete — buy %s." % ", ".join(parts)

func _current() -> bool:
	if not error.is_empty() and _state.is_empty():
		return false
	if _scope.is_empty() or _scope != ProfileMgr.get_profile_dir():
		error = "Your profile changed. Reopen the Elements collection."
		return false
	if _state.is_empty():
		return false
	# Other open surfaces (rewards, console, shop) may have saved since this object loaded.
	return load_profile()

func _valid_state(value: Variant) -> bool:
	if not value is Dictionary or not value.get("owned") is Dictionary or not value.get("decks") is Array:
		return false
	var version: Variant = value.get("version")
	if not (version is int or version is float) or float(version) not in [1.0, 2.0]:
		return false
	for id: Variant in value.owned:
		if not id is String or not _persisted_cards().has(id):
			return false
		var count: Variant = value.owned[id]
		if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floor(float(count)) or int(count) < 0:
			return false
	if value.has("progression") and not Progression.valid(value.progression):
		return false
	var seen: Dictionary = {}
	for deck: Variant in value.decks:
		if not deck is Dictionary or str(deck.get("id", "")).is_empty() or seen.has(deck.id) or not _valid_saved_deck(deck):
			return false
		seen[deck.id] = true
	if int(value.version) == 2:
		if not value.get("starter_selected") is bool:
			return false
		if not value.starter_selected and seen.is_empty():
			return str(value.get("active", "")).is_empty()
	return not seen.is_empty() and seen.has(value.get("active", ""))

func _write(candidate: Dictionary) -> Error:
	if _scope.is_empty() or _scope != ProfileMgr.get_profile_dir():
		return ERR_UNAUTHORIZED
	var path := ProfileMgr.get_profile_path(FILE_NAME)
	var result := ProfileJSON.recover(_scope)
	if result == OK:
		result = ProfileJSON.write(path, candidate)
	if result == OK:
		_state = candidate
		error = ""
		_register_profile_providers()
		_evaluate_collection_unlocks()
	else:
		error = "Unable to save your Elements collection."
	return result

func _picture_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for id: String in _state.get("owned", {}):
		if owned_count(id) < 1:
			continue
		var card: Dictionary = catalog.cards.get(id, {})
		if card.is_empty() or Adapter.artwork_reference(card).is_empty():
			continue
		entries.append({"id": id, "tooltip": str(card.name), "focus": null})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.tooltip).naturalnocasecmp_to(str(b.tooltip)) < 0)
	return entries

func _picture_texture(id: String) -> Texture2D:
	return Adapter.detail_art(catalog.cards.get(id, {})) if owned_count(id) > 0 else null

func _profile_banners() -> Array[Dictionary]:
	var banners: Array[Dictionary] = []
	for element in range(1, 13):
		banners.append({
			"id": StringName("iconic_element_%d" % element),
			"label": str(Catalog.ELEMENTS[element]),
			"color": Adapter.element_color(element),
			"border": Adapter.SECOND_COLORS[element],
		})
	return banners

func _banner_unlocked(banner_id: StringName) -> bool:
	var prefix := "iconic_element_"
	if not str(banner_id).begins_with(prefix):
		return false
	return _owns_element_core(str(banner_id).trim_prefix(prefix).to_int())

func _base_core_ids(element: int) -> Array[String]:
	var ids: Array[String] = []
	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		if int(card.get("element", 0)) == element and Economy.purchasable(card):
			ids.append(id)
	ids.sort()
	return ids

func _owns_family(base_id: String) -> bool:
	var card: Dictionary = catalog.cards.get(base_id, {})
	var upgraded_id := "etg_v_%d" % (int(card.get("code", 0)) + 2000)
	return owned_count(base_id) > 0 or owned_count(upgraded_id) > 0

func _owns_element_core(element: int) -> bool:
	var ids := _base_core_ids(element)
	return not ids.is_empty() and ids.all(_owns_family)

func _upgraded_element_core(element: int) -> bool:
	var ids := _base_core_ids(element)
	if ids.is_empty():
		return false
	for base_id: String in ids:
		var upgraded_id := "etg_v_%d" % (int(catalog.cards[base_id].code) + 2000)
		if owned_count(upgraded_id) < 1:
			return false
	return true

func _owns_named_set(predicate: Callable) -> bool:
	var found := false
	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		if not predicate.call(card):
			continue
		found = true
		if owned_count(id) < 1:
			return false
	return found

func _evaluate_collection_unlocks() -> void:
	if not ProfileMgr.has_profile() or catalog == null or _state.is_empty():
		return
	for element in range(1, 13):
		var slug: String = str(Catalog.ELEMENTS[element]).to_lower()
		if _owns_element_core(element):
			AchievementMgr.force_unlock(StringName("mod:iconic_elements:%s_collector" % slug))
		if _upgraded_element_core(element):
			AchievementMgr.force_unlock(StringName("mod:iconic_elements:%s_curator" % slug))
	if _owns_named_set(func(card: Dictionary) -> bool:
		return str(card.get("name", "")).begins_with("Shard of ")):
		AchievementMgr.force_unlock(&"mod:iconic_elements:shard_collector")
	if _owns_named_set(func(card: Dictionary) -> bool:
		var name := str(card.get("name", ""))
		return name.ends_with(" Dragon") or name.begins_with("Dragon ")):
		AchievementMgr.force_unlock(&"mod:iconic_elements:dragon_tamer")
	if _owns_named_set(func(card: Dictionary) -> bool:
		return "Nymph" in str(card.get("name", ""))):
		AchievementMgr.force_unlock(&"mod:iconic_elements:nymphomaniac")
	ProfileMgr.check_banner_unlocks()

func _valid_saved_deck(deck: Dictionary) -> bool:
	# Legacy decks may violate restored player rules; preserve them for inspection/repair.
	if not deck.get("cards") is Array or not deck.get("name") is String or int(deck.get("mark", 0)) not in range(0, 13):
		return false
	for id: Variant in deck.cards:
		if not id is String or not _persisted_cards().has(id):
			return false
	return true

func prepare_grant(ids: Array) -> Dictionary:
	if not _current():
		return {"error": ERR_UNAUTHORIZED, "data": {}}
	var candidate := _state.duplicate(true)
	for id: Variant in ids:
		if not id is String or not _persisted_cards().has(id) or bool(_persisted_cards()[id].get("token", false)):
			return {"error": ERR_INVALID_DATA, "data": {}}
		candidate.owned[id] = int(candidate.owned.get(id, 0)) + 1
	return {"error": OK, "data": candidate}

func progression_state() -> Dictionary:
	return _state.get("progression", Progression.initial()).duplicate(true)

func quest_status() -> Dictionary:
	return Progression.status(progression_state())

func level_unlocked(level: int) -> bool:
	return level != 6 or int(progression_state().quest) >= 7

func rare_weapon_ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		if card.kind == "weapon" and not card.upgraded and int(card.rarity) == 6 and int(card.element) > 0:
			result.append(id)
	result.sort()
	return result

func claim_quest(rare_id: String = "") -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	var quest := quest_status()
	if not quest.ready:
		error = "Complete the current quest first."
		return ERR_UNAVAILABLE
	var candidate := _state.duplicate(true)
	if int(quest.index) == 6:
		if rare_id not in rare_weapon_ids():
			error = "Choose one of the twelve rare weapons."
			return ERR_INVALID_PARAMETER
		candidate.owned[rare_id] = int(candidate.owned.get(rare_id, 0)) + 1
		candidate.progression.rare_weapon = rare_id
	var now := int(Time.get_unix_time_from_system())
	var times: Dictionary = candidate.progression.get("quest_times", {}).duplicate(true)
	var completed: Dictionary = times.get(str(quest.index), {})
	completed["completed_at"] = now
	times[str(quest.index)] = completed
	candidate.progression.quest = int(quest.index) + 1
	if int(candidate.progression.quest) < 7:
		times[str(candidate.progression.quest)] = {"unlocked_at": now}
	candidate.progression["quest_times"] = times
	return _exchange(candidate, int(quest.reward), "Quest reward")

func prepare_match_progress(won: bool, level: int, hp: int, max_hp: int, details: Dictionary = {}) -> Dictionary:
	if not _current():
		return {"error": ERR_UNAUTHORIZED, "data": {}}
	var candidate := _state.duplicate(true)
	candidate.progression = Progression.match_result(candidate.progression, won, level, hp, max_hp, details)
	return {"error": OK, "data": candidate}

func upgrade_card(id: String) -> Error:
	if not _current():
		return ERR_UNAUTHORIZED
	if not level_unlocked(6):
		error = "Finish the seven quests to unlock upgrades."
		return ERR_UNAVAILABLE
	var card: Dictionary = catalog.cards.get(id, {})
	if card.is_empty() or bool(card.get("upgraded", false)) or bool(card.get("token", false)) or owned_count(id) < 1:
		error = "Choose an owned base card to upgrade."
		return ERR_INVALID_PARAMETER
	var upgraded_id := "etg_v_%d" % (int(card.code) + 2000)
	if not catalog.cards.has(upgraded_id):
		return ERR_INVALID_DATA
	if CurrencyMgr.get_currency(CURRENCY_ID) < Economy.UPGRADE_COST:
		error = "An upgrade costs 1,500 Electrum."
		return ERR_UNAVAILABLE
	var candidate := _state.duplicate(true)
	candidate.owned[id] = owned_count(id) - 1
	candidate.owned[upgraded_id] = int(candidate.owned.get(upgraded_id, 0)) + 1
	# Replace only the newly missing reserved copy in each saved deck.
	for deck: Dictionary in candidate.decks:
		if deck.cards.count(id) > int(candidate.owned[id]):
			deck.cards[deck.cards.find(id)] = upgraded_id
			if deck.portrait_card_id == id and not id in deck.cards:
				deck.portrait_card_id = upgraded_id
	return _exchange(candidate, -Economy.UPGRADE_COST, "Upgrade: " + str(catalog.cards[id].name))

func _persisted_cards() -> Dictionary:
	if _inventory_cards.is_empty():_inventory_cards=catalog.inventory_definitions() if catalog.has_method("inventory_definitions") else catalog.cards
	return _inventory_cards

## One atomic import, with source bytes retained and a durable once-only receipt.
func _merge_season_inventory() -> bool:
	var source:String=_scope.path_join("iconic_elements_s25_collection.json")
	if not FileAccess.file_exists(source):return true
	if _state.has("s25_inventory_import"):
		var archived:Dictionary=ProfileJSON.read(source)
		if archived.error!=OK or not archived.data.get("owned") is Dictionary or not archived.data.get("decks") is Array or not archived.data.get("active") is String:
			error="The retained season inventory is unreadable. Both files were preserved.";return false
		if str(_state.s25_inventory_import.get("legacy_inventory_digest",""))!=inventory_digest(archived.data):
			error="The retained season inventory changed outside this shared inventory. Both files were preserved for recovery.";return false
		return true
	var read:Dictionary=ProfileJSON.read(source)
	if read.error!=OK:error="The season inventory needs recovery. Its files were preserved.";return false
	var season_catalog=load("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").for_rewards(_persisted_cards())
	var validator=load("res://mods/iconic_elements/scripts/seasons/s25_collection.gd").new()
	validator.catalog=season_catalog
	if season_catalog==null or not validator._valid(season_catalog.plain(read.data)):error="The season inventory is unsupported. Its files were preserved.";return false
	var candidate:Dictionary=_state.duplicate(true)
	for id:String in read.data.owned:candidate.owned[id]=int(candidate.owned.get(id,0))+int(read.data.owned[id])
	var ids:Dictionary={}
	for deck:Dictionary in candidate.decks:ids[str(deck.id)]=true
	var imported:Dictionary={}
	for deck:Dictionary in read.data.decks:
		var copy:Dictionary=deck.duplicate(true);var id:String=str(copy.id)
		var collision:int=0
		while ids.has(id):
			collision+=1;id=str(copy.id).left(96)+"_s25_"+str(collision)
		imported[str(copy.id)]=id;copy.id=id;ids[id]=true;candidate.decks.append(copy)
	if str(candidate.active).is_empty():candidate.active=imported.get(str(read.data.active),"")
	candidate.s25_inventory_import={"version":1,"source_sha256":FileAccess.get_sha256(source),"deck_ids":imported,"legacy_inventory_digest":inventory_digest(read.data)}
	if not _valid_state(candidate):error="The combined inventory could not be validated. Both source files were preserved.";return false
	return _write(candidate)==OK

func state()->Dictionary:return _state.duplicate(true)

static func inventory_digest(value:Dictionary)->String:
	var inventory:Dictionary={"owned":value.get("owned",{}),"decks":value.get("decks",[]),"active":value.get("active","")}
	return JSON.stringify(JSON.parse_string(JSON.stringify(inventory)),"",true).sha256_text()
