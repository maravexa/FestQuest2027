## BattleViewerController — the LAN guest / spectator interaction layer of CardBattleController.
## In viewer mode no local TCGMatchManager runs: the board is rebuilt from the host's authoritative
## snapshots (CardBattleController.apply_snapshot), and the guest's inputs are relayed up through
## viewer_action_submitter rather than mutating the board locally. This sub-controller owns the
## lightweight viewer interaction handlers (hand / board / identity clicks, the relayed-action
## submit, the End Turn confirm, combat auto-end, and the display-only board queries) that the
## controller's interactive handlers branch to while is_viewer.
##
## The turn model mirrors the engine's ONE-PHASE turn (DRAW → PLAY → END; combat runs inside PLAY —
## see TCGMatchManager._execute_play_phase): every interactive verb here gates on PLAY, and an
## attacker is picked straight from the idle board exactly as the host's PLAY_IDLE click does. The
## guest's End Turn always relays `skip_combat`, whose host-side application spends remaining
## attacks on an undefended face before ending the turn — the same auto-swing the local End Turn
## performs — and is guarded by the same "you still have X" confirmation.
##
## State stays on CardBattleController (the _v_* selection vars, _viewer_hand_cards, and the ViewerSel
## enum) because the snapshot ingestion (apply_snapshot) and the hover-preview layer also read it; this
## class reaches it — and the shared UI components / helpers — back through _bc. Built once in
## CardBattleController._ready as _viewer (inert outside viewer mode). See docs/games/icons-tcg/networking.md.
class_name BattleViewerController
extends RefCounted

var _bc: CardBattleController

func _init(bc: CardBattleController) -> void:
	_bc = bc

# ---------------------------------------------------------------------------
# Viewer-side audio (the engine's BattleAudioPresenter never runs on a viewer)
# ---------------------------------------------------------------------------

## Plays a registered SFX unless this viewer's audio is muted (the tournament referee's self-fed
## spectator view — its process already hears the match through the live engine's presenter, so
## replaying the relayed events would sound everything twice).
func play_sfx(sfx_id: StringName, pitch_variation: float = 0.0) -> void:
	if _bc.viewer_audio_muted:
		return
	AudioMgr.play_sfx(sfx_id, pitch_variation)

## Element-hit counterpart of play_sfx, same mute rule.
func play_element_sfx(element: int) -> void:
	if _bc.viewer_audio_muted:
		return
	AudioMgr.play_element_sfx(element, BattleAudioPresenter.HIT_PITCH_VARIATION)

## VIEWER: replays the host's recorded tracers as flash arrows on this board. Endpoints arrive as
## board-relative fractions (already vertically flipped per-recipient by the host when the viewer's
## perspective is mirrored), so we map endpoints and the optional parallel-lane vector straight
## back onto our own board's global rect.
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
		var dmg: int = int(ev.get("dmg", 0))
		var tracer_id := StringName(str(ev.get("tp", "")))
		var impact_id := StringName(str(ev.get("ip", "")))
		var sound_id := StringName(str(ev.get("sfx", "")))
		var offset := Vector2(float(ev.get("ox", 0.0)) * rect.size.x,
			float(ev.get("oy", 0.0)) * rect.size.y)
		# viewer_tracer_scale is 1.0 for live LAN; replay playback shortens tracer lifetimes with
		# its speed control so a fast replay isn't buried under stale arrows.
		var visual: Dictionary=ev.get("visual",{})
		var request:=AttackArrowsOverlay.FlashRequest.new(from_global,to_global,dmg,element)
		request.offset=offset;request.duration_scale=_bc.viewer_tracer_scale
		request.shape=clampi(int(visual.get("shape",ProjectileShape.Kind.BOLT)),0,6)
		request.vfx_scale=clampf(float(visual.get("scale",1.0)),.05,4.0)
		request.attack_type=attack_type;request.tracer_particle_id=tracer_id;request.impact_particle_id=impact_id
		request.tracer_options=preload("res://shared/vfx/beam_parameters.gd").read(visual.get("beam",{}))
		request.sound_effect_id=sound_id
		request.authored_audio_at_impact=bool(visual.get("impact_audio",false)) and not _bc.viewer_audio_muted
		request.cast_sound_id=StringName(str(visual.get("cast",""))) if not _bc.viewer_audio_muted else &""
		_bc._attack_arrows_overlay.add_flash_request(request)
		# Every tracer is a landed hit / heal (a dodge draws no arrow on the host either), so it is
		# also the viewer's element-hit sound — the same element-keyed noise the host's
		# BattleAudioPresenter makes off attack_resolved. AudioMgr's repeat guard folds a splash
		# batch replayed in one frame into a single impact, exactly as it does live.
		if dmg > 0 and sound_id != &"__none__" and not bool(visual.get("impact_audio",false)):
			if sound_id != &"" and AudioMgr.sound_path(sound_id) != "":
				if not _bc.viewer_audio_muted:
					AudioMgr.play_sfx(sound_id, BattleAudioPresenter.HIT_PITCH_VARIATION)
			else:
				play_element_sfx(int(element))

