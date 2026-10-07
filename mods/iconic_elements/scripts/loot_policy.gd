extends RefCounted
## Original reward selection from pinned vanilla/views/Result.jsx and Card.js. Deck duplicates
## remain weighted; the four-candidate table determines matching odds instead of TCG rarity tiers.
const RELIC_ID := "etg_v_1033"
const LEVEL_SPINS: Array[int] = [0, 1, 2, 3, 3, 3, 3]
const BASE_REWARDS: Array[int] = [1, 2, 5, 10, 15, 15, 30]
const HP_REWARDS: Array[int] = [0, 3, 5, 10, 25, 15, 30]
const LEVEL_COSTS: Array[int] = [0, 0, 5, 10, 20, 15, 30]

static func eligible(card: Dictionary) -> bool:
	var free_pillar := is_pillar(card) and not bool(card.get("upgraded", false)) and int(card.get("rarity", 0)) == 0
	return not card.is_empty() and not bool(card.get("token", false)) and not free_pillar and not str(card.get("name", "")).begins_with("Mark of ")

static func is_pillar(card: Dictionary) -> bool:
	return "pillar" in card.get("flags", [])

static func pool(cards: Dictionary, opponent: Array, allow_upgraded: bool = false, upgraded_only: bool = false) -> Array[String]:
	var result: Array[String] = []
	for id: String in opponent:
		var upgraded := bool(cards.get(id, {}).get("upgraded", false))
		if eligible(cards.get(id, {})) and (allow_upgraded or not upgraded) and (not upgraded_only or upgraded):
			result.append(id)
	return result

static func roll(cards: Dictionary, opponent: Array, choose_index: Callable = Callable(), allow_upgraded: bool = false, upgraded_only: bool = false) -> Dictionary:
	var eligible_ids := pool(cards, opponent, allow_upgraded, upgraded_only)
	if eligible_ids.is_empty():
		return {"faces": [], "card_id": "", "electrum": 0}
	var candidates: Array[String] = []
	for i: int in 4:
		var id: String = eligible_ids[_choose(eligible_ids.size(), choose_index)]
		if is_pillar(cards[id]):
			id = eligible_ids[_choose(eligible_ids.size(), choose_index)]
		if int(cards[id].rarity) in [15, 20]:
			id = RELIC_ID
		candidates.append(id)
	var faces: Array[String] = []
	for i: int in 3:
		faces.append(candidates[_choose(4, choose_index)])
	return {"faces": faces, "card_id": faces[0] if faces[0] == faces[1] and faces[1] == faces[2] else "", "electrum": 5 if faces[0] == faces[1] else 0}

static func _choose(count: int, picker: Callable) -> int:
	return clampi(int(picker.call(count)), 0, count - 1) if picker.is_valid() else randi_range(0, count - 1)

static func currency(level: int, hp: int, max_hp: int) -> int:
	var row := clampi(level, 0, LEVEL_SPINS.size() - 1)
	# Original Result.jsx divides remaining HP by 100 (including modified maximum HP).
	return int((BASE_REWARDS[row] + HP_REWARDS[row] * (maxi(0, hp) / 100.0)) * (2 if hp == max_hp else 1))
