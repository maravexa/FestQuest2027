## MultiplayerBattleViewController — the destination screen a LAN match transitions into once the
## host presses START. It runs the live, server-authoritative match.
##
## Role-driven (see docs/games/icons-tcg/networking.md). Every role renders the SAME battle scene
## (CardBattleController) so the view is identical to single-player / quickplay:
##   - HOST: stands up a real CardBattleController/TCGMatchManager. Player 1 plays on the normal
##     local UI; the opponent (the engine's `false` side) is driven NOT by the AI but by the
##     remote player's relayed, validated actions (TCGMatchManager.apply_remote_*). After every
##     state-changing engine signal the host streams a per-recipient board snapshot through the
##     NetMatchBridge — each PLAYER sees only their own hand, spectators see neither. The host also
##     paints both identity squares with the two accounts' usernames + avatars, and arms the
##     60-second multiplayer turn clock.
##   - PLAYER (guest): a CardBattleController in viewer mode — the same board/hand/chrome rebuilt
##     from snapshots, with a minimal interaction layer that relays spawn / equip / special /
##     end-play / attack / direct / skip up to the host. Nothing is simulated locally.
##   - SPECTATOR: the same viewer with both hands hidden and all input disabled, but it still sees
##     a card-flash preview of BOTH players' plays so the watcher can follow the match.
class_name MultiplayerBattleViewController
extends PanelContainer

## Leave the match and tear the session down (return to the Icons & Minions menu).
signal exit_requested

## LAN TOURNAMENT referee only: the authoritative engine declared a winner. `winner_is_a` is true
## when seat A (player one / the `true` side) won. The tournament leader advances to its post-match
## screen on this rather than waiting for a manual referee call.
signal referee_concluded(winner_is_a: bool)

## Multiplayer turn clock: the maximum seconds a single turn may take before the host force-ends it.
const MP_TURN_SECONDS: float = 60.0

## Sentinel recipient id for the referee's own spectator self-view snapshot (never a real peer id).
const REFEREE_SELF_ID: int = -1

var session: MultiplayerSession = null
var config: Dictionary = {}

# --- Tournament / referee / seat-aware play -----------------------------------
## True when this view is the tournament leader's REFEREE of a refereed match: it runs the
## authoritative engine (player one is also remote — remote_player_one) but plays NEITHER seat,
## watching the board through a self-fed spectator view and driving it only via the admin bar.
var referee: bool = false
## True when this view is part of a tournament match (referee, seat player, or spectator). Switches
## the snapshot/action paths to be seat-aware (config carries seat_a_peer / seat_b_peer) instead of
## the 1v1 role-based paths.
var tournament_match: bool = false
## REFEREE only: when seat B (the `false` side) is an Exotic AI bot rather than a human contestant,
## that seat is driven by the AI instead of relayed input. Set by the tournament leader before mount.
var opponent_is_bot: bool = false
## REFEREE only: the AIPersonality for the bot seat (used only when opponent_is_bot). Carried as a
## direct object reference (not through the Variant-safe broadcast config) since only the host needs
## it and only the host simulates.
var bot_ai: AIPersonality = null
## Seat → peer id. seat_a_peer drives the `true` side (player one), seat_b_peer the `false` side
## (player two). 0 = an unfilled seat (a bot, which the leader never relays for). Set from config.
## Cache the 1v1 seated peer before session disconnect processing removes its role.
var _opponent_peer_id: int = 0
var _seat_a_peer: int = 0
var _seat_b_peer: int = 0
## This viewer's own perspective seat (1 = seat A, 0 = seat B / 1v1 guest, -1 = spectator/referee),
## computed at viewer setup. A seated viewer (>= 0) relays input; -1 only watches. Seat-based (not
## role-based) so a tournament contestant seated just before mount isn't misread as a spectator if the
## roster role broadcast lands after the match-state broadcast.
var _my_seat: int = -1

## The in-match networking seam, reparented to /root for a stable RPC path.
var bridge: NetMatchBridge = null

# --- Host state ---------------------------------------------------------------
var _host_battle: CardBattleController = null
## Stable per-match net id registry (host): net_id -> TCGCardInstance, for resolving the inst ids
## in relayed actions back to live board creatures.
var _net_by_id: Dictionary = {}
var _net_counter: int = 0
## Coalesces multiple engine signals fired within one frame into a single snapshot broadcast.
var _snap_pending: bool = false
## The most recent play to flash on viewers' boards: { "card_id": String, "owner_is_player": bool }.
## Set by the play signals, attached per-recipient in _build_snapshot_for_peer, cleared after each
## broadcast. Empty means no new play to flash.
var _pending_flash: Dictionary = {}
## Combat damage tracers recorded (in host-perspective, board-relative fractions) since the last
## broadcast. Each is remapped per-recipient in _build_snapshot_for_peer and attached as the
## snapshot "log", then cleared. Lets viewers replay the host's damage arrows.
var _pending_tracers: Array = []
## Seated remote peers that must finish the opening presentation before turn one can begin.
var _opening_required_peers: Dictionary = {}
var _opening_ready_peers: Dictionary = {}
var _host_opening_ready: bool = false
var _viewer_opening_reported: bool = false

