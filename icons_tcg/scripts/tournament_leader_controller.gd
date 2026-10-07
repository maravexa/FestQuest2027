## TournamentLeaderController — the LAN tournament leader (referee) screen.
##
## The leader is the host (peer 1) but plays NO match. They authoritatively own the
## double-elimination bracket and drive every screen for the whole field; contestants follow.
## This controller stands up three screens and broadcasts the authoritative tournament state to
## all peers (via NetTournamentBridge) at each transition:
##
##   bracket  — the drawn double-elim bracket + admin bar (only "Next" active)
##   match    — the live match board + admin bar (End Phase / End Turn / Sandbox / End Match)
##   postmatch— the engine's completed result + admin bar ("Next")
##
## Admin actions (the AdminControlBar, mounted where a player's hand would sit):
##   End Phase / End Turn / Sandbox  -> drive the in-match engine (see _match seam below)
##   End Match                       -> choose a conceding seat -> HP-zero result
##   Next                            -> advance the screen (postmatch -> bracket -> next match)
##
## LIVE MATCH: the match screen mounts a refereed `MultiplayerBattleViewController` (referee = true)
## that runs the authoritative engine with BOTH seats driven by relayed client input (or the AI for
## an Exotic-bot seat). The leader watches it as a spectator and referees via the admin bar; the
## engine declares the winner (`referee_concluded`), which auto-advances to the post-match screen.
## See docs/games/icons-tcg/networking.md.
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

## The live refereed match view (the authoritative engine + the leader's spectator display), mounted
## into _match_screen while a match is in progress. Null between matches.
var _match_view: MultiplayerBattleViewController = null
## The Variant-safe match config last broadcast (rides in the tournament state so contestants/
## spectators mount their own battle views from it). {} between matches.
var _match_config: Dictionary = {}
## Bracket-entrant indices for the two seats of the active match (seat A = the engine's `true` side /
## player one; seat B = the `false` side). Lets the engine's victory/defeat verdict map back to which
## entrant won for report_result. -1 when no match is active.
var _seat_a_idx: int = -1
var _seat_b_idx: int = -1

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
	_status_label.add_theme_font_size_override("font_size", UITouch.font_px(13))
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
	_match_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	vb.add_child(_match_label)
	var seam: Label = Label.new()
	seam.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seam.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	seam.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	# Shown only briefly before the live refereed board mounts on top (and while a match is loading).
	seam.text = "Loading match…"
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
	_post_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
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
			"board_background": session.peer_board_background(id),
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
			"board_background": "none",
			"is_player": false,  # bot: bot-vs-bot matches auto-resolve
			"eliminated": false,
			"peer_id": 0,
		})
		bot_n += 1

func _load_exotic_decks() -> Array:
	# ResourceLibrary handles the exported-build `.tres.remap` naming a bare filter would miss.
	var out: Array = []
	for path: String in ResourceLibrary.list_resource_paths(EXOTIC_DECK_DIR):
		var res: Resource = load(path)
		if res is DeckDefinition:
			out.append(res)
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
	_match_config = {}
	_seat_a_idx = -1
	_seat_b_idx = -1
	_teardown_match_view()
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

	# Seat ordering: the engine drives player one (seat A / the `true` side) from relayed input and
	# the other seat from relayed input OR (for an Exotic bot opponent) the AI. Put the/a human on
	# seat A so a human-vs-bot match runs as one remote seat + one AI seat. next_player_match() only
	# returns matches with at least one human, so seat A is always a real contestant.
	var a_peer: int = int(_seed_peer.get(a, 0))
	if a_peer != 0:
		_seat_a_idx = a
		_seat_b_idx = b
	else:
		_seat_a_idx = b
		_seat_b_idx = a
	var seat_a_peer: int = int(_seed_peer.get(_seat_a_idx, 0))
	var seat_b_peer: int = int(_seed_peer.get(_seat_b_idx, 0))

	if session != null:
		# Seat the human contestant(s) as PLAYERs; a bot seat (peer 0) matches nobody, so only the
		# real contestant(s) are seated and everyone else returns to spectating.
		session.assign_match_players(seat_a_peer, seat_b_peer)

	_match_config = _build_match_config(_seat_a_idx, _seat_b_idx, seat_a_peer, seat_b_peer)

	_bracket_view.visible = false
	_post_screen.visible = false
	_match_screen.visible = true
	_match_label.text = "%s   vs   %s" % [_entrant_name(_seat_a_idx), _entrant_name(_seat_b_idx)]
	_admin_bar.set_match_controls_enabled(true)
	_admin_bar.set_next_enabled(false)
	_status_label.text = "Match in progress — the engine decides the winner; referee with the admin bar."

	# Stand up the authoritative refereed match (both seats from relayed input, AI for a bot seat).
	_mount_match_view(seat_b_peer == 0)
	_broadcast()

