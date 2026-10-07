## ReplayPlaybackScreen — fullscreen spectator playback of a recorded Icons TCG match
## (Player Profile → Stats → Match History → WATCH REPLAY).
##
## It is the LAN referee's self-view with a file instead of a wire: a spectator-mode
## CardBattleController (the full battle chrome — board, identity squares, combat log, tracers,
## card flashes) fed the snapshots MatchReplayRecorder captured live, one per action, through the
## same apply_snapshot seam a LAN watcher uses. The recorded combat-log lines replay in lockstep,
## prefix-identical to the live match, so the log can be read and filtered mid-replay.
##
## Playback is paced at a fixed per-action cadence (BASE_STEP_SECONDS) scaled by the speed
## control — recorded thinking pauses are deliberately NOT reproduced, the way a chess replay
## steps moves rather than re-living the clock. The speed control also shortens replayed tracer
## lifetimes (CardBattleController.viewer_tracer_scale) so a ×4 replay isn't buried under arrows.
##
## The controls (restart / play-pause / speed / progress) live in the battle's HAND PANEL — see
## ReplayControlBar. A watcher holds no cards, so the slot is free, and taking it means the controls
## slide away exactly as a hand does: press HIDE to watch the board uncovered, and the slim bar left
## behind still carries play/pause and the progress line.
##
## Leaving (the battle bar's ✕ → Leave, or Escape) emits back_requested; the host profile screen
## frees the overlay. Hosted by PlayerProfileController._open_replay in the About-overlay shape.
class_name ReplayPlaybackScreen
extends PanelContainer

signal back_requested

## Seconds per recorded snapshot at ×1 speed.
const BASE_STEP_SECONDS: float = 1.1
## The speed cycle, in press order. Index 1 (×1) is the default.
const SPEEDS: Array[float] = [0.5, 1.0, 2.0, 4.0]

## The MatchHistoryMgr entry id to play. Set by the host BEFORE add_child.
var entry_id: String = ""
## An already-loaded record to play instead of reading one off disk by `entry_id`. Set by a host
## that is holding the record already — the headless probe drives the real screen through this
## rather than writing a throwaway match into the player's own history.
var record_override: Dictionary = {}

var _battle: CardBattleController = null
var _snapshots: Array = []
var _lines: Array = []
var _next_snap: int = 0
var _next_line: int = 0
var _playing: bool = false
var _speed_idx: int = 1
var _accum: float = 0.0

## The playback controls, mounted in the battle's hand panel (see _build_playback_bar).
var _controls: ReplayControlBar = null


func _ready() -> void:
	# TOP-LEVEL, because the host is a Container. PlayerProfileController is a PanelContainer, and a
	# Container lays out every child into its own content rect — which squeezed this full-screen
	# match view into the profile panel's inset area, put the battle's bottom-anchored hand panel up
	# near the top of the screen, and left the whole subtree outside the region the GUI hit-tests, so
	# nothing on it could be clicked at all. `top_level` exempts a child from that sorting (Godot's
	# Container skips top-level children) and resolves these anchors against the VIEWPORT instead, so
	# the replay is the full-screen overlay it is written to be wherever it is parented.
	top_level = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)

	var record: Dictionary = record_override
	if record.is_empty():
		record = get_node("/root/MatchHistoryMgr").load_replay(entry_id)
	var snapshots: Array = record.get("snapshots", []) if record.get("snapshots", []) is Array else []
	if record.is_empty() or snapshots.is_empty():
		_build_unavailable_notice()
		return
	_snapshots = snapshots
	_lines = record.get("log", []) if record.get("log", []) is Array else []
	var header: Dictionary = record.get("header", {}) if record.get("header", {}) is Dictionary else {}

	_battle = CardBattleController.new()
	_battle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_battle.replay_mode = true
	# Leaving through the battle's own exit flow (✕ → Leave, or Escape) closes the overlay.
	_battle.match_finished.connect(func(_r: String, _a: String) -> void: back_requested.emit())
	add_child(_battle)
	_battle.setup_viewer(
		int(header.get("player_guild", 0)),
		int(header.get("opponent_guild", 0)),
		str(header.get("board_theme", "cyber")),
		true,
		str(header.get("player_name", "Player 1")),
		&"",
		str(header.get("opponent_name", "Player 2")),
		&"",
		null,
		StringName(str(header.get("player_board_background", "none"))),
		StringName(str(header.get("opponent_board_background", "none")))
	)

	_build_playback_bar()
	_apply_speed()
	# Land on the opening board immediately, then run.
	_advance()
	_playing = true
	_refresh_play_button()


