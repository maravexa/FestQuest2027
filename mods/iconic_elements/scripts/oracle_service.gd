extends RefCounted
## One atomic daily fortune per profile; revisiting reveals the saved award.
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const FILE_NAME := "iconic_elements_oracle.json"
const CURRENCY_ID := "iconic_elements:electrum"
const ZODIAC := ["", "Capricorn", "Scorpio", "Libra", "Taurus", "Aries", "Leo", "Pisces", "Virgo", "Aquarius", "Sagittarius", "Cancer", "Gemini"]
const PET_BATTLES := 3
const VISION_MATCHES := 7
const FORTUNE_OPENINGS := [
	"The sign of %s turns toward %s.",
	"Under %s, the Oracle draws %s from the dark.",
	"%s crosses the path of %s today.",
	"The wheel rests on %s and names %s.",
	"A %s current gathers around %s.",
	"The house of %s opens before %s.",
]
const FORTUNE_COUNSEL := [
	"Commit to the first clear choice, but leave room for one surprise.",
	"What looks delayed is gathering strength beyond your sight.",
	"Protect the resource you would usually spend first.",
	"A quiet ally will matter more than the loudest threat.",
	"Change your rhythm once and an old obstacle will lose its hold.",
	"Fortune favors patience until the field reveals its weakest edge.",
	"The smallest opening is enough if you act without hesitation.",
	"Keep one answer in reserve; the obvious path is not the only one.",
]

var catalog: RefCounted
var _season_catalog:RefCounted
var _reward_cards:Dictionary={}
var _season_enabled:=false
var collection = Collection.new()
var error := ""
var _profile_id := ""
var _scope := ""
var _record: Dictionary = {}

func configure(source: RefCounted) -> void:
	catalog = source
	_reward_cards=catalog.cards.duplicate()
	_season_enabled=ModLoader.is_mod_enabled("iconic_elements_s25") and ModLoader.is_mod_enabled("iconic_elements")
	# Keep a saved fortune readable after disabling its optional card pool.
	var backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
	if not backend.installed_record().is_empty():
		_season_catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").for_rewards(catalog.cards)
		if _season_catalog!=null and _season_catalog.error.is_empty():_reward_cards.merge(_season_catalog.cards,false)
	_profile_id = str(ProfileMgr.get_profile_id())
	_scope = ProfileMgr.get_profile_dir()
	collection.configure(catalog)
	error = str(collection.error)
	if error.is_empty():
		load_record()

func is_current() -> bool:
	return ProfileMgr.has_profile() and not _profile_id.is_empty() and str(ProfileMgr.get_profile_id()) == _profile_id and ProfileMgr.get_profile_dir() == _scope

static func utc_day() -> int:
	return int(floor(Time.get_unix_time_from_system() / 86400.0))

func load_record() -> bool:
	error = ""
	if not is_current():
		error = "This fortune belongs to the profile that opened Oracle."
		return false
	if ProfileJSON.recover(_scope) != OK:
		error = "Oracle could not recover a pending reward. Saved files were preserved."
		return false
	var loaded := ProfileJSON.read(_scope.path_join(FILE_NAME), {"version": 1, "last_day": -1,
		"card_id": "", "element": 0, "electrum": 0, "fortune_text": "", "pet_id": "", "pet_battles": 0})
	if loaded.error != OK or not _valid(loaded.data):
		error = "Oracle's saved fortune could not be read. Saved files were preserved."
		return false
	_record = loaded.data
	for key: String in ["version", "last_day", "element", "electrum", "pet_battles"]:
		_record[key] = int(_record.get(key, 0))
	_record["fortune_text"] = str(_record.get("fortune_text", ""))
	_record["pet_id"] = str(_record.get("pet_id", ""))
	_record["vision_matches"] = int(_record.get("vision_matches", 0))
	_record["vision_receipts"] = _record.get("vision_receipts", {}).duplicate(true)
	_record["pet_receipts"] = _record.get("pet_receipts", {}).duplicate(true)
	if not _record.card_id.is_empty() and _record.fortune_text.is_empty():
		_record.fortune_text = _fallback_fortune(_record)
	return true