# --- Viewer state -------------------------------------------------------------
## The reused battle scene, in viewer mode (guest / spectator). Snapshots are fed straight in.
var _viewer_battle: CardBattleController = null
var _result_overlay: Control = null
## The PLAYER-client's full post-game screen (built on conclude). Spectators keep the lightweight
## _result_overlay instead. Seat guilds are captured at setup so the screen can label both sides.
var _post_game: PostGameController = null
var _view_player_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _view_opp_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	# Seat-aware tournament play: read the seat→peer map from the config the leader broadcast (1v1
	# matches leave these unset and use the role-based paths instead).
	tournament_match = bool(config.get("tournament", false))
	_seat_a_peer = int(config.get("seat_a_peer", 0))
	_seat_b_peer = int(config.get("seat_b_peer", 0))
	_install_bridge()
	if session != null:
		session.server_disconnected.connect(_on_server_disconnected)
	var role: int = session.role if session != null else MultiplayerSession.Role.NONE
	if role == MultiplayerSession.Role.HOST:
		if not tournament_match:
			for peer_id: int in session.get_viewer_peer_ids():
				if session.role_of(peer_id) == MultiplayerSession.Role.PLAYER:
					_opponent_peer_id = peer_id
		multiplayer.peer_disconnected.connect(_on_match_peer_disconnected)
		_setup_host()
		# The tournament leader also watches its own authoritative match as a spectator (it plays no
		# seat); the visible board is a self-fed snapshot view, the engine runs hidden.
		if referee:
			_setup_viewer()
	else:
		_setup_viewer()

func _exit_tree() -> void:
	if multiplayer.peer_disconnected.is_connected(_on_match_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_match_peer_disconnected)
	_remove_bridge()

# ---------------------------------------------------------------------------
# Bridge
# ---------------------------------------------------------------------------

func _install_bridge() -> void:
	bridge = NetMatchBridge.new()
	var bridge_name: String = String(NetMatchBridge.BRIDGE_NODE_NAME)
	bridge.name = bridge_name
	bridge.session = session
	var root: Node = get_tree().root
	var stale: Node = root.get_node_or_null(NodePath(bridge_name))
	if stale != null:
		stale.queue_free()
	root.call_deferred("add_child", bridge)
	bridge.match_concluded.connect(_on_match_concluded)
	# Run post-bridge wiring after the deferred add_child has flushed (same frame), so the bridge
	# node is in the tree and its RPC path is resolvable.
	call_deferred("_post_bridge_setup")

func _post_bridge_setup() -> void:
	if bridge == null or not is_instance_valid(bridge):
		return
	if session != null and session.role == MultiplayerSession.Role.HOST:
		bridge.build_snapshot_callable = Callable(self, "_build_snapshot_for_peer")
		bridge.remote_action_received.connect(_on_remote_action)
		bridge.opening_ready_received.connect(_on_remote_opening_ready)
	else:
		bridge.snapshot_received.connect(_on_snapshot)
		# Pull an initial (or late-join) snapshot from the host.
		bridge.request_initial_snapshot()

func _remove_bridge() -> void:
	if bridge != null and is_instance_valid(bridge):
		bridge.queue_free()
		bridge = null

# ---------------------------------------------------------------------------
# Deck / config helpers
# ---------------------------------------------------------------------------

func _build_deck(ids: Array, deck_name: String) -> DeckDefinition:
	var deck: DeckDefinition = DeckDefinition.new()
	deck.deck_name = deck_name
	var typed_ids: Array[StringName] = []
	for cid: Variant in ids:
		typed_ids.append(StringName(String(cid)))
	deck.card_ids = typed_ids
	return deck

func _guild(key: String) -> Constants.GuildFaction:
	return config.get(key, 0)

func _is_player() -> bool:
	return session != null and session.role == MultiplayerSession.Role.PLAYER

# ---------------------------------------------------------------------------
# HOST — run the authoritative match, stream snapshots, apply relayed actions
# ---------------------------------------------------------------------------

func _setup_host() -> void:
	var player_deck: DeckDefinition = _build_deck(config.get("host_deck_ids", []), String(config.get("host_name", "Host")))
	var opponent_deck: DeckDefinition = _build_deck(config.get("client_deck_ids", []), String(config.get("client_name", "Opponent")))
	var board_theme: String = String(config.get("board_theme", "parchment"))
	var seed_value: int = int(config.get("seed", 0))
	var match_rules: TCGMatchRules = TCGMatchRules.from_dict(config.get("match_rules", {}))

	_host_battle = CardBattleController.new()
	_host_battle.defer_start_after_opening = true
	_host_battle.opening_presentation_completed.connect(_on_host_opening_ready)
	_host_battle.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The referee runs the engine purely to simulate + stream snapshots; it watches the match through
	# a separate self-fed spectator view (see _setup_viewer), so the live engine board stays hidden.
	_host_battle.visible = not referee
	# Relay the host's combat flash arrows to viewers as board-relative tracer events.
	_host_battle.emit_net_tracers = true
	_host_battle.net_tracer_fired.connect(_on_host_tracer)
	add_child(_host_battle)

	# Seat B (the `false` side) is a remote human unless it is a tournament Exotic AI bot. With a
	# remote opponent the AI never decides, so a blank personality suffices; a bot seat gets the real
	# Exotic personality. The referee flag makes player one (seat A, the `true` side) remote too, so
	# the leader drives NEITHER seat — both come from relayed input (or the bot's AI).
	var remote_opp: bool = not opponent_is_bot
	var ai_personality: AIPersonality = bot_ai if (opponent_is_bot and bot_ai != null) else AIPersonality.new()
	_host_battle.setup_match(
		player_deck, opponent_deck, ai_personality, [],
		_guild("host_guild"), _guild("client_guild"),
		board_theme, &"", remote_opp, seed_value, referee, match_rules,
		StringName(str(config.get("host_board_background", "none"))),
		StringName(str(config.get("client_board_background", "none")))
	)
	_collect_opening_participants()

	# Both identity squares show the two accounts' usernames + avatars (not faction names).
	_host_battle.set_identity_profiles(
		String(config.get("host_name", "Host")), StringName(String(config.get("host_pic", ""))),
		String(config.get("client_name", "Opponent")), StringName(String(config.get("client_pic", "")))
	)

	# setup_match defers _start_match, so the match manager exists now and we can wire it before
	# the first turn begins.
	var mm: TCGMatchManager = _host_battle.match_manager
	if mm != null:
		# Multiplayer-only: cap each turn at 60s so games can't stall (single-player stays untimed).
		mm.turn_time_limit = MP_TURN_SECONDS
		for sig: StringName in [
			&"turn_started", &"phase_changed", &"creature_spawned", &"creature_killed",
			&"attack_resolved", &"special_played", &"gear_equipped", &"direct_damage_dealt",
			&"element_stack_applied", &"conjure_resolved", &"creature_state_changed",
			&"creature_stance_changed", &"cards_drawn",
		]:
			mm.connect(sig, Callable(self, "_on_host_state_changed"))
		# Capture the played card for the viewers' flash preview (both sides for spectators).
		mm.creature_spawned.connect(func(card: TCGCardInstance, _r: Variant, _s: Variant) -> void: _record_flash(card))
		mm.gear_equipped.connect(func(_c: TCGCardInstance, gear: TCGCardInstance) -> void: _record_flash(gear))
		mm.special_played.connect(func(card: TCGCardInstance, _res: Variant) -> void: _record_flash(card))
		mm.match_ended.connect(_on_host_match_ended)
	# The host's own planning stance toggles (right-click) mutate the board but fire no engine signal,
	# so schedule a snapshot off this dedicated hook to relay the orientation flip to viewers.
	_host_battle.board_display_changed.connect(_on_host_state_changed)
	_host_battle.match_finished.connect(_on_host_battle_finished)

