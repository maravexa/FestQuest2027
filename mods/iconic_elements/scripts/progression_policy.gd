extends RefCounted
## Seven-quest wiki chain; match score uses the documented local health/mastery policy.
const Loot = preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const QUEST_TEXT := ["Win a level 0 match.", "Save a deck after removing at least one starter card.", "Buy and sell at least one card in the Bazaar.", "Win a level 1 match.", "Win a level 2 match.", "Reach a score of 150.", "Reach a score of 500 and choose a rare weapon."]
const QUEST_REWARDS := [10, 20, 30, 35, 40, 150, 0]
const DETAIL_LIMIT := 100
const POINT_LIMIT := 900
const HISTORY_LIMIT := DETAIL_LIMIT + POINT_LIMIT
const ARCHIVE_LIMIT := 100

static func initial() -> Dictionary:
	return {"score": 0, "score_history": [], "score_archive": [], "match_count": 0,
		"quest": 0, "wins": {}, "deck_improved": false, "bought": false, "sold": false, "rare_weapon": ""}

static func valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	for key: String in ["score", "quest"]:
		if not value.get(key) is float and not value.get(key) is int:
			return false
		if not is_finite(float(value[key])) or float(value[key]) != floor(float(value[key])):
			return false
	if int(value.quest) < 0 or int(value.quest) > 7 or not value.get("wins") is Dictionary:
		return false
	for key: Variant in value.wins:
		if not key is String or key not in ["0", "1", "2", "3", "4", "5", "6"]:
			return false
		var count: Variant = value.wins[key]
		if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floor(float(count)) or int(count) < 0:
			return false
	if value.has("score_history"):
		if not value.score_history is Array:
			return false
		var previous_after := 0
		var has_previous := false
		for entry: Variant in value.score_history:
			if not _valid_score_entry(entry):
				return false
			if has_previous and int(entry.score_before) != previous_after:
				return false
			previous_after = int(entry.score_after)
			has_previous = true
		if has_previous and previous_after != int(value.score):
			return false
	var archive: Variant = value.get("score_archive", [])
	if not archive is Array or archive.size() > ARCHIVE_LIMIT:
		return false
	var archive_after := 0
	var has_archive := false
	var represented := 0
	for entry: Variant in archive:
		if not _valid_rollup(entry):
			return false
		if has_archive and int(entry.score_before) != archive_after:
			return false
		archive_after = int(entry.score_after)
		has_archive = true
		represented += int(entry.match_count)
	if has_archive and not value.get("score_history", []).is_empty() \
			and archive_after != int(value.score_history[0].score_before):
		return false
	for entry: Variant in value.get("score_history", []):
		represented += int(entry.get("match_count", 1))
	if value.has("match_count"):
		var count: Variant = value.match_count
		if not (count is int or count is float) or not is_finite(float(count)) \
				or float(count) != floor(float(count)) or int(count) != represented:
			return false
	return value.get("deck_improved") is bool and value.get("bought") is bool and value.get("sold") is bool and value.get("rare_weapon") is String

static func _valid_score_entry(entry: Variant) -> bool:
	if not entry is Dictionary:
		return false
	for key: String in ["score_before", "score_delta", "score_after"]:
		var number: Variant = entry.get(key)
		if not (number is int or number is float) or not is_finite(float(number)) or float(number) != floor(float(number)):
			return false
	if int(entry.score_before) + int(entry.score_delta) != int(entry.score_after):
		return false
	if str(entry.get("kind", "detail")) == "point":
		return entry.get("won") is bool and int(entry.get("match_count", 1)) == 1
	if not entry.get("won") is bool:
		return false
	for key: String in ["level", "player_hp", "max_hp", "settled_at"]:
		var number: Variant = entry.get(key)
		if not (number is int or number is float) or not is_finite(float(number)) or float(number) != floor(float(number)):
			return false
	if int(entry.level) < 0 or int(entry.level) > 6 or int(entry.max_hp) < 1:
		return false
	return entry.get("match_id", "") is String and entry.get("opponent", "") is String

static func _valid_rollup(entry: Variant) -> bool:
	if not entry is Dictionary or str(entry.get("kind", "")) != "rollup":
		return false
	for key: String in ["score_before", "score_after", "score_low", "score_high", "match_count", "wins", "losses"]:
		var number: Variant = entry.get(key)
		if not (number is int or number is float) or not is_finite(float(number)) or float(number) != floor(float(number)):
			return false
	return int(entry.match_count) > 0 and int(entry.wins) >= 0 and int(entry.losses) >= 0 \
		and int(entry.wins) + int(entry.losses) == int(entry.match_count) \
		and int(entry.score_low) <= mini(int(entry.score_before), int(entry.score_after)) \
		and int(entry.score_high) >= maxi(int(entry.score_before), int(entry.score_after))

static func chart_entries(state: Dictionary) -> Array:
	var result: Array = state.get("score_archive", []).duplicate(true)
	result.append_array(state.get("score_history", []).duplicate(true))
	return result

