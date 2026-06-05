## TournamentLeaderController — the LAN tournament leader (referee) screen.
##
## The leader is the host (peer 1) but plays NO match. They authoritatively own the
## double-elimination bracket and drive every screen for the whole field; contestants follow.
## This controller stands up three screens and broadcasts the authoritative tournament state to
## all peers (via NetTournamentBridge) at each transition:
##
##   bracket  — the drawn double-elim bracket + admin bar (only "Next" active)
##   match    — the live match board + admin bar (End Phase / End Turn / Sandbox / End Match)
##   postmatch— the match result + referee winner call + admin bar ("Next")
##
## Admin actions (the AdminControlBar, mounted where a player's hand would sit):
##   End Phase / End Turn / Sandbox  -> drive the in-match engine (see _match seam below)
##   End Match                       -> conclude the match -> post-match popup
##   Next                            -> advance the screen (postmatch -> bracket -> next match)
##
## SEAM (scaffold): the leader-refereed LIVE match between two contestants needs the engine to
## drive BOTH seats from relayed client input (the existing engine drives at most one remote
## seat). Until that lands, the match screen shows the board area as a placeholder and the
## winner is the leader's referee call on the post-match screen. Everything else — bracket
## authority, the 16/32 field with Exotic-bot fill, screen sync, spectator/active routing, and
## the admin flow — is wired. See docs/MULTIPLAYER_LAN.md.
class_name TournamentLeaderController
extends Control

signal exit_requested

const EXOTIC_DECK_DIR: String = "res://shared/data/decks/exotic/"
const MIN_FIELD: int = 16

var session: MultiplayerSession = null
var bridge: NetTournamentBridge = null

var _run: TournamentRun = null
## seed index -> peer id (0 for an Exotic bot). Lets the leader seat the right contestants.
var _seed_peer: Dictionary = {}

var _phase: String = ""
var _active_match_id: StringName = &""
var _declared_winner_idx: int = -1

# Screens / widgets.
var _stack: Control = null
var _bracket_view: TournamentBracketView = null
var _match_screen: Control = null
var _match_label: Label = null
var _post_screen: Control = null
var _post_label: Label = null
var _post_a_btn: Button = null
var _post_b_btn: Button = null
var _admin_bar: AdminControlBar = null
var _status_label: Label = null

func _ready() -> void:
	_build_chrome()
	_start_tournament()

# ---------------------------------------------------------------------------
# Chrome
# ---------------------------------------------------------------------------

func _build_chrome() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color("#0C0F16")
	add_child(bg)

	# The screen stack fills everything above the admin bar; the bar is pinned to the bottom in
	# the player-hand slot, so the leader reads the board exactly like a player would.
	_stack = Control.new()
	_stack.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stack.offset_bottom = -160
	add_child(_stack)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color("#9AA4B2"))
	_status_label.position = Vector2(16, 8)
	add_child(_status_label)

	_admin_bar = AdminControlBar.new()
	_admin_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_admin_bar.offset_top = -150
	_admin_bar.action_pressed.connect(_on_admin_action)
	_admin_bar.sandbox_toggled.connect(_on_sandbox_toggled)
	add_child(_admin_bar)

	_build_bracket_screen()
	_build_match_screen()
	_build_post_screen()

func _build_bracket_screen() -> void:
	_bracket_view = TournamentBracketView.new()
	_bracket_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bracket_view.read_only = true  # the bracket's own Next/Back are unused; the admin bar drives
	_stack.add_child(_bracket_view)

func _build_match_screen() -> void:
	_match_screen = Control.new()
	_match_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_match_screen.visible = false
	_stack.add_child(_match_screen)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(520, 220)
	_match_screen.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	_match_label = Label.new()
	_match_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_match_label.add_theme_font_size_override("font_size", 18)
	vb.add_child(_match_label)
	var seam: Label = Label.new()
	seam.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seam.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	seam.add_theme_color_override("font_color", Color("#7E8A9A"))
	seam.text = "Live board sync between the two contestants is the next step. Use the admin bar to End Phase / End Turn / Sandbox, then End Match to call the result."
	vb.add_child(seam)

