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
## Entrant indices are seeded 0..7 (the human player is placed at seed 0 by the host). Used only
## by the hardcoded 8-entrant Campaign bracket; the generic builder seeds sequentially.
const SEED_PAIRS: Array = [
	[0, 7],  # W1
	[3, 4],  # W2
	[2, 5],  # W3
	[1, 6],  # W4
]

## Deterministic iteration order for the hardcoded 8-bracket. Each id only references earlier
## ids, so a single forward pass resolves slots and computes layout positions. The generic
## builder fills `match_order` (the instance var below) the same way for N = 16 / 32.
const MATCH_ORDER_8: Array = [
	&"W1", &"W2", &"W3", &"W4", &"W5", &"W6", &"W7",
	&"L1", &"L2", &"L3", &"L4", &"L5", &"L6",
	&"GF",
]

## Bracket sizes the generic builder supports (powers of two, large enough for a real LAN field).
const SUPPORTED_SIZES: Array = [8, 16, 32]

## Topological match order (sources before consumers), set by whichever builder runs. The view
## and the resolver iterate this rather than a fixed constant so 8 / 16 / 32 all render.
var match_order: Array = []

## Entrants: Array of Dictionaries, one per seed index. Each:
##   { "name": String, "deck": DeckDefinition, "profile_card_id": StringName,
##     "is_player": bool, "eliminated": bool }
## (Display rebuilds on a client carry no `deck`.)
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

## Builds a bracket sized for `num_entrants`. 8 → the hand-tuned Campaign bracket (unchanged);
## 16 / 32 → a programmatically generated double-elim graph; 0 (or anything else) → an empty shell
## for a display-only rebuild on a client (see from_display).
func _init(num_entrants: int = 8) -> void:
	_rng.randomize()
	if num_entrants == 8:
		_build_graph()
	elif num_entrants in SUPPORTED_SIZES:
		_build_generic(num_entrants)
	# else: empty shell (from_display fills matches/entrants directly).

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
	match_order = MATCH_ORDER_8.duplicate()

# ---------------------------------------------------------------------------
# Generic graph construction (N = 16 / 32, single grand final, no bracket reset)
# ---------------------------------------------------------------------------

## Builds a standard 2^k double-elimination bracket for `num` power-of-two entrants. The Winners
## bracket is an ordinary single-elim tree (sequential seeding); the Losers bracket alternates
## "minor" rounds (LB winners paired) and "major" rounds (LB winners meet that round's WB
## drop-downs), as in canonical double elimination. Sources reference earlier matches only, so
## `match_order` stays topologically sorted.
func _build_generic(num: int) -> void:
	matches.clear()
	match_order.clear()
	var k: int = _log2i(num)

	# --- Winners bracket ---
	var wb_rounds: Array = []  # Array of Array[StringName], one per WB round
	var r1: Array = []
	for i: int in range(num / 2):
		var id: StringName = _gid("W", 1, i)
		_add_match(id, "W", _wb_label(1, k), 0, i, _seed_src(2 * i), _seed_src(2 * i + 1))
		r1.append(id)
	wb_rounds.append(r1)
	for r: int in range(2, k + 1):
		var prev: Array = wb_rounds[r - 2]
		var cur: Array = []
		for i: int in range(prev.size() / 2):
			var id: StringName = _gid("W", r, i)
			_add_match(id, "W", _wb_label(r, k), r - 1, i, _winner_src(prev[2 * i]), _winner_src(prev[2 * i + 1]))
			cur.append(id)
		wb_rounds.append(cur)
	var wb_final: StringName = wb_rounds[k - 1][0]

	# --- Losers bracket ---
	var lb_rounds: Array = []
	var lb_col: int = 0
	var lb_round_num: int = 1
	# LB round 1 (minor): losers of WB round 1, paired.
	var lb1: Array = []
	for i: int in range(num / 4):
		var id: StringName = _gid("L", lb_round_num, i)
		_add_match(id, "L", "Losers R1", lb_col, i, _loser_src(wb_rounds[0][2 * i]), _loser_src(wb_rounds[0][2 * i + 1]))
		lb1.append(id)
	lb_rounds.append(lb1)
	lb_col += 1
	lb_round_num += 1
	var prev_lb: Array = lb1
	for m: int in range(1, k):  # m = 1 .. k-1
		# Major round: winner(prev_lb[i]) vs the WB round (m+1) drop-down loser[i].
		var wb_drop: Array = wb_rounds[m]
		var major: Array = []
		var is_final: bool = m == (k - 1)
		for i: int in range(prev_lb.size()):
			var id: StringName = _gid("L", lb_round_num, i)
			var label: String = "Losers Final" if is_final else "Losers R%d" % lb_round_num
			_add_match(id, "L", label, lb_col, i, _winner_src(prev_lb[i]), _loser_src(wb_drop[i]))
			major.append(id)
		lb_rounds.append(major)
		lb_col += 1
		lb_round_num += 1
		prev_lb = major
		if not is_final:
			# Minor round: pair the major-round winners.
			var minor: Array = []
			for i: int in range(major.size() / 2):
				var id: StringName = _gid("L", lb_round_num, i)
				_add_match(id, "L", "Losers R%d" % lb_round_num, lb_col, i, _winner_src(major[2 * i]), _winner_src(major[2 * i + 1]))
				minor.append(id)
			lb_rounds.append(minor)
			lb_col += 1
			lb_round_num += 1
			prev_lb = minor
	var lb_final: StringName = prev_lb[0]

	# --- Grand final ---
	_add_match(&"GF", "GF", "Grand Final", lb_col, 0, _winner_src(wb_final), _winner_src(lb_final))

	# Topological order: every WB round, then every LB round, then GF.
	for rr: Array in wb_rounds:
		for id: StringName in rr:
			match_order.append(id)
	for rr: Array in lb_rounds:
		for id: StringName in rr:
			match_order.append(id)
	match_order.append(&"GF")

