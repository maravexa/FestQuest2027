## BattleViewerController — the LAN guest / spectator interaction layer of CardBattleController.
## In viewer mode no local TCGMatchManager runs: the board is rebuilt from the host's authoritative
## snapshots (CardBattleController.apply_snapshot), and the guest's inputs are relayed up through
## viewer_action_submitter rather than mutating the board locally. This sub-controller owns the
## lightweight viewer interaction handlers (hand / board / identity clicks, the relayed-action
## submit, combat auto-end, and the display-only board queries) that the controller's interactive
## handlers branch to while is_viewer.
##
## State stays on CardBattleController (the _v_* selection vars, _viewer_hand_cards, and the ViewerSel
## enum) because the snapshot ingestion (apply_snapshot) and the hover-preview layer also read it; this
## class reaches it — and the shared UI components / helpers — back through _bc. Built once in
## CardBattleController._ready as _viewer (inert outside viewer mode). See docs/MULTIPLAYER_LAN.md.
class_name BattleViewerController
extends RefCounted

var _bc: CardBattleController

func _init(bc: CardBattleController) -> void:
	_bc = bc

## VIEWER: replays the host's recorded tracers as flash arrows on this board. Endpoints arrive as
## board-relative fractions (already vertically flipped per-recipient by the host when the viewer's
## perspective is mirrored), so we map them straight back onto our own board's global rect.
func replay_tracers(events: Array) -> void:
	if _bc._attack_arrows_overlay == null or _bc._game_board == null:
		return
	var rect: Rect2 = _bc._game_board.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	for ev_v: Variant in events:
		var ev: Dictionary = ev_v as Dictionary
		var from_global := Vector2(
			rect.position.x + float(ev.get("fx", 0.0)) * rect.size.x,
			rect.position.y + float(ev.get("fy", 0.0)) * rect.size.y
		)
		var to_global := Vector2(
			rect.position.x + float(ev.get("tx", 0.0)) * rect.size.x,
			rect.position.y + float(ev.get("ty", 0.0)) * rect.size.y
		)
		var element: Constants.ElementType = int(ev.get("el", 0)) as Constants.ElementType
		# "at" is the damage type driving the tracer silhouette; a peer that doesn't send it (older
		# build) falls back to -1 = the classic arrow.
		var attack_type: int = int(ev.get("at", -1))
		_bc._attack_arrows_overlay.add_flash_arrow(from_global, to_global, int(ev.get("dmg", 0)), element,
			Vector2.ZERO, 1.0, ProjectileShape.Kind.BOLT, 1.0, attack_type)

## Rebuilds the guest's hand strip from the snapshot's revealed hand views.
func rebuild_hand(hand_views: Array, spawn_points: int) -> void:
	_bc._viewer_hand_cards.clear()
	for hv: Variant in hand_views:
		var inst: TCGCardInstance = TCGCardInstance.from_net_view(hv as Dictionary, true)
		if inst != null:
			_bc._viewer_hand_cards.append(inst)
	_bc._hand_area.update_hand(_bc._viewer_hand_cards, _bc._v_phase, spawn_points)
	_bc._bottom_bar.update_hand_count(_bc._viewer_hand_cards.size())

## Flashes a just-played card on the correct side. The host computes which side ("is_player") the
## play lands on from this recipient's seat, so we just forward it to the board.
func flash(flash_data: Dictionary) -> void:
	var card_id: StringName = StringName(String(flash_data.get("card_id", "")))
	var def: CardDefinition = CardDatabase.get_card(card_id)
	if def == null:
		return
	var inst: TCGCardInstance = TCGCardInstance.new()
	inst.definition = def
	inst.net_display = true
	_bc._game_board.flash_card(bool(flash_data.get("is_player", false)), inst)

func update_bottom_bar() -> void:
	_bc._bottom_bar.update_phase(_bc._v_turn, _bc._v_phase)
	# update_phase exposes the End button for PLAY/COMBAT; a spectator never gets one, and a guest
	# only on their own turn.
	if _bc.is_spectator:
		_bc._bottom_bar.set_end_phase_visible(false)
	else:
		var can_act: bool = _bc._v_your_turn and (_bc._v_phase == Constants.TurnPhase.PLAY or _bc._v_phase == Constants.TurnPhase.COMBAT)
		_bc._bottom_bar.set_end_phase_visible(can_act)

func clear_selection() -> void:
	_bc._v_sel = CardBattleController.ViewerSel.NONE
	_bc._v_hand_index = -1
	_bc._v_attacker_inst = 0
	if _bc._hand_area != null:
		_bc._hand_area.deselect_all()
	if _bc._game_board != null:
		_bc._game_board.clear_all_highlights()
	_bc._hover.clear_hover_damage_preview()

