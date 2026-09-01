extends Node

## probe_match_replay — headless end-to-end check of the match-log / replay work (0.4.4):
##   A) TCGUpkeepResolver event surfacing + the TCGNotation square standard,
##   B) a full seeded AI-vs-AI match through the REAL CardBattleController with the
##      MatchReplayRecorder attached: structured-event coverage (draws, upkeep, squares on
##      spawns/kills), snapshot-stream integrity, display-board rebuild of every snapshot,
##      captured log lines, and the gzip replay round-trip.
##
## Prints one PASS/FAIL line per check and a final RESULT line; exits 1 on any failure.
## Run: godot --headless tools/probe_match_replay.tscn
## (A scene, not --script — statics are undispatchable under --script; see CLAUDE.md.)

var _fails: int = 0

func _ready() -> void:
	_run.call_deferred()

func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("PASS  %s" % label)
	else:
		_fails += 1
		print("FAIL  %s%s" % [label, "" if detail.is_empty() else "  (%s)" % detail])

func _run() -> void:
	_part_a_upkeep_and_notation()
	await _part_b_full_match()
	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d checks)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)

# ---------------------------------------------------------------------------
# A — upkeep event surfacing + notation, no full match needed
# ---------------------------------------------------------------------------

func _part_a_upkeep_and_notation() -> void:
	var db: Node = get_node("/root/CardDatabase")
	var forager: CardDefinition = db.get_card(&"gg_gourmet_forager")
	_check("A1 gg_gourmet_forager exists", forager != null)
	if forager == null:
		return
	var board: TCGBoardState = TCGBoardState.new()
	var c: TCGCardInstance = TCGCardInstance.create_from_definition(forager, true)
	c.creature_state = Constants.CreatureState.AWAKE
	board.place_creature(c, Constants.BoardRow.FRONT, 2, true)
	# REGENERATE is stance-gated: make sure the carried ability is live in the stance we hold.
	if not c.has_active_stance_keyword(&"REGENERATE"):
		c.switch_stance(Constants.Stance.ATTACK if c.stance == Constants.Stance.DEFENSE else Constants.Stance.DEFENSE)
	_check("A2 REGENERATE active in some stance", c.has_active_stance_keyword(&"REGENERATE"))
	c.current_hp = maxi(1, c.max_hp - 3)

	var events: Array = []
	TCGUpkeepResolver.run_healing_keywords(board, true, TCGMatchStats.new(), events)
	_check("A3 upkeep payout surfaced as an event", not events.is_empty())
	if not events.is_empty():
		var ev: Dictionary = events[0]
		_check("A4 event carries creature/keyword/amount",
			ev.get("creature") == c and str(ev.get("keyword", "")) != "" and int(ev.get("healed", 0)) > 0,
			str(ev))

	_check("A5 square_of: P1 front slot 2 is c2", TCGNotation.square_of(board, c) == "c2",
		TCGNotation.square_of(board, c))
	_check("A6 square_for spread (a4 / i3 / d1 / e2)",
		TCGNotation.square_for(false, Constants.BoardRow.BACK, 0) == "a4"
		and TCGNotation.square_for(false, Constants.BoardRow.FRONT, 8) == "i3"
		and TCGNotation.square_for(true, Constants.BoardRow.BACK, 3) == "d1"
		and TCGNotation.square_for(true, Constants.BoardRow.FRONT, 4) == "e2")
	_check("A7 faces + phase letters", TCGNotation.face_of(true) == "P1"
		and TCGNotation.face_of(false) == "P2" and TCGNotation.phase_letter(int(Constants.TurnPhase.PLAY)) == "P")

# ---------------------------------------------------------------------------
# B — full seeded AI-vs-AI match through the real battle controller + recorder
# ---------------------------------------------------------------------------

