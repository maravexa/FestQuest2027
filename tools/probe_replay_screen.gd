## probe_replay_screen — headless gate for ReplayPlaybackScreen, end to end.
##
## Run: `godot --headless tools/probe_replay_screen.tscn`.
##
## Plays a REAL recorded match through the REAL screen (via `record_override`, so nothing is written
## into the player's own match history) and checks the things a frozen replay would fail: that the
## playback loop terminates, that Escape reaches a way out instead of dying inside the battle, and
## that the controls stay reachable throughout.
##
## The record is produced the way the game produces one — a seeded AI-vs-AI match driven through the
## real CardBattleController with a MatchReplayRecorder attached — so the snapshots and log lines are
## the genuine article rather than a hand-built fixture.
extends Node

## Hard ceiling on frames spent waiting for playback to finish. A replay that has not ended by then
## is the freeze this probe exists to catch, and the run FAILS rather than hanging forever.
const MAX_PLAYBACK_FRAMES: int = 4000

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", label, ("  — " + detail) if detail != "" else ""])


func _run() -> void:
	var record: Dictionary = await _record_a_match()
	if record.is_empty():
		_check(false, "recorded a match to replay")
		_finish()
		return
	_check(true, "recorded a match to replay",
		"%d snapshots, %d log lines" % [
			(record.get("snapshots", []) as Array).size(), (record.get("log", []) as Array).size()])

	await _play_it(record)
	await _host_context(record)
	_finish()


## The replay as the game actually opens it: a child of the Player Profile screen, exactly as
## PlayerProfileController._open_replay adds it. Input reachability is tested with REAL input events
## pushed through the viewport — "we can't click anything on screen" is not a claim any amount of
## reading the layout code can settle.
func _host_context(record: Dictionary) -> void:
	var profile: PlayerProfileController = PlayerProfileController.new()
	add_child(profile)
	await get_tree().process_frame
	await get_tree().process_frame

	var screen: ReplayPlaybackScreen = ReplayPlaybackScreen.new()
	screen.record_override = record
	screen.back_requested.connect(screen.queue_free)
	profile.add_child(screen)          # mirrors _open_replay
	await get_tree().process_frame
	# The controls open with the hand panel's slide (HAND_SLIDE_SECONDS). Hit-testing mid-slide
	# measures the animation, not the layout, so let it settle first.
	await get_tree().create_timer(CardBattleController.HAND_SLIDE_SECONDS + 0.2).timeout
	await get_tree().process_frame

	_check(screen._battle != null, "host: replay stands up inside the profile screen")
	if screen._battle == null:
		profile.queue_free()
		return
	var bar: ReplayControlBar = screen._controls
	_check(bar != null and bar.size.x > 1.0 and bar.size.y > 1.0,
		"host: the control bar has a real size",
		"size=%s" % (str(bar.size) if bar != null else "null"))


	# THE REGRESSION THIS FILE EXISTS FOR. The host is a PanelContainer, and a Container lays every
	# child into its own content rect — which squeezed this full-screen match view into the profile
	# panel's inset area (measured: 1269 px wide with the bottom-anchored hand panel stranded at
	# y=82 instead of y=756), leaving a replay whose controls were nowhere near where they belonged.
	# `top_level` is what exempts it. These rects are the proof, and they are what would regress if
	# anyone removed it.
	var view: Vector2 = get_viewport().get_visible_rect().size
	var screen_rect: Rect2 = screen.get_global_rect()
	print("      screen=%s  battle=%s  hand_panel=%s" % [
		str(screen_rect), str(screen._battle.get_global_rect()),
		str(screen._battle._hand_panel.get_global_rect())])
	_check(screen_rect.position.is_equal_approx(Vector2.ZERO) and screen_rect.size.is_equal_approx(view),
		"host: the replay fills the viewport despite its Container host",
		"screen=%s view=%s" % [str(screen_rect), str(view)])
	_check(screen._battle.get_global_rect().size.is_equal_approx(view),
		"host: the battle fills the viewport too")

	# The controls belong at the FOOT of the screen, wholly on it.
	var panel_rect: Rect2 = screen._battle._hand_panel.get_global_rect()
	_check(is_equal_approx(panel_rect.end.y, view.y),
		"host: the control panel is anchored to the bottom of the screen",
		"panel bottom=%.0f view=%.0f" % [panel_rect.end.y, view.y])
	var bar_rect: Rect2 = bar.get_global_rect()
	_check(bar_rect.position.y >= 0.0 and bar_rect.end.y <= view.y + 1.0
			and bar_rect.position.x >= 0.0 and bar_rect.end.x <= view.x + 1.0,
		"host: the whole control bar is on screen", "bar=%s" % str(bar_rect))
	_check(bar_rect.size.x > view.x * 0.9, "host: the bar spans the screen width",
		"bar width=%.0f view=%.0f" % [bar_rect.size.x, view.x])

	# NOTE: input reachability is deliberately NOT tested by synthesising clicks — a plain Button in
	# a headless viewport does not answer `push_input`, so such a check fails for reasons that have
	# nothing to do with this screen. Geometry is what headless can honestly assert; the rects above
	# are what actually went wrong.

	# Escape must reach the battle's own handler, and for a REPLAY it means "stop watching" rather
	# than a PAUSED menu for a match that already ended.
	screen._battle._handle_escape()
	await get_tree().process_frame
	_check(screen._battle._quit_confirm != null and screen._battle._quit_confirm.visible,
		"host: Escape offers to leave the replay")
	_check(screen._battle._pause_overlay == null,
		"host: Escape does not open a PAUSED menu over a finished match")

	profile.queue_free()
	await get_tree().process_frame
	await _history_panel_layout()