func submit(action: Dictionary) -> void:
	if _bc.viewer_action_submitter.is_valid():
		_bc.viewer_action_submitter.call(action)
	# The board only changes when the host's next snapshot arrives — never simulate locally.
	clear_selection()
	update_bottom_bar()

## The display-only creature at a board position, read from the snapshot-built board state.
func creature_at(is_player_side: bool, is_front_row: bool, slot: int) -> TCGCardInstance:
	if _bc._game_board == null or _bc._game_board.board_state == null:
		return null
	var row: Array = _bc._game_board.board_state.get_front_row(is_player_side) if is_front_row else _bc._game_board.board_state.get_back_row(is_player_side)
	if slot >= 0 and slot < row.size():
		return row[slot] as TCGCardInstance
	return null

func on_hand_card_clicked(hand_index: int) -> void:
	if _bc.is_spectator or not _bc._v_your_turn or _bc._v_phase != Constants.TurnPhase.PLAY:
		return
	if hand_index < 0 or hand_index >= _bc._viewer_hand_cards.size():
		return
	# Clicking the selected card again cancels.
	if hand_index == _bc._v_hand_index:
		clear_selection()
		update_bottom_bar()
		return
	_bc._v_hand_index = hand_index
	_bc._hand_area.select_card(hand_index)
	_bc._game_board.clear_all_highlights()
	match _bc._viewer_hand_cards[hand_index].definition.card_class:
		Constants.CardClass.ICON, Constants.CardClass.MINION:
			_bc._v_sel = CardBattleController.ViewerSel.HAND_CREATURE
			highlight_empty_player_slots()
		Constants.CardClass.GEAR:
			_bc._v_sel = CardBattleController.ViewerSel.HAND_GEAR
			_bc._game_board.highlight_valid_targets(all_creatures(true), "valid_target")
		Constants.CardClass.SPECIAL:
			_bc._v_sel = CardBattleController.ViewerSel.HAND_SPECIAL
			# Same per-type highlighting as the host: foes red, friendlies green, faces lit for
			# SELF_PLAYER / ENEMY_PLAYER. The local player (bottom side) is always the caster.
			var stt: Constants.SpecialTarget = _bc._viewer_hand_cards[hand_index].definition.special_target_type
			if SpecialResolver.highlights_enemy_creatures(stt):
				_bc._game_board.highlight_valid_targets(all_creatures(false), "valid_target")
			if SpecialResolver.highlights_ally_creatures(stt):
				_bc._game_board.highlight_valid_targets(all_creatures(true), "heal_living")
			if SpecialResolver.targets_self_face(stt):
				_bc._game_board.highlight_identity(true, "valid_target")
			if SpecialResolver.targets_enemy_face(stt):
				_bc._game_board.highlight_identity(false, "valid_target")
		_:
			_bc._v_sel = CardBattleController.ViewerSel.NONE

func on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	if _bc.is_spectator or not _bc._v_your_turn:
		return
	if _bc._v_phase == Constants.TurnPhase.PLAY:
		match _bc._v_sel:
			CardBattleController.ViewerSel.HAND_CREATURE:
				if is_player_side and creature_at(true, is_front_row, slot_index) == null:
					submit({"type": "spawn", "hand_index": _bc._v_hand_index, "slot": slot_index})
			CardBattleController.ViewerSel.HAND_GEAR:
				var gtarget: TCGCardInstance = creature_at(is_player_side, is_front_row, slot_index)
				if gtarget != null:
					submit({"type": "equip", "hand_index": _bc._v_hand_index, "target_inst": gtarget.net_id})
			CardBattleController.ViewerSel.HAND_SPECIAL:
				var stt: Constants.SpecialTarget = aimed_special_target_type()
				# Whole-side specials fire from ANY square of an accepted side, empty included —
				# the guest seat mirrors the host's rule (see SpecialResolver.accepts_side_click).
				if SpecialResolver.accepts_side_click(stt, is_player_side):
					submit_whole_side_special(is_player_side)
					return
				var starget: TCGCardInstance = creature_at(is_player_side, is_front_row, slot_index)
				if starget != null and _bc._v_hand_index >= 0 and _bc._v_hand_index < _bc._viewer_hand_cards.size():
					var v_side_ok: bool = (is_player_side and SpecialResolver.highlights_ally_creatures(stt)) \
						or (not is_player_side and SpecialResolver.highlights_enemy_creatures(stt))
					if v_side_ok:
						# AoE specials hit the whole side — send no target (-1); the host resolver
						# iterates the side. Single / splash send the clicked creature's inst id.
						var inst_id: int = -1 if SpecialResolver.is_aoe(stt) else starget.net_id
						submit({"type": "special", "hand_index": _bc._v_hand_index, "target_inst": inst_id})
			_:
				pass
	elif _bc._v_phase == Constants.TurnPhase.COMBAT:
		if _bc._v_sel == CardBattleController.ViewerSel.ATTACKER:
			if not is_player_side:
				var tgt: TCGCardInstance = creature_at(false, is_front_row, slot_index)
				if tgt != null:
					submit({"type": "attack", "attacker_inst": _bc._v_attacker_inst, "stance": int(_bc._v_stance), "target_inst": tgt.net_id})
			return
		if is_player_side:
			var atk: TCGCardInstance = creature_at(true, is_front_row, slot_index)
			if atk != null and atk.can_attack():
				_bc._v_attacker_inst = atk.net_id
				_bc._v_sel = CardBattleController.ViewerSel.ATTACKER
				_bc._v_stance = Constants.Stance.ATTACK
				_bc._game_board.clear_all_highlights()
				_bc._game_board.highlight_valid_targets([atk], "selected")
				_bc._game_board.highlight_valid_targets(all_creatures(false), "valid_target")
				_bc._combat_log.add_event("Selected attacker — click an enemy (or the enemy face) to attack; right-click to toggle stance", "combat", "select")

