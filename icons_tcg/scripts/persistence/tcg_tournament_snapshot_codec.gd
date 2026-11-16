extends RefCounted
## Authoritative local bracket prerequisite. This is not LAN display recovery or a
## complete Tournament session: hosts must also transact match/progression rewards.
const MatchCodec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const VERSION := 1
const MAX_BYTES := 8 * 1024 * 1024
const MAX_DECK_CARDS := 4096

func snapshot(run: TournamentRun) -> Dictionary:
	if run == null or run.entrants.size() not in TournamentRun.SUPPORTED_SIZES:
		return _failure("Unsupported local tournament size.")
	var entries: Array = []
	var definitions: Dictionary = {}
	var codec := MatchCodec.new()
	for raw: Variant in run.entrants:
		if not raw is Dictionary or not raw.get("deck") is DeckDefinition or not raw.get("is_player") is bool or not raw.get("eliminated") is bool or int(raw.get("peer_id", 0)) != 0:
			return _failure("Only authoritative local entrants can be saved.")
		var deck: DeckDefinition = raw.deck
		var ids: Array = []
		for id: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(id)
			if card == null: return _failure("Tournament deck contains unavailable cards.")
			ids.append(str(id))
			definitions[str(id)] = codec._definition(card)
			if not codec._error.is_empty(): return _failure("Tournament card definitions exceed supported structure.")
		entries.append({"name": str(raw.get("name", "")), "profile_card_id": str(raw.get("profile_card_id", "")),
			"is_player": raw.is_player, "deck": {"name": deck.deck_name, "difficulty": deck.campaign_difficulty, "portrait": str(deck.profile_card_id), "cards": ids}})
	var outcomes: Array = []
	for id: Variant in run.match_order:
		var match_data: Variant = run.matches.get(id)
		if not match_data is Dictionary or not match_data.get("played") is bool:
			return _failure("Malformed tournament graph.")
		if match_data.played:
			outcomes.append({"id": str(id), "winner": match_data.get("winner")})
	var payload := {"version": VERSION, "rules_identity": MatchCodec.rules_identity(),
		"engine": Engine.get_version_info().string, "size": run.entrants.size(), "entrants": entries,
		"definitions": definitions, "outcomes": outcomes, "last_player_match": str(run.last_player_match_id),
		"rng": {"seed": str(run._rng.seed), "state": str(run._rng.state)},
		"display_digest": _display_digest(run)}
	var checked := restore(payload)
	if not checked.ok: return checked
	if _display_digest(checked.run) != _display_digest(run): return _failure("Tournament graph differs from built-in rules.")
	return {"ok": true, "state": payload}