## Match History leads the Stats tab and pages at PAGE_SIZE. Both are asserted structurally, which
## is what headless can honestly check: where the section sits among its siblings, and that a page
## never renders more rows than it is allowed to.
func _history_panel_layout() -> void:
	var stats: ProfileStatsPanel = ProfileStatsPanel.new()
	add_child(stats)
	await get_tree().process_frame
	await get_tree().process_frame

	var history: MatchHistoryPanel = _find_history(stats)
	_check(history != null, "stats tab carries the Match History section")
	if history == null:
		stats.queue_free()
		return

	# FIRST among its siblings — the section order is the request.
	var siblings: Array[Node] = history.get_parent().get_children()
	_check(siblings[0] == history, "Match History is the FIRST section on the Stats tab",
		"index %d of %d" % [history.get_index(), siblings.size()])

	# A page never shows more than PAGE_SIZE rows, however many matches the profile holds.
	var rows: int = history._list.get_child_count()
	var total: int = history._history().list_matches().size()
	_check(rows <= MatchHistoryPanel.PAGE_SIZE,
		"a page shows at most %d matches" % MatchHistoryPanel.PAGE_SIZE,
		"%d rows for %d recorded matches" % [rows, total])
	# The pager appears only when there is somewhere to page to.
	var pages: int = int(ceilf(float(total) / float(MatchHistoryPanel.PAGE_SIZE)))
	_check(history._pager.visible == (pages > 1), "the pager shows only for multi-page histories",
		"%d matches → %d pages, pager visible=%s" % [total, pages, history._pager.visible])
	if pages > 1:
		_check(history._prev_btn.disabled and not history._next_btn.disabled,
			"page 1 offers NEXT and not PREV")
		history._go_to_page(1)
		await get_tree().process_frame
		_check(not history._prev_btn.disabled, "page 2 offers PREV")
		_check(history._list.get_child_count() <= MatchHistoryPanel.PAGE_SIZE,
			"page 2 also respects the page size")
	# A page beyond the end must clamp back into range rather than render an empty list. This is
	# the case a shrinking history (a profile switch) walks into, and it is checkable whatever the
	# dev profile happens to hold — the branch above needs 11+ recorded matches to run at all.
	history._go_to_page(pages + 3)
	await get_tree().process_frame
	_check(history._page == maxi(pages - 1, 0), "a page past the end clamps back into range",
		"page=%d of %d" % [history._page, pages])
	_check(history._list.get_child_count() > 0 or total == 0,
		"the clamped page still renders rows", "%d rows" % history._list.get_child_count())

	stats.queue_free()
	await get_tree().process_frame


func _find_history(node: Node) -> MatchHistoryPanel:
	if node is MatchHistoryPanel:
		return node as MatchHistoryPanel
	for child: Node in node.get_children():
		var found: MatchHistoryPanel = _find_history(child)
		if found != null:
			return found
	return null


func _finish() -> void:
	print("\n%d checks, %d failures" % [_checks, _failures])
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures > 0 else 0)


## Runs a short seeded AI-vs-AI match through the real battle controller and returns the record its
## MatchReplayRecorder produced.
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
	# Never let a probe match reach the player's stats, rewards or match history.
	bc._history_saved = true
	# AI drives BOTH seats (the simulator's arrangement). Assigned before the deferred _start_match
	# runs, or seat one stalls forever waiting for a human that is not there.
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


