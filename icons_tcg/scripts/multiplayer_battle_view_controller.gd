## MultiplayerBattleViewController — the destination screen a LAN match transitions into once the
## host presses START. It now runs the live, server-authoritative match.
##
## Role-driven (see docs/MULTIPLAYER_LAN.md):
##   - HOST: stands up a real CardBattleController/TCGMatchManager. Player 1 plays on the normal
##     local UI; the opponent (the engine's `false` side) is driven NOT by the AI but by the
##     remote player's relayed, validated actions (TCGMatchManager.apply_remote_*). After every
##     state-changing engine signal the host streams a per-recipient board snapshot through the
##     NetMatchBridge — each PLAYER sees only their own hand, spectators see neither.
##   - PLAYER: a read-only board rebuilt from snapshots, PLUS their own hand and a minimal
##     interaction layer (spawn / equip / special / end-play / attack / direct / skip) whose inputs
##     are routed up to the host through NetMatchBridge.submit_action. Nothing is simulated
##     locally — the board only changes when the host's next snapshot arrives.
##   - SPECTATOR: the same read-only board with both hands hidden and all input disabled.
class_name MultiplayerBattleViewController
extends PanelContainer

## Leave the match and tear the session down (return to the Icons & Minions menu).
signal exit_requested

var session: MultiplayerSession = null
var config: Dictionary = {}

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

# --- Viewer state -------------------------------------------------------------
var _viewer_root: Control = null
var _board: GameBoardController = null
var _status_label: Label = null
var _hand_bar: HBoxContainer = null
var _action_bar: HBoxContainer = null
var _result_overlay: Control = null

## Display-only hand instances rebuilt from the latest snapshot (index == host hand index).
var _hand_cards: Array[TCGCardInstance] = []
var _your_turn: bool = false
var _phase: int = Constants.TurnPhase.DRAW
var _turn: int = 0

enum Sel { NONE, HAND_CREATURE, HAND_GEAR, HAND_SPECIAL, ATTACKER }
var _sel_mode: Sel = Sel.NONE
var _sel_hand_index: int = -1
var _sel_attacker_inst: int = 0
var _sel_stance: Constants.Stance = Constants.Stance.ATTACK

# Action buttons (player only).
var _btn_end_play: Button = null
var _btn_end_combat: Button = null
var _btn_direct: Button = null
var _btn_no_target: Button = null
var _btn_stance: Button = null
var _btn_cancel: Button = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_install_bridge()
	if session != null:
		session.server_disconnected.connect(_on_server_disconnected)
	var role: int = session.role if session != null else MultiplayerSession.Role.NONE
	if role == MultiplayerSession.Role.HOST:
		_setup_host()
	else:
		_setup_viewer()

func _exit_tree() -> void:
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

# ---------------------------------------------------------------------------
# HOST — run the authoritative match, stream snapshots, apply relayed actions
# ---------------------------------------------------------------------------

func _setup_host() -> void:
	var player_deck: DeckDefinition = _build_deck(config.get("host_deck_ids", []), String(config.get("host_name", "Host")))
	var opponent_deck: DeckDefinition = _build_deck(config.get("client_deck_ids", []), String(config.get("client_name", "Opponent")))
	var board_theme: String = String(config.get("board_theme", "parchment"))
	var seed_value: int = int(config.get("seed", 0))

	_host_battle = CardBattleController.new()
	_host_battle.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_host_battle)

	# A blank AIPersonality satisfies the engine's setup wiring; with remote_opponent the AI never
	# makes a decision, so its contents are irrelevant.
	var dummy_ai: AIPersonality = AIPersonality.new()
	_host_battle.setup_match(
		player_deck, opponent_deck, dummy_ai, [],
		_guild("host_guild"), _guild("client_guild"),
		board_theme, &"", true, seed_value
	)

	# setup_match defers _start_match, so the match manager exists now and we can wire it before
	# the first turn begins.
	var mm: TCGMatchManager = _host_battle.match_manager
	if mm != null:
		for sig: StringName in [
			&"turn_started", &"phase_changed", &"creature_spawned", &"creature_killed",
			&"attack_resolved", &"special_played", &"gear_equipped", &"direct_damage_dealt",
			&"element_stack_applied", &"conjure_resolved",
		]:
			mm.connect(sig, Callable(self, "_on_host_state_changed"))
		mm.match_ended.connect(_on_host_match_ended)
	_host_battle.match_finished.connect(_on_host_battle_finished)