## Hard ceiling on playback steps run in ONE frame.
##
## Without it this loop is a spiral of death. A step that overruns its slot makes the NEXT frame's
## delta larger, which banks more than one step of `_accum`, which runs _advance() several times in
## that frame, which makes that frame longer still — and nothing bounds the feedback. On a machine
## at the low end of the project's target (integrated graphics), or at x4 where a step is allotted
## only 275 ms, one hitch was enough to wedge the replay solid: the window stops answering and the
## player force-quits it. That is the reported "replay freezes and crashes".
##
## 2 rather than 1 so a single slow step can still be made up, but a backlog can never compound.
const MAX_STEPS_PER_FRAME: int = 2


func _process(delta: float) -> void:
	if not _playing or _battle == null:
		return
	# Clamp the incoming delta as well: alt-tabbing away, a window resize or a load hitch can hand
	# _process a delta of seconds, and un-clamped that alone banks a whole backlog in one go.
	_accum += minf(delta, BASE_STEP_SECONDS) * SPEEDS[_speed_idx]
	var steps: int = 0
	while _accum >= BASE_STEP_SECONDS and _playing and steps < MAX_STEPS_PER_FRAME:
		_accum -= BASE_STEP_SECONDS
		_advance()
		steps += 1
	# Drop whatever backlog is left rather than owing it to the next frame. A replay is watched, not
	# simulated: running a touch behind nominal speed is invisible, and refusing to bank the debt is
	# what makes the loop unconditionally bounded.
	if _accum > BASE_STEP_SECONDS:
		_accum = 0.0


## Plays the next recorded step: first the log lines that belong to it (prefix-identical to the
## live match), then the board snapshot they describe. Parks at the end when the record runs out.
func _advance() -> void:
	if _next_snap >= _snapshots.size():
		_finish()
		return
	while _next_line < _lines.size() and int((_lines[_next_line] as Dictionary).get("snap", 0)) <= _next_snap:
		var line: Dictionary = _lines[_next_line]
		_battle.viewer_log_line(str(line.get("prefix", "")), str(line.get("text", "")), str(line.get("type", "normal")))
		_next_line += 1
	var step: Dictionary = _snapshots[_next_snap]
	_battle.apply_snapshot(step.get("snap", {}))
	_next_snap += 1
	_update_progress()
	if _next_snap >= _snapshots.size():
		_finish()


## The record is exhausted: drain any trailing log lines (the match-end banner) and pause.
func _finish() -> void:
	while _next_line < _lines.size():
		var line: Dictionary = _lines[_next_line]
		_battle.viewer_log_line(str(line.get("prefix", "")), str(line.get("text", "")), str(line.get("type", "normal")))
		_next_line += 1
	_playing = false
	_refresh_play_button()

func _restart() -> void:
	_next_snap = 0
	_next_line = 0
	_accum = 0.0
	_battle.viewer_clear_log()
	_advance()
	_playing = true
	_refresh_play_button()

func _toggle_play() -> void:
	# Pressing play on a finished replay starts it over.
	if not _playing and _next_snap >= _snapshots.size():
		_restart()
		return
	_playing = not _playing
	_refresh_play_button()

func _cycle_speed() -> void:
	_speed_idx = (_speed_idx + 1) % SPEEDS.size()
	_apply_speed()


## Jumps playback to `target_steps` (a count of played steps, i.e. what _next_snap holds) and pauses:
## a watcher who is stepping is reading, not watching.
##
## Rewinding cannot un-draw anything, so it rebuilds instead. The board is a single ABSOLUTE
## snapshot, which means the intermediate ones between here and the target never need painting — but
## the combat log is CUMULATIVE, so going backwards clears it and re-emits every line up to the
## target. Line/snapshot bookkeeping mirrors _advance() exactly: after step i is applied, _next_snap
## is i+1 and every line tagged snap <= i has been printed.
func _seek_to(target_steps: int) -> void:
	if _battle == null or _snapshots.is_empty():
		return
	var target: int = clampi(target_steps, 1, _snapshots.size())
	_playing = false
	_accum = 0.0
	if target < _next_snap:
		_battle.viewer_clear_log()
		_next_line = 0
	while _next_line < _lines.size() \
			and int((_lines[_next_line] as Dictionary).get("snap", 0)) <= target - 1:
		var line: Dictionary = _lines[_next_line]
		_battle.viewer_log_line(str(line.get("prefix", "")), str(line.get("text", "")), str(line.get("type", "normal")))
		_next_line += 1
	_battle.apply_snapshot((_snapshots[target - 1] as Dictionary).get("snap", {}))
	_next_snap = target
	_update_progress()
	# Landing on the last step means the record is exhausted — drain the trailing match-end lines the
	# same way playback would have.
	if _next_snap >= _snapshots.size():
		_finish()
		return
	_refresh_play_button()