## The target type of the special this seat is currently aiming, or SINGLE_ENEMY when it is not
## aiming one (a value accepts_side_click() answers false for, so callers need no second guard).
func aimed_special_target_type() -> Constants.SpecialTarget:
	if _bc._v_sel != CardBattleController.ViewerSel.HAND_SPECIAL \
			or _bc._v_hand_index < 0 or _bc._v_hand_index >= _bc._viewer_hand_cards.size():
		return Constants.SpecialTarget.SINGLE_ENEMY
	return _bc._viewer_hand_cards[_bc._v_hand_index].definition.special_target_type

## Relays a whole-side special aimed at one side of the board. AoE sends no target (-1) and the host
## iterates the side; ALL_EITHER_SIDE sends any creature standing there, which is how the host reads
## back WHICH side was picked. An empty side is left alone — the effect would do nothing, so the aim
## stays up instead of spending the card.
func submit_whole_side_special(side_is_player: bool) -> void:
	var stt: Constants.SpecialTarget = aimed_special_target_type()
	var occupants: Array[TCGCardInstance] = all_creatures(side_is_player)
	if occupants.is_empty():
		return
	var inst_id: int = -1 if SpecialResolver.is_aoe(stt) else occupants[0].net_id
	submit({"type": "special", "hand_index": _bc._v_hand_index, "target_inst": inst_id})

## A click on the bare board from a guest seat: fires a whole-side special aimed at that side, and
## otherwise does nothing (a guest's selection is cleared with Escape, not by clicking away).
func on_board_background_clicked(side_is_player: bool) -> void:
	if _bc.is_spectator or not _bc._v_your_turn or _bc._v_phase != Constants.TurnPhase.PLAY:
		return
	if SpecialResolver.accepts_side_click(aimed_special_target_type(), side_is_player):
		submit_whole_side_special(side_is_player)

func on_board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	# Right-click an own creature while an attacker is selected to flip the stance the attack is
	# sent with (matching single-player's right-click-to-toggle-stance).
	if _bc.is_spectator or _bc._v_sel != CardBattleController.ViewerSel.ATTACKER or not is_player_side:
		return
	var creature: TCGCardInstance = creature_at(true, is_front_row, slot_index)
	if creature == null or creature.net_id != _bc._v_attacker_inst:
		return
	_bc._v_stance = Constants.Stance.DEFENSE if _bc._v_stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK
	_bc._combat_log.add_event("Attack stance: %s" % Constants.Stance.keys()[_bc._v_stance], "combat", "stance")
	# Relay the toggle so the host flips the authoritative creature's stance now (matching the host's
	# own planning behaviour) and broadcasts a snapshot — that makes the orientation flip visible to
	# the host, the spectator, and (via the returning snapshot) this guest. Unlike the other viewer
	# actions we do NOT clear the selection: the guest is still picking an attack target. The chosen
	# stance also rides along with the eventual "attack" action, so the host stays in sync either way.
	if _bc.viewer_action_submitter.is_valid():
		_bc.viewer_action_submitter.call({"type": "stance", "attacker_inst": _bc._v_attacker_inst, "stance": int(_bc._v_stance)})