## A single state-changing engine signal fired — mark the snapshot dirty. Multiple signals in one
## frame coalesce into one broadcast on the next idle. The optional params absorb each signal's
## payload (the widest connected signal, direct_damage_dealt, carries four).
func _on_host_state_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	if _snap_pending:
		return
	_snap_pending = true
	call_deferred("_flush_snapshots")


func _collect_opening_participants() -> void:
	_opening_required_peers.clear()
	if tournament_match:
		for peer_id: int in [_seat_a_peer, _seat_b_peer]:
			if peer_id > 1:
				_opening_required_peers[peer_id] = true
	elif _opponent_peer_id > 1:
		_opening_required_peers[_opponent_peer_id] = true


func _on_host_opening_ready() -> void:
	_host_opening_ready = true
	_try_release_opening_barrier()


func _on_remote_opening_ready(peer_id: int) -> void:
	if not _opening_required_peers.has(peer_id):
		return
	_opening_ready_peers[peer_id] = true
	_try_release_opening_barrier()


func _try_release_opening_barrier() -> void:
	if not _host_opening_ready or _host_battle == null:
		return
	for peer_id: int in _opening_required_peers:
		if not _opening_ready_peers.has(peer_id):
			return
	if _host_battle.release_opening_start():
		_on_host_state_changed()

func _flush_snapshots() -> void:
	_snap_pending = false
	if bridge != null and is_instance_valid(bridge):
		bridge.broadcast_snapshots()
	# The referee watches its own authoritative match through the spectator view — feed it the same
	# snapshot locally (built before the flash/tracers are cleared below, so it sees them too).
	if referee and _viewer_battle != null and is_instance_valid(_viewer_battle):
		_viewer_battle.apply_snapshot(_build_snapshot_for_peer(REFEREE_SELF_ID))
	# The flash and tracers are one-shot: they rode along in the snapshots just sent, so clear them.
	_pending_flash = {}
	_pending_tracers = []

## A combat flash arrow fired on the host's board (board-relative fractions). Buffer it for the next
## snapshot and ensure a broadcast is scheduled — some tracers (momentum / splash) fire on a delay
## after their triggering signal's snapshot already went out, so they need their own flush.
func _on_host_tracer(event: Dictionary) -> void:
	_pending_tracers.append(event)
	_on_host_state_changed()

## Records the card a side just played so the next snapshot flashes it on the viewers' boards.
func _record_flash(card: TCGCardInstance) -> void:
	if card != null and card.definition != null:
		_pending_flash = {"card_id": String(card.definition.id), "owner_is_player": card.owner_is_player}

func _on_host_match_ended(result: String) -> void:
	if bridge != null and is_instance_valid(bridge):
		bridge.conclude_match(result, _build_conclude_stats())
	# `result` is from player one's (seat A / the `true` side) perspective, so "victory" means seat A
	# won. The tournament leader uses this to advance to its post-match screen with the engine verdict.
	if referee:
		referee_concluded.emit(result == "victory")

## Host-perspective end-of-match summary the PLAYER-client renders in its full post-game screen.
## HP + deck counts also ride snapshots, but sending them here avoids any final-frame lag.
func _build_conclude_stats() -> Dictionary:
	if _host_battle == null or _host_battle.match_manager == null:
		return {}
	var mm: TCGMatchManager = _host_battle.match_manager
	var bs: TCGBoardState = mm.board_state
	var stats: Dictionary = {
		"turn": mm.current_turn,
		"match_stats": mm.get_match_stats(),
	}
	if bs != null:
		stats["player_hp"] = bs.player_hp
		stats["opponent_hp"] = bs.opponent_hp
		stats["player_deck_count"] = bs.player_deck.size()
		stats["opponent_deck_count"] = bs.opponent_deck.size()
	return stats