func _apply_speed() -> void:
	var speed: float = SPEEDS[_speed_idx]
	if _controls != null:
		_controls.set_speed_text(("×%.1f" % speed) if speed < 1.0 else ("×%d" % int(speed)))
	# Faster playback shortens the replayed tracers so arrows don't outlive their moves.
	if _battle != null:
		_battle.viewer_tracer_scale = clampf(1.0 / speed, 0.25, 1.0)

func _refresh_play_button() -> void:
	if _controls != null:
		_controls.set_playing(_playing)

func _update_progress() -> void:
	if _controls == null or _snapshots.is_empty():
		return
	var shown: int = clampi(_next_snap, 1, _snapshots.size())
	var snap: Dictionary = (_snapshots[shown - 1] as Dictionary).get("snap", {})
	_controls.set_progress("Turn %d %s move %d/%d" % [
		int(snap.get("turn", 0)), TCGNotation.SEP, shown, _snapshots.size()])

# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------

## Mounts the playback controls into the battle's HAND PANEL rather than floating them over the
## board. A watcher holds no cards, so the slot is free — and taking it means the controls inherit
## the panel's slide, so they can be tucked away to watch the match and pulled back up to steer it.
## The old fixed bar sat permanently over the board it was controlling, which is the bug this fixes.
func _build_playback_bar() -> void:
	_controls = ReplayControlBar.new()
	_controls.restart_pressed.connect(_restart)
	_controls.play_toggled.connect(_toggle_play)
	_controls.speed_pressed.connect(_cycle_speed)
	_battle.mount_hand_panel(_controls)
	# Open on arrival: the controls are the first thing a watcher looks for, and the slim bar they
	# collapse to keeps play/pause and the progress line anyway.
	_battle.set_hand_expanded(true)
	_refresh_play_button()
	_update_progress()
	# The transport keys are the only way to steer a replay without a mouse, so they are announced
	# the same way the board cursor's keys are — one line in the log the watcher is already reading.
	_battle.log_hint("Playback: P play/pause, , and . step, S speed, Home restart.")

## Shown when the entry has no loadable replay blob (deleted, or a failed write): a plain notice
## with a way back, rather than a black screen.
func _build_unavailable_notice() -> void:
	var col: VBoxContainer = VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 24)
	add_child(col)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "REPLAY UNAVAILABLE", 48)
	col.add_child(title)

	var detail: Label = Label.new()
	detail.text = "This match's replay data could not be loaded."
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.add_theme_font_size_override("font_size", 24)
	detail.add_theme_color_override("font_color", Color(0.85, 0.85, 0.92))
	col.add_child(detail)

	var back: Button = Button.new()
	back.text = "BACK"
	MenuStyle.style_menu_button(back, 22, 240, 56)
	back.pressed.connect(func() -> void: back_requested.emit())
	col.add_child(back)

func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.is_echo():
		return
	# Escape backs out of the notice screen; with a battle up, the battle's own Escape flow
	# (✕ → Leave Replay) runs first and consumes the event.
	if key.keycode == KEY_ESCAPE and _battle == null:
		get_viewport().set_input_as_handled()
		back_requested.emit()
		return
	if _battle == null or _snapshots.is_empty():
		return
	# TRANSPORT KEYS. Every control on the bar is focus_mode NONE, so without these the whole replay
	# was mouse-only — watchable, but not steerable.
	#
	# None of these are keys the battle underneath claims. It is a CHILD of this screen, so its
	# _input runs first and consumes the arrows, SPACE, TAB and ENTER to drive the viewer's board
	# cursor (which a watcher wants — it is how you read the board mid-replay). These are the
	# video-transport conventions instead, and they arrive here unhandled. They drive the same
	# handlers the bar's buttons fire, so the two paths cannot drift apart.
	match key.keycode:
		KEY_P:
			_toggle_play()
		KEY_COMMA:
			_seek_to(_next_snap - 1)
		KEY_PERIOD:
			_seek_to(_next_snap + 1)
		KEY_S:
			_cycle_speed()
		KEY_HOME:
			_restart()
		_:
			return
	get_viewport().set_input_as_handled()
