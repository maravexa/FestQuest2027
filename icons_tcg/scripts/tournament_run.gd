## TournamentRun — an 8-entrant, single-grand-final DOUBLE-ELIMINATION bracket model.
##
## Pure data + routing (RefCounted, no scene/UI dependencies) so it can be reused by the
## Campaign tournament tier and, later, a Multiplayer tournament mode. The host plays the
## human player's matches as real TCG battles and reports each result; every other match on
## the bracket (AI vs AI) is auto-resolved by a per-run seeded RNG, so the bracket fills in
## around the player and a save/redisplay never re-rolls a settled match.
##
## Layout note: each match carries a region ("W"/"L"/"GF") and a (col,row) hint; the view
## (TournamentBracketView) turns those plus the winner/loser source links into a drawn bracket.
class_name TournamentRun
extends RefCounted

## Standard 8-seed bracket: kept apart so the two top seeds can only meet in the Winners Final.
## Entrant indices are seeded 0..7 (the human player is placed at seed 0 by the host).
const SEED_PAIRS: Array = [
	[0, 7],  # W1
	[3, 4],  # W2
	[2, 5],  # W3
	[1, 6],  # W4
]

## Deterministic iteration order. Each id only references earlier ids, so a single forward
## pass resolves slots and computes layout positions.
const MATCH_ORDER: Array = [
	&"W1", &"W2", &"W3", &"W4", &"W5", &"W6", &"W7",
	&"L1", &"L2", &"L3", &"L4", &"L5", &"L6",
	&"GF",
]

## Match ids whose slots are seeded directly (the bracket's leaves).
const WINNERS_LEAVES: Array = [&"W1", &"W2", &"W3", &"W4"]
const LOSERS_LEAVES: Array = [&"L1", &"L2"]

## Entrants: Array of Dictionaries, one per seed index 0..7. Each:
##   { "name": String, "deck": DeckDefinition, "profile_card_id": StringName,
##     "is_player": bool, "eliminated": bool }
var entrants: Array = []

## Matches keyed by id. Each:
##   { "id", "bracket"("W"/"L"/"GF"), "round_label", "col", "row",
##     "src_a", "src_b"  (slot sources, see _seed_src/_winner_src/_loser_src),
##     "a", "b"          (resolved entrant index, -1 = not yet known),
##     "winner", "loser" (entrant index, -1 = unplayed),
##     "played": bool }
var matches: Dictionary = {}

## Id of the most recently reported player match (for the view's status line).
var last_player_match_id: StringName = &""

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _init() -> void:
	_rng.randomize()
	_build_graph()

# ---------------------------------------------------------------------------
# Graph construction
# ---------------------------------------------------------------------------

func _seed_src(seed_index: int) -> Dictionary:
	return {"type": "seed", "seed": seed_index}

func _winner_src(match_id: StringName) -> Dictionary:
	return {"type": "winner", "match": match_id}

func _loser_src(match_id: StringName) -> Dictionary:
	return {"type": "loser", "match": match_id}

func _add_match(id: StringName, bracket: String, round_label: String, col: int, row: int,
		src_a: Dictionary, src_b: Dictionary) -> void:
	matches[id] = {
		"id": id,
		"bracket": bracket,
		"round_label": round_label,
		"col": col,
		"row": row,
		"src_a": src_a,
		"src_b": src_b,
		"a": -1,
		"b": -1,
		"winner": -1,
		"loser": -1,
		"played": false,
	}