func _on_host_battle_finished(_result: String, _action: String) -> void:
	# The referee's engine board is hidden and has no interactive post-game; the tournament leader
	# drives the post-match flow off referee_concluded instead, so don't exit here.
	if referee:
		return
	# Any post-game choice on the host (back / play again / forfeit) leaves the LAN match — there
	# is no single-player "play again" across the network.
	exit_requested.emit()

## Net-id registry: get-or-assign a stable id for a live board/hand creature so relayed actions
## can refer back to it.
func _net_id_for(card: TCGCardInstance) -> int:
	if card == null:
		return 0
	if card.net_id == 0:
		_net_counter += 1
		card.net_id = _net_counter
	_net_by_id[card.net_id] = card
	return card.net_id

func _resolve_inst(inst_id: int) -> TCGCardInstance:
	if inst_id <= 0:
		return null
	return _net_by_id.get(inst_id, null) as TCGCardInstance

## The recipient's perspective seat: 1 = the engine's `true` side (player one / seat A) is "you",
## 0 = the `false` side (player two / seat B) is "you", -1 = spectator (host orientation, no hand).
## In a tournament this comes from the seat→peer map; in 1v1 the single PLAYER is always seat B and
## everyone else is a spectator (the local host never views over the wire).
func _perspective_seat(peer_id: int) -> int:
	if tournament_match:
		if _seat_a_peer != 0 and peer_id == _seat_a_peer:
			return 1
		if _seat_b_peer != 0 and peer_id == _seat_b_peer:
			return 0
		return -1
	return 0 if session.role_of(peer_id) == MultiplayerSession.Role.PLAYER else -1

## Builds the per-recipient snapshot for one viewer (see net_match_bridge.gd SNAPSHOT SCHEMA).
func _build_snapshot_for_peer(peer_id: int) -> Dictionary:
	if _host_battle == null or _host_battle.match_manager == null:
		return {}
	var mm: TCGMatchManager = _host_battle.match_manager
	var bs: TCGBoardState = mm.board_state
	if bs == null:
		return {}
	var idp: Callable = Callable(self, "_net_id_for")
	var seat: int = _perspective_seat(peer_id)
	var snapshot: Dictionary = {
		"v": NetMatchBridge.SNAPSHOT_VERSION,
		"turn": mm.current_turn,
		"phase": int(mm.current_phase),
		"opening_side": 1 if mm.player_goes_first else 0,
		"opening_pending": mm.match_state == TCGMatchManager.MatchState.SETUP,
		"opening_result_index": 0 if mm.player_goes_first else 1,
		"turn_seconds_left": mm.get_turn_time_left(),
		"log": [],
		"match_rules": mm.rules.to_dict(),
	}
	if seat == 1:
		snapshot["opening_result_text"] = "YOU GO FIRST" if mm.player_goes_first else "OPPONENT GOES FIRST"
		# Seat A (player one) is "you": own hand revealed, opponent (the `false` side) hidden. Their
		# board renders host-orientation (true side on the bottom), so it is their turn — and the
		# bottom side is active — exactly when the engine is on player one's turn.
		snapshot["your_turn"] = mm.is_player_turn
		snapshot["active_is_player"] = mm.is_player_turn
		snapshot["spawn_points"] = mm.active_spawn_points
		snapshot["can_purchase_draw"] = mm.can_purchase_draw(true)
		snapshot["paid_draw_cost"] = mm.current_paid_draw_cost()
		snapshot["you_economy_effects"] = mm.get_player_economy_effects(true)
		snapshot["their_economy_effects"] = mm.get_player_economy_effects(false)
		snapshot["you_board_aura_effects"] = mm.get_player_board_aura_effects(true)
		snapshot["their_board_aura_effects"] = mm.get_player_board_aura_effects(false)
		snapshot["you"] = bs.build_side_view(true, true, idp)
		snapshot["them"] = bs.build_side_view(false, false, idp)
	elif seat == 0:
		snapshot["opening_result_text"] = "YOU GO FIRST" if not mm.player_goes_first else "OPPONENT GOES FIRST"
		# Seat B (player two / the 1v1 guest) is "you": own hand revealed, opponent hidden. Their
		# board renders mirrored (the `false` side on the bottom), so it is their turn when the
		# engine is on the opponent's turn.
		snapshot["your_turn"] = (not mm.is_player_turn)
		snapshot["active_is_player"] = (not mm.is_player_turn)
		snapshot["spawn_points"] = mm.active_spawn_points
		snapshot["can_purchase_draw"] = mm.can_purchase_draw(false)
		snapshot["paid_draw_cost"] = mm.current_paid_draw_cost()
		snapshot["you_economy_effects"] = mm.get_player_economy_effects(false)
		snapshot["their_economy_effects"] = mm.get_player_economy_effects(true)
		snapshot["you_board_aura_effects"] = mm.get_player_board_aura_effects(false)
		snapshot["their_board_aura_effects"] = mm.get_player_board_aura_effects(true)
		snapshot["you"] = bs.build_side_view(false, true, idp)
		snapshot["them"] = bs.build_side_view(true, false, idp)
	else:
		snapshot["opening_result_text"] = "PLAYER 1 GOES FIRST" if mm.player_goes_first else "PLAYER 2 GOES FIRST"
		# Spectator (and the referee's own self-view): field only, both hands hidden. Host orientation
		# — the `true` side (seat A) on the bottom ("you"), the `false` side (seat B) on top.
		snapshot["your_turn"] = false
		snapshot["active_is_player"] = mm.is_player_turn
		snapshot["you_economy_effects"] = mm.get_player_economy_effects(true)
		snapshot["their_economy_effects"] = mm.get_player_economy_effects(false)
		snapshot["you_board_aura_effects"] = mm.get_player_board_aura_effects(true)
		snapshot["their_board_aura_effects"] = mm.get_player_board_aura_effects(false)
		snapshot["you"] = bs.build_side_view(true, false, idp)
		snapshot["them"] = bs.build_side_view(false, false, idp)

	# Attach combat damage tracers, mapped to this recipient's perspective. Only seat B renders the
	# board vertically mirrored relative to the host, so flip its y fractions; seat A and spectators
	# share the host's orientation and pass through unchanged.
	if not _pending_tracers.is_empty():
		var flip: bool = seat == 0
		var out_log: Array = []
		for tr: Variant in _pending_tracers:
			var ev: Dictionary = (tr as Dictionary).duplicate()
			if flip:
				ev["fy"] = 1.0 - float(ev.get("fy", 0.0))
				ev["ty"] = 1.0 - float(ev.get("ty", 0.0))
				ev["oy"] = -float(ev.get("oy", 0.0))
			out_log.append(ev)
		snapshot["log"] = out_log

	# Attach the just-played card to flash, mapped to this recipient's seat. A seat player, like
	# single-player, flashes only the OPPONENT's plays (not their own); a spectator flashes both.
	if not _pending_flash.is_empty():
		var owner_is_p: bool = bool(_pending_flash.get("owner_is_player", true))
		var card_id: String = String(_pending_flash.get("card_id", ""))
		if seat == 1:
			# Bottom = the `true` side. Their own play is owner_is_player; flash only the opponent's.
			if not owner_is_p:
				snapshot["flash"] = {"card_id": card_id, "is_player": false}
		elif seat == 0:
			# Bottom = the `false` side. The opponent is the `true` side (owner_is_player); flash it.
			if owner_is_p:
				snapshot["flash"] = {"card_id": card_id, "is_player": false}
		else:
			# Spectator: host = bottom ("you" = is_player true), client = top (false).
			snapshot["flash"] = {"card_id": card_id, "is_player": owner_is_p}
	return snapshot

