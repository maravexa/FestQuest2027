## TournamentClientController — a tournament CONTESTANT / spectator screen.
##
## Every non-leader peer runs this. It owns no authority: it mirrors whatever screen the leader
## broadcasts (NetTournamentBridge) and can NEVER advance the tournament — only the leader does.
##
##   PHASE_BRACKET / DONE — show the read-only double-elim bracket (own entrant accented).
##   PHASE_MATCH          — if this client is one of the two active contestants, show their play
##                          screen; otherwise spectate (read-only bracket, active match noted).
##   PHASE_POSTMATCH      — show the (read-only) result; wait for the leader to press Next.
##
## After a contestant's match concludes they drop straight back into spectating the bracket — the
## leader's clear-active-players + next broadcast does that automatically.
##
## LIVE MATCH: during PHASE_MATCH every non-leader peer mounts a `MultiplayerBattleViewController`
## from the leader's broadcast match config. The two seated contestants get a playable board (input
## relayed to the leader over NetMatchBridge); every other contestant watches the same board as a
## spectator. The view reads its own seat from the config's seat→peer map. See docs/games/icons-tcg/networking.md.
class_name TournamentClientController
extends Control

signal exit_requested

var session: MultiplayerSession = null
var bridge: NetTournamentBridge = null

var _run: TournamentRun = null
var _bracket_view: TournamentBracketView = null
var _banner: Label = null
var _match_screen: Control = null
var _match_label: Label = null

## The live match view (this contestant's play screen when seated, or a spectator board otherwise),
## mounted during PHASE_MATCH from the leader's broadcast match config. Null outside a match.
var _match_view: MultiplayerBattleViewController = null

func _ready() -> void:
	_build_chrome()
	if bridge != null:
		bridge.tournament_state_received.connect(_on_state)
		bridge.request_state()  # pull current state on entry / late join
	if session != null:
		# If the leader goes away, leave the tournament screen.
		session.server_disconnected.connect(func() -> void: exit_requested.emit())

func _build_chrome() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color("#0C0F16")
	add_child(bg)

	_banner = Label.new()
	_banner.add_theme_font_size_override("font_size", UITouch.font_px(15))
	_banner.add_theme_color_override("font_color", Color("#FFD24A"))
	_banner.position = Vector2(16, 8)
	add_child(_banner)

	_bracket_view = TournamentBracketView.new()
	_bracket_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bracket_view.offset_top = 34
	_bracket_view.read_only = true  # contestants can't advance the bracket
	add_child(_bracket_view)

	_match_screen = Control.new()
	_match_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_match_screen.visible = false
	add_child(_match_screen)
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(480, 180)
	_match_screen.add_child(panel)
	_match_label = Label.new()
	_match_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_match_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_match_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_match_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	panel.add_child(_match_label)

# ---------------------------------------------------------------------------
# State following
# ---------------------------------------------------------------------------

func _on_state(state: Dictionary) -> void:
	var phase: String = String(state.get("phase", ""))
	_rebuild_run(state.get("bracket", {}))
	match phase:
		NetTournamentBridge.PHASE_MATCH:
			_apply_match(state.get("active", {}))
		NetTournamentBridge.PHASE_POSTMATCH:
			_show_bracket("Match over — waiting for the tournament leader to continue…")
		NetTournamentBridge.PHASE_DONE:
			_show_bracket("Tournament complete.")
			exit_requested.emit()
		_:
			_show_bracket("Waiting for the next match…")

## Rebuilds the display-only run from the broadcast bracket, then marks THIS client's own entrant
## as is_player (so the bracket accents it and the status line reads from its perspective).
func _rebuild_run(bracket: Dictionary) -> void:
	if bracket.is_empty():
		_run = null
		return
	_run = TournamentRun.from_display(bracket)
	var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else -1
	for e: Dictionary in _run.entrants:
		e["is_player"] = int(e.get("peer_id", 0)) == my_id

func _show_bracket(banner_text: String) -> void:
	# Leaving the match screen (or never on it): drop any live match board and show the bracket.
	_teardown_match_view()
	_match_screen.visible = false
	_bracket_view.visible = true
	_banner.text = banner_text
	if _run != null:
		_bracket_view.setup(_run)

func _apply_match(active: Dictionary) -> void:
	var config: Dictionary = active.get("match_config", {})
	if config.is_empty():
		# No live config yet — show a brief banner until the match config arrives.
		var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else -1
		var a_peer: int = int(active.get("a_peer", 0))
		var b_peer: int = int(active.get("b_peer", 0))
		var am_playing: bool = my_id == a_peer or my_id == b_peer
		_teardown_match_view()
		_bracket_view.visible = false
		_match_screen.visible = true
		if am_playing:
			_banner.text = "YOUR MATCH"
			_match_label.text = "Your match vs %s is starting." % _opponent_name(active, my_id)
		else:
			_banner.text = ""
			_match_label.text = "Spectating: %s vs %s" % [String(active.get("a_name", "?")), String(active.get("b_name", "?"))]
		return
	# Mount the live battle view. It reads its own seat from the config's seat→peer map, so the two
	# seated contestants get a playable board (input relayed up to the leader) while every other
	# contestant watches the same board as a spectator.
	_mount_match_view(config)

## Stands up the live match view from the leader's broadcast config. Idempotent within a match (the
## board itself updates over NetMatchBridge snapshots, not repeated tournament-state broadcasts).
func _mount_match_view(config: Dictionary) -> void:
	if _match_view != null and is_instance_valid(_match_view):
		return
	_bracket_view.visible = false
	_match_screen.visible = false
	_banner.text = ""
	_match_view = MultiplayerBattleViewController.new()
	_match_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_match_view.session = session
	_match_view.config = config
	# A contestant leaving the match board returns to spectating the bracket — the leader, not this
	# client, ends the tournament.
	_match_view.exit_requested.connect(_on_match_view_exit)
	add_child(_match_view)

func _on_match_view_exit() -> void:
	_show_bracket("Spectating the bracket…")

func _teardown_match_view() -> void:
	if _match_view != null and is_instance_valid(_match_view):
		_match_view.queue_free()
	_match_view = null

func _opponent_name(active: Dictionary, my_id: int) -> String:
	if my_id == int(active.get("a_peer", 0)):
		return String(active.get("b_name", "opponent"))
	return String(active.get("a_name", "opponent"))