## A single state-changing engine signal fired — mark the snapshot dirty. Multiple signals in one
## frame coalesce into one broadcast on the next idle. The optional params absorb each signal's
## payload (the widest connected signal, direct_damage_dealt, carries four).
func _on_host_state_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	if _snap_pending:
		return
	_snap_pending = true
	call_deferred("_flush_snapshots")

func _flush_snapshots() -> void:
	_snap_pending = false
	if bridge != null and is_instance_valid(bridge):
		bridge.broadcast_snapshots()

func _on_host_match_ended(result: String) -> void:
	if bridge != null and is_instance_valid(bridge):
		bridge.conclude_match(result)

func _on_host_battle_finished(_result: String, _action: String) -> void:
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

## Builds the per-recipient snapshot for one viewer (see net_match_bridge.gd SNAPSHOT SCHEMA).
func _build_snapshot_for_peer(peer_id: int) -> Dictionary:
	if _host_battle == null or _host_battle.match_manager == null:
		return {}
	var mm: TCGMatchManager = _host_battle.match_manager
	var bs: TCGBoardState = mm.board_state
	if bs == null:
		return {}
	var idp: Callable = Callable(self, "_net_id_for")
	var role: int = session.role_of(peer_id)
	var snapshot: Dictionary = {
		"v": NetMatchBridge.SNAPSHOT_VERSION,
		"turn": mm.current_turn,
		"phase": int(mm.current_phase),
		"log": [],
	}
	if role == MultiplayerSession.Role.PLAYER:
		# The PLAYER client is the engine's `false` side. From their seat they are "you" (own hand
		# revealed) and the host is "them" (hand hidden). It is their turn when the engine is on
		# the opponent's turn.
		snapshot["your_turn"] = (not mm.is_player_turn)
		snapshot["you"] = bs.build_side_view(false, true, idp)
		snapshot["them"] = bs.build_side_view(true, false, idp)
	else:
		# Spectator: field only, both hands hidden. Host on the bottom ("you"), client on top.
		snapshot["your_turn"] = false
		snapshot["you"] = bs.build_side_view(true, false, idp)
		snapshot["them"] = bs.build_side_view(false, false, idp)
	return snapshot

## A relayed action arrived from the PLAYER — resolve its inst ids and apply it to the engine.
## All turn/phase/legality validation lives in the match manager's apply_remote_* methods.
func _on_remote_action(action: Dictionary) -> void:
	if _host_battle == null or _host_battle.match_manager == null:
		return
	var mm: TCGMatchManager = _host_battle.match_manager
	match String(action.get("type", "")):
		"spawn":
			mm.apply_remote_spawn(int(action.get("hand_index", -1)), int(action.get("slot", -1)))
		"equip":
			mm.apply_remote_equip(int(action.get("hand_index", -1)), _resolve_inst(int(action.get("target_inst", 0))))
		"special":
			mm.apply_remote_special(int(action.get("hand_index", -1)), _resolve_inst(int(action.get("target_inst", -1))))
		"end_play":
			mm.apply_remote_end_play()
		"attack":
			mm.apply_remote_attack(
				_resolve_inst(int(action.get("attacker_inst", 0))),
				action.get("stance", Constants.Stance.ATTACK),
				_resolve_inst(int(action.get("target_inst", 0)))
			)
		"direct":
			mm.apply_remote_direct_attack(_resolve_inst(int(action.get("attacker_inst", 0))))
		"skip_combat":
			mm.apply_remote_skip_combat()
		_:
			return
	# Guarantee a snapshot goes out even if the action was rejected (so the client re-syncs).
	_on_host_state_changed()