## A relayed action arrived from a seat PLAYER — resolve its inst ids and apply it to the engine.
## All turn/phase/legality validation lives in the match manager's apply_remote_* methods; here we
## additionally gate by SEAT in a tournament: a refereed match has two remote seats, and the engine's
## apply_remote_* always act on whichever side's turn it is, so an action from the seat whose turn it
## is NOT must be dropped (otherwise seat B could act on seat A's turn). In 1v1 there is only one
## remote seat (player two), so the engine's own awaiting/turn guards suffice.
func _on_remote_action(action: Dictionary, sender_id: int) -> void:
	if _host_battle == null or _host_battle.match_manager == null:
		return
	var mm: TCGMatchManager = _host_battle.match_manager
	var seat: int = _perspective_seat(sender_id)
	if seat == -1:
		return
	if tournament_match:
		# seat 1 = the `true` side; it may only act on player one's turn (mm.is_player_turn).
		if (seat == 1) != mm.is_player_turn:
			return
	match String(action.get("type", "")):
		"draw":
			mm.apply_remote_purchase_draw()
		"spawn":
			mm.apply_remote_spawn(int(action.get("hand_index", -1)), int(action.get("slot", -1)))
		"restless_bones":
			mm.apply_remote_restless_bones(_resolve_inst(int(action.get("grave_inst", 0))))
		"equip":
			mm.apply_remote_equip(int(action.get("hand_index", -1)), _resolve_inst(int(action.get("target_inst", 0))))
		"special":
			var regrowth_choice: TCGCardInstance = null
			if action.has("regrowth_inst") != action.has("special_inst"):
				return
			if action.has("regrowth_inst"):
				if typeof(action["regrowth_inst"]) != TYPE_INT \
						or typeof(action.get("special_inst")) != TYPE_INT \
						or typeof(action.get("hand_index")) != TYPE_INT:
					return
				regrowth_choice = _resolve_inst(int(action["regrowth_inst"]))
				var regrowth_special: TCGCardInstance = _resolve_inst(int(action["special_inst"]))
				var hand_index: int = int(action["hand_index"])
				var acting_hand: Array[TCGCardInstance] = mm.board_state.get_hand(seat == 1)
				if regrowth_choice == null or regrowth_special == null \
						or hand_index < 0 or hand_index >= acting_hand.size() \
						or acting_hand[hand_index] != regrowth_special \
						or regrowth_special.definition.id != &"tf_special_regrowth":
					return
			var pick_key: String = "necromancy_insts" if action.has("necromancy_insts") \
				else "grave_rob_insts"
			var graveyard_choices: Array[TCGCardInstance] = []
			for inst_value: Variant in action.get(pick_key, []):
				var grave_card: TCGCardInstance = _resolve_inst(int(inst_value))
				if grave_card != null and not graveyard_choices.has(grave_card):
					graveyard_choices.append(grave_card)
			var special_aux: Variant = regrowth_choice if action.has("regrowth_inst") else (graveyard_choices \
				if action.has("necromancy_insts") or action.has("grave_rob_insts") else null)
			if action.has("direction"):
				if typeof(action.direction) != TYPE_INT or int(action.direction) not in [-1, 1] or special_aux != null: return
				special_aux = {"direction": int(action.direction)}
			mm.apply_remote_special(
				int(action.get("hand_index", -1)),
				_resolve_inst(int(action.get("target_inst", -1))),
				special_aux
			)
		"end_play":
			mm.apply_remote_end_play()
		"stance":
			# apply_remote_stance mutates the creature's stance silently (switch_stance fires no engine
			# signal), so unlike every other relayed action it triggers none of the host's engine-signal
			# handlers — the host's own live board would not repaint and the guest's flip would stay
			# invisible to the host. Refresh the host's local board on success (the snapshot broadcast
			# below separately re-syncs guests/spectators). Only on success to skip redundant redraws on
			# rejected input.
			if mm.apply_remote_stance(
				_resolve_inst(int(action.get("attacker_inst", 0))),
				action.get("stance", Constants.Stance.ATTACK)
			) and _host_battle != null:
				_host_battle.refresh_board_display()
		"attack":
			if action.has("direction") and (typeof(action.direction) != TYPE_INT or int(action.direction) not in [-1, 1]): return
			mm.apply_remote_attack(
				_resolve_inst(int(action.get("attacker_inst", 0))),
				action.get("stance", Constants.Stance.ATTACK),
				_resolve_inst(int(action.get("target_inst", 0))), int(action.get("direction", 1))
			)
		"conjure_minion", "recycle_gear":
			# Missing or wrongly typed values reject before resolution. A missing grave choice must
			# never become null and acquire a resolver's fallback/random meaning.
			if typeof(action.get("attacker_inst")) != TYPE_INT \
					or typeof(action.get("grave_inst")) != TYPE_INT \
					or typeof(action.get("source_is_player")) != TYPE_BOOL \
					or typeof(action.get("stance")) != TYPE_INT:
				return
			var stance_value: int = int(action["stance"])
			if stance_value < 0 or stance_value >= Constants.Stance.size():
				return
			var attacker: TCGCardInstance = _resolve_inst(int(action["attacker_inst"]))
			var chosen: TCGCardInstance = _resolve_inst(int(action["grave_inst"]))
			if attacker == null or chosen == null:
				return
			var acting_side: bool = seat == 1
			if String(action["type"]) == "conjure_minion":
				mm.apply_remote_conjure_minion(acting_side, attacker,
					stance_value as Constants.Stance, bool(action["source_is_player"]), chosen)
			else:
				mm.apply_remote_recycle_gear(acting_side, attacker,
					stance_value as Constants.Stance, bool(action["source_is_player"]), chosen)
		"launcher", "empower_icon":
			if typeof(action.get("attacker_inst")) != TYPE_INT \
					or typeof(action.get("target_inst")) != TYPE_INT \
					or typeof(action.get("stance")) != TYPE_INT:
				return
			var stance_value: int = int(action["stance"])
			if stance_value < 0 or stance_value >= Constants.Stance.size():
				return
			var attacker: TCGCardInstance = _resolve_inst(int(action["attacker_inst"]))
			var target: TCGCardInstance = _resolve_inst(int(action["target_inst"]))
			if attacker == null or target == null:
				return
			var acting_side: bool = seat == 1
			if String(action["type"]) == "launcher":
				if typeof(action.get("sacrifice_inst")) != TYPE_INT:
					return
				var sacrifice: TCGCardInstance = _resolve_inst(int(action["sacrifice_inst"]))
				if sacrifice == null:
					return
				mm.apply_remote_launcher(acting_side, attacker,
					stance_value as Constants.Stance, sacrifice, target)
			else:
				mm.apply_remote_empower_icon(acting_side, attacker,
					stance_value as Constants.Stance, target)
		"direct":
			mm.apply_remote_direct_attack(_resolve_inst(int(action.get("attacker_inst", 0))))
		"skip_combat":
			mm.apply_remote_skip_combat()
		_:
			return
	# Guarantee a snapshot goes out even if the action was rejected (so the client re-syncs).
	_on_host_state_changed()