func _gid(prefix: String, round_num: int, index: int) -> StringName:
	return StringName("%s%d_%d" % [prefix, round_num, index])

func _log2i(n: int) -> int:
	var k: int = 0
	var v: int = n
	while v > 1:
		v = v >> 1
		k += 1
	return k

## Winners-round label by round number (1 = first round) for a k-round bracket: the last round is
## the Winners Final, the second-to-last the Semifinal, etc.
func _wb_label(round_num: int, k: int) -> String:
	if round_num == k:
		return "Winners Final"
	if round_num == k - 1:
		return "Winners Semifinal"
	if round_num == k - 2:
		return "Winners Quarterfinal"
	return "Winners R%d" % round_num

## Rounds `count` up to the smallest supported bracket size (8/16/32) that holds it and is at least
## `floor`. Used by the tournament host to size the field after padding with bots.
static func bracket_size_for(count: int, floor_size: int = 16) -> int:
	var target: int = maxi(count, floor_size)
	for size: int in SUPPORTED_SIZES:
		if size >= target:
			return size
	return SUPPORTED_SIZES[SUPPORTED_SIZES.size() - 1]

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
	while guard < match_order.size() * 2:
		guard += 1
		_refresh_slots()
		var resolved_one: bool = false
		for id: StringName in match_order:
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
	for id: StringName in match_order:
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

## Referee result reporter (multiplayer tournament leader). Records an explicit WINNER entrant
## index for any match — used when the leader runs matches between two contestants (where there
## is no single "player" perspective) — then auto-resolves any now-ready bot-vs-bot matches. In a
## leader-run tournament, human contestants are flagged `is_player` (= "needs a real game") so
## `next_player_match()` returns the next human match and `auto_resolve_ai()` only settles
## bot-only matches.
func report_result(match_id: StringName, winner_idx: int) -> void:
	var m: Dictionary = matches.get(match_id, {})
	if m.is_empty() or m["played"]:
		return
	if winner_idx != m["a"] and winner_idx != m["b"]:
		push_warning("TournamentRun.report_result: winner %d not in match %s" % [winner_idx, match_id])
		return
	_record_result(match_id, winner_idx)
	last_player_match_id = match_id
	auto_resolve_ai()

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

## True when the player ever lost a match in this run — i.e. they were dropped into the LOSERS
## bracket at some point and came back up, rather than clearing the WINNERS side undefeated.
##
## Read by the reward path: an undefeated champion is guaranteed the Tournament bounty's Exotic
## Icon outright, while a champion who fought back through the losers side only gets a coin flip
## at it (SlotMachineController.LOSERS_BRACKET_GUARANTEE).
func player_came_through_losers() -> bool:
	var p: int = player_index()
	if p < 0:
		return false
	for m: Dictionary in matches.values():
		if m.get("played", false) and int(m.get("loser", -1)) == p:
			return true
	return false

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
	for id: StringName in match_order:
		out.append(matches[id])
	return out

# ---------------------------------------------------------------------------
# Display serialization (host -> clients over the tournament bridge)
# ---------------------------------------------------------------------------

## Variant-safe snapshot of everything a client needs to DRAW the bracket: the match graph
## (already pure ints/strings/bools) plus entrants stripped of their DeckDefinition (a Resource
## can't ride an RPC, and the client never simulates — it only renders names + profile art +
## results). `match_order` is sent so the client iterates in the same topological order.
func serialize_display() -> Dictionary:
	var ents: Array = []
	for e: Dictionary in entrants:
		ents.append({
			"name": String(e.get("name", "")),
			"profile_card_id": e.get("profile_card_id", &""),
			# is_player is per-leader ("human, needs a real game"); a receiving client re-derives
			# its OWN is_player from peer_id, so it travels but the client overwrites it locally.
			"is_player": bool(e.get("is_player", false)),
			"eliminated": bool(e.get("eliminated", false)),
			"peer_id": int(e.get("peer_id", 0)),
		})
	return {
		"match_order": match_order.duplicate(),
		"matches": matches.duplicate(true),
		"entrants": ents,
		"size": entrants.size(),
	}

## Rebuilds a display-only run from serialize_display() data (no decks, no RNG simulation). The
## query helpers (player_won_tournament, next_player_match, …) operate on matches/entrants, so the
## bracket view reads identically to the host's.
static func from_display(data: Dictionary) -> TournamentRun:
	var run: TournamentRun = TournamentRun.new(0)  # empty shell — no builder
	run.match_order = (data.get("match_order", []) as Array).duplicate()
	run.matches = (data.get("matches", {}) as Dictionary).duplicate(true)
	run.entrants = (data.get("entrants", []) as Array).duplicate(true)
	return run