static func status(state: Dictionary) -> Dictionary:
	var index := int(state.get("quest", 0))
	if index >= 7:
		return {"index": 7, "text": "Quests complete. Upgrades and False Gods unlocked.", "ready": false, "reward": 0, "complete": true}
	var wins: Dictionary = state.get("wins", {})
	var ready := false
	match index:
		0: ready = int(wins.get("0", 0)) > 0
		1: ready = bool(state.get("deck_improved", false))
		2: ready = bool(state.get("bought", false)) and bool(state.get("sold", false))
		3: ready = int(wins.get("1", 0)) > 0
		4: ready = int(wins.get("2", 0)) > 0
		5: ready = int(state.get("score", 0)) >= 150
		6: ready = int(state.get("score", 0)) >= 500
	return {"index": index, "text": QUEST_TEXT[index], "ready": ready, "reward": QUEST_REWARDS[index], "complete": false}

static func match_result(state: Dictionary, won: bool, level: int, hp: int, max_hp: int, details: Dictionary = {}) -> Dictionary:
	var result := state.duplicate(true)
	var row := clampi(level, 0, 6)
	# Exact historical score arithmetic is not established by the available sources.
	var score_before := int(result.score)
	var score_delta: int = Loot.currency(row, hp, max_hp) if won else -maxi(1, Loot.LEVEL_COSTS[row])
	result.score = score_before + score_delta
	var history: Array = result.get("score_history", []).duplicate(true)
	history.append({
		"kind": "detail",
		"match_count": 1,
		"match_id": str(details.get("match_id", "")),
		"settled_at": int(details.get("settled_at", Time.get_unix_time_from_system())),
		"level": row,
		"opponent": str(details.get("opponent", "")),
		"won": won,
		"player_hp": hp,
		"max_hp": maxi(1, max_hp),
		"score_before": score_before,
		"score_delta": score_delta,
		"score_after": int(result.score),
		"opponent_deck": str(details.get("opponent_deck", details.get("opponent", ""))),
		"opponent_portrait_id": str(details.get("opponent_portrait_id", "")),
		"match_duration_seconds": maxi(0, int(details.get("match_duration_seconds", 0))),
		"turns": maxi(1, int(details.get("turns", 1))),
		"opponent_hp": int(details.get("opponent_hp", 0)),
		"opponent_max_hp": maxi(1, int(details.get("opponent_max_hp", 100))),
		"player_deck_remaining": maxi(0, int(details.get("player_deck_remaining", 0))),
		"opponent_deck_remaining": maxi(0, int(details.get("opponent_deck_remaining", 0))),
	})
	# A legacy profile may already exceed the detail window. Normalize the entire older side in
	# one pass so the next successful settlement establishes the bounded contract immediately.
	for compact_index: int in maxi(0, history.size() - DETAIL_LIMIT):
		if str(history[compact_index].get("kind", "detail")) != "point":
			history[compact_index] = _compact_point(history[compact_index])
	var archive: Array = result.get("score_archive", []).duplicate(true)
	while history.size() > HISTORY_LIMIT:
		archive.append(_rollup_from_entry(history.pop_front()))
		if archive.size() > ARCHIVE_LIMIT:
			archive = _compress_archive(archive)
	result.score_history = history
	result.score_archive = archive
	result.match_count = _represented_matches(archive, history)
	if won:
		result.wins[str(row)] = int(result.wins.get(str(row), 0)) + 1
	return result

static func _compact_point(entry: Dictionary) -> Dictionary:
	return {"kind": "point", "match_count": 1, "won": bool(entry.get("won", false)),
		"score_before": int(entry.get("score_before", 0)),
		"score_delta": int(entry.get("score_delta", 0)),
		"score_after": int(entry.get("score_after", 0))}

static func _rollup_from_entry(entry: Dictionary) -> Dictionary:
	var before := int(entry.get("score_before", 0))
	var after := int(entry.get("score_after", before))
	return {"kind": "rollup", "match_count": int(entry.get("match_count", 1)),
		"score_before": before, "score_after": after,
		"score_low": mini(before, after), "score_high": maxi(before, after),
		"wins": 1 if bool(entry.get("won", false)) else 0,
		"losses": 0 if bool(entry.get("won", false)) else 1}

static func _merge_rollups(left: Dictionary, right: Dictionary) -> Dictionary:
	return {"kind": "rollup", "match_count": int(left.match_count) + int(right.match_count),
		"score_before": int(left.score_before), "score_after": int(right.score_after),
		"score_low": mini(int(left.score_low), int(right.score_low)),
		"score_high": maxi(int(left.score_high), int(right.score_high)),
		"wins": int(left.wins) + int(right.wins), "losses": int(left.losses) + int(right.losses)}

static func _compress_archive(archive: Array) -> Array:
	var compressed: Array = []
	var index := 0
	while index < archive.size():
		if index + 1 < archive.size():
			compressed.append(_merge_rollups(archive[index], archive[index + 1]))
		else:
			compressed.append(archive[index])
		index += 2
	return compressed

static func _represented_matches(archive: Array, history: Array) -> int:
	var count := 0
	for entry: Dictionary in archive:
		count += int(entry.get("match_count", 1))
	for entry: Dictionary in history:
		count += int(entry.get("match_count", 1))
	return count