func _build_post_screen() -> void:
	_post_screen = Control.new()
	_post_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_post_screen.visible = false
	_stack.add_child(_post_screen)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(460, 200)
	_post_screen.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	_post_label = Label.new()
	_post_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_post_label.add_theme_font_size_override("font_size", 18)
	vb.add_child(_post_label)
	var pick_row: HBoxContainer = HBoxContainer.new()
	pick_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pick_row.add_theme_constant_override("separation", 16)
	vb.add_child(pick_row)
	_post_a_btn = Button.new()
	_post_a_btn.custom_minimum_size = Vector2(180, 40)
	_post_a_btn.pressed.connect(_on_declare_a)
	pick_row.add_child(_post_a_btn)
	_post_b_btn = Button.new()
	_post_b_btn.custom_minimum_size = Vector2(180, 40)
	_post_b_btn.pressed.connect(_on_declare_b)
	pick_row.add_child(_post_b_btn)

# ---------------------------------------------------------------------------
# Tournament setup
# ---------------------------------------------------------------------------

## Seeds the bracket from the connected contestants, padding with random Exotic-deck bots up to
## the next supported size (>= 16), then shows the bracket.
func _start_tournament() -> void:
	if session != null:
		session.tournament_mode = true
	var entrants: Array = _build_entrants()
	var size: int = TournamentRun.bracket_size_for(entrants.size(), MIN_FIELD)
	_pad_entrants_to(entrants, size)
	_run = TournamentRun.new(size)
	# Record each seed's peer id (0 = bot) so the leader can seat the right two clients per match.
	for i: int in range(entrants.size()):
		_seed_peer[i] = int(entrants[i].get("peer_id", 0))
	_run.seed(entrants)
	_show_bracket()

## Human contestants from the lobby become entrants flagged is_player ("needs a real game"); the
## leader itself never plays.
func _build_entrants() -> Array:
	var entrants: Array = []
	if session == null:
		return entrants
	for id: int in session.get_contestant_ids():
		var deck_ids: Array = session.peer_deck_ids(id)
		entrants.append({
			"name": session.peer_name(id),
			"deck": _deck_from_ids(deck_ids),
			"profile_card_id": _profile_from_ids(deck_ids),
			"is_player": true,
			"eliminated": false,
			"peer_id": id,
		})
	return entrants

## Pads the field with random Exotic-deck AI bots until it reaches `size` entrants.
func _pad_entrants_to(entrants: Array, size: int) -> void:
	var exotic: Array = _load_exotic_decks()
	var bot_n: int = 1
	while entrants.size() < size:
		var deck: DeckDefinition = exotic[randi() % exotic.size()] if not exotic.is_empty() else null
		entrants.append({
			"name": "Bot %d" % bot_n,
			"deck": deck,
			"profile_card_id": deck.get_profile_card_id(CardDatabase) if deck != null else &"",
			"is_player": false,  # bot: bot-vs-bot matches auto-resolve
			"eliminated": false,
			"peer_id": 0,
		})
		bot_n += 1

func _load_exotic_decks() -> Array:
	var out: Array = []
	var dir: DirAccess = DirAccess.open(EXOTIC_DECK_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".tres"):
			var res: Resource = load(EXOTIC_DECK_DIR + fname)
			if res is DeckDefinition:
				out.append(res)
		fname = dir.get_next()
	dir.list_dir_end()
	return out

func _deck_from_ids(deck_ids: Array) -> DeckDefinition:
	var deck: DeckDefinition = DeckDefinition.new()
	var typed: Array[StringName] = []
	for cid: Variant in deck_ids:
		typed.append(StringName(cid))
	deck.card_ids = typed
	return deck

func _profile_from_ids(deck_ids: Array) -> StringName:
	var deck: DeckDefinition = _deck_from_ids(deck_ids)
	return deck.get_profile_card_id(CardDatabase) if not deck.card_ids.is_empty() else &""

# ---------------------------------------------------------------------------
# Screen transitions (each broadcasts the authoritative state)
# ---------------------------------------------------------------------------

func _show_bracket() -> void:
	_phase = NetTournamentBridge.PHASE_BRACKET
	_active_match_id = &""
	if session != null:
		session.clear_active_players()  # everyone back to spectator between matches
	_match_screen.visible = false
	_post_screen.visible = false
	_bracket_view.visible = true
	_bracket_view.setup(_run)
	_admin_bar.set_match_controls_enabled(false)
	_admin_bar.set_next_enabled(true)
	var complete: bool = _run.next_player_match().is_empty()
	_status_label.text = "Tournament complete — press Next to finish." if complete else "Bracket — press Next to start the next match."
	_broadcast()