func _part_b_full_match() -> void:
	# Foragers vs a burn deck: the foragers get damaged and then REGENERATE at their upkeep, so the
	# match reliably produces `upkeep` events for B5 (a deck that never takes chip damage heals 0
	# and surfaces nothing — that pairing made this probe flaky).
	var player_deck: DeckDefinition = load("res://shared/data/decks/exotic/gourmet_guild_foragers_table.tres")
	var opp_deck: DeckDefinition = load("res://shared/data/decks/exotic/bards_college_bardic_flames.tres")
	var personality: AIPersonality = load("res://shared/data/ai/act1_grunt_ai.tres")
	_check("B1 decks + AI personality load", player_deck != null and opp_deck != null and personality != null)
	if player_deck == null or opp_deck == null or personality == null:
		return

	var bc: CardBattleController = CardBattleController.new()
	add_child(bc)
	bc.setup_match(player_deck, opp_deck, personality, [],
		Constants.GuildFaction.GOURMET_GUILD, Constants.GuildFaction.IMPERIAL_LEGION,
		"cyber", &"", false, 1337)
	var mm: TCGMatchManager = bc.match_manager
	# The probe must never write into the dev machine's REAL profile history.
	bc._history_saved = true
	# AI drives BOTH seats (the simulator's arrangement), instantly.
	var player_ai: AIController = AIController.new()
	player_ai.setup(personality, mm.board_state, true, 1337)
	mm.player_ai = player_ai
	mm.ai_action_delay = 0.0

	var result: Array = [""]
	mm.match_ended.connect(func(r: String) -> void: result[0] = r)
	var t0: int = Time.get_ticks_msec()
	while result[0] == "" and Time.get_ticks_msec() - t0 < 180000:
		await get_tree().process_frame
	_check("B2 match concluded", result[0] != "", "timed out after 180s")
	if result[0] == "":
		return
	# Let the trailing deferred work (final snapshot flush, presenter tails) land.
	await get_tree().process_frame
	await get_tree().process_frame

	# --- board timeline (the post-game review's line charts read this) ---
	var ms: Dictionary = mm.get_match_stats()
	var p_line: Array = ms.get("player_board_timeline", [])
	var o_line: Array = ms.get("opponent_board_timeline", [])
	_check("B2b board timeline sampled every turn (+ the closing sample)",
		p_line.size() >= mm.current_turn and p_line.size() == o_line.size(),
		"player=%d opponent=%d turns=%d" % [p_line.size(), o_line.size(), mm.current_turn])
	var timeline_shape_ok: bool = not p_line.is_empty()
	var saw_board: bool = false
	for row_v: Variant in p_line:
		var row: Dictionary = row_v as Dictionary
		for key: String in ["turn", "atk", "hp", "shield", "count", "face_hp"]:
			if not row.has(key):
				timeline_shape_ok = false
		if int(row.get("count", 0)) > 0:
			saw_board = true
	_check("B2c timeline rows carry every charted field", timeline_shape_ok)
	_check("B2d timeline saw creatures on the board", saw_board)

	# --- structured events ---
	var events: Array = mm.get_combat_events()
	_check("B3 structured events recorded", events.size() > 20, str(events.size()))
	var kinds: Dictionary = {}
	var seq_ok: bool = true
	var last_seq: int = -1
	for ev_v: Variant in events:
		var ev: Dictionary = ev_v as Dictionary
		var kind: String = str(ev.get("kind", ""))
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		if int(ev.get("seq", -99)) <= last_seq:
			seq_ok = false
		last_seq = int(ev.get("seq", -99))
	print("      event kinds: %s" % [kinds])
	_check("B4 seq strictly increasing", seq_ok)
	# STRUCTURAL kinds: every match produces these whatever the decks do, so their absence is a real
	# recorder fault. `upkeep` is deliberately NOT among them — see B5b.
	for want: String in ["match_start", "coin_flip", "turn_start", "draw", "spawn", "attack", "kill", "match_end"]:
		_check("B5 kind '%s' present" % want, kinds.has(want))

	# B5b — `upkeep` is CONTENT-dependent: it only fires when a REGENERATE/MENDING/REGENERATE carrier
	# actually has something to heal on its turn. It used to be asserted with the structural kinds
	# above on the assumption that this matchup "reliably" produces one, and that assumption broke
	# the first time an engine change shifted the seeded match's trajectory — a green gate turning
	# red without a defect behind it.
	#
	# So the wiring is checked directly instead: drive the manager's signal and confirm the recorder
	# turns it into an `upkeep` event. That is what B5 was actually protecting, and it holds whatever
	# the match happens to play out as. (Measured for scale: 1,137 upkeep events across 272 matches
	# of this same matchup — the mechanism is not rare, one match is just a small sample of it.)
	_check("B5b upkeep events reach the recorder (wiring, not luck)", _upkeep_wiring_records())
	if not kinds.has("upkeep"):
		print("      note: this seeded match produced no upkeep payout — content, not a fault")

	var spawn_sq_ok: bool = true
	var kill_seen: bool = false
	var kill_sq_ok: bool = true
	for ev_v: Variant in events:
		var ev: Dictionary = ev_v as Dictionary
		match str(ev.get("kind", "")):
			"spawn":
				if str(ev.get("actor_sq", "")) == "":
					spawn_sq_ok = false
			"kill":
				kill_seen = true
				if str(ev.get("target_sq", "")) == "":
					kill_sq_ok = false
	_check("B6 spawn events carry squares", spawn_sq_ok)
	_check("B7 kill events name the square (death-position capture)", kill_seen and kill_sq_ok)

	# --- recorder: snapshots, log lines, round trip ---
	var rec: MatchReplayRecorder = bc._replay_recorder
	_check("B8 replay recorder attached", rec != null)
	if rec == null:
		bc.queue_free()
		return
	var record: Dictionary = rec.finalize(result[0], bc._build_history_header(result[0]))
	var snaps: Array = record.get("snapshots", [])
	_check("B9 snapshots recorded (>= one per turn)", snaps.size() >= mm.current_turn,
		"%d snaps for %d turns" % [snaps.size(), mm.current_turn])
	if not snaps.is_empty():
		var last_snap: Dictionary = (snaps.back() as Dictionary).get("snap", {})
		_check("B10 final snapshot HP matches the board",
			int((last_snap.get("you", {}) as Dictionary).get("hp", -1)) == mm.board_state.player_hp
			and int((last_snap.get("them", {}) as Dictionary).get("hp", -1)) == mm.board_state.opponent_hp)
		var rebuild_ok: bool = true
		var turn_ok: bool = true
		var prev_turn: int = 0
		for s_v: Variant in snaps:
			var snap: Dictionary = (s_v as Dictionary).get("snap", {})
			if int(snap.get("turn", 0)) < prev_turn:
				turn_ok = false
			prev_turn = int(snap.get("turn", 0))
			var display: TCGBoardState = TCGBoardState.new()
			display.apply_display_side(true, snap.get("you", {}))
			display.apply_display_side(false, snap.get("them", {}))
			# The rebuilt rows must resolve every occupied card view back into a display instance.
			for side: bool in [true, false]:
				var side_dict: Dictionary = snap.get("you" if side else "them", {})
				var want_count: int = 0
				for v: Variant in (side_dict.get("front", []) as Array) + (side_dict.get("back", []) as Array):
					if v != null:
						want_count += 1
				if display.get_all_creatures(side).size() != want_count:
					rebuild_ok = false
		_check("B11 snapshot turns never decrease", turn_ok)
		_check("B12 every snapshot rebuilds into a display board", rebuild_ok)
	var lines: Array = record.get("log", [])
	var prefix_ok: bool = not lines.is_empty()
	for line_v: Variant in lines:
		if not str((line_v as Dictionary).get("prefix", "")).begins_with("["):
			prefix_ok = false
	_check("B13 combat-log lines captured verbatim with prefixes", prefix_ok, "%d lines" % lines.size())

	var tmp_path: String = "user://_probe_replay_roundtrip.tmp"
	var out: FileAccess = FileAccess.open_compressed(tmp_path, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	out.store_var(record)
	out = null
	var in_file: FileAccess = FileAccess.open_compressed(tmp_path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	var back: Variant = in_file.get_var()
	in_file = null
	DirAccess.remove_absolute(tmp_path)
	var back_ok: bool = back is Dictionary \
		and ((back as Dictionary).get("snapshots", []) as Array).size() == snaps.size() \
		and str(((back as Dictionary).get("header", {}) as Dictionary).get("result", "")) == result[0]
	_check("B14 gzip replay round-trip preserves the record", back_ok)

	# Captured before bc (and the match manager under it) is freed.
	var final_player_hp: int = mm.board_state.player_hp
	var final_opponent_hp: int = mm.board_state.opponent_hp
	bc.queue_free()
	await get_tree().process_frame

	# --- C: the playback path — a spectator viewer consumes the whole record ---
	var viewer: CardBattleController = CardBattleController.new()
	add_child(viewer)
	viewer.replay_mode = true
	viewer.setup_viewer(Constants.GuildFaction.GOURMET_GUILD, Constants.GuildFaction.BARDS_COLLEGE,
		"cyber", true, "P1", &"", "P2", &"")
	for s_v: Variant in snaps:
		viewer.apply_snapshot((s_v as Dictionary).get("snap", {}))
		# One frame between snapshots so deferred repaints run like real playback.
		await get_tree().process_frame
	for line_v: Variant in lines:
		var line: Dictionary = line_v as Dictionary
		viewer.viewer_log_line(str(line.get("prefix", "")), str(line.get("text", "")), str(line.get("type", "normal")))
	await get_tree().process_frame
	var final_turn: int = int(((snaps.back() as Dictionary).get("snap", {}) as Dictionary).get("turn", -1))
	_check("C1 viewer consumed every snapshot (final turn tracked)", viewer._v_turn == final_turn,
		"viewer turn %d vs %d" % [viewer._v_turn, final_turn])
	var viewer_board: TCGBoardState = viewer._game_board.board_state
	_check("C2 viewer board shows the recorded final HP",
		viewer_board != null and viewer_board.player_hp == final_player_hp
		and viewer_board.opponent_hp == final_opponent_hp)
	viewer.queue_free()

	# The unavailable-replay notice path (a bad id must degrade gracefully, not black-screen).
	var rps: ReplayPlaybackScreen = ReplayPlaybackScreen.new()
	rps.entry_id = "not_a_real_id"
	add_child(rps)
	await get_tree().process_frame
	_check("C3 playback screen degrades to a notice on a missing replay", rps.get_child_count() > 0)
	rps.queue_free()

	# --- D: the replay controls live IN THE HAND PANEL, not over the board ---
	# Driven against the real seam rather than through ReplayPlaybackScreen, because opening that
	# for real needs a recorded entry and recording one would write into the dev's own profile.
	var rv: CardBattleController = CardBattleController.new()
	add_child(rv)
	rv.replay_mode = true
	rv.setup_viewer(Constants.GuildFaction.GOURMET_GUILD, Constants.GuildFaction.BARDS_COLLEGE,
		"cyber", true, "P1", &"", "P2", &"")
	var bar: ReplayControlBar = ReplayControlBar.new()
	rv.mount_hand_panel(bar)
	await get_tree().process_frame

	_check("D1 controls mounted inside the hand panel", rv._hand_panel.is_ancestor_of(bar))
	_check("D2 the card hand strip is hidden behind them", not rv._hand_area.visible)
	_check("D3 mounted bar becomes the panel's occupant", rv._hand_occupant == bar)

	# A spectator could not open the hand at all before — which is what stranded these controls in
	# a floating bar. With an occupant mounted, the slot opens and shuts.
	rv.set_hand_expanded(true)
	await get_tree().process_frame
	_check("D4 spectator can OPEN the panel with controls mounted", rv.is_hand_expanded())
	_check("D5 open panel shows the full control strip", not bar.is_collapsed())
	var open_h: float = rv._hand_panel.custom_minimum_size.y

	rv.set_hand_expanded(false)
	await get_tree().process_frame
	_check("D6 panel closes again", not rv.is_hand_expanded())
	_check("D7 closed panel swaps the bar to its slim layout", bar.is_collapsed())
	var shut_h: float = rv._hand_panel.custom_minimum_size.y
	_check("D8 closing frees the board (panel shrinks to bar height)",
		shut_h < open_h and is_equal_approx(shut_h, CardBattleController._hand_bar_height()),
		"open=%.0f shut=%.0f bar=%.0f" % [open_h, shut_h, CardBattleController._hand_bar_height()])

	# The bar's own SHOW / HIDE controls drive the panel, wired by mount_hand_panel.
	bar.expand_requested.emit()
	await get_tree().process_frame
	_check("D9 the bar's SHOW control opens the panel", rv.is_hand_expanded() and not bar.is_collapsed())
	bar.collapse_requested.emit()
	await get_tree().process_frame
	_check("D10 the bar's HIDE control closes it", not rv.is_hand_expanded() and bar.is_collapsed())

	# State setters must reach BOTH layouts, so a mode swap needs no extra call.
	bar.set_playing(true)
	bar.set_speed_text("×4")
	bar.set_progress("Turn 7 · move 21/48")
	_check("D11 play state reaches the slim bar's button", bar._bar_play_button.text == "II")
	_check("D12 progress reaches both layouts",
		bar._bar_progress_label.text == "Turn 7 · move 21/48"
		and bar._progress_label.text == "Turn 7 · move 21/48")
	_check("D13 speed reaches the speed card", bar._speed_label.text == "×4")
	bar.set_playing(false)
	_check("D14 pausing repaints the slim bar", bar._bar_play_button.text == "▶")

	rv.queue_free()
	await get_tree().process_frame

	# The history panel builds against whatever MatchHistoryMgr holds (read-only).
	var panel: MatchHistoryPanel = MatchHistoryPanel.new()
	add_child(panel)
	await get_tree().process_frame
	_check("C4 match-history panel builds", panel.get_child_count() > 0)
	panel.queue_free()


## Emits the manager's upkeep signal and confirms a CombatEventRecorder listening to it records an
## `upkeep` event. Deterministic: no match, no RNG, no deck content.
func _upkeep_wiring_records() -> bool:
	var mm: TCGMatchManager = TCGMatchManager.new()
	add_child(mm)
	var rec: CombatEventRecorder = CombatEventRecorder.new()
	rec.setup(mm)
	var subject: TCGCardInstance = TCGCardInstance.create_from_definition(
		CardDatabase.get_card(&"gg_gourmet_forager"), true)
	if subject == null:
		mm.queue_free()
		return false
	mm.upkeep_resolved.emit(subject, &"REGENERATE", 2, 0, 0)
	var found: bool = false
	for ev_v: Variant in rec.to_dicts():
		if str((ev_v as Dictionary).get("kind", "")) == "upkeep":
			found = true
			break
	mm.queue_free()
	return found
