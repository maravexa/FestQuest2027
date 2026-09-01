## probe_replay_perf — WHERE the replay's per-step cost goes.
##
## `tools/probe_replay_screen.tscn` measures that a playback step is too slow (worst 37 ms, mean
## 17.5 ms, HEADLESS — before any rendering is stacked on top). This one attributes that cost, by
## timing the two halves of CardBattleController.apply_snapshot separately across a real record:
##
##   A. TCGBoardState.apply_display_side  — rebuilding the board model from the snapshot dict,
##      which calls TCGCardInstance.from_net_view once per creature AND once per GRAVEYARD card.
##   B. GameBoardController.refresh_full_board — repainting the slots from that model.
##
## The graveyard is the suspect: it only grows, and nothing on screen reads more than its size and
## its top card — so if A dominates and tracks graveyard size, the replay is paying O(snapshots x
## graveyard) allocations to render two numbers.
##
##   godot --headless tools/probe_replay_perf.tscn
extends Node


func _ready() -> void:
	await get_tree().process_frame
	var record: Dictionary = await _record_a_match()
	if record.is_empty():
		print("FAILED to record a match")
		get_tree().quit(1)
		return

	var snaps: Array = record.get("snapshots", [])
	print("\nrecord: %d snapshots" % snaps.size())

	var bc: CardBattleController = CardBattleController.new()
	bc.is_viewer = true
	bc.is_spectator = true
	add_child(bc)
	await get_tree().process_frame
	await get_tree().process_frame
	if bc._game_board == null:
		print("no game board — cannot time")
		get_tree().quit(1)
		return

	var rows: Array[Dictionary] = []
	var total_a: float = 0.0
	var total_b: float = 0.0
	var total_instances: int = 0
	for i: int in snaps.size():
		var snap: Dictionary = (snaps[i] as Dictionary).get("snap", {})
		var you: Dictionary = snap.get("you", {})
		var them: Dictionary = snap.get("them", {})
		var gy: int = int((you.get("graveyard", []) as Array).size()) \
			+ int((them.get("graveyard", []) as Array).size())

		var t0: int = Time.get_ticks_usec()
		var bs: TCGBoardState = TCGBoardState.new()
		bs.apply_display_side(true, you)
		bs.apply_display_side(false, them)
		var t1: int = Time.get_ticks_usec()
		bc._game_board.board_state = bs
		bc._game_board.refresh_full_board()
		var t2: int = Time.get_ticks_usec()

		var a: float = float(t1 - t0) / 1000.0
		var b: float = float(t2 - t1) / 1000.0
		total_a += a
		total_b += b
		total_instances += gy
		rows.append({"i": i, "gy": gy, "a": a, "b": b})

	var n: float = float(maxi(snaps.size(), 1))
	print("\n-- per-step cost, averaged over %d steps --" % snaps.size())
	print("  A  rebuild board model (apply_display_side) : %6.2f ms  (%4.1f%%)"
		% [total_a / n, 100.0 * total_a / maxf(total_a + total_b, 0.001)])
	print("  B  repaint slots (refresh_full_board)       : %6.2f ms  (%4.1f%%)"
		% [total_b / n, 100.0 * total_b / maxf(total_a + total_b, 0.001)])
	print("  total                                       : %6.2f ms" % ((total_a + total_b) / n))
	print("\n  graveyard cards rebuilt across the replay   : %d" % total_instances)
	print("  ...to render two numbers per side (a count and the top card's name).")

	# Does A track graveyard size? Compare the first and last thirds of the record.
	var third: int = maxi(rows.size() / 3, 1)
	var early_a: float = 0.0
	var early_gy: float = 0.0
	var late_a: float = 0.0
	var late_gy: float = 0.0
	for k: int in third:
		early_a += float(rows[k]["a"])
		early_gy += float(rows[k]["gy"])
		var j: int = rows.size() - 1 - k
		late_a += float(rows[j]["a"])
		late_gy += float(rows[j]["gy"])
	print("\n-- does the cost grow with the graveyard? --")
	print("  first third : graveyard %5.1f cards, model rebuild %5.2f ms" % [early_gy / third, early_a / third])
	print("  last  third : graveyard %5.1f cards, model rebuild %5.2f ms" % [late_gy / third, late_a / third])
	if early_a > 0.0:
		print("  growth      : x%.2f in cost for x%.2f in graveyard size"
			% [(late_a / third) / maxf(early_a / third, 0.001), (late_gy / third) / maxf(early_gy / third, 0.001)])

	var worst: Dictionary = rows[0]
	for r: Dictionary in rows:
		if float(r["a"]) + float(r["b"]) > float(worst["a"]) + float(worst["b"]):
			worst = r
	print("\n  worst step: #%d at %.2f ms (model %.2f + paint %.2f), graveyard %d"
		% [int(worst["i"]), float(worst["a"]) + float(worst["b"]), float(worst["a"]), float(worst["b"]), int(worst["gy"])])

	bc.queue_free()
	await get_tree().process_frame
	get_tree().quit(0)


func _record_a_match() -> Dictionary:
	var player_deck: DeckDefinition = load("res://shared/data/decks/exotic/gourmet_guild_foragers_table.tres")
	var opp_deck: DeckDefinition = load("res://shared/data/decks/exotic/bards_college_bardic_flames.tres")
	var personality: AIPersonality = load("res://shared/data/ai/act1_grunt_ai.tres")
	if player_deck == null or opp_deck == null or personality == null:
		return {}
	var bc: CardBattleController = CardBattleController.new()
	add_child(bc)
	bc.setup_match(player_deck, opp_deck, personality, [],
		Constants.GuildFaction.GOURMET_GUILD, Constants.GuildFaction.IMPERIAL_LEGION,
		"cyber", &"", false, 1337)
	var mm: TCGMatchManager = bc.match_manager
	bc._history_saved = true
	var player_ai: AIController = AIController.new()
	player_ai.setup(personality, mm.board_state, true, 1337)
	mm.player_ai = player_ai
	mm.ai_action_delay = 0.0
	var result: Array[String] = [""]
	mm.match_ended.connect(func(r: String) -> void: result[0] = r)
	var t0: int = Time.get_ticks_msec()
	while result[0] == "" and Time.get_ticks_msec() - t0 < 180000:
		await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var rec: MatchReplayRecorder = bc._replay_recorder
	var record: Dictionary = {}
	if rec != null and result[0] != "":
		record = rec.finalize(result[0], bc._build_history_header(result[0]))
	bc.queue_free()
	await get_tree().process_frame
	return record