func _show_match(m: Dictionary) -> void:
	_phase = NetTournamentBridge.PHASE_MATCH
	_active_match_id = m["id"]
	_declared_winner_idx = -1
	var a: int = int(m["a"])
	var b: int = int(m["b"])
	if session != null:
		session.assign_match_players(int(_seed_peer.get(a, 0)), int(_seed_peer.get(b, 0)))
	_bracket_view.visible = false
	_post_screen.visible = false
	_match_screen.visible = true
	_match_label.text = "%s   vs   %s" % [_entrant_name(a), _entrant_name(b)]
	_admin_bar.set_match_controls_enabled(true)
	_admin_bar.set_next_enabled(false)
	_status_label.text = "Match in progress — referee with the admin bar, then End Match."
	# SEAM: stand up the leader-refereed live match (both seats from relayed client input) here,
	# mounting the board into _match_screen and wiring the admin actions to its match manager.
	_broadcast()

func _show_post(m: Dictionary) -> void:
	_phase = NetTournamentBridge.PHASE_POSTMATCH
	var a: int = int(m["a"])
	var b: int = int(m["b"])
	_bracket_view.visible = false
	_match_screen.visible = false
	_post_screen.visible = true
	_post_label.text = "Match over — declare the winner"
	_post_a_btn.text = _entrant_name(a)
	_post_b_btn.text = _entrant_name(b)
	_admin_bar.set_match_controls_enabled(false)
	# Next stays disabled until the referee picks a winner (the live engine will pick it for them).
	_admin_bar.set_next_enabled(_declared_winner_idx >= 0)
	_status_label.text = "Post-match — declare the winner, then Next."
	_broadcast()

func _finish() -> void:
	_phase = NetTournamentBridge.PHASE_DONE
	_broadcast()
	exit_requested.emit()

# ---------------------------------------------------------------------------
# Admin actions
# ---------------------------------------------------------------------------

func _on_admin_action(action: StringName) -> void:
	match action:
		&"end_phase":
			_status_label.text = "End Phase — (drives the live match engine once bound)."
			# SEAM: match_manager._execute_combat_phase() / equivalent on the refereed match.
		&"end_turn":
			_status_label.text = "End Turn — (force_end_turn on the live match once bound)."
			# SEAM: match_manager.force_end_turn().
		&"end_match":
			if _phase == NetTournamentBridge.PHASE_MATCH and _active_match_id != &"":
				_show_post(_run.matches[_active_match_id])
		&"next":
			_on_next()

func _on_sandbox_toggled(enabled: bool) -> void:
	_status_label.text = "Sandbox %s — board editing (binds to the live match's sandbox_mode)." % ("ON" if enabled else "OFF")
	# SEAM: card_battle_controller.sandbox_mode = enabled on the refereed match.

func _on_next() -> void:
	match _phase:
		NetTournamentBridge.PHASE_POSTMATCH:
			if _declared_winner_idx >= 0 and _active_match_id != &"":
				_run.report_result(_active_match_id, _declared_winner_idx)
			_show_bracket()
		NetTournamentBridge.PHASE_BRACKET:
			var m: Dictionary = _run.next_player_match()
			if m.is_empty():
				_finish()
			else:
				_show_match(m)
		_:
			pass

func _on_declare_a() -> void:
	_declare_winner(int(_run.matches[_active_match_id]["a"]))

func _on_declare_b() -> void:
	_declare_winner(int(_run.matches[_active_match_id]["b"]))

func _declare_winner(idx: int) -> void:
	_declared_winner_idx = idx
	_post_label.text = "Winner: %s — press Next" % _entrant_name(idx)
	_admin_bar.set_next_enabled(true)
	_broadcast()

# ---------------------------------------------------------------------------
# Broadcast + helpers
# ---------------------------------------------------------------------------

func _broadcast() -> void:
	if bridge == null:
		return
	var active: Dictionary = {}
	if _active_match_id != &"":
		var m: Dictionary = _run.matches[_active_match_id]
		active = {
			"match_id": String(_active_match_id),
			"a_peer": int(_seed_peer.get(int(m["a"]), 0)),
			"b_peer": int(_seed_peer.get(int(m["b"]), 0)),
			"a_name": _entrant_name(int(m["a"])),
			"b_name": _entrant_name(int(m["b"])),
		}
	bridge.broadcast_state(NetTournamentBridge.make_state(_phase, _run.serialize_display(), active))

func _entrant_name(idx: int) -> String:
	if idx < 0 or idx >= _run.entrants.size():
		return "TBD"
	return String(_run.entrants[idx].get("name", "Contestant"))