## Rebuilds the guest's hand strip from the snapshot's revealed hand views.
func rebuild_hand(hand_views: Array, spawn_points: int) -> void:
	_bc._viewer_hand_cards.clear()
	for hv: Variant in hand_views:
		var inst: TCGCardInstance = TCGCardInstance.from_net_view(hv as Dictionary, true)
		if inst != null:
			_bc._viewer_hand_cards.append(inst)
	var draw_visible: bool = not _bc.is_spectator \
		and _bc._v_match_rules.cards_per_paid_draw > 0
	_bc._hand_area.update_hand(_bc._viewer_hand_cards, _bc._v_phase, spawn_points,
		draw_visible, _bc._v_can_purchase_draw, _bc._v_paid_draw_cost)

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
	# A relayed play is the viewer's card-hits-the-table moment — the same sound the host's
	# BattleAudioPresenter makes off creature_spawned / gear_equipped / special_played.
	play_sfx(&"card_play", 0.05)

## Refreshes the END control on the hand panel — which is the whole bottom bar now. A spectator
## never gets one, and a guest only on their own turn in a phase they could end.
func update_bottom_bar() -> void:
	if _bc.is_spectator:
		_bc._hand_area.set_end_phase_visible(false)
		return
	# PLAY is the only endable phase the host ever relays — combat resolves inside it since the
	# one-phase turn, so there is no COMBAT phase for a guest to be sitting in.
	var can_act: bool = _bc._v_your_turn and _bc._v_phase == Constants.TurnPhase.PLAY
	_bc._hand_area.set_end_phase_visible(can_act)

## Drops the selection STATE only. This is the primitive snapshot ingestion uses to invalidate a
## selection the host's new board may have outdated, so it deliberately leaves the hand panel and
## the keyboard cursor alone — a snapshot arriving mid-aim must not yank the hand around.
## Player-driven backing out goes through cancel_selection() instead.
func clear_selection() -> void:
	_bc._v_sel = CardBattleController.ViewerSel.NONE
	_bc._v_hand_index = -1
	_bc._v_attacker_inst = 0
	_bc._v_launch_sacrifice_inst = 0
	if _bc._hand_area != null:
		_bc._hand_area.deselect_all()
	if _bc._game_board != null:
		_bc._game_board.clear_all_highlights()
	if _bc._hover != null:
		_bc._hover.clear_hover_damage_preview()

## The viewer's twin of the host's _cancel_current_selection: the player backed out of (or
## committed) a selection, so the half-drop peek the selection asked for ends with it and the
## keyboard cursor goes back to the hand. Idle attacker highlights are repainted for the same
## reason the host repaints them — a purely local cancel produces no snapshot to redraw from.
func cancel_selection() -> void:
	clear_selection()
	_bc._set_hand_peek(false)
	if _bc._nav != null:
		_bc._nav.on_selection_ended()
	repaint_idle_highlights()

## Repaints the idle-board attacker highlights (yellow plain / light-blue ability, via the shared
## _paint_attacker_highlights) after a local deselect — a purely local action produces no snapshot,
## so without this the selectable-attacker markers stayed dark until the next host update.
func repaint_idle_highlights() -> void:
	if _bc.is_spectator or not _bc._v_your_turn or _bc._v_phase != Constants.TurnPhase.PLAY:
		return
	if _bc._v_sel != CardBattleController.ViewerSel.NONE or _bc._game_board == null:
		return
	_bc._paint_attacker_highlights(get_selectable_attackers())