func _valid(value: Dictionary) -> bool:
	if value.get("version") != 1 or not value.get("card_id") is String:
		return false
	for key: String in ["last_day", "element", "electrum", "pet_battles"]:
		var number: Variant = value.get(key)
		if key == "pet_battles" and number == null:
			number = 0
		if not (number is int or number is float) or not is_finite(float(number)) or float(number) != floorf(float(number)):
			return false
	if not value.get("fortune_text", "") is String or not value.get("pet_id", "") is String:
		return false
	var vision: Variant = value.get("vision_matches", 0)
	if not (vision is int or vision is float) or not is_finite(float(vision)) or float(vision) != floorf(float(vision)) or int(vision) < 0 or int(vision) > VISION_MATCHES:
		return false
	var receipts: Variant = value.get("vision_receipts", {})
	if not receipts is Dictionary: return false
	for identity: Variant in receipts:
		if not identity is String or identity.is_empty() or not receipts[identity] is bool: return false
	var pet_receipts: Variant = value.get("pet_receipts", {})
	if not pet_receipts is Dictionary: return false
	for identity: Variant in pet_receipts:
		if not identity is String or identity.is_empty() or not pet_receipts[identity] is String or pet_receipts[identity].is_empty(): return false
	var pet_id := str(value.get("pet_id", ""))
	var pet_battles := int(value.get("pet_battles", 0))
	if pet_battles < 0 or pet_battles > PET_BATTLES or pet_id.is_empty() != (pet_battles == 0):
		return false
	if not pet_id.is_empty():
		var pet: Dictionary = reward_card(pet_id)
		if pet.is_empty() or str(pet.get("kind", "")) != "creature" or bool(pet.get("upgraded", false)) or bool(pet.get("token", false)):
			return false
	if int(value.last_day) == -1:
		return value.card_id.is_empty() and value.element == 0 and value.electrum == 0 and pet_id.is_empty()
	return int(value.last_day) >= 0 and int(value.element) in range(1, 13) and int(value.electrum) >= 0 and _reward_cards.has(value.card_id) and int(_reward_cards[value.card_id].element) == int(value.element)

func reward_card(id:String)->Dictionary:return _reward_cards.get(id,{})

func current_fortune() -> Dictionary:
	return _record.duplicate(true) if load_record() else {}

func available(day: int = -1) -> bool:
	if not load_record():
		return false
	return (utc_day() if day < 0 else day) > int(_record.last_day)

func active_pet() -> Dictionary:
	if not load_record():
		return {}
	var id := str(_record.get("pet_id", ""))
	var battles := int(_record.get("pet_battles", 0))
	return {"id": id, "battles": battles} if not id.is_empty() and battles > 0 else {}

## Consume only after a non-PvP native match has successfully started. The expected id prevents a
## stale menu from spending a replacement pet rolled by another Oracle view.
func prepare_pet_admission(expected_id: String, match_identity: String = "") -> Dictionary:
	if not load_record() or expected_id.is_empty():
		return {"error": ERR_INVALID_DATA}
	if not match_identity.is_empty() and _record.pet_receipts.has(match_identity):
		return {"error": OK, "data": _record.duplicate(true), "already_applied": true} if str(_record.pet_receipts[match_identity]) == expected_id else {"error": ERR_INVALID_DATA}
	if str(_record.get("pet_id", "")) != expected_id or int(_record.get("pet_battles", 0)) <= 0:
		return {"error": ERR_UNAVAILABLE}
	var candidate := _record.duplicate(true)
	if not match_identity.is_empty():
		candidate.pet_receipts[match_identity] = expected_id
	candidate.pet_battles = int(candidate.pet_battles) - 1
	if int(candidate.pet_battles) == 0:
		candidate.pet_id = ""
	return {"error": OK, "data": candidate}

func consume_pet_battle(expected_id: String, match_identity: String = "") -> bool:
	var prepared := prepare_pet_admission(expected_id, match_identity)
	if int(prepared.error) != OK: return false
	if bool(prepared.get("already_applied", false)): return true
	var result := ProfileJSON.write(_scope.path_join(FILE_NAME), prepared.data)
	if result != OK:
		error = "Oracle could not record the pet battle (%s)." % error_string(result)
		return false
	_record = prepared.data
	return true

## Durable admission receipt; even an unassisted match is recorded so a later spin cannot
## retroactively spend a charge when that same match resumes.
func vision_remaining() -> int:
	return int(_record.get("vision_matches", 0)) if load_record() else 0

func consume_vision_match(identity: String) -> Error:
	if identity.is_empty(): return ERR_INVALID_PARAMETER
	if not load_record(): return ERR_CANT_OPEN
	if _record.vision_receipts.has(identity): return OK
	var candidate := _record.duplicate(true)
	var used: bool = int(candidate.vision_matches) > 0
	candidate.vision_receipts[identity] = used
	if used: candidate.vision_matches = int(candidate.vision_matches) - 1
	var result := ProfileJSON.write(_scope.path_join(FILE_NAME), candidate)
	if result != OK:
		error = "Oracle could not record this match. Retry or exit before playing."
		return result
	_record = candidate
	return OK

func eligible_cards(element: int, nymph: bool) -> Array[String]:
	var result: Array[String] = []
	for id: String in _reward_cards:
		var card: Dictionary = _reward_cards[id]
		if card.get("season", "") == "s25" and not _season_enabled: continue
		if int(card.element) != element or bool(card.upgraded) or bool(card.get("token", false)) or str(card.name).begins_with("Mark of "):
			continue
		if "pillar" in card.get("flags", []) and int(card.rarity) == 0:
			continue
		if (int(card.rarity) == 15) == nymph:
			result.append(id)
	result.sort()
	return result