# ---------------------------------------------------------------------------
# VIEWER (player / spectator) — render snapshots, route player input to the host
# ---------------------------------------------------------------------------

func _is_player() -> bool:
	return session != null and session.role == MultiplayerSession.Role.PLAYER

func _setup_viewer() -> void:
	_viewer_root = VBoxContainer.new()
	_viewer_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewer_root.add_theme_constant_override("separation", 4)
	add_child(_viewer_root)

	# Status / toolbar row.
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_viewer_root.add_child(top)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.95))
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_status_label)

	var leave_btn: Button = Button.new()
	leave_btn.text = "LEAVE"
	MenuStyle.style_menu_button(leave_btn, 18, 140, 40)
	MenuStyle.style_back_button(leave_btn)
	leave_btn.pressed.connect(func() -> void: exit_requested.emit())
	top.add_child(leave_btn)

	# Board — fills the remaining space. Built (slots created) the moment it enters the tree.
	_board = GameBoardController.new()
	_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer_root.add_child(_board)
	_board.board_slot_clicked.connect(_on_board_slot_clicked)

	var player_guild: Constants.GuildFaction
	var opp_guild: Constants.GuildFaction
	if _is_player():
		player_guild = _guild("client_guild")
		opp_guild = _guild("host_guild")
	else:
		player_guild = _guild("host_guild")
		opp_guild = _guild("client_guild")
	_board.setup(TCGBoardState.new(), player_guild, opp_guild)

	# Player-only action bar + hand strip.
	if _is_player():
		_build_action_bar()
		_hand_bar = HBoxContainer.new()
		_hand_bar.add_theme_constant_override("separation", 4)
		_hand_bar.custom_minimum_size = Vector2(0, 120)
		_viewer_root.add_child(_hand_bar)

	_update_status()

func _build_action_bar() -> void:
	_action_bar = HBoxContainer.new()
	_action_bar.add_theme_constant_override("separation", 8)
	_viewer_root.add_child(_action_bar)

	_btn_end_play = _make_action_button("END PLAY → COMBAT", _on_end_play_pressed)
	_btn_stance = _make_action_button("STANCE: ATTACK", _on_stance_toggle)
	_btn_direct = _make_action_button("DIRECT ATTACK", _on_direct_pressed)
	_btn_no_target = _make_action_button("USE (NO TARGET)", _on_no_target_pressed)
	_btn_end_combat = _make_action_button("END COMBAT", _on_end_combat_pressed)
	_btn_cancel = _make_action_button("CANCEL", _on_cancel_pressed)
	_update_action_buttons()

func _make_action_button(text: String, handler: Callable) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 16, 200, 40)
	btn.pressed.connect(handler)
	_action_bar.add_child(btn)
	return btn

# --- Snapshot consumption -----------------------------------------------------

func _on_snapshot(snapshot: Dictionary) -> void:
	if _board == null:
		return
	var you: Dictionary = snapshot.get("you", {})
	var them: Dictionary = snapshot.get("them", {})
	var bs: TCGBoardState = TCGBoardState.new()
	bs.apply_display_side(true, you)
	bs.apply_display_side(false, them)
	_board.board_state = bs
	_board.refresh_full_board()

	_phase = int(snapshot.get("phase", Constants.TurnPhase.DRAW))
	_your_turn = bool(snapshot.get("your_turn", false))
	_turn = int(snapshot.get("turn", _turn))

	if _is_player():
		_rebuild_hand(you.get("hand", []))
	# A fresh authoritative state invalidates any in-progress selection.
	_clear_selection()
	_update_status()
	_update_action_buttons()

func _rebuild_hand(hand_views: Array) -> void:
	_hand_cards.clear()
	for child: Node in _hand_bar.get_children():
		child.queue_free()
	for i: int in range(hand_views.size()):
		var inst: TCGCardInstance = TCGCardInstance.from_net_view(hand_views[i] as Dictionary, false)
		if inst == null:
			continue
		_hand_cards.append(inst)
		var idx: int = _hand_cards.size() - 1
		_hand_bar.add_child(_make_hand_button(inst, idx))