func submit(action: Dictionary) -> void:
	if str(action.get("type", "")) == "special" and _bc._v_hand_index >= 0 and _bc._v_hand_index < _bc._viewer_hand_cards.size():
		var ability := _bc._viewer_hand_cards[_bc._v_hand_index].definition.get_special_ability()
		if ability != null and ability.damage_pattern == 2:
			for side in [true, false]:
				for target: TCGCardInstance in all_creatures(side):
					if target.net_id == int(action.get("target_inst", -1)): action["direction"] = _bc.area_direction(target)

	if _bc.viewer_action_submitter.is_valid():
		_bc.viewer_action_submitter.call(action)
	var action_type: String = String(action.get("type", ""))
	# Local click feedback for the guest's own plays: the host's card_play sound fires off engine
	# signals that never reach a viewer, and the guest's own plays are (correctly) never flashed
	# back at them — so the sound happens here, at the click, where single-player also lands it.
	if action_type == "spawn" or action_type == "equip" or action_type == "special":
		play_sfx(&"card_play", 0.05)
	# Remember whether an authoritative combat response should preserve the selected attacker.
	_bc._v_last_action_combat = action_type == "attack" or action_type == "direct"
	# An attack keeps its selection: the snapshot that answers re-anchors it while the attacker can
	# still swing (apply_snapshot's preservation path), mirroring the host's automatic re-select
	# between a multi-speed creature's swings. Every other verb ends the selection — and with it the
	# peek the aim asked for, exactly as the host's post-play _cancel_current_selection does. The
	# board only changes when the host's next snapshot arrives; never simulate locally.
	if not _bc._v_last_action_combat:
		cancel_selection()
	if _bc._hand_area != null:
		update_bottom_bar()

func submit_graveyard_action(kind: String, source_is_local: bool, chosen_inst: int) -> void:
	submit({
		"type": kind, "attacker_inst": _bc._v_attacker_inst,
		"stance": int(_bc._v_stance),
		"source_is_player": source_is_local == _bc.viewer_authoritative_side_is_player,
		"grave_inst": chosen_inst,
	})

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
		cancel_selection()
		update_bottom_bar()
		return
	# Reaching for the hand drops any attacker selection first (one free-form phase, matching the
	# host's COMBAT_* → hand-click fall-through).
	_bc._v_attacker_inst = 0
	_bc._v_hand_index = hand_index
	_bc._hand_area.select_card(hand_index)
	_bc._game_board.clear_all_highlights()
	match _bc._viewer_hand_cards[hand_index].definition.card_class:
		Constants.CardClass.ICON, Constants.CardClass.MINION:
			_bc._v_sel = CardBattleController.ViewerSel.HAND_CREATURE
			highlight_empty_player_slots()
		Constants.CardClass.GEAR:
			_bc._v_sel = CardBattleController.ViewerSel.HAND_GEAR
			highlight_gear_targets(_bc._viewer_hand_cards[hand_index])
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

	# A card now waiting for a square drops the hand to half height and hands the keyboard cursor to
	# the board — the tail of the host's _select_hand_card, which the guest seat never ran. The hand
	# panel covers the back (Icon) row outright, so without this a guest aiming an Icon was placing
	# it into a row hidden behind their own cards.
	if _bc.has_pending_target_selection():
		_bc._set_hand_peek(true)
		if _bc._nav != null:
			_bc._nav.on_targeting_started()

func on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	if _bc.is_spectator or not _bc._v_your_turn or _bc._v_phase != Constants.TurnPhase.PLAY:
		return
	match _bc._v_sel:
		CardBattleController.ViewerSel.HAND_CREATURE:
			if is_player_side and creature_at(true, is_front_row, slot_index) == null:
				submit({"type": "spawn", "hand_index": _bc._v_hand_index, "slot": slot_index})
		CardBattleController.ViewerSel.HAND_GEAR:
			var gtarget: TCGCardInstance = creature_at(is_player_side, is_front_row, slot_index)
			if gtarget == null or _bc._v_hand_index < 0 \
					or _bc._v_hand_index >= _bc._viewer_hand_cards.size():
				return
			var gear: TCGCardInstance = _bc._viewer_hand_cards[_bc._v_hand_index]
			if not is_player_side and not PotionEffect.is_offensive_poison(gear.definition):
				return
			if not gtarget.can_equip_gear(gear) or not gtarget.is_targetable_by(true):
				return
			var displaced: TCGCardInstance = gtarget.get_gear_in_slot_for(gear)
			if displaced != null:
				_bc._confirm_gear_replacement(displaced, gear,
					_submit_gear_equip.bind(_bc._v_hand_index, gtarget.net_id))
			else:
				_submit_gear_equip(_bc._v_hand_index, gtarget.net_id)
		CardBattleController.ViewerSel.HAND_SPECIAL:
			var stt: Constants.SpecialTarget = aimed_special_target_type()
			# Side-click specials fire from ANY square of an accepted side, empty included — the
			# guest seat calls the host's OWN predicate rather than carrying a copy, because this
			# mirror is exactly where the screen's rules have rotted before.
			if CardBattleController.side_click_fires_special(stt, is_player_side):
				submit_side_click_special(is_player_side)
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
		CardBattleController.ViewerSel.ATTACKER:
			_handle_attacker_state_click(slot_index, is_front_row, is_player_side)
		CardBattleController.ViewerSel.LAUNCHER_SACRIFICE:
			_handle_launcher_sacrifice_click(slot_index, is_front_row, is_player_side)
		CardBattleController.ViewerSel.LAUNCHER_TARGET:
			_handle_launcher_target_click(slot_index, is_front_row, is_player_side)
		_:
			# Idle board click during the one-phase turn: pick an ATTACKER, exactly as the host's
			# PLAY_IDLE click does (_handle_combat_idle_click). can_act_in_combat() so a burrowed
			# creature is still selectable — right-click surfaces it.
			if not is_player_side:
				return
			var atk: TCGCardInstance = creature_at(true, is_front_row, slot_index)
			if atk != null and atk.can_act_in_combat():
				select_attacker(atk)