# ---------------------------------------------------------------------------
# Live refereed match (authoritative engine + leader's spectator display)
# ---------------------------------------------------------------------------

## Mounts the refereed battle view into _match_screen. `opponent_is_bot` true → seat B is an Exotic
## AI bot (one remote seat + one AI seat); false → both seats are remote human contestants.
func _mount_match_view(opponent_is_bot: bool) -> void:
	_teardown_match_view()
	if session == null:
		return
	_match_view = MultiplayerBattleViewController.new()
	_match_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_match_view.session = session
	_match_view.config = _match_config
	_match_view.referee = true
	_match_view.opponent_is_bot = opponent_is_bot
	if opponent_is_bot:
		_match_view.bot_ai = _make_bot_ai()
	_match_view.referee_concluded.connect(_on_referee_concluded)
	# A referee never leaves the match on its own (no post-game button); the leader drives the flow.
	_match_view.exit_requested.connect(func() -> void: pass)
	_match_screen.add_child(_match_view)

func _teardown_match_view() -> void:
	if _match_view != null and is_instance_valid(_match_view):
		_match_view.queue_free()
	_match_view = null

## The engine declared a winner. Map seat A/B → the bracket entrant that won, pre-fill it, and move
## to the post-match screen. A completed HP-zero result cannot be overwritten by a later choice.
func _on_referee_concluded(winner_is_a: bool) -> void:
	if _phase != NetTournamentBridge.PHASE_MATCH:
		return
	_declared_winner_idx = _seat_a_idx if winner_is_a else _seat_b_idx
	if _active_match_id != &"":
		var m: Dictionary = _run.matches[_active_match_id]
		_show_post(m)
		_post_label.text = "Winner: %s — press Next" % _entrant_name(_declared_winner_idx)

## Builds the Variant-safe match config (no Resource/object refs) for both the leader's authoritative
## engine and the broadcast to contestants/spectators. host_* = seat A, client_* = seat B.
func _build_match_config(seat_a_idx: int, seat_b_idx: int, seat_a_peer: int, seat_b_peer: int) -> Dictionary:
	var ea: Dictionary = _run.entrants[seat_a_idx] if seat_a_idx >= 0 and seat_a_idx < _run.entrants.size() else {}
	var eb: Dictionary = _run.entrants[seat_b_idx] if seat_b_idx >= 0 and seat_b_idx < _run.entrants.size() else {}
	return {
		"tournament": true,
		"seed": randi(),
		"board_theme": "parchment",
		"seat_a_peer": seat_a_peer,
		"seat_b_peer": seat_b_peer,
		"host_name": String(ea.get("name", "Seat A")),
		"host_deck_ids": _deck_ids_of(ea.get("deck", null)),
		"host_guild": _seat_guild(ea),
		"host_pic": String(ea.get("profile_card_id", &"")),
		"host_board_background": String(ea.get("board_background", "none")),
		"client_name": String(eb.get("name", "Seat B")),
		"client_deck_ids": _deck_ids_of(eb.get("deck", null)),
		"client_guild": _seat_guild(eb),
		"client_pic": String(eb.get("profile_card_id", &"")),
		"client_board_background": String(eb.get("board_background", "none")),
	}

## A deck's card ids as a String Array (Variant-safe for the wire / config). Empty when null.
func _deck_ids_of(deck: Variant) -> Array:
	var ids: Array = []
	if deck is DeckDefinition:
		for cid: StringName in (deck as DeckDefinition).card_ids:
			ids.append(String(cid))
	return ids

