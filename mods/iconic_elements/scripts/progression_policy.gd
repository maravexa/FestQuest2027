extends RefCounted
## Seven-quest wiki chain; match score uses the documented local health/mastery policy.
const Loot = preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const QUEST_TEXT := ["Win a level 0 match.", "Save a deck after removing at least one starter card.", "Buy and sell at least one card in the Bazaar.", "Win a level 1 match.", "Win a level 2 match.", "Reach a score of 150.", "Reach a score of 500 and choose a rare weapon."]
const QUEST_REWARDS := [10, 20, 30, 35, 40, 150, 0]

static func initial() -> Dictionary:
	return {"score": 0, "quest": 0, "wins": {}, "deck_improved": false, "bought": false, "sold": false, "rare_weapon": ""}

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
	return value.get("deck_improved") is bool and value.get("bought") is bool and value.get("sold") is bool and value.get("rare_weapon") is String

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

static func match_result(state: Dictionary, won: bool, level: int, hp: int, max_hp: int) -> Dictionary:
	var result := state.duplicate(true)
	var row := clampi(level, 0, 6)
	# Exact historical score arithmetic is not established by the available sources.
	result.score = int(result.score) + (Loot.currency(row, hp, max_hp) if won else -maxi(1, Loot.LEVEL_COSTS[row]))
	if won:
		result.wins[str(row)] = int(result.wins.get(str(row), 0)) + 1
	return result