# ---------------------------------------------------------------------------
# VIEWER (player / spectator) — reuse CardBattleController in viewer mode
# ---------------------------------------------------------------------------

func _setup_viewer() -> void:
	var board_theme: String = String(config.get("board_theme", "parchment"))
	var match_rules: TCGMatchRules = TCGMatchRules.from_dict(config.get("match_rules", {}))

	# Which seat the local viewer occupies decides which account it labels as "you" (the bottom
	# square). 1v1 uses the role (the single PLAYER is always seat B — the client; everyone else,
	# including the referee, is a spectator viewing host orientation). A tournament reads the seat
	# straight off the broadcast seat→peer map (host_* = seat A, client_* = seat B).
	var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else -1
	var my_seat: int = _perspective_seat(my_id) if tournament_match else (0 if _is_player() else -1)
	_my_seat = my_seat
	var spectator: bool = my_seat == -1

	var player_guild: Constants.GuildFaction
	var opp_guild: Constants.GuildFaction
	var player_name: String
	var player_pic: String
	var opp_name: String
	var opp_pic: String
	var player_board_background: StringName
	var opp_board_background: StringName
	if my_seat == 0:
		# Seat B / 1v1 guest: own account on the bottom (client_*), opponent (host/seat A) on top.
		player_guild = _guild("client_guild")
		opp_guild = _guild("host_guild")
		player_name = String(config.get("client_name", "You"))
		player_pic = String(config.get("client_pic", ""))
		opp_name = String(config.get("host_name", "Host"))
		opp_pic = String(config.get("host_pic", ""))
		player_board_background = StringName(str(config.get("client_board_background", "none")))
		opp_board_background = StringName(str(config.get("host_board_background", "none")))
	else:
		# Seat A (own account = host_*) and spectators/referee (host orientation) both put the `true`
		# side (seat A / host) on the bottom and the `false` side (seat B / client) on top.
		player_guild = _guild("host_guild")
		opp_guild = _guild("client_guild")
		player_name = String(config.get("host_name", "Host"))
		player_pic = String(config.get("host_pic", ""))
		opp_name = String(config.get("client_name", "Opponent"))
		opp_pic = String(config.get("client_pic", ""))
		player_board_background = StringName(str(config.get("host_board_background", "none")))
		opp_board_background = StringName(str(config.get("client_board_background", "none")))

	# Remember the seat guilds so the PLAYER-client's post-game screen can label both sides.
	_view_player_guild = player_guild
	_view_opp_guild = opp_guild

	_viewer_battle = CardBattleController.new()
	if _my_seat != -1:
		_viewer_battle.opening_presentation_completed.connect(_report_viewer_opening_ready)
	_viewer_battle.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The referee's self-fed spectator view must stay silent: its process already hears the match
	# through the hidden authoritative engine's BattleAudioPresenter, and replaying the relayed
	# events would sound everything twice. Every other viewer makes its own noise.
	_viewer_battle.viewer_audio_muted = referee
	_viewer_battle.viewer_authoritative_side_is_player = my_seat == 1
	# A seated player's input is relayed up to the host; spectators (and the referee) leave this unset.
	if _my_seat != -1:
		_viewer_battle.viewer_action_submitter = Callable(bridge, "submit_action") if bridge != null else Callable()
	_viewer_battle.match_finished.connect(func(_r: String, _a: String) -> void: exit_requested.emit())
	add_child(_viewer_battle)
	_viewer_battle.setup_viewer(
		player_guild, opp_guild, board_theme, spectator,
		player_name, StringName(player_pic), opp_name, StringName(opp_pic), match_rules,
		player_board_background, opp_board_background
	)
	# A referee view is fed locally rather than through RPC, so give it the same pre-start snapshot
	# remote viewers request. This makes the authoritative opening visible without making a spectator
	# part of the presentation barrier.
	if referee and _host_battle != null:
		_viewer_battle.apply_snapshot(_build_snapshot_for_peer(REFEREE_SELF_ID))


