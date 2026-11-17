## Profile-owned TD roster, qualified campaign progress and exactly-once run settlement.
## Global save slots are migration input; an existing profile file remains authoritative.
extends Node

const Spoils = preload("res://icons_td/scripts/data/td_spoils.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const CoreRewards = preload("res://shared/progression/core_campaign_rewards.gd")
var _storage_revision := 0

const Roster = preload("res://icons_td/scripts/data/td_roster_policy.gd")
const FILE_NAME: String = "icons_td.json"
const SAVE_VERSION: int = 2
const DECK_SIZE: int = 8
const CAMPAIGN_IDS: Array[StringName] = [
	&"td_l1_harbor_approach", &"td_l2_market_row", &"td_l3_guild_gate",
	&"td_l4_inner_keep",
]

const ENDLESS_ID: StringName = &"td_l5_throne_siege"
const BUILT_IN_IDS: Array[StringName] = [
	&"td_l1_harbor_approach", &"td_l2_market_row", &"td_l3_guild_gate",
	&"td_l4_inner_keep", ENDLESS_ID,
]

signal deck_changed(card_ids: Array)
signal progress_changed
signal persistence_failed(reason: String)

var _state: Dictionary = {}
var _profile_id: String = ""
var _load_failed: bool = false
var _last_error: String = ""

func _ready() -> void:
	reload_from_disk()

func _profile() -> Node:
	return get_node("/root/ProfileMgr")

func _current_profile_id() -> String:
	return _profile().get_profile_id() if _profile().has_profile() else ""

func _empty_state(owner: String) -> Dictionary:
	return {"version": SAVE_VERSION, "profile_id": owner, "deck": [], "reserve_ids": [],
		"campaign_clears": {}, "campaign_wins": {}, "opponent_results": {}, "legacy_unlocked": [], "stats": {}, "settled_runs": {}, "spoils_runs": {},
		"legacy_clears": {}, "legacy_imports": {}, "decks": {}, "active_deck": ""}

func get_last_error() -> String:
	return _last_error

func get_deck() -> Array[StringName]:
	_ensure_profile()
	var result: Array[StringName] = []
	for id: Variant in _state.get("deck", []):
		result.append(StringName(str(id)))
	return result

func get_reserve_ids() -> Array:
	_ensure_profile()
	return _state.get("reserve_ids", []).duplicate()

func get_legacy_clears() -> Dictionary:
	_ensure_profile()
	return _state.get("legacy_clears", {}).duplicate(true)

func has_deck() -> bool:
	return not get_deck().is_empty()

func set_deck(card_ids: Array) -> bool:
	_ensure_profile()
	var candidate: Dictionary = _state.duplicate(true)
	_apply_roster(candidate, card_ids)
	_sync_active_record(candidate)
	return _commit(candidate)

## Named TD decks stay in this profile store, independently of the TCG deck library.
func get_named_decks() -> Array[DeckDefinition]:
	_ensure_profile()
	var decks: Array[DeckDefinition] = []
	for name: String in _state.get("decks", {}):
		decks.append(_deck_resource(name, _state.decks[name]))
	return decks

func get_named_deck(name: StringName) -> DeckDefinition:
	_ensure_profile()
	var record: Variant = _state.get("decks", {}).get(str(name))
	return _deck_resource(str(name), record) if record is Dictionary else null

func get_active_named_deck() -> DeckDefinition:
	_ensure_profile()
	return get_named_deck(StringName(str(_state.get("active_deck", ""))))

func save_named_deck(name: String, ids: Array, portrait: StringName = &"") -> bool:
	_ensure_profile()
	name = name.strip_edges()
	if name.is_empty() or name.length() > 64:
		return _deck_error("Give the deck a name of 1–64 characters.")
	var normalized: Dictionary = Roster.normalize(ids)
	if not normalized.errors.is_empty() or normalized.card_ids.size() != ids.size():
		return _deck_error("Choose distinct owned TD cards, with at most four Icons and four Specials.")
	var has_icon: bool = false
	for id: StringName in normalized.card_ids:
		has_icon = has_icon or CardDatabase.get_card(id).card_class == Constants.CardClass.ICON
	if not has_icon:
		return _deck_error("A TD deck needs at least one owned Icon.")
	var candidate: Dictionary = _state.duplicate(true)
	var reserve: Array = candidate.decks.get(name, {}).get("reserve_ids", []).duplicate()
	for id: StringName in normalized.card_ids:
		reserve.erase(str(id))
	candidate.decks[name] = {"card_ids": normalized.card_ids, "profile_card_id": str(portrait), "reserve_ids": reserve}
	candidate.active_deck = name
	_apply_roster(candidate, normalized.card_ids)
	return _commit(candidate)

func select_named_deck(name: StringName) -> bool:
	_ensure_profile()
	if not _state.decks.has(str(name)):
		return _deck_error("That TD deck is no longer available.")
	var candidate: Dictionary = _state.duplicate(true)
	candidate.active_deck = str(name)
	_apply_roster(candidate, candidate.decks[str(name)].card_ids)
	return _commit(candidate)

func delete_named_deck(name: StringName) -> bool:
	_ensure_profile()
	if not _state.decks.has(str(name)):
		return false
	var candidate: Dictionary = _state.duplicate(true)
	candidate.decks.erase(str(name))
	if candidate.active_deck == str(name):
		candidate.active_deck = candidate.decks.keys()[0] if not candidate.decks.is_empty() else ""
		candidate.deck = candidate.decks[candidate.active_deck].card_ids.duplicate() if candidate.active_deck != "" else []
	return _commit(candidate)

func set_named_deck_portrait(name: StringName, card_id: StringName, working_ids: Array) -> bool:
	_ensure_profile()
	var card: CardDefinition = CardDatabase.get_card(card_id)
	if not _state.decks.has(str(name)) or card_id not in working_ids or not Roster.is_eligible(card) or card.card_class != Constants.CardClass.ICON:
		return _deck_error("Choose an owned Icon from this deck for its portrait.")
	var candidate: Dictionary = _state.duplicate(true)
	candidate.decks[str(name)].profile_card_id = str(card_id)
	return _commit(candidate)

func _deck_error(message: String) -> bool:
	_last_error = message
	return false

func _deck_resource(name: String, record: Dictionary) -> DeckDefinition:
	var deck := DeckDefinition.new()
	deck.deck_name = name
	for id: Variant in record.get("card_ids", []):
		deck.card_ids.append(StringName(str(id)))
	deck.profile_card_id = StringName(str(record.get("profile_card_id", "")))
	deck.set_meta("use_local_portrait", true)
	return deck

func _sync_active_record(candidate: Dictionary) -> void:
	var name: String = str(candidate.get("active_deck", ""))
	if name.is_empty() and not candidate.deck.is_empty():
		name = "TD Deck"
		candidate.active_deck = name
	if name.is_empty():
		return
	var record: Dictionary = candidate.decks.get(name, {"profile_card_id": "", "reserve_ids": []}).duplicate(true)
	record.card_ids = candidate.deck.duplicate()
	candidate.decks[name] = record

func add_to_deck(card_id: StringName) -> bool:
	var ids := get_deck()
	if not Roster.can_add(ids, card_id):
		return false
	ids.append(card_id)
	return set_deck(ids)

func remove_from_deck(card_id: StringName) -> bool:
	var ids := get_deck()
	if card_id not in ids:
		return false
	ids.erase(card_id)
	return set_deck(ids)

func clear_deck() -> bool:
	return set_deck([])

func _apply_roster(candidate: Dictionary, ids: Array) -> void:
	var normalized: Dictionary = Roster.normalize(ids)
	candidate["deck"] = normalized["card_ids"]
	var reserve: Array = candidate.get("reserve_ids", []).duplicate()
	for id: Variant in normalized["reserve_ids"]:
		if str(id) not in reserve:
			reserve.append(str(id))
	for id: Variant in normalized["card_ids"]:
		reserve.erase(str(id))
	candidate["reserve_ids"] = reserve

## Legacy direct calls preserve evidence without manufacturing campaign provenance.
func record_clear(level_id: StringName, stars: int) -> bool:
	_ensure_profile()
	var candidate: Dictionary = _state.duplicate(true)
	var legacy: Dictionary = candidate["legacy_clears"]
	legacy[str(level_id)] = maxi(int(legacy.get(str(level_id), 0)), clampi(stars, 0, 3))
	return _commit(candidate)

func is_cleared(level_id: StringName) -> bool:
	return get_stars(level_id) > 0

func get_stars(level_id: StringName) -> int:
	_ensure_profile()
	return int(_state.get("campaign_clears", {}).get(str(level_id), 0))

func get_cleared_count() -> int:
	_ensure_profile()
	return _state.get("campaign_clears", {}).size()

func has_campaign_completion(minimum_stars: int = 1) -> bool:
	for id: StringName in CAMPAIGN_IDS:
		if get_stars(id) < minimum_stars:
			return false
	return true

func get_best_stars() -> int:
	var best: int = 0
	for id: StringName in CAMPAIGN_IDS:
		best = maxi(best, get_stars(id))
	return best

func get_stat(key: String) -> int:
	_ensure_profile()
	return int(_state.get("stats", {}).get(key, 0))

func _qualified_run(run: Dictionary) -> bool:
	return str(run.get("mode", "")) == "campaign" \
		and StringName(str(run.get("level_id", ""))) in TDCampaignCatalog.all_ids() \
		and is_season_unlocked(TDCampaignCatalog.season_for(StringName(str(run.get("level_id", ""))))) \
		and not bool(run.get("developer", true)) and not bool(run.get("modded", true))

## Caller passes the session's immutable launch provenance and terminal engine metrics.
## A failed write leaves both memory and the previous file unchanged, so the same run can retry.
func settle_run(run: Dictionary, won: bool, stars: int, summary: Dictionary) -> Dictionary:
	_ensure_profile()
	var id: String = str(run.get("run_id", ""))
	var qualified: bool = _qualified_run(run)
	if not qualified:
		var reason: String = "Practice: custom maps do not grant Campaign progress."
		if str(run.get("mode", "")) != "campaign": reason = "Practice: Quick Play does not grant Campaign progress."
		elif bool(run.get("developer", false)): reason = "Practice: a battle cheat was used. Campaign stars and wins are not awarded."
		elif bool(run.get("modded", false)): reason = "Practice: user-installed TD gameplay mods are active. Campaign stars and wins are not awarded."
		return _result(true, false, false, reason)
	if id.is_empty() or _profile_id.is_empty() or str(run.get("profile_id", "")) != _profile_id:
		return _result(false, true, false, "The initiating profile is not active.")
	if _state["settled_runs"].has(id):
		return _result(true, true, true, "Already saved.")
	var candidate: Dictionary = _state.duplicate(true)
	candidate["settled_runs"][id] = true
	var stats: Dictionary = candidate["stats"]
	stats["boss_kills"] = int(stats.get("boss_kills", 0)) + maxi(0, int(summary.get("boss_kills", 0)))
	stats["best_tower_level"] = maxi(int(stats.get("best_tower_level", 0)), clampi(int(summary.get("max_tower_level", 0)), 0, 4))
	stats["early_waves"] = int(stats.get("early_waves", 0)) + maxi(0, int(summary.get("early_waves", 0)))
	if int(summary.get("specials_unlocked", -1)) == 0 and not bool(summary.get("forfeited", true)) and int(summary.get("highest_wave", 0)) > 0:
		stats["matches_without_specials"] = int(stats.get("matches_without_specials", 0)) + 1
	stats["max_special_kills"] = maxi(int(stats.get("max_special_kills", 0)), maxi(0, int(summary.get("max_special_kills", 0))))
	var level_key := StringName(str(run.get("level_id", "")))
	var endless: bool = TDCampaignCatalog.is_endless(level_key)
	if endless:
		var key: String = TDCampaignCatalog.best_wave_key(TDCampaignCatalog.season_for(level_key))
		stats[key] = maxi(int(stats.get(key, 0)), maxi(0, int(summary.get("highest_wave", 0))))
	if won and not endless:
		var level_id: String = str(run["level_id"])
		candidate["campaign_clears"][level_id] = maxi(int(candidate["campaign_clears"].get(level_id, 0)), clampi(stars, 1, 3))
		candidate.campaign_wins[level_id] = int(candidate.campaign_wins.get(level_id, 0)) + 1
		candidate.spoils_runs[id] = Spoils.freeze(run)
		var opponent: String = str(run.get("opponent_id", ""))
		if not opponent.is_empty():
			var opponents: Dictionary = candidate.opponent_results.get(level_id, {})
			var record: Dictionary = opponents.get(opponent, {"wins": 0, "stars": 0})
			record.wins = int(record.wins) + 1
			record.stars = maxi(int(record.stars), clampi(stars, 1, 3))
			opponents[opponent] = record
			candidate.opponent_results[level_id] = opponents
		stats["best_winning_tower_level"] = maxi(int(stats.get("best_winning_tower_level", 0)), clampi(int(summary.get("max_tower_level", 0)), 0, 4))
		var casts: Variant = summary.get("distinct_specials_cast", 0)
		var count: int = 0
		if casts is Array:
			var unique: Dictionary = {}
			for card_id: Variant in casts:
				unique[str(card_id)] = true
			count = unique.size()
		else:
			count = int(casts)
		stats["best_winning_distinct_specials"] = maxi(int(stats.get("best_winning_distinct_specials", 0)), clampi(count, 0, 4))
	if not _commit(candidate):
		return _result(false, true, false, _last_error)
	var achievements: Node = get_node_or_null("/root/AchievementMgr")
	if achievements != null:
		achievements.check_all()
	return _result(true, true, false, "Campaign result saved.")

func _result(saved: bool, qualified: bool, duplicate: bool, reason: String) -> Dictionary:
	return {"saved": saved, "qualified": qualified, "duplicate": duplicate, "reason": reason}

func serialize() -> Dictionary:
	_ensure_profile()
	return _state.duplicate(true)

## Importing an old slot never relabels unprovenanced clears as Campaign wins.
## Cross-profile snapshots are retained for review but never applied to the active profile.
func deserialize(data: Dictionary) -> bool:
	_ensure_profile()
	if data.is_empty():
		return true
	var modern: bool = _integer(data.get("version", 0)) >= SAVE_VERSION
	var owner: String = str(data.get("profile_id", ""))
	if modern and _integer(data.get("version", 0)) == SAVE_VERSION and owner == _profile_id:
		if FileAccess.file_exists(_profile().get_profile_path(FILE_NAME)):
			return true  # Profile storage wins over older/global slot snapshots.
		return _commit(_validated_state(data))
	var candidate: Dictionary = _state.duplicate(true)
	var digest: String = JSON.stringify(data).sha256_text()
	if candidate["legacy_imports"].has(digest):
		return true
	candidate["legacy_imports"][digest] = data.duplicate(true)
	if not modern:
		if data.get("deck", null) is Array:
			# Keep the existing chosen deck; imported/displaced cards remain recoverable.
			if candidate["deck"].is_empty():
				_apply_roster(candidate, data["deck"])
			else:
				for raw: Variant in data["deck"]:
					if str(raw) not in candidate["reserve_ids"]:
						candidate["reserve_ids"].append(str(raw))
		if data.get("cleared", null) is Dictionary:
			for raw: Variant in data["cleared"]:
				candidate["legacy_clears"][str(raw)] = data["cleared"][raw]
	_sync_active_record(candidate)
	return _commit(candidate)

func reset_for_new_profile() -> void:
	_profile_id = _current_profile_id()
	_storage_revision = ProfileJSON.revision(_profile().get_profile_dir()) if not _profile_id.is_empty() else 0
	_state = _empty_state(_profile_id)
	_load_failed = false
	_last_error = ""
	if not _profile_id.is_empty():
		_commit(_state.duplicate(true))
	else:
		_emit_state()

func reload_from_disk() -> void:
	var previous_owner := _profile_id
	var previous_state := _state
	_profile_id = _current_profile_id()
	_state = _empty_state(_profile_id)
	_load_failed = false
	_last_error = ""
	if _profile_id.is_empty():
		_emit_state()
		return
	var recovery := ProfileJSON.recover(_profile().get_profile_dir())
	_storage_revision = ProfileJSON.revision(_profile().get_profile_dir())
	if recovery != OK:
		if previous_owner == _profile_id: _state = previous_state
		_load_failed = true
		_fail("TD reward recovery could not complete; saved files are preserved.")
		return
	var path: String = _profile().get_profile_path(FILE_NAME)
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		var parsed: Variant = null
		if file != null:
			var json := JSON.new()
			if json.parse(file.get_as_text()) == OK:
				parsed = json.data
			file.close()
		if not parsed is Dictionary or str(parsed.get("profile_id", "")) != _profile_id or _integer(parsed.get("version", 0)) != SAVE_VERSION or not Spoils.valid_records(parsed.get("spoils_runs", {}), _profile_id):
			_load_failed = true
			_fail("TD progress could not be read; the existing file was preserved.")
		else:
			_state = _validated_state(parsed)
	_emit_state()

func _validated_state(data: Dictionary) -> Dictionary:
	var result: Dictionary = _empty_state(_profile_id)
	for key: String in ["stats", "settled_runs", "spoils_runs", "legacy_clears", "legacy_imports"]:
		if data.get(key, null) is Dictionary:
			result[key] = data[key].duplicate(true)
	if data.get("reserve_ids", null) is Array:
		result["reserve_ids"] = data["reserve_ids"].duplicate()
	if data.get("deck", null) is Array:
		_apply_roster(result, data["deck"])
	if data.get("decks", null) is Dictionary:
		for raw_name: Variant in data.decks:
			var name: String = str(raw_name)
			var raw: Variant = data.decks[raw_name]
			if name.strip_edges().is_empty() or not raw is Dictionary or not raw.get("card_ids", null) is Array:
				continue
			var normalized: Dictionary = Roster.normalize(raw.card_ids)
			var reserve: Array = raw.get("reserve_ids", []).duplicate() if raw.get("reserve_ids", null) is Array else []
			for id: Variant in normalized.reserve_ids:
				if str(id) not in reserve: reserve.append(str(id))
			result.decks[name] = {"card_ids": normalized.card_ids, "profile_card_id": str(raw.get("profile_card_id", "")), "reserve_ids": reserve}
		var active: String = str(data.get("active_deck", ""))
		if not result.decks.has(active) and not result.decks.is_empty(): active = str(result.decks.keys()[0])
		if result.decks.has(active):
			result.active_deck = active
			result.deck = result.decks[active].card_ids.duplicate()
	_sync_active_record(result)
	var cleared: Variant = data.get("campaign_clears", {})
	if cleared is Dictionary:
		if int(cleared.get(str(ENDLESS_ID), 0)) > 0:
			result.legacy_clears[str(ENDLESS_ID)] = maxi(int(result.legacy_clears.get(str(ENDLESS_ID), 0)), clampi(int(cleared[str(ENDLESS_ID)]), 0, 3))
		for id: StringName in TDCampaignCatalog.all_ids(true):
			var stars: int = clampi(_integer(cleared.get(str(id), 0)), 0, 3)
			if stars > 0:
				result["campaign_clears"][str(id)] = stars
	var wins: Variant = data.get("campaign_wins", null)
	if wins is Dictionary:
		for id: StringName in TDCampaignCatalog.all_ids(true): result.campaign_wins[str(id)] = maxi(0, _integer(wins.get(str(id), 0)))
	else:
		# Earlier saves know best stars, not repeat-win totals; preserve their open tiers.
		for index: int in CAMPAIGN_IDS.size():
			if int(result.campaign_clears.get(str(CAMPAIGN_IDS[index]), 0)) > 0:
				result.campaign_wins[str(CAMPAIGN_IDS[index])] = 1
				result.legacy_unlocked.append(str(BUILT_IN_IDS[index + 1]))
	for id: Variant in data.get("legacy_unlocked", []) if data.get("legacy_unlocked", []) is Array else []:
		if StringName(str(id)) in TDCampaignCatalog.all_ids() and str(id) not in result.legacy_unlocked: result.legacy_unlocked.append(str(id))
	var opponents: Variant = data.get("opponent_results", {})
	if opponents is Dictionary:
		for level_id: StringName in TDCampaignCatalog.all_ids(true):
			var records: Variant = opponents.get(str(level_id), {})
			if not records is Dictionary: continue
			result.opponent_results[str(level_id)] = {}
			for opponent: Variant in records:
				var record: Variant = records[opponent]
				if record is Dictionary:
					result.opponent_results[str(level_id)][str(opponent)] = {"wins": maxi(0, _integer(record.get("wins", 0))), "stars": clampi(_integer(record.get("stars", 0)), 0, 3)}
	for key: Variant in result["stats"]:
		result["stats"][key] = maxi(0, _integer(result["stats"][key]))
	return result

func _integer(value: Variant) -> int:
	if value is int:
		return value
	if value is float and is_finite(value):
		return int(value)
	if value is String and value.is_valid_int():
		return value.to_int()
	return 0

func _ensure_profile() -> void:
	if not _current_profile_id().is_empty():
		var scope: String = _profile().get_profile_dir()
		if FileAccess.file_exists(scope.path_join(ProfileJSON.JOURNAL)) or ProfileJSON.revision(scope) != _storage_revision:
			reload_from_disk()
	if _profile_id != _current_profile_id() or _state.is_empty():
		reload_from_disk()

func _commit(candidate: Dictionary) -> bool:
	if _profile_id.is_empty() or _profile_id != _current_profile_id():
		return _fail("Create or select a profile before saving TD progress.")
	if _load_failed:
		return _fail("TD progress could not be read; repair or restore its file before saving.")
	var recovery := ProfileJSON.recover(_profile().get_profile_dir())
	if recovery != OK: return _fail("TD reward recovery is pending; retry saving.")
	if ProfileJSON.revision(_profile().get_profile_dir()) != _storage_revision:
		reload_from_disk()
		return _fail("TD rewards recovered. Retry saving with current progress.")
	if not Spoils.valid_records(candidate.get("spoils_runs", {}), _profile_id): return _fail("TD reward records are unsupported; saved files are preserved.")
	var path: String = _profile().get_profile_path(FILE_NAME)
	var temporary: String = path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _fail("TD progress could not be saved. Previous progress is unchanged; retry when storage is available.")
	file.store_string(JSON.stringify(candidate, "\t"))
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return _fail("TD progress could not be committed. Previous progress is unchanged; retry saving.")
	_state = candidate
	_last_error = ""
	_emit_state()
	return true

func _fail(reason: String) -> bool:
	_last_error = reason
	persistence_failed.emit(reason)
	return false

func _emit_state() -> void:
	deck_changed.emit(get_deck())
	progress_changed.emit()

## Reuse the Standard TCG thresholds while retaining TD-owned counters and Endless identity.
func tier_prerequisite(level_id: StringName) -> Dictionary:
	var levels: Array[StringName] = TDCampaignCatalog.ids(TDCampaignCatalog.season_for(level_id))
	var index: int = levels.find(level_id)
	if index <= 0: return {}
	var tier: String = ["common", "odd", "rare", "exotic", "tournament"][index]
	return {"level_id": levels[index - 1], "tier": StatsMgr.TIER_PREREQS[tier].tier, "wins": StatsMgr.TIER_PREREQS[tier].wins}

func get_campaign_wins(level_id: StringName) -> int:
	_ensure_profile()
	return int(_state.campaign_wins.get(str(level_id), 0))

func is_tier_unlocked(level_id: StringName) -> bool:
	_ensure_profile()
	if level_id not in TDCampaignCatalog.all_ids() or not is_season_unlocked(TDCampaignCatalog.season_for(level_id)): return false
	if str(level_id) in _state.legacy_unlocked: return true
	var req: Dictionary = tier_prerequisite(level_id)
	return req.is_empty() or get_campaign_wins(req.level_id) >= int(req.wins)

func is_rarity_unlocked(tier: int) -> bool:
	if tier < 0 or tier > 4: return false
	for season: int in TDCampaignCatalog.shipped_seasons():
		if is_tier_unlocked(TDCampaignCatalog.ids(season)[tier]): return true
	return false

func get_opponent_result(level_id: StringName, opponent: StringName) -> Dictionary:
	_ensure_profile()
	return _state.opponent_results.get(str(level_id), {}).get(str(opponent), {"wins": 0, "stars": 0}).duplicate(true)

func dev_set_progress(level_id: StringName, wins: int, stars: int) -> bool:
	if not DevTools.is_button_visible() or level_id not in TDCampaignCatalog.all_ids(true) or wins < 0 or stars < 0 or stars > 3: return false
	_ensure_profile()
	var candidate: Dictionary = _state.duplicate(true)
	candidate.campaign_wins[str(level_id)] = wins
	if stars > 0: candidate.campaign_clears[str(level_id)] = stars
	else: candidate.campaign_clears.erase(str(level_id))
	return _commit(candidate)

func dev_unlock_tier(level_id: StringName) -> bool:
	if not DevTools.is_button_visible() or level_id not in TDCampaignCatalog.all_ids(): return false
	_ensure_profile()
	var candidate: Dictionary = _state.duplicate(true)
	var levels: Array[StringName] = TDCampaignCatalog.ids(TDCampaignCatalog.season_for(level_id))
	for index: int in range(1, levels.find(level_id) + 1):
		var req: Dictionary = tier_prerequisite(levels[index])
		candidate.campaign_wins[str(req.level_id)] = maxi(int(candidate.campaign_wins.get(str(req.level_id), 0)), int(req.wins))
	return _commit(candidate)

## Compatibility entry point: new frozen rewards settle atomically; legacy flags stay consumed.
func claim_spoils(run: Dictionary) -> bool:
	var plan := spoils_plan(run)
	if plan.has("spins") and not plan.claimed: return settle_spoils(run, plan.spins.size()) == OK
	return false

func spoils_plan(run: Dictionary) -> Dictionary:
	_ensure_profile()
	if _load_failed or _profile_id.is_empty() or run.get("profile_id") != _profile_id: return {}
	var plan: Dictionary = _state.spoils_runs.get(str(run.get("run_id", "")), {})
	return plan.duplicate(true) if plan.get("version") == 1 and plan.get("run") == run else {}

func has_unclaimed_spoils(run: Dictionary) -> bool:
	_ensure_profile()
	var id: String = str(run.get("run_id", ""))
	return not _load_failed and not _profile_id.is_empty() and run.get("profile_id") == _profile_id and _state.spoils_runs.has(id) and not bool(_state.spoils_runs[id].get("claimed", true))

func pending_spoils() -> Dictionary:
	_ensure_profile()
	if _load_failed: return {}
	for plan: Dictionary in _state.get("spoils_runs", {}).values():
		if plan.get("version") == 1 and not plan.claimed: return plan.run.duplicate(true)
	return {}

## The profile journal commits currency, inventory/skins/art and cursor together.
func settle_spoils(run: Dictionary, count: int) -> Error:
	var plan := spoils_plan(run)
	if plan.is_empty() or run.get("profile_id") != _current_profile_id(): return ERR_UNAUTHORIZED
	if count < 0 or count > plan.spins.size(): return ERR_INVALID_PARAMETER
	if int(plan.cursor) > 0:
		var receipt: Dictionary = CurrencyMgr.profile_transaction_status(plan.transaction, _profile_id)
		if receipt.error != OK: return receipt.error
		if not receipt.applied: return ERR_FILE_CORRUPT
	if count <= int(plan.cursor): return OK
	var identity := Spoils.identity(str(run.run_id), count)
	var status: Dictionary = CurrencyMgr.profile_transaction_status(identity, _profile_id)
	if status.error != OK: return status.error
	# Receipt lookup may complete an interrupted journal: use its after-image.
	plan = spoils_plan(run)
	if plan.is_empty(): return ERR_FILE_CORRUPT
	if count <= int(plan.cursor):
		CoreRewards.publish_batch(_profile_id, {}, "td_reward")
		return OK
	if status.applied: return ERR_FILE_CORRUPT
	var documents := {}
	var prepared := CoreRewards.prepare_batch(_profile_id, str(run.run_id), plan, int(plan.cursor), count, documents, "icons_td")
	if prepared.error != OK: return prepared.error
	var candidate: Dictionary = _state.duplicate(true)
	candidate.spoils_runs[str(run.run_id)].cursor = count
	candidate.spoils_runs[str(run.run_id)].claimed = count == plan.spins.size()
	candidate.spoils_runs[str(run.run_id)].transaction = identity
	documents[FILE_NAME] = candidate
	var owner := _profile_id
	var result: Error = CurrencyMgr.apply_profile_transaction(identity, int(prepared.delta), documents, owner, false, true, "Campaign reel rewards", "icons_td", "doubloons", int(prepared.delta))
	if result == OK:
		reload_from_disk()
		CoreRewards.publish_batch(owner, prepared, "td_reward")
	return result

## Restores only the enclosing owner and frozen provenance; identities/outcomes stay unchanged.
func rebind_imported_document(staged_dir: String, target_id: String) -> bool:
	var path := staged_dir.path_join(FILE_NAME)
	if not FileAccess.file_exists(path): return true
	if ProfileJSON.recover(staged_dir) != OK: return false
	var loaded := ProfileJSON.read(path)
	if loaded.error != OK or loaded.data.get("version") != SAVE_VERSION or not loaded.data.get("profile_id") is String: return false
	if not Spoils.valid_records(loaded.data.get("spoils_runs", {}), loaded.data.profile_id): return false
	var document: Dictionary = loaded.data.duplicate(true)
	document.profile_id = target_id
	for plan: Dictionary in document.get("spoils_runs", {}).values():
		if plan.has("version"): plan.run.profile_id = target_id
	return ProfileJSON.write(path, document) == OK

func is_season_unlocked(season: int) -> bool:
	if not BuildProfile.ships_season(season): return false
	if season == Constants.Season.S25: return true
	return season == Constants.Season.S26 and get_stat("endless_best_wave") >= TDCampaignCatalog.S26_UNLOCK_WAVE

## Live milestones commit before achievements and are retried by terminal settlement.
func record_tower_level(run: Dictionary, level: int) -> bool:
	_ensure_profile()
	if level < 4 or not _qualified_run(run): return false
	if _profile_id.is_empty() or str(run.get("profile_id", "")) != _profile_id: return false
	if get_stat("best_tower_level") >= 4: return true
	var candidate: Dictionary = _state.duplicate(true)
	candidate.stats.best_tower_level = 4
	return _commit_milestone(candidate)

func record_endless_milestone(run: Dictionary, wave: int) -> bool:
	_ensure_profile()
	var level := StringName(str(run.get("level_id", "")))
	if wave < 69 or not TDCampaignCatalog.is_endless(level) or not _qualified_run(run): return false
	if _profile_id.is_empty() or str(run.get("profile_id", "")) != _profile_id: return false
	var key: String = TDCampaignCatalog.best_wave_key(TDCampaignCatalog.season_for(level))
	if get_stat(key) >= 69: return true
	var candidate: Dictionary = _state.duplicate(true)
	candidate.stats[key] = wave
	return _commit_milestone(candidate)

func _commit_milestone(candidate: Dictionary) -> bool:
	if not _commit(candidate): return false
	var achievements: Node = get_node_or_null("/root/AchievementMgr")
	if achievements != null: achievements.check_all()
	return true

func dev_unlock_season26() -> bool:
	if not DevTools.is_button_visible() or not BuildProfile.ships_season(Constants.Season.S26): return false
	_ensure_profile()
	var candidate: Dictionary = _state.duplicate(true)
	candidate.stats.endless_best_wave = maxi(int(candidate.stats.get("endless_best_wave", 0)), TDCampaignCatalog.S26_UNLOCK_WAVE)
	return _commit(candidate)

## Optional roster-store shop policy used by the shared deck builder.
func is_shop_card_visible(card: CardDefinition) -> bool:
	return Roster.is_eligible(card, false)

func is_shop_card_unlocked(card: CardDefinition) -> bool:
	if not is_shop_card_visible(card): return false
	if card.season == Constants.Season.MOD: return true
	if CardCollectionMgr.has_card(card.id) or StatsMgr.is_card_unlock_purchased(card.id): return true
	if card.card_class == Constants.CardClass.ICON and card.rarity == Constants.Rarity.EXOTIC: return false
	return is_tier_unlocked(TDCampaignCatalog.ids(card.season)[clampi(card.rarity, 0, 3)])

func can_purchase_shop_unlock(card: CardDefinition) -> bool:
	return is_shop_card_visible(card) and not is_shop_card_unlocked(card) and card.card_class == Constants.CardClass.ICON and card.rarity == Constants.Rarity.EXOTIC and is_tier_unlocked(TDCampaignCatalog.ids(card.season)[3])

func shop_card_lock_reason(card: CardDefinition) -> String:
	if not is_shop_card_visible(card): return "Reach wave 69 in Season 25 Campaign Endless to open Redfang Armada."
	if can_purchase_shop_unlock(card): return "Win a copy, or pay %d doubloons to unlock it for purchase." % Constants.EXOTIC_ICON_UNLOCK_COST
	return "Unlock this rarity on the TD bounty board, or win a copy."