## A seat's representative guild: a human contestant's registered guild, or a bot's deck-derived one.
func _seat_guild(entrant: Dictionary) -> int:
	var peer_id: int = int(entrant.get("peer_id", 0))
	if peer_id != 0 and session != null:
		return session.peer_guild(peer_id)
	var deck: Variant = entrant.get("deck", null)
	if deck is DeckDefinition:
		for cid: StringName in (deck as DeckDefinition).card_ids:
			var card: CardDefinition = CardDatabase.get_card(cid)
			if card != null:
				return int(card.faction)
	return int(Constants.GuildFaction.IMPERIAL_LEGION)

## A reasonable AI for an Exotic bot seat: a random one of the five personalities at a high tier.
func _make_bot_ai() -> AIPersonality:
	var ai: AIPersonality = AIPersonality.new()
	var modes: Array = [
		Constants.AIPersonalityMode.ALL_IN,
		Constants.AIPersonalityMode.DEFENSIVE,
		Constants.AIPersonalityMode.CONTROL,
		Constants.AIPersonalityMode.ATTRITION,
		Constants.AIPersonalityMode.COUNTERSTEAL,
	]
	ai.mode = modes[randi() % modes.size()]
	ai.difficulty_tier = 3
	return ai

func _show_post(m: Dictionary) -> void:
	_phase = NetTournamentBridge.PHASE_POSTMATCH
	# Only the engine HP-zero verdict reaches this screen and tears down the live board.
	_teardown_match_view()
	var a: int = int(m["a"])
	var b: int = int(m["b"])
	_bracket_view.visible = false
	_match_screen.visible = false
	_post_screen.visible = true
	_post_label.text = "Match over — press Next"
	_post_a_btn.text = _entrant_name(a)
	_post_b_btn.text = _entrant_name(b)
	_post_a_btn.disabled = true
	_post_b_btn.disabled = true
	_admin_bar.set_match_controls_enabled(false)
	# The engine has supplied the winner; Next settles it into the bracket.
	_admin_bar.set_next_enabled(_declared_winner_idx >= 0)
	_status_label.text = "Post-match — result final, press Next."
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
			if _match_view != null and is_instance_valid(_match_view):
				_match_view.referee_end_phase()
				_status_label.text = "End Phase — advanced the active side's phase."
		&"end_turn":
			if _match_view != null and is_instance_valid(_match_view):
				_match_view.referee_end_turn()
				_status_label.text = "End Turn — passed the turn to the other seat."
		&"end_match":
			if _phase == NetTournamentBridge.PHASE_MATCH and _active_match_id != &"":
				_show_concession_choice()
		&"next":
			_on_next()

func _on_sandbox_toggled(enabled: bool) -> void:
	if _match_view != null and is_instance_valid(_match_view):
		_match_view.referee_set_sandbox(enabled)
	_status_label.text = "Sandbox %s — board editing on the authoritative match." % ("ON" if enabled else "OFF")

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
	_declare_winner(_seat_a_idx)

func _on_declare_b() -> void:
	_declare_winner(_seat_b_idx)

## Keep the authoritative match alive until the referee chooses which side concedes.
## Remote peers retain the live match until its resulting HP-zero conclusion is broadcast.
func _show_concession_choice() -> void:
	if _match_view == null or not is_instance_valid(_match_view):
		return
	_match_screen.visible = false
	_post_screen.visible = true
	_post_label.text = "Choose the winning seat. The other player concedes at 0 HP."
	_post_a_btn.text = _entrant_name(_seat_a_idx)
	_post_b_btn.text = _entrant_name(_seat_b_idx)
	_post_a_btn.disabled = false
	_post_b_btn.disabled = false
	_admin_bar.set_next_enabled(false)
	_status_label.text = "Referee concession — the engine will record the result."

func _declare_winner(idx: int) -> void:
	if _phase != NetTournamentBridge.PHASE_MATCH or _match_view == null or not is_instance_valid(_match_view):
		return
	if idx != _seat_a_idx and idx != _seat_b_idx:
		return
	_match_view.referee_force_win(idx == _seat_a_idx)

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
			# The Variant-safe match config so each contestant/spectator mounts its own battle view
			# (seated players relay input; everyone else watches). Only present during PHASE_MATCH.
			"match_config": _match_config,
		}
	bridge.broadcast_state(NetTournamentBridge.make_state(_phase, _run.serialize_display(), active))

func _entrant_name(idx: int) -> String:
	if idx < 0 or idx >= _run.entrants.size():
		return "TBD"
	return String(_run.entrants[idx].get("name", "Contestant"))