func _make_hand_button(inst: TCGCardInstance, index: int) -> Button:
	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(86, 116)
	btn.clip_text = true
	btn.icon = CardDatabase.get_card_texture(inst.definition.id)
	btn.expand_icon = true
	btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	var cost_suffix: String = ""
	if inst.definition.card_class == Constants.CardClass.ICON or inst.definition.card_class == Constants.CardClass.MINION:
		cost_suffix = "  (%d)" % inst.get_spawn_cost()
	btn.text = inst.definition.card_name + cost_suffix
	btn.add_theme_font_size_override("font_size", 11)
	btn.pressed.connect(func() -> void: _on_hand_card_clicked(index))
	return btn

# --- Player interaction -------------------------------------------------------

func _on_hand_card_clicked(index: int) -> void:
	if not _is_player() or not _your_turn or _phase != Constants.TurnPhase.PLAY:
		return
	if index < 0 or index >= _hand_cards.size():
		return
	_sel_hand_index = index
	var cls: int = _hand_cards[index].definition.card_class
	match cls:
		Constants.CardClass.ICON, Constants.CardClass.MINION:
			_sel_mode = Sel.HAND_CREATURE
		Constants.CardClass.GEAR:
			_sel_mode = Sel.HAND_GEAR
		Constants.CardClass.SPECIAL:
			_sel_mode = Sel.HAND_SPECIAL
		_:
			_sel_mode = Sel.NONE
	_update_status()
	_update_action_buttons()

func _on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	if not _is_player() or not _your_turn:
		return
	if _phase == Constants.TurnPhase.PLAY:
		_play_phase_slot_click(slot_index, is_front_row, is_player_side)
	elif _phase == Constants.TurnPhase.COMBAT:
		_combat_phase_slot_click(slot_index, is_front_row, is_player_side)