func _report_viewer_opening_ready() -> void:
	if _viewer_opening_reported or _my_seat == -1 or bridge == null:
		return
	_viewer_opening_reported = true
	bridge.report_opening_ready()

## A fresh authoritative snapshot arrived — render it on the reused battle scene.
func _on_snapshot(snapshot: Dictionary) -> void:
	# The seated player's submitter is (re)bound here as well as in _setup_viewer, because the bridge
	# is reparented deferred and may not have existed when the battle was first built.
	if _my_seat != -1 and _viewer_battle != null and not _viewer_battle.viewer_action_submitter.is_valid() and bridge != null:
		_viewer_battle.viewer_action_submitter = Callable(bridge, "submit_action")
	if _viewer_battle != null:
		_viewer_battle.apply_snapshot(snapshot)

# ---------------------------------------------------------------------------
# Match end
# ---------------------------------------------------------------------------

func _on_match_concluded(result: String, stats: Dictionary) -> void:
	# `result` is "victory"/"defeat" from player one's (seat A / the `true` side) perspective.
	var role: int = session.role if session != null else MultiplayerSession.Role.NONE
	# The referee handles the post-match flow through referee_concluded → the tournament leader's
	# post-match screen, so it shows no overlay of its own here.
	if role == MultiplayerSession.Role.HOST:
		return
	if tournament_match:
		# A refereed match: show a brief seat-relative result. The leader advances every peer to the
		# post-match (then bracket) screen shortly after, which tears this view down.
		var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else -1
		var my_seat: int = _perspective_seat(my_id)
		var seat_a_won: bool = result == "victory"
		if my_seat == 1:
			_play_conclude_sting(seat_a_won)
			_show_result_overlay("VICTORY" if seat_a_won else "DEFEAT")
		elif my_seat == 0:
			_play_conclude_sting(not seat_a_won)
			_show_result_overlay("VICTORY" if not seat_a_won else "DEFEAT")
		else:
			_play_conclude_sting(true)
			var winner: String = String(config.get("host_name", "Seat A")) if seat_a_won else String(config.get("client_name", "Seat B"))
			_show_result_overlay("%s WINS" % winner)
		return
	if role == MultiplayerSession.Role.PLAYER:
		# The 1v1 PLAYER-client gets the full host-style VICTORY/DEFEAT post-game screen.
		_play_conclude_sting(result != "victory")  # host-perspective result — flipped to this seat
		_show_player_post_game(result, stats)
	else:
		# Spectator keeps the lightweight overlay.
		_play_conclude_sting(true)
		_show_result_overlay("HOST WINS" if result == "victory" else "OPPONENT WINS")

## The end-of-match stinger the host hears from BattleAudioPresenter.on_match_ended — a viewer's
## engine never runs, so it fires here off the relayed conclusion instead. Seat players hear their
## own seat's verdict; a neutral watcher gets the victory sting (a match ending is a win for
## SOMEONE — a defeat jingle would read as the spectator having lost something).
func _play_conclude_sting(won: bool) -> void:
	if _viewer_battle == null or _viewer_battle.viewer_audio_muted:
		return
	AudioMgr.play_sfx(&"victory" if won else &"defeat")