func _build_graph() -> void:
	matches.clear()
	# Winners bracket.
	_add_match(&"W1", "W", "Quarterfinal", 0, 0, _seed_src(SEED_PAIRS[0][0]), _seed_src(SEED_PAIRS[0][1]))
	_add_match(&"W2", "W", "Quarterfinal", 0, 1, _seed_src(SEED_PAIRS[1][0]), _seed_src(SEED_PAIRS[1][1]))
	_add_match(&"W3", "W", "Quarterfinal", 0, 2, _seed_src(SEED_PAIRS[2][0]), _seed_src(SEED_PAIRS[2][1]))
	_add_match(&"W4", "W", "Quarterfinal", 0, 3, _seed_src(SEED_PAIRS[3][0]), _seed_src(SEED_PAIRS[3][1]))
	_add_match(&"W5", "W", "Semifinal", 1, 0, _winner_src(&"W1"), _winner_src(&"W2"))
	_add_match(&"W6", "W", "Semifinal", 1, 1, _winner_src(&"W3"), _winner_src(&"W4"))
	_add_match(&"W7", "W", "Winners Final", 2, 0, _winner_src(&"W5"), _winner_src(&"W6"))
	# Losers bracket.
	_add_match(&"L1", "L", "Losers R1", 0, 0, _loser_src(&"W1"), _loser_src(&"W2"))
	_add_match(&"L2", "L", "Losers R1", 0, 1, _loser_src(&"W3"), _loser_src(&"W4"))
	_add_match(&"L3", "L", "Losers R2", 1, 0, _winner_src(&"L2"), _loser_src(&"W5"))
	_add_match(&"L4", "L", "Losers R2", 1, 1, _winner_src(&"L1"), _loser_src(&"W6"))
	_add_match(&"L5", "L", "Losers Semi", 2, 0, _winner_src(&"L3"), _winner_src(&"L4"))
	_add_match(&"L6", "L", "Losers Final", 3, 0, _winner_src(&"L5"), _loser_src(&"W7"))
	# Grand final (single, no bracket reset).
	_add_match(&"GF", "GF", "Grand Final", 4, 0, _winner_src(&"W7"), _winner_src(&"L6"))

# ---------------------------------------------------------------------------
# Seeding
# ---------------------------------------------------------------------------

## Seeds the bracket with exactly 8 entrants (index 0 is conventionally the human player).
## The host is responsible for padding to 8 before calling. After seeding, the opening round
## of AI-vs-AI matches is auto-resolved up to the player's first match.
func seed(p_entrants: Array) -> void:
	entrants = p_entrants
	for m: Dictionary in matches.values():
		m["a"] = -1
		m["b"] = -1
		m["winner"] = -1
		m["loser"] = -1
		m["played"] = false
	_refresh_slots()
	auto_resolve_ai()

# ---------------------------------------------------------------------------
# Slot resolution
# ---------------------------------------------------------------------------

func _slot_value(src: Dictionary) -> int:
	match String(src.get("type", "")):
		"seed":
			return int(src.get("seed", -1))
		"winner":
			var mw: Dictionary = matches.get(src.get("match", &""), {})
			return int(mw.get("winner", -1)) if mw.get("played", false) else -1
		"loser":
			var ml: Dictionary = matches.get(src.get("match", &""), {})
			return int(ml.get("loser", -1)) if ml.get("played", false) else -1
	return -1

func _refresh_slots() -> void:
	for m: Dictionary in matches.values():
		if m["played"]:
			continue
		m["a"] = _slot_value(m["src_a"])
		m["b"] = _slot_value(m["src_b"])

func _record_result(match_id: StringName, winner_idx: int) -> void:
	var m: Dictionary = matches[match_id]
	if m["a"] < 0 or m["b"] < 0:
		push_warning("TournamentRun: result for unresolved match %s" % match_id)
		return
	var loser_idx: int = m["b"] if winner_idx == m["a"] else m["a"]
	m["winner"] = winner_idx
	m["loser"] = loser_idx
	m["played"] = true
	# A loss in the losers bracket or the grand final eliminates the entrant; a winners-bracket
	# loss only drops them to the losers side (not eliminated yet).
	if (m["bracket"] == "L" or m["bracket"] == "GF") and loser_idx >= 0 and loser_idx < entrants.size():
		entrants[loser_idx]["eliminated"] = true
	_refresh_slots()

func _is_player_match(m: Dictionary) -> bool:
	return _slot_is_player(m["a"]) or _slot_is_player(m["b"])

func _slot_is_player(idx: int) -> bool:
	return idx >= 0 and idx < entrants.size() and entrants[idx].get("is_player", false)

# ---------------------------------------------------------------------------
# Auto-resolution of AI matches
# ---------------------------------------------------------------------------