func restore(payload: Dictionary) -> Dictionary:
	# No decoded path or graph may instantiate a resource. Only installed card IDs
	# and the built-in graph are authoritative; all allocations remain detached.
	if not Store.new("validation", "user://validation/", "tournament")._json_safe(payload) or JSON.stringify(payload).to_utf8_buffer().size() > MAX_BYTES:
		return _failure("Tournament checkpoint exceeds supported values or size.")
	if payload.size() != 10 or payload.get("version") != VERSION or payload.get("engine") != Engine.get_version_info().string or payload.get("rules_identity") != MatchCodec.rules_identity() or MatchCodec.rules_identity().is_empty():
		return _failure("Tournament checkpoint version or installed rules differ.")
	if not _integer(payload.get("size"), 8, 32) or int(payload.size) not in TournamentRun.SUPPORTED_SIZES:
		return _failure("Unsupported tournament size.")
	var size := int(payload.size)
	if not payload.get("entrants") is Array or payload.entrants.size() != size or not payload.get("definitions") is Dictionary or not payload.get("outcomes") is Array or payload.outcomes.size() > 2 * size:
		return _failure("Malformed tournament entries or outcomes.")
	if not payload.get("rng") is Dictionary or payload.rng.size() != 2 or not _decimal64(payload.rng.get("seed")) or not _decimal64(payload.rng.get("state")):
		return _failure("Invalid tournament RNG state.")
	if not payload.get("last_player_match") is String or not _sha(payload.get("display_digest")):
		return _failure("Invalid tournament result metadata.")
	var run := TournamentRun.new(size)
	var codec := MatchCodec.new()
	var used: Dictionary = {}
	var human_count := 0
	for row: Variant in payload.entrants:
		if not row is Dictionary or row.size() != 4 or not _text(row.get("name")) or not _portrait(row.get("profile_card_id")) or not row.get("is_player") is bool or not row.get("deck") is Dictionary:
			return _failure("Malformed local tournament entrant.")
		var raw_deck: Dictionary = row.deck
		if raw_deck.size() not in [3, 4] or (raw_deck.size() == 4 and not raw_deck.has("difficulty")) or not _text(raw_deck.get("name")) or not _portrait(raw_deck.get("portrait")) or not raw_deck.get("cards") is Array or raw_deck.cards.is_empty() or raw_deck.cards.size() > MAX_DECK_CARDS:
			return _failure("Malformed tournament deck.")
		if raw_deck.has("difficulty") and (not (raw_deck.difficulty is int or raw_deck.difficulty is float) or float(raw_deck.difficulty) != floor(float(raw_deck.difficulty)) or raw_deck.difficulty < 0 or raw_deck.difficulty > 4): return _failure("Invalid tournament difficulty.")
		var deck := DeckDefinition.new()
		deck.campaign_difficulty = int(raw_deck.get("difficulty", 0))
		deck.deck_name = raw_deck.name
		deck.profile_card_id = StringName(raw_deck.portrait)
		for id: Variant in raw_deck.cards:
			if not id is String or id.is_empty() or id.length() > 256: return _failure("Invalid tournament card ID.")
			var card := CardDatabase.get_card(StringName(id))
			if card == null or not _sha(payload.definitions.get(id)) or codec._definition(card) != payload.definitions[id] or not codec._error.is_empty():
				return _failure("A required tournament card changed or is unavailable.")
			used[id] = true
			deck.card_ids.append(StringName(id))
		human_count += 1 if row.is_player else 0
		run.entrants.append({"name": row.name, "profile_card_id": StringName(row.profile_card_id), "is_player": row.is_player, "eliminated": false, "deck": deck})
	if human_count != 1 or used.size() != payload.definitions.size(): return _failure("Tournament checkpoint is not a single-human local run.")
	run._refresh_slots()
	var prior_index := -1
	var last_human := ""
	for result: Variant in payload.outcomes:
		if not result is Dictionary or result.size() != 2 or not result.get("id") is String or not _integer(result.get("winner"), 0, size - 1):
			return _failure("Malformed tournament result.")
		var id := StringName(result.id)
		var index := run.match_order.find(id)
		if index <= prior_index: return _failure("Tournament outcomes are duplicated, unordered or unknown.")
		prior_index = index
		var match_data: Dictionary = run.matches[id]
		var winner := int(result.winner)
		if int(match_data.a) < 0 or int(match_data.b) < 0 or winner not in [int(match_data.a), int(match_data.b)]:
			return _failure("Tournament result has unresolved or contradictory participants.")
		if run._is_player_match(match_data): last_human = str(id)
		run._record_result(id, winner)
	if payload.last_player_match != last_human: return _failure("Tournament last-player result differs.")
	run.last_player_match_id = StringName(last_human)
	# Reconstructing settled results must not reroll AI matches or consume RNG.
	run._rng.seed = payload.rng.seed.to_int()
	run._rng.state = payload.rng.state.to_int()
	if _display_digest(run) != payload.display_digest: return _failure("Tournament graph or eliminated entrants differ.")
	return {"ok": true, "run": run}

func _display_digest(run: TournamentRun) -> String:
	return JSON.stringify(run.serialize_display(), "", true, true).sha256_text()

func _decimal64(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.length() <= 20 and value.is_valid_int() and str(value.to_int()) == value

func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == floor(value) and value >= minimum and value <= maximum

func _text(value: Variant) -> bool:
	return value is String and value.length() <= 256

func _portrait(value: Variant) -> bool:
	return _text(value) and (value.is_empty() or CardDatabase.get_card(StringName(value)) != null)

func _sha(value: Variant) -> bool:
	if not value is String or value.length() != 64: return false
	for ch: String in value:
		if not "0123456789abcdef".contains(ch): return false
	return true

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