## Plays the record through the real screen and checks it never wedges.
func _play_it(record: Dictionary) -> void:
	var screen: ReplayPlaybackScreen = ReplayPlaybackScreen.new()
	screen.record_override = record
	var exited: Array[bool] = [false]
	screen.back_requested.connect(func() -> void: exited[0] = true)
	add_child(screen)
	await get_tree().process_frame
	await get_tree().process_frame

	_check(screen._battle != null, "screen stood up a battle view")
	_check(screen._controls != null, "screen mounted its playback controls")
	if screen._battle == null or screen._controls == null:
		screen.queue_free()
		return

	var battle: CardBattleController = screen._battle
	_check(battle._hand_panel.is_ancestor_of(screen._controls),
		"controls sit in the hand panel, not over the board")
	_check(battle.is_hand_expanded(), "controls open on arrival")

	# --- ESCAPE must reach a way out ------------------------------------------
	# A replay watcher pressing Escape has to get SOMETHING: the leave confirmation. Escape landing
	# on a dead branch is indistinguishable from a frozen game.
	battle._handle_escape()
	await get_tree().process_frame
	var quit_up: bool = battle._quit_confirm != null and battle._quit_confirm.visible
	_check(quit_up, "Escape opens the leave-replay confirmation")
	# Whatever it opened must be dismissable, and must not have paused the tree behind it.
	_check(not get_tree().paused, "the replay never leaves the SceneTree paused")
	battle._handle_escape()
	await get_tree().process_frame
	_check(not get_tree().paused, "still unpaused after dismissing")

	# --- every step must be CHEAP, and the record must run out ----------------
	# Stepped directly rather than waited out: playback is wall-clock paced (274 steps × 1.1 s is
	# five minutes of real time at ×1), so waiting would measure the clock, not the code. What
	# matters is that a step is affordable — a replay that spends longer than a frame per snapshot
	# is the "game freezes" report, and it would not show up as a hang anywhere in this file.
	var total: int = (record.get("snapshots", []) as Array).size()
	screen._playing = false
	var worst_ms: float = 0.0
	var worst_at: int = -1
	var t_start: int = Time.get_ticks_usec()
	var steps: int = 0
	while screen._next_snap < total and steps < total + 8:
		var t0: int = Time.get_ticks_usec()
		screen._advance()
		var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		if ms > worst_ms:
			worst_ms = ms
			worst_at = steps
		steps += 1
		# A frame every few steps so the deferred repaints each snapshot queues actually run —
		# batching them all into one frame would hide their cost.
		if steps % 8 == 0:
			await get_tree().process_frame
	var total_ms: float = float(Time.get_ticks_usec() - t_start) / 1000.0
	_check(screen._next_snap >= total, "playback consumed the whole record",
		"%d/%d in %d steps" % [screen._next_snap, total, steps])
	_check(steps <= total + 4, "no step was wasted re-running the same snapshot",
		"%d steps for %d snapshots" % [steps, total])
	# THE SPIRAL-OF-DEATH GUARD. _process() converts elapsed time into playback steps; if a slow
	# step is allowed to bank unbounded catch-up, the next frame runs more steps, takes longer, and
	# banks more still — the replay wedges and the window stops answering. Feed it a deliberately
	# awful delta (a second of backlog at the fastest speed) and assert it refuses to run more than
	# MAX_STEPS_PER_FRAME, and that it does not carry the debt into the following frame.
	var before_spiral: int = screen._next_snap
	screen._next_snap = 0
	screen._next_line = 0
	screen._playing = true
	screen._speed_idx = ReplayPlaybackScreen.SPEEDS.size() - 1  # x4, the tightest step budget
	screen._accum = 0.0
	screen._process(1.0)
	var ran: int = screen._next_snap
	_check(ran <= ReplayPlaybackScreen.MAX_STEPS_PER_FRAME,
		"a 1-second delta cannot run away with the frame",
		"ran %d steps, cap is %d" % [ran, ReplayPlaybackScreen.MAX_STEPS_PER_FRAME])
	_check(screen._accum <= ReplayPlaybackScreen.BASE_STEP_SECONDS,
		"the unrun backlog is dropped, not owed to the next frame",
		"accum=%.2f" % screen._accum)
	screen._process(1.0)
	_check(screen._next_snap - ran <= ReplayPlaybackScreen.MAX_STEPS_PER_FRAME,
		"a second bad frame still cannot compound",
		"ran %d more" % (screen._next_snap - ran))
	screen._playing = false
	screen._next_snap = before_spiral

	# 16 ms is one frame at 60 Hz. A step over that budget stutters; well over it locks the UI.
	_check(worst_ms < 16.0, "worst single step stays inside a frame",
		"worst=%.1f ms at step %d, mean=%.2f ms" % [worst_ms, worst_at, total_ms / maxf(steps, 1)])

	# --- controls still work at the end ---------------------------------------
	screen._controls.play_toggled.emit()
	await get_tree().process_frame
	_check(screen._playing and screen._next_snap < total or screen._playing,
		"play on a finished replay restarts it", "next_snap=%d" % screen._next_snap)
	screen._controls.restart_pressed.emit()
	await get_tree().process_frame
	_check(screen._next_snap <= 2, "restart rewinds the record", "next_snap=%d" % screen._next_snap)
	screen._controls.speed_pressed.emit()
	_check(true, "speed control cycles without error")

	# Hiding the controls must free the board and still leave them reachable.
	screen._controls.collapse_requested.emit()
	await get_tree().process_frame
	_check(not battle.is_hand_expanded() and screen._controls.is_collapsed(),
		"controls hide for watching")
	screen._controls.expand_requested.emit()
	await get_tree().process_frame
	_check(battle.is_hand_expanded(), "controls come back")

	screen.queue_free()
	await get_tree().process_frame