func _play_phase_slot_click(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	match _sel_mode:
		Sel.HAND_CREATURE:
			# Summon into one of your own slots. The host enforces the row by card class and
			# validates the slot, so we just forward the clicked slot index of an own slot.
			if is_player_side and _creature_at(true, is_front_row, slot_index) == null:
				_submit({"type": "spawn", "hand_index": _sel_hand_index, "slot": slot_index})
		Sel.HAND_GEAR:
			var target: TCGCardInstance = _creature_at(is_player_side, is_front_row, slot_index)
			if target != null:
				_submit({"type": "equip", "hand_index": _sel_hand_index, "target_inst": target.net_id})
		Sel.HAND_SPECIAL:
			var starget: TCGCardInstance = _creature_at(is_player_side, is_front_row, slot_index)
			if starget != null:
				_submit({"type": "special", "hand_index": _sel_hand_index, "target_inst": starget.net_id})

func _combat_phase_slot_click(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	if _sel_mode == Sel.ATTACKER:
		# Clicking an enemy creature commits the attack.
		if not is_player_side:
			var tgt: TCGCardInstance = _creature_at(false, is_front_row, slot_index)
			if tgt != null:
				_submit({
					"type": "attack", "attacker_inst": _sel_attacker_inst,
					"stance": int(_sel_stance), "target_inst": tgt.net_id,
				})
		return
	# Selecting one of your own creatures that can still attack.
	if is_player_side:
		var atk: TCGCardInstance = _creature_at(true, is_front_row, slot_index)
		if atk != null and atk.can_attack():
			_sel_attacker_inst = atk.net_id
			_sel_mode = Sel.ATTACKER
			_update_status()
			_update_action_buttons()

func _creature_at(is_player_side: bool, is_front_row: bool, slot: int) -> TCGCardInstance:
	if _board == null or _board.board_state == null:
		return null
	var row: Array = _board.board_state.get_front_row(is_player_side) if is_front_row else _board.board_state.get_back_row(is_player_side)
	if slot >= 0 and slot < row.size():
		return row[slot] as TCGCardInstance
	return null

func _on_end_play_pressed() -> void:
	if _your_turn and _phase == Constants.TurnPhase.PLAY:
		_submit({"type": "end_play"})

func _on_end_combat_pressed() -> void:
	if _your_turn and _phase == Constants.TurnPhase.COMBAT:
		_submit({"type": "skip_combat"})

func _on_direct_pressed() -> void:
	if _sel_mode == Sel.ATTACKER:
		_submit({"type": "direct", "attacker_inst": _sel_attacker_inst})

func _on_no_target_pressed() -> void:
	if _sel_mode == Sel.HAND_SPECIAL:
		_submit({"type": "special", "hand_index": _sel_hand_index, "target_inst": -1})

func _on_stance_toggle() -> void:
	_sel_stance = Constants.Stance.DEFENSE if _sel_stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK
	_update_action_buttons()

func _on_cancel_pressed() -> void:
	_clear_selection()
	_update_status()
	_update_action_buttons()

## Sends an action to the host and clears local selection. The board only updates when the host's
## next snapshot arrives — we never simulate locally.
func _submit(action: Dictionary) -> void:
	if bridge != null and is_instance_valid(bridge):
		bridge.submit_action(action)
	_clear_selection()
	_update_action_buttons()

func _clear_selection() -> void:
	_sel_mode = Sel.NONE
	_sel_hand_index = -1
	_sel_attacker_inst = 0

# --- Viewer UI state ----------------------------------------------------------

func _update_status() -> void:
	if _status_label == null:
		return
	if not _is_player():
		_status_label.text = "SPECTATING — %s vs %s   (turn %d)" % [
			String(config.get("host_name", "Host")),
			String(config.get("client_name", "Opponent")),
			_turn,
		]
		return
	var phase_name: String = Constants.TurnPhase.keys()[_phase] if _phase >= 0 and _phase < Constants.TurnPhase.size() else "?"
	var whose: String = "YOUR TURN" if _your_turn else "OPPONENT'S TURN"
	var hint: String = ""
	match _sel_mode:
		Sel.HAND_CREATURE:
			hint = " — pick a slot to summon"
		Sel.HAND_GEAR:
			hint = " — pick a creature to equip"
		Sel.HAND_SPECIAL:
			hint = " — pick a target, or USE (NO TARGET)"
		Sel.ATTACKER:
			hint = " — pick an enemy, or DIRECT ATTACK"
	_status_label.text = "%s — %s%s" % [whose, phase_name, hint]

func _update_action_buttons() -> void:
	if not _is_player() or _action_bar == null:
		return
	var play: bool = _your_turn and _phase == Constants.TurnPhase.PLAY
	var combat: bool = _your_turn and _phase == Constants.TurnPhase.COMBAT
	_btn_end_play.visible = play
	_btn_end_combat.visible = combat
	_btn_stance.visible = combat
	_btn_stance.text = "STANCE: %s" % Constants.Stance.keys()[_sel_stance]
	_btn_direct.visible = combat and _sel_mode == Sel.ATTACKER
	_btn_no_target.visible = play and _sel_mode == Sel.HAND_SPECIAL
	_btn_cancel.visible = _sel_mode != Sel.NONE

# ---------------------------------------------------------------------------
# Match end
# ---------------------------------------------------------------------------

func _on_match_concluded(result: String) -> void:
	# `result` is "victory"/"defeat" from player 1's (the host's) perspective. Translate for the
	# recipient's seat.
	var role: int = session.role if session != null else MultiplayerSession.Role.NONE
	# The host's reused CardBattleController already shows its own post-game screen; don't stack a
	# second overlay on top of it.
	if role == MultiplayerSession.Role.HOST:
		return
	var text: String
	if role == MultiplayerSession.Role.PLAYER:
		text = "DEFEAT" if result == "victory" else "VICTORY"
	else:
		text = "HOST WINS" if result == "victory" else "OPPONENT WINS"
	_show_result_overlay(text)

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
	back_btn.pressed.connect(func() -> void: exit_requested.emit())
	col.add_child(back_btn)

func _on_server_disconnected() -> void:
	exit_requested.emit()