## A board click while this seat already has an attacker selected. Graveyard-directed RAISE_DEAD
## and RECYCLE use the shared modal; LAUNCHER and targeted EMPOWER_ICON have dedicated guest paths.
## Passive AMPLIFY remains an aura rather than an activated action.
func _handle_attacker_state_click(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	var clicked: TCGCardInstance = creature_at(is_player_side, is_front_row, slot_index)
	var selected: TCGCardInstance = find_creature_by_net_id(true, _bc._v_attacker_inst)
	if is_player_side:
		if clicked == null:
			cancel_selection()
			return
		# A selected HEAL caster may target itself. Use the same explicit confirmation as the host so
		# the tap is not mistaken for the historical deselect gesture on touchscreens.
		if clicked.net_id == _bc._v_attacker_inst:
			if selected != null and selected.can_attack() and preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(selected, _bc._v_stance) and preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").can_command(selected, _bc._game_board.board_state):
				submit({"type": "attack", "attacker_inst": _bc._v_attacker_inst, "stance": int(_bc._v_stance), "target_inst": clicked.net_id})
				return
			if selected != null and selected.can_attack() \
					and selected.get_element_for_stance(_bc._v_stance) == Constants.ElementType.HEAL:
				var self_heal_action: Dictionary = {
					"type": "attack", "attacker_inst": _bc._v_attacker_inst,
					"stance": int(_bc._v_stance), "target_inst": clicked.net_id,
				}
				_bc._confirm_self_heal(selected, submit.bind(self_heal_action), int(_bc._v_stance))
				return
			cancel_selection()
			return
		# Cannabilize is a DEF action against a friendly Skeleton. Relay it as the existing attack
		# verb with DEF committed; the host revalidates both the ability and the sacrifice family.
		if selected != null and selected.can_attack() \
				and AttackerCapabilities.is_cannibalize_target(selected, clicked):
			_bc._v_stance = Constants.Stance.DEFENSE
			submit({"type": "attack", "attacker_inst": _bc._v_attacker_inst,
				"stance": int(Constants.Stance.DEFENSE), "target_inst": clicked.net_id})
			return
		# HEAL: clicking a living ally with a healer selected directs the heal at them rather than
		# switching the selection — checked first, exactly as the host does. A burrowed healer
		# cannot act from underground, so the detour needs the attacker actually able to swing.
		if selected != null and selected.can_attack() and clicked.is_alive() \
				and selected.get_element_for_stance(_bc._v_stance) == Constants.ElementType.HEAL:
			submit({"type": "attack", "attacker_inst": _bc._v_attacker_inst,
				"stance": int(_bc._v_stance), "target_inst": clicked.net_id, "direction": _bc.area_direction(clicked)})
			return
		if selected != null and selected.can_attack() and clicked.is_alive() \
				and clicked.definition.card_class == Constants.CardClass.ICON \
				and clicked.can_be_targeted_by(true) \
				and AttackerCapabilities.creature_has_research_ability(selected):
			submit_empower_icon(selected.net_id, clicked.net_id)
			return
		# Clicking a different selectable creature hands the selection over.
		if clicked.can_act_in_combat():
			select_attacker(clicked)
			return
		cancel_selection()
		return
	# Enemy side: relay the attack. The host validates target legality (front-row-first, burrow,
	# taunt…) and a rejected swing simply re-syncs on the next snapshot, selection preserved.
	if clicked != null:
		submit({"type": "attack", "attacker_inst": _bc._v_attacker_inst,
			"stance": int(_bc._v_stance), "target_inst": clicked.net_id, "direction": _bc.area_direction(clicked)})
		return
	# An empty enemy square is a click away — cancel, as the host's handler does.
	cancel_selection()

## Selects a board creature as this seat's attacker and paints the same selection the host shows:
## the gold ring, red enemy targets (green/red allies for a healer), or the burrowed-selection hint.
func select_attacker(atk: TCGCardInstance) -> void:
	_bc._v_hand_index = -1
	_bc._hand_area.deselect_all()
	_bc._v_attacker_inst = atk.net_id
	_bc._v_sel = CardBattleController.ViewerSel.ATTACKER
	# The attack is sent with the creature's CURRENT stance (the host's _select_attacker never
	# forces one); right-click flips it before committing.
	_bc._v_stance = atk.stance
	_bc._game_board.clear_all_highlights()
	if atk.can_attack() and atk.has_intrinsic_keyword(&"LAUNCHER") and _has_launch_candidate(atk):
		_bc._v_sel = CardBattleController.ViewerSel.LAUNCHER_SACRIFICE
		_highlight_launcher_candidates(atk)
		return
	highlight_attacker_selection(atk)
	if not atk.can_attack():
		_bc._combat_log.add_event(
			"Selected %s — burrowed; right-click to surface into ATTACK stance" % _display_name(atk),
			"combat", "select")
		return
	if not _bc._game_board.board_state.has_face_blocker(false):
		_bc._combat_log.add_event("No blocking creatures — attack can hit opponent directly", "combat", "target")
	_bc._combat_log.add_event("Selected %s — right-click to toggle stance, left-click target to attack" % _display_name(atk), "combat", "select")

func _has_launch_candidate(launcher: TCGCardInstance) -> bool:
	for ally: TCGCardInstance in all_creatures(true):
		if ally != launcher and ally.is_alive() \
				and TCGMatchManager.is_valid_launch_sacrifice(launcher, ally):
			return true
	return false

func _highlight_launcher_candidates(launcher: TCGCardInstance) -> void:
	_bc._game_board.highlight_valid_targets([launcher], "attackable")
	for ally: TCGCardInstance in all_creatures(true):
		if ally == launcher or not ally.is_alive():
			continue
		if not TCGMatchManager.is_valid_launch_sacrifice(launcher, ally):
			continue
		if ally.has_intrinsic_keyword(&"LAUNCHABLE"):
			_bc._game_board.highlight_valid_targets([ally], "heal_living")
		else:
			_bc._game_board.highlight_valid_targets([ally], "valid_target")
	_bc._game_board.highlight_valid_targets(
		_bc._game_board.board_state.get_valid_targets(launcher, true), "valid_target")

func _handle_launcher_sacrifice_click(slot: int, front: bool, player_side: bool) -> void:
	var clicked: TCGCardInstance = creature_at(player_side, front, slot)
	var launcher: TCGCardInstance = find_creature_by_net_id(true, _bc._v_attacker_inst)
	if clicked == null or launcher == null:
		return
	if not player_side:
		if clicked in _bc._game_board.board_state.get_valid_targets(launcher, true):
			submit({"type": "attack", "attacker_inst": launcher.net_id,
				"stance": int(_bc._v_stance), "target_inst": clicked.net_id, "direction": _bc.area_direction(clicked)})
		return
	if clicked == launcher or not clicked.is_alive() \
			or not TCGMatchManager.is_valid_launch_sacrifice(launcher, clicked):
		return
	_bc._v_launch_sacrifice_inst = clicked.net_id
	_bc._v_sel = CardBattleController.ViewerSel.LAUNCHER_TARGET
	_bc._game_board.clear_all_highlights()
	_bc._game_board.highlight_valid_targets(
		_bc._game_board.board_state.get_valid_targets(launcher, true), "valid_target")

func _handle_launcher_target_click(slot: int, front: bool, player_side: bool) -> void:
	if player_side:
		return
	var target: TCGCardInstance = creature_at(false, front, slot)
	if target == null:
		return
	submit_launcher(_bc._v_attacker_inst, _bc._v_launch_sacrifice_inst, target.net_id)

func submit_launcher(attacker_inst: int, sacrifice_inst: int, target_inst: int) -> void:
	submit({"type": "launcher", "attacker_inst": attacker_inst,
		"stance": int(_bc._v_stance), "sacrifice_inst": sacrifice_inst,
		"target_inst": target_inst})

func submit_empower_icon(attacker_inst: int, target_inst: int) -> void:
	submit({"type": "empower_icon", "attacker_inst": attacker_inst,
		"stance": int(Constants.Stance.ATTACK), "target_inst": target_inst})

## Paints the selection ring + target highlights for `atk`. Shared by select_attacker and
## apply_snapshot's selection-preservation path so the two cannot drift.
func highlight_attacker_selection(atk: TCGCardInstance) -> void:
	if _bc._game_board == null:
		return
	_bc._game_board.highlight_valid_targets([atk], "selected")
	# A burrowed selection shows the ring alone — painting targets would promise attacks the
	# engine refuses from underground (mirrors the host's _select_attacker).
	if not atk.can_attack():
		return
	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(atk, _bc._v_stance):
		if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").can_command(atk, _bc._game_board.board_state): _bc._game_board.highlight_valid_targets([atk], "has_ability")
		return
	var enemies: Array[TCGCardInstance] = all_creatures(false)
	var valid: Array[TCGCardInstance] = _bc._game_board.board_state.get_valid_targets(atk, true)
	var unavailable: Array[TCGCardInstance] = []
	for enemy: TCGCardInstance in enemies:
		if enemy not in valid:
			unavailable.append(enemy)
	_bc._game_board.highlight_invalid_targets(unavailable)
	_bc._game_board.highlight_valid_targets(valid, "valid_target")
	# HEAL: allies are targets too — green for the living, red for undead the heal would burn
	# (the host's _highlight_attacker_and_targets heal branch).
	if atk.get_element_for_stance(_bc._v_stance) == Constants.ElementType.HEAL:
		for ally: TCGCardInstance in all_creatures(true):
			if ally == atk or ally == null or not ally.is_alive():
				continue
			if ally.is_undead():
				_bc._game_board.highlight_valid_targets([ally], "valid_target")
			else:
				_bc._game_board.highlight_valid_targets([ally], "heal_living")
	if AttackerCapabilities.creature_has_cannibalize_ability(atk):
		for ally: TCGCardInstance in all_creatures(true):
			if AttackerCapabilities.is_cannibalize_target(atk, ally):
				_bc._game_board.highlight_valid_targets([ally], "valid_target")
	if atk.has_intrinsic_keyword(&"RAISE_DEAD"):
		if GraveyardResolver.can_place_conjured_creature(
				_bc._game_board.board_state, true, true, _bc._v_spawn_points):
			_bc._game_board.highlight_graveyard(true, "conjure")
		if GraveyardResolver.can_place_conjured_creature(
				_bc._game_board.board_state, true, false, _bc._v_spawn_points):
			_bc._game_board.highlight_graveyard(false, "conjure")
	if AttackerCapabilities.attacker_has_recycle(atk) \
			and GraveyardResolver.can_receive_recycled_card(_bc._game_board.board_state, true):
		if GraveyardResolver.graveyard_has_recyclable_card(_bc._game_board.board_state, true, false):
			_bc._game_board.highlight_graveyard(true, "conjure")
		if GraveyardResolver.graveyard_has_recyclable_card(_bc._game_board.board_state, false, false):
			_bc._game_board.highlight_graveyard(false, "conjure")
	# No face blocker: light the enemy face even when a protected spawning creature occupies the board.
	if not _bc._game_board.board_state.has_face_blocker(false):
		_bc._game_board.highlight_identity(false, "valid_target")

## Faction-coloured card name for the viewer's local hint lines (the display board has no squares
## resolvable through the local engine, so the name stands alone).
func _display_name(card: TCGCardInstance) -> String:
	if card == null or card.definition == null:
		return "unknown"
	return CombatLogController.fmt_card_reference(str(card.definition.id), CombatLogController.fmt_creature(card.definition.card_name, card.definition.faction))

## The target type of the special this seat is currently aiming, or SINGLE_ENEMY when it is not
## aiming one (a value side_click_fires_special() answers false for, so callers need no second guard).
func aimed_special_target_type() -> Constants.SpecialTarget:
	if _bc._v_sel != CardBattleController.ViewerSel.HAND_SPECIAL \
			or _bc._v_hand_index < 0 or _bc._v_hand_index >= _bc._viewer_hand_cards.size():
		return Constants.SpecialTarget.SINGLE_ENEMY
	return _bc._viewer_hand_cards[_bc._v_hand_index].definition.special_target_type

## Relays a special fired from any square of one side of the board. AoE sends no target (-1) and the
## host iterates the side; ALL_EITHER_SIDE sends any creature standing there, which is how the host
## reads back WHICH side was picked. A whole-side effect on an EMPTY side is left alone — it would do
## nothing, so the aim stays up instead of spending the card — but a SELF_PLAYER buff still fires,
## because it never needed a body.
func submit_side_click_special(side_is_player: bool) -> void:
	var stt: Constants.SpecialTarget = aimed_special_target_type()
	# A SELF_PLAYER buff takes no board target at all, so it relays with -1 and fires on an empty
	# friendly board too — mirroring the host's _fire_side_click_special.
	if side_is_player and SpecialResolver.targets_self_face(stt):
		if _open_special_graveyard_picker_if_needed():
			return
		submit({"type": "special", "hand_index": _bc._v_hand_index, "target_inst": -1})
		return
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
	if CardBattleController.side_click_fires_special(aimed_special_target_type(), side_is_player):
		submit_side_click_special(side_is_player)

func on_board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	# Right-click toggles an own creature's stance from the idle board OR mid-selection, exactly as
	# the host's handler does — the old gate (only the already-selected attacker) swallowed every
	# right-click at the start of a turn. A right-click on a different creature selects it first,
	# then toggles, mirroring the host's hand-off branch.
	if _bc.is_spectator or not _bc._v_your_turn or _bc._v_phase != Constants.TurnPhase.PLAY or not is_player_side:
		return
	# Mid-aim of a hand card the right-click stays swallowed (the host gates the same way).
	if _bc._v_sel != CardBattleController.ViewerSel.NONE \
			and _bc._v_sel != CardBattleController.ViewerSel.ATTACKER \
			and _bc._v_sel != CardBattleController.ViewerSel.LAUNCHER_SACRIFICE:
		return
	var creature: TCGCardInstance = creature_at(true, is_front_row, slot_index)
	if creature == null:
		return
	# The host's right-click gate: a creature out of swings stays locked, EXCEPT a burrowed one —
	# the flip is the only way back out from underground. The host re-validates authoritatively
	# (apply_remote_stance mirrors these same checks).
	if not creature.can_attack() and not creature.can_surface_to_attack():
		return
	if creature.net_id != _bc._v_attacker_inst:
		select_attacker(creature)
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
			if _open_special_graveyard_picker_if_needed():
				return
			submit({"type": "special", "hand_index": _bc._v_hand_index, "target_inst": -1})
		return
	# Clicking the enemy face with an attacker selected is a direct attack.
	if _bc._v_sel not in [CardBattleController.ViewerSel.ATTACKER,
			CardBattleController.ViewerSel.LAUNCHER_SACRIFICE] or p_is_player:
		return
	# Use the same row-aware screen rule the host validates. In particular, a protected spawning
	# back-row Icon is not a blocker and the direct action should be relayed.
	var selected: TCGCardInstance = find_creature_by_net_id(true, _bc._v_attacker_inst)
	if selected != null and _bc._game_board != null and _bc._game_board.board_state != null \
			and _bc._game_board.board_state.has_face_blocker(false):
		_bc._combat_log.add_event("Can't attack player directly while creatures are in play", "warning", "warn")
		return
	submit({"type": "direct", "attacker_inst": _bc._v_attacker_inst})

## LAN guests use the same graveyard modal as the authoritative local seat. The snapshot carries
## stable ids for graveyard cards, and multi-picks relay those ids for host-side atomic validation.
## Returning true even with no eligible source prevents a blind automatic cast.
func _open_special_graveyard_picker_if_needed() -> bool:
	if _bc._v_hand_index < 0 or _bc._v_hand_index >= _bc._viewer_hand_cards.size():
		return false
	var special_id: StringName = _bc._viewer_hand_cards[_bc._v_hand_index].definition.id
	if special_id not in [&"tf_special_regrowth", &"sl_special_necromancy", &"sl_special_grave_robbing"]:
		return false
	if not _bc._graveyard_menus.open_special_pick_menu(_bc._v_hand_index):
		var reason: String = "No GEAR in either graveyard to rob" \
			if special_id == &"sl_special_grave_robbing" \
			else ("No creature in your graveyard to regrow" if special_id == &"tf_special_regrowth" \
			else "No open front-rank slots or Common Minions to raise")
		_bc._combat_log.add_event(reason, "warning", "warn")
	return true

func on_end_phase_pressed() -> void:
	if _bc.is_spectator or not _bc._v_your_turn or _bc._v_phase != Constants.TurnPhase.PLAY:
		return
	# One way to end a turn, with the same guard the host's End Turn has: confirm what is being
	# thrown away, then hand over. Attacks that the relayed end will SPEND (the undefended-face
	# auto-swing) are not in the summary — see unused_turn_summary.
	var unused: String = unused_turn_summary()
	if unused != "":
		_bc._confirm_end_turn(unused, Callable(self, "commit_end_turn"))
		return
	commit_end_turn()

## The relayed turn hand-off. Always `skip_combat`: its host-side application
## (TCGMatchManager.apply_remote_skip_combat) first spends the side's remaining attacks on an
## UNDEFENDED face — the auto-swing the host's own End Turn performs — and then ends the same
## one-phase turn. With no attackers left it degenerates to exactly apply_remote_end_play.
func commit_end_turn() -> void:
	submit({"type": "skip_combat"})

## Viewer mirror of the host's _unused_turn_summary(): combat actions ending the turn would throw
## away, or "" when none remain. Bankable SP and playable cards never prompt. Attackers facing an EMPTY enemy board are not counted when
## they can reach the face — the relayed End Turn spends those on the undefended face rather than
## wasting them (healers abstain from the face, so they still count).
func unused_turn_summary() -> String:
	if _bc._game_board == null or _bc._game_board.board_state == null:
		return ""
	var board: TCGBoardState = _bc._game_board.board_state
	var attacks: int = TurnActionAvailability.combat_action_count(
		board, true, _bc._v_spawn_points)
	# The guest's relayed END spends face-capable attacks whenever the enemy has no blocker, so those
	# attacks are not being thrown away and do not belong in its confirmation sentence.
	if not board.has_face_blocker(false):
		for attacker: TCGCardInstance in get_attackers():
			if AttackerCapabilities.can_attack_face(attacker):
				attacks = maxi(0, attacks - 1)
	if attacks > 0:
		return "%d creature%s can still attack" % [attacks, "" if attacks == 1 else "s"]
	return ""

## True while the turn still has SOMETHING to spend — an attack, an affordable hand card, or the
## host-approved paid draw. The viewer twin of the host's _turn_has_actions_left.
func turn_has_actions_left() -> bool:
	if _bc._game_board == null or _bc._game_board.board_state == null:
		return false
	return TurnActionAvailability.has_actions(
		_bc._game_board.board_state, _bc._viewer_hand_cards, true, _bc._v_spawn_points,
		_bc._v_can_purchase_draw)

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

## Green means this gear's slot is empty; yellow means clicking will replace and discard the old
## piece after confirmation. Uses display-card instances reconstructed from the snapshot, but the
## slot lookup is the same method the authoritative host uses when the relayed action arrives.
func highlight_gear_targets(gear: TCGCardInstance) -> void:
	if gear == null or gear.definition == null:
		return
	var candidates: Array[TCGCardInstance] = all_creatures(true)
	if PotionEffect.is_offensive_poison(gear.definition):
		candidates.append_array(all_creatures(false))
	var empty_slot: Array[TCGCardInstance] = []
	var occupied_slot: Array[TCGCardInstance] = []
	for creature: TCGCardInstance in candidates:
		if creature == null or not creature.can_equip_gear(gear) \
				or not creature.is_targetable_by(true):
			continue
		if creature.get_gear_in_slot_for(gear) == null:
			empty_slot.append(creature)
		else:
			occupied_slot.append(creature)
	_bc._game_board.highlight_valid_targets(empty_slot, "gear_empty")
	_bc._game_board.highlight_valid_targets(occupied_slot, "gear_replace")

func _submit_gear_equip(hand_index: int, target_inst: int) -> void:
	submit({"type": "equip", "hand_index": hand_index, "target_inst": target_inst})

## The guest's own creatures that can still attack this turn (display-board twin of the count the
## host's unused-turn summary makes). Display instances answer can_attack() from the host snapshot.
func get_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for c: TCGCardInstance in all_creatures(true):
		if c != null and c.can_attack():
			result.append(c)
	return result

## The SELECTABLE set — can_act_in_combat(), so a burrowed creature is included and painted as
## selectable exactly as the host's _get_player_attackers paints it (right-click surfaces it).
func get_selectable_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for c: TCGCardInstance in all_creatures(true):
		if c != null and c.can_act_in_combat():
			result.append(c)
	return result

## Relays a single automatic end-of-turn whenever the guest has no legal combat or card action.
## Called after the newest snapshot's hand and board are both rebuilt, and guarded once per turn.
## Returns true if it relayed (the caller then skips re-highlighting).
func maybe_autoend_turn() -> bool:
	if _bc._v_autoend_sent:
		return false
	if _bc._game_board == null or _bc._game_board.board_state == null:
		return false
	if turn_has_actions_left():
		return false
	_bc._v_autoend_sent = true
	commit_end_turn()
	return true

## Finds the display-only board creature carrying the given stable net id (or null), used to
## re-anchor the guest's attacker selection after a snapshot rebuilds the board.
func find_creature_by_net_id(is_player_side: bool, net_id: int) -> TCGCardInstance:
	if net_id == 0:
		return null
	for c: TCGCardInstance in all_creatures(is_player_side):
		if c != null and c.net_id == net_id:
			return c
	return null