func eligible_pets() -> Array[String]:
	var result: Array[String] = []
	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		if str(card.get("kind", "")) == "creature" and not bool(card.get("upgraded", false)) and not bool(card.get("token", false)):
			result.append(id)
	result.sort()
	return result

func fortune_text(fortune: Dictionary = {}) -> String:
	var source := _record if fortune.is_empty() else fortune
	var saved := str(source.get("fortune_text", ""))
	return saved if not saved.is_empty() else _fallback_fortune(source)

func _fallback_fortune(fortune: Dictionary) -> String:
	var id := str(fortune.get("card_id", ""))
	var card: Dictionary = catalog.cards.get(id, {})
	if card.is_empty():
		return "The wheel is silent. Return when another fortune can be drawn."
	var element := int(fortune.get("element", card.get("element", 0)))
	var seed_value := hash([id, int(fortune.get("last_day", 0))])
	var opening: String = FORTUNE_OPENINGS[int(posmod(seed_value, FORTUNE_OPENINGS.size()))]
	var counsel_seed := floori(float(seed_value) / FORTUNE_OPENINGS.size())
	var counsel: String = FORTUNE_COUNSEL[int(posmod(counsel_seed, FORTUNE_COUNSEL.size()))]
	return (opening % [str(catalog.ELEMENTS[element]), str(card.get("name", "your card"))]) + " " + counsel

func _roll_fortune(card: Dictionary, element: int, rng: RandomNumberGenerator) -> String:
	var opening: String = FORTUNE_OPENINGS[rng.randi_range(0, FORTUNE_OPENINGS.size() - 1)]
	var counsel: String = FORTUNE_COUNSEL[rng.randi_range(0, FORTUNE_COUNSEL.size() - 1)]
	return (opening % [str(catalog.ELEMENTS[element]), str(card.get("name", "your card"))]) + " " + counsel

## The injected seed/day supports isolated boundary tests; UI uses the system UTC day.
func claim(day: int = -1, seed_value: int = -1) -> Dictionary:
	if not load_record() or not collection.load_profile():
		return {"ok": false, "error": error if not error.is_empty() else collection.error}
	if collection.needs_starter():
		return {"ok": false, "error": "Choose your starter deck before visiting Oracle."}
	var today := utc_day() if day < 0 else day
	if today <= int(_record.last_day):
		return {"ok": true, "fresh": false, "fortune": _record.duplicate(true)}
	var rng := RandomNumberGenerator.new()
	if seed_value < 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	var element := rng.randi_range(1, 12)
	# The pinned Original oracle uses a 3% nymph roll. Each fortune is an elemental
	# card so the element/zodiac/card presentation always describes one award.
	var candidates := eligible_cards(element, rng.randi_range(0, 99) < 3)
	if candidates.is_empty():
		return {"ok": false, "error": "No Oracle cards are available for this element."}
	var id := candidates[rng.randi_range(0, candidates.size() - 1)]
	var pets := eligible_pets()
	if pets.is_empty():
		return {"ok": false, "error": "No Oracle pets are available."}
	var pet_id := pets[rng.randi_range(0, pets.size() - 1)]
	var is_season:bool=str(reward_card(id).get("season",""))=="s25"
	var reward_collection:RefCounted=collection
	var reward_file:String=Collection.FILE_NAME
	if is_season:
		reward_collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd").new()
		reward_collection.configure(_season_catalog)
		reward_file=reward_collection.FILE_NAME
	var prepared: Dictionary = reward_collection.prepare_grant([id])
	if prepared.error != OK:
		return {"ok": false, "error": "Oracle could not prepare your card reward."}
	var electrum: int = preload("res://mods/iconic_elements/scripts/economy_policy.gd").sell_price(reward_card(id))
	var fortune := {"version": 1, "last_day": today, "card_id": id, "element": element,
		"electrum": electrum, "fortune_text": _roll_fortune(reward_card(id), element, rng),
		"pet_id": pet_id, "pet_battles": PET_BATTLES,
		"vision_matches": VISION_MATCHES, "vision_receipts": _record.get("vision_receipts", {}).duplicate(true),
		"pet_receipts": _record.get("pet_receipts", {}).duplicate(true)}
	var status := CurrencyMgr.apply_currency_transaction(CURRENCY_ID, "oracle:%d" % today, electrum,
		{FILE_NAME: fortune, reward_file: prepared.data}, _profile_id)
	if status != OK:
		error = "Oracle could not finish saving (%s). Reopen Oracle to recover your fortune." % error_string(status)
		return {"ok": false, "error": error}
	_record = fortune
	collection.load_profile()
	return {"ok": true, "fresh": true, "fortune": fortune.duplicate(true)}