func on_identity_clicked(p_is_player: bool) -> void:
	if _bc.is_spectator:
		return
	# Face-targeting specials (SELF_PLAYER / ENEMY_PLAYER) confirm on the matching identity square.
	if _bc._v_sel == CardBattleController.ViewerSel.HAND_SPECIAL and _bc._v_your_turn and _bc._v_phase == Constants.TurnPhase.PLAY \
			and _bc._v_hand_index >= 0 and _bc._v_hand_index < _bc._viewer_hand_cards.size():
		var stt: Constants.SpecialTarget = _bc._viewer_hand_cards[_bc._v_hand_index].definition.special_target_type
		var face_ok: bool = (p_is_player and SpecialResolver.targets_self_face(stt)) \
			or (not p_is_player and SpecialResolver.targets_enemy_face(stt))
		if face_ok:
			submit({"type": "special", "hand_index": _bc._v_hand_index, "target_inst": -1})
		return
	# Clicking the enemy face with an attacker selected is a direct attack.
	if _bc._v_sel != CardBattleController.ViewerSel.ATTACKER or p_is_player:
		return
	submit({"type": "direct", "attacker_inst": _bc._v_attacker_inst})

func on_end_phase_pressed() -> void:
	if _bc.is_spectator or not _bc._v_your_turn:
		return
	if _bc._v_phase == Constants.TurnPhase.PLAY:
		submit({"type": "end_play"})
	elif _bc._v_phase == Constants.TurnPhase.COMBAT:
		submit({"type": "skip_combat"})

func highlight_empty_player_slots() -> void:
	var sel_card: TCGCardInstance = _bc._viewer_hand_cards[_bc._v_hand_index] if (_bc._v_hand_index >= 0 and _bc._v_hand_index < _bc._viewer_hand_cards.size()) else null
	if sel_card == null:
		return
	var want_front: bool = sel_card.definition.card_class == Constants.CardClass.MINION
	var data_row: Array = _bc._game_board.board_state.get_front_row(true) if want_front else _bc._game_board.board_state.get_back_row(true)
	var visual_slots: Array[CardSlot] = _bc._game_board._player_front_slots if want_front else _bc._game_board._player_back_slots
	for i: int in range(data_row.size()):
		if i < visual_slots.size() and data_row[i] == null:
			visual_slots[i].set_highlight("spawn_valid")

func all_creatures(is_player_side: bool) -> Array[TCGCardInstance]:
	var empty: Array[TCGCardInstance] = []
	if _bc._game_board == null or _bc._game_board.board_state == null:
		return empty
	return _bc._game_board.board_state.get_all_creatures(is_player_side)

## The guest's own creatures that can still attack this combat phase (display-board equivalent of
## the host's _get_player_attackers). Display instances answer can_attack() from the host snapshot.
func get_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for c: TCGCardInstance in all_creatures(true):
		if c != null and c.can_attack():
			result.append(c)
	return result

## Relays a single `skip_combat` when the guest has nothing left to do this combat turn — no
## attackers remain, or no remaining attacker has an enemy creature target or a non-combat action.
## With apply_remote_skip_combat's undefended-face auto-attack, an empty enemy board is handled by
## the host. Returns true if it relayed (the caller then skips re-highlighting). Guarded to fire
## once per combat turn. Mirrors single-player's _check_arrow_preview_transition auto-skip.
func maybe_autoend_combat() -> bool:
	if _bc._v_combat_autoend_sent or _bc._game_board == null or _bc._game_board.board_state == null:
		return false
	var remaining: Array[TCGCardInstance] = get_attackers()
	var should_end: bool = true
	if not remaining.is_empty():
		for atk: TCGCardInstance in remaining:
			if not _bc._game_board.board_state.get_valid_targets(atk, true).is_empty():
				should_end = false
				break
			if attacker_has_noncombat_action(atk):
				should_end = false
				break
	if not should_end:
		return false
	_bc._v_combat_autoend_sent = true
	submit({"type": "skip_combat"})
	return true

## True if the attacker has a useful combat action that needs no enemy creature — a HEAL-ability
## creature with an injured non-MECH ally. Mirrors the heal branch of the host's
## _attacker_has_ally_or_graveyard_action; GRAVE_ROB/RECYCLE conjure verbs are intentionally not
## covered for the remote client (already unwired per docs/MULTIPLAYER_LAN.md).
func attacker_has_noncombat_action(attacker: TCGCardInstance) -> bool:
	if attacker == null or not _bc._creature_has_heal_ability(attacker):
		return false
	for ally: TCGCardInstance in all_creatures(true):
		if ally == attacker or ally == null or not ally.is_alive():
			continue
		if ally.definition.living_type == Constants.LivingType.MECH:
			continue
		if ally.current_hp < ally.max_hp:
			return true
	return false

## Finds the display-only board creature carrying the given stable net id (or null), used to
## re-anchor the guest's attacker selection after a snapshot rebuilds the board.
func find_creature_by_net_id(is_player_side: bool, net_id: int) -> TCGCardInstance:
	if net_id == 0:
		return null
	for c: TCGCardInstance in all_creatures(is_player_side):
		if c != null and c.net_id == net_id:
			return c
	return null