## Resolves every match that is ready (both slots known), not yet played, and does NOT involve
## the human player, by a seeded coin-flip. Stops where a player match is required, so the
## bracket is always filled in exactly up to the player's next fight.
func auto_resolve_ai() -> void:
	var guard: int = 0
	while guard < MATCH_ORDER.size() * 2:
		guard += 1
		_refresh_slots()
		var resolved_one: bool = false
		for id: StringName in MATCH_ORDER:
			var m: Dictionary = matches[id]
			if m["played"] or m["a"] < 0 or m["b"] < 0:
				continue
			if _is_player_match(m):
				continue
			var winner_idx: int = m["a"] if _rng.randf() < 0.5 else m["b"]
			_record_result(id, winner_idx)
			resolved_one = true
		if not resolved_one:
			break

# ---------------------------------------------------------------------------
# Player flow
# ---------------------------------------------------------------------------

## The next unplayed match the human player is in, with both slots resolved, or {} if the
## player has no more matches (champion or eliminated).
func next_player_match() -> Dictionary:
	_refresh_slots()
	for id: StringName in MATCH_ORDER:
		var m: Dictionary = matches[id]
		if m["played"] or m["a"] < 0 or m["b"] < 0:
			continue
		if _is_player_match(m):
			return m
	return {}

## The player's opponent entrant index in the given match (the slot that isn't the player).
func opponent_index(match_id: StringName) -> int:
	var m: Dictionary = matches.get(match_id, {})
	if m.is_empty():
		return -1
	return m["b"] if _slot_is_player(m["a"]) else m["a"]

## Reports the outcome of the player's match, then auto-resolves any AI matches that become
## ready. Safe to call once per match (the host guards against double-reporting).
func report_player_result(match_id: StringName, player_won: bool) -> void:
	var m: Dictionary = matches.get(match_id, {})
	if m.is_empty() or m["played"]:
		return
	var player_idx: int = m["a"] if _slot_is_player(m["a"]) else m["b"]
	var opp_idx: int = opponent_index(match_id)
	_record_result(match_id, player_idx if player_won else opp_idx)
	last_player_match_id = match_id
	auto_resolve_ai()

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

func player_index() -> int:
	for i: int in range(entrants.size()):
		if entrants[i].get("is_player", false):
			return i
	return -1

## True once the grand final is played and the player won it.
func player_won_tournament() -> bool:
	var gf: Dictionary = matches.get(&"GF", {})
	return gf.get("played", false) and _slot_is_player(int(gf.get("winner", -1)))

## True when the player has lost their second match (a loss anywhere in the losers bracket or
## the grand final) — i.e. they are out of the tournament without the title.
func player_eliminated() -> bool:
	var p: int = player_index()
	if p < 0:
		return false
	return entrants[p].get("eliminated", false)

## True when the player has no further matches to play (champion or eliminated).
func is_player_finished() -> bool:
	return player_won_tournament() or player_eliminated()

## Number of matches the player has actually played so far.
func player_matches_played() -> int:
	var n: int = 0
	var p: int = player_index()
	for m: Dictionary in matches.values():
		if m["played"] and (m["winner"] == p or m["loser"] == p):
			n += 1
	return n

## Which side of the bracket the player is currently fighting on: "W", "L", "GF", or "" when
## finished. Reads the player's next pending match.
func player_current_bracket() -> String:
	var m: Dictionary = next_player_match()
	return String(m.get("bracket", "")) if not m.is_empty() else ""

## True when the player's most recent reported match was a winners-bracket loss that dropped
## them to the losers side (used for the "fight on" status line).
func player_just_dropped_to_losers() -> bool:
	if last_player_match_id == &"":
		return false
	var m: Dictionary = matches.get(last_player_match_id, {})
	if m.is_empty() or not m["played"]:
		return false
	var p: int = player_index()
	return m["bracket"] == "W" and m["loser"] == p and not player_eliminated()

## Ordered match dicts for the view.
func get_matches() -> Array:
	var out: Array = []
	for id: StringName in MATCH_ORDER:
		out.append(matches[id])
	return out