## Builds the PLAYER-client's full post-game screen (the same PostGameController the host uses),
## seat-relative: the host-perspective `result` and `stats` are flipped to the client's side.
func _show_player_post_game(result: String, stats: Dictionary) -> void:
	if _post_game != null and is_instance_valid(_post_game):
		_post_game.queue_free()
	_post_game = PostGameController.new()
	# Above the pause menu: the tree is not paused while that is open, so a relayed match end can
	# land underneath it. See the same line in CardBattleController.
	_post_game.z_index = PauseOverlay.OVERLAY_Z_INDEX + 100
	_post_game.viewer_mode = true  # single BACK button; no Play Again / Change Guild / Proceed
	_post_game.back_requested.connect(func() -> void: exit_requested.emit())
	add_child(_post_game)

	# Flip the result and the host-perspective stat keys onto the client's seat.
	var seat_result: String = "defeat" if result == "victory" else "victory"
	var seat_stats: Dictionary = _flip_stats_for_player(stats.get("match_stats", {}))
	var board: TCGBoardState = _player_seat_board(stats)
	_post_game.show_results(
		seat_result,
		_view_player_guild,
		_view_opp_guild,
		int(stats.get("turn", 0)),
		board,
		seat_stats
	)

## Swaps the host-perspective `player_*`/`opponent_*` stat keys so the PLAYER-client sees its own
## numbers on its side of the post-game table.
func _flip_stats_for_player(host_stats: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in host_stats:
		var k: String = String(key)
		var flipped: String = k
		if k.begins_with("player_"):
			flipped = "opponent_" + k.substr(7)
		elif k.begins_with("opponent_"):
			flipped = "player_" + k.substr(9)
		out[flipped] = host_stats[key]
	return out

## A board state for the post-game stat rows (deck counts + final HP), seen from the client's seat.
## The live display board is already client-perspective (its player_/opponent_ deck + HP map to the
## guest's seat); we only overlay the authoritative final HP from the conclude payload (host-
## perspective, so flipped) to avoid any last-frame snapshot lag on the killing blow.
func _player_seat_board(stats: Dictionary) -> TCGBoardState:
	var board: TCGBoardState = null
	if _viewer_battle != null and _viewer_battle._game_board != null:
		board = _viewer_battle._game_board.board_state
	if board == null:
		board = TCGBoardState.new()
	if stats.has("player_hp"):
		board.player_hp = int(stats.get("opponent_hp", board.player_hp))
		board.opponent_hp = int(stats.get("player_hp", board.opponent_hp))
	return board

func _show_result_overlay(text: String) -> void:
	if _result_overlay != null and is_instance_valid(_result_overlay):
		_result_overlay.queue_free()
	_result_overlay = PanelContainer.new()
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.8)
	_result_overlay.add_theme_stylebox_override("panel", bg)
	add_child(_result_overlay)

	var col: VBoxContainer = VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 24)
	_result_overlay.add_child(col)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, text, 64)
	col.add_child(title)

	var back_btn: Button = Button.new()
	back_btn.text = "BACK TO MENU"
	MenuStyle.style_menu_button(back_btn, 22, 300, 60)
	MenuStyle.style_exit_button(back_btn)
	back_btn.pressed.connect(func() -> void: exit_requested.emit())
	col.add_child(back_btn)
	# The overlay's only action, and a spectator's only way out. Seed focus so a keyboard or
	# controller can press it: Godot's directional walk needs an existing focus owner, and this
	# overlay covers the whole screen with nothing else to tab to.
	back_btn.grab_focus.call_deferred()

## Losing a seated connection concedes that side in the authoritative engine.
## Spectators never own a side; a second disconnect after conclusion cannot replace the result.
func _on_match_peer_disconnected(peer_id: int) -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	if _opening_required_peers.erase(peer_id):
		_try_release_opening_barrier()
	var manager: TCGMatchManager = referee_match_manager()
	if manager == null or manager.match_state != TCGMatchManager.MatchState.IN_PROGRESS:
		return
	if tournament_match:
		if peer_id == _seat_a_peer and _seat_a_peer > 0:
			manager.concede(true, "disconnect")
		elif peer_id == _seat_b_peer and _seat_b_peer > 0:
			manager.concede(false, "disconnect")
	elif peer_id == _opponent_peer_id and _opponent_peer_id > 0:
		manager.concede(false, "disconnect")


func _on_server_disconnected() -> void:
	exit_requested.emit()

# ---------------------------------------------------------------------------
# Tournament referee controls (driven by the leader's AdminControlBar)
# ---------------------------------------------------------------------------

## REFEREE: the leader's match-manager handle (null until the host engine is up). Lets the tournament
## leader read live state (e.g. whose turn / phase it is) for the admin status line.
func referee_match_manager() -> TCGMatchManager:
	if _host_battle != null and is_instance_valid(_host_battle):
		return _host_battle.match_manager
	return null

## REFEREE "End Phase": end the active side's PLAY turn through the engine.
func referee_end_phase() -> void:
	var mm: TCGMatchManager = referee_match_manager()
	if mm != null:
		mm.referee_end_phase()

## REFEREE "End Turn": force the active side's whole turn to end and pass to the other seat.
func referee_end_turn() -> void:
	var mm: TCGMatchManager = referee_match_manager()
	if mm != null:
		mm.force_end_turn()

## REFEREE "Sandbox": toggle the authoritative engine's sandbox board-editing mode.
func referee_set_sandbox(enabled: bool) -> void:
	if _host_battle != null and is_instance_valid(_host_battle):
		_host_battle.sandbox_mode = enabled

## REFEREE "End Match": end the match immediately and declare a winner (used to resolve a stalled or
## abandoned match). `winner_is_a` true → seat A (player one) wins. Routes through the engine so the
## conclude → referee_concluded path fires exactly as a natural finish.
func referee_force_win(winner_is_a: bool) -> void:
	var mm: TCGMatchManager = referee_match_manager()
	if mm != null:
		mm.referee_force_win(winner_is_a)
