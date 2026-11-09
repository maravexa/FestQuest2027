extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_tournament_snapshot_codec.gd")
const FILE := "user://tournament-checkpoint.json"
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func fixture(size: int) -> TournamentRun:
	var run := TournamentRun.new(size)
	run._rng.seed = -9223372036854775700 + size
	var entries: Array = []
	for i in size:
		var deck := DeckDefinition.new()
		deck.deck_name = "Fixed entrant %d" % i
		deck.profile_card_id = &"tf_scraphopper"
		for _card in 12: deck.card_ids.append(&"tf_scraphopper")
		entries.append({"name": "Entrant %d" % i, "deck": deck, "profile_card_id": &"tf_scraphopper", "is_player": i == 0, "eliminated": false})
	run.seed(entries)
	var next := run.next_player_match()
	run.report_player_result(next.id, false)
	return run
func finish_run(run: TournamentRun) -> void:
	var guard := 0
	while not run.is_player_finished() and guard < 64:
		guard += 1
		var next := run.next_player_match()
		if next.is_empty(): break
		run.report_player_result(next.id, true)
func encoded(run: TournamentRun) -> String:
	return JSON.stringify({"display": run.serialize_display(), "last": str(run.last_player_match_id), "seed": str(run._rng.seed), "state": str(run._rng.state)}, "", true, true)
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2); return
	var codec := Codec.new()
	if "--tournament-read" in OS.get_cmdline_user_args():
		var saved: Array = JSON.parse_string(FileAccess.get_file_as_string(FILE))
		for row: Dictionary in saved:
			var loaded: Dictionary = codec.restore(row.state)
			check(loaded.ok, "fresh process restores exact bracket: " + str(loaded.get("error", "")))
			if not loaded.ok: continue
			check(encoded(loaded.run) == row.before, "fresh process retains settled graph and decimal RNG")
			finish_run(loaded.run)
			check(encoded(loaded.run) == row.after, "fresh-process next AI results and final bracket match uninterrupted run")
	else:
		var saved: Array = []
		for size in [8, 16, 32]:
			var run := fixture(size)
			var before := encoded(run)
			var checkpoint: Dictionary = codec.snapshot(run)
			check(checkpoint.ok, "authoritative %d entrant snapshot accepted: %s" % [size, checkpoint.get("error", "")])
			if not checkpoint.ok: continue
			check(encoded(run) == before, "capture never changes settled results or RNG")
			var payload: Dictionary = JSON.parse_string(JSON.stringify(checkpoint.state))
			var loaded: Dictionary = codec.restore(payload)
			check(loaded.ok and encoded(loaded.run) == before, "JSON round trip preserves authoritative bracket")
			if loaded.ok:
				check(loaded.run.entrants[0].deck != run.entrants[0].deck and loaded.run.entrants[0].deck.card_ids == run.entrants[0].deck.card_ids, "restored decks are detached authored-ID copies")
				finish_run(loaded.run)
			finish_run(run)
			check(loaded.ok and encoded(loaded.run) == encoded(run), "next AI resolutions preserve exact seeded RNG and champion")
			saved.append({"state": payload, "before": before, "after": encoded(run)})
			var corrupt := payload.duplicate(true)
			corrupt.outcomes[0].winner = size - 1 if int(corrupt.outcomes[0].winner) != size - 1 else 0
			check(not codec.restore(corrupt).ok, "contradictory winner cannot restore")
			corrupt = payload.duplicate(true)
			corrupt.outcomes = [{"id": "GF", "winner": 0}]
			check(not codec.restore(corrupt).ok, "unresolved final cannot restore")
			corrupt = payload.duplicate(true)
			corrupt.rng.state = "9223372036854775808"
			check(not codec.restore(corrupt).ok, "overflow RNG state rejected")
			corrupt.rng.state = "01"
			check(not codec.restore(corrupt).ok, "noncanonical RNG state rejected")
			corrupt = payload.duplicate(true)
			corrupt.definitions["tf_scraphopper"] = "0".repeat(64)
			check(not codec.restore(corrupt).ok, "changed installed definition rejected")
			corrupt = payload.duplicate(true)
			corrupt.entrants[1].is_player = true
			check(not codec.restore(corrupt).ok, "multiplayer authority rejected")
			corrupt = payload.duplicate(true)
			corrupt.entrants[0].deck.cards = ["res://untrusted.tres"]
			check(not codec.restore(corrupt).ok, "arbitrary resource path rejected")
			check(encoded(run) == saved[-1].after, "failed restores never mutate live bracket")
		var display := TournamentRun.from_display(fixture(8).serialize_display())
		check(not codec.snapshot(display).ok, "network display snapshot cannot claim authority")
		var malformed := fixture(8)
		malformed.matches[&"GF"].col += 1
		check(not codec.snapshot(malformed).ok, "mutated graph cannot be encoded")
		var file := FileAccess.open(FILE, FileAccess.WRITE)
		file.store_string(JSON.stringify(saved)); file.flush(); file.close()
	print("TCG TOURNAMENT CHECKPOINT: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
