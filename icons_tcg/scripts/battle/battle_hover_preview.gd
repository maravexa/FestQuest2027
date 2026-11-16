## BattleHoverPreview — the hover / preview layer of CardBattleController.
## Drives everything that paints while the mouse merely hovers: the card info preview on board
## slots, the translucent damage tracers (attack, splash, momentum, direct-face), the special /
## gear targeting previews with their stat-coloured "+N" tokens, and the temporary red/green
## square highlights that override (and are restored to) the resting selection highlights.
## All overlays it draws on (_attack_arrows_overlay, _floating_combat_text, _card_preview,
## _game_board) live in CardBattleController's tree; this class only reads state and paints.
class_name BattleHoverPreview
extends RefCounted

var _special_area: Dictionary = {}
var _area_target: TCGCardInstance
var _area_direction := 1
var _bc: CardBattleController

## Caption painted above an enemy square when the selected attacker's swing would HEAL it instead of
## damaging it (a heal-element weapon into a living/mech foe). Amber, half-size, drawn one slot-ish
## above the green "+N" so the two read as one warning rather than two numbers.
const HEAL_ENEMY_WARNING: String = "HEALS ENEMY"
const HEAL_ENEMY_WARNING_COLOR: Color = Color("#FFB300")
## Vertical offset (px, global) of the warning caption above the target square's centre.
const HEAL_ENEMY_WARNING_OFFSET: float = 46.0
## Font-size multiplier for the caption — it is a label, not a damage number.
const HEAL_ENEMY_WARNING_SIZE: float = 0.45

## Creatures whose slot highlight the hover-damage preview overrode (red for damage, green for
## healing) on top of the resting attack-selection highlights. Restored to their base highlight
## when the hover clears so moving between targets doesn't leave stale paint behind.
var _hover_highlight_overrides: Array[TCGCardInstance] = []

func _init(bc: CardBattleController) -> void:
	_bc = bc

func on_slot_hovered(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if _bc.is_viewer:
		var vc: TCGCardInstance = _bc._viewer_creature_at(is_player, is_front_row, slot_index)
		# While aiming a special, draw the same translucent affected-creature tracers as the host,
		# built from the snapshot board state (the local player is always the caster: bottom side).
		if _bc._v_sel == CardBattleController.ViewerSel.HAND_SPECIAL \
				and _bc._v_hand_index >= 0 and _bc._v_hand_index < _bc._viewer_hand_cards.size():
			_update_special_hover_preview(vc, _bc._viewer_hand_cards[_bc._v_hand_index], _bc._game_board.board_state, true)
			return
		# Otherwise a read-only board info preview from the snapshot-built state (no damage tracer).
		if vc != null and _bc._card_preview != null:
			_bc._card_preview.queue_preview(vc, _bc._game_board.get_slot_global_position(slot_index, is_front_row, is_player))
		return
	if _bc.match_manager == null or _bc.match_manager.board_state == null:
		return
	var creature: TCGCardInstance = _bc._get_creature_at(slot_index, is_front_row, is_player)

	# With an attacker selected, hovering a target shows a translucent damage tracer
	# (splash/momentum aware) so the player can preview the hit before committing.
	if _bc.interaction_state == CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED \
			and _bc.selected_attacker != null:
		_update_hover_damage_preview(creature)
		return

	# While aiming a special, hovering shows translucent tracers from the player square to every
	# creature the special would affect (single, splash, or whole-side AoE) — same tracer style as
	# the attack targeting flow.
	if _bc.interaction_state == CardBattleController.InteractionState.PLAY_CHOOSING_TARGET \
			and _bc._selected_card != null \
			and _bc._selected_card.definition.card_class == Constants.CardClass.SPECIAL:
		_update_special_hover_preview(creature, _bc._selected_card, _bc.match_manager.board_state, true)
		return

	# While aiming a gear card, hovering an equip target previews the stat buffs it grants — a green
	# tracer from the player square plus stat-coloured "+N" tokens (offensive poison potions show a
	# poison "-N" instead), mirroring the special-targeting hover.
	if _bc.interaction_state == CardBattleController.InteractionState.PLAY_CHOOSING_TARGET \
			and _bc._selected_card != null \
			and _bc._selected_card.definition.card_class == Constants.CardClass.GEAR:
		_update_gear_hover_preview(creature)
		return

	# Suppress the card info preview during the other active selection states — it
	# would distract from targeting.
	if _bc.interaction_state in [CardBattleController.InteractionState.PLAY_CHOOSING_SLOT,
			CardBattleController.InteractionState.PLAY_CHOOSING_TARGET]:
		return
	if creature != null:
		var slot_pos: Vector2 = _bc._game_board.get_slot_global_position(slot_index, is_front_row, is_player)
		_bc._card_preview.queue_preview(creature, slot_pos)

func on_slot_hover_exited() -> void:
	_special_area.clear()
	_area_target = null
	_bc._card_preview.hide_preview()
	clear_hover_damage_preview()

## Hovering an identity square while an attacker is selected and the board has no defenders previews
## the direct face hit — the same translucent tracer, red square highlight, and floating damage number
## the board-slot hover gives, so a held-up healer / recycler / conjurer reads identically when aimed
## at the player square. No-op unless the opponent face is a legal direct target right now.
func on_identity_hovered_preview(p_is_player: bool) -> void:
	if _bc.is_viewer:
		return
	if _bc.interaction_state != CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED \
			or _bc.selected_attacker == null:
		return
	if _bc.match_manager == null or _bc.match_manager.board_state == null:
		return
	# Only the OPPONENT face can be struck directly, and only while no creature screens it. A
	# spawning back-row creature is protected from targeting but does not count as that screen.
	if p_is_player:
		return
	if _bc.match_manager.board_state.has_face_blocker(false):
		return
	_update_face_hover_damage_preview()

func on_identity_hover_exited_preview() -> void:
	# The end-of-combat arrow preview owns the same channels; clear_hover_damage_preview already
	# no-ops in that state, so this is safe to call unconditionally.
	clear_hover_damage_preview()

## Draws the direct-face hit preview for the currently selected attacker: up to three parallel
## translucent tracers for its remaining combat turns, the full summed damage as a white floating
## number on the face, and the face lit red — mirroring _draw_attack_arrows' face accounting so the
## manual (held-up) route reads like the auto direct-attack preview.
func _update_face_hover_damage_preview() -> void:
	clear_hover_damage_preview()
	if _bc._attack_arrows_overlay == null or _bc.selected_attacker == null:
		return
	var attacker: TCGCardInstance = _bc.selected_attacker
	var attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
	var face_pos: Vector2 = _bc._game_board.get_identity_global_center(false)
	if attacker_pos == Vector2.ZERO or face_pos == Vector2.ZERO:
		return
	var damage: int = attacker.get_effective_attack()
	var element: Constants.ElementType = attacker.get_active_element()
	var attack_type: int = int(attacker.get_active_attack_type())
	# get_display_speed() rather than the raw combat_turns_remaining — see _draw_attack_arrows for
	# why the stored count is a stale estimate until the creature's first swing commits it.
	var turns: int = maxi(attacker.get_display_speed(), 1)
	var arrows: Array[Dictionary] = []
	# Show at most the three shared lanes: centre first, then one on either side. The face number
	# still reports every remaining swing when an unusually fast creature has more than three.
	for lane: int in range(AttackArrowsOverlay.parallel_count(turns)):
		arrows.append({
			"source": attacker, "from_global": attacker_pos, "to_global": face_pos,
			"damage": damage, "element": element, "attack_type": attack_type,
			"offset": AttackArrowsOverlay.parallel_offset(attacker_pos, face_pos, lane),
		})
	_bc._attack_arrows_overlay.set_preview_arrows(arrows)
	_bc._game_board.highlight_identity(false, "valid_target")
	_bc._update_face_damage_preview(face_pos, damage * turns)

## Draws translucent preview tracer(s) from the selected attacker to the hovered
## target — including SPLASH lines onto adjacent creatures and MOMENTUM hops when
## the hit would kill the target. No-op (and clears) if the hovered creature is not
## a valid target for the current attacker.
func _update_hover_damage_preview(target: TCGCardInstance) -> void:
	clear_hover_damage_preview()
	_area_target = target
	_area_direction = _bc.area_direction(target)
	if _bc._attack_arrows_overlay == null or _bc.selected_attacker == null:
		return
	var attacker: TCGCardInstance = _bc.selected_attacker
	if target == null or not target.is_alive():
		return

	# Validate the hovered creature is something this attacker can actually hit.
	var atk_element: Constants.ElementType = attacker.get_active_element()
	var valid_targets: Array[TCGCardInstance] = _bc.match_manager.board_state.get_valid_targets(attacker, true)
	var is_valid: bool = target in valid_targets
	if not is_valid and atk_element == Constants.ElementType.HEAL \
			and target in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").friendly_heal_targets(attacker, _bc.match_manager.board_state):
		# HEAL attackers may target friendly creatures, including themselves (mirrors the click handler).
		is_valid = true
	# AMPLIFY (Tutelage) attackers may "attack" a friendly Icon to empower it — preview the buff
	# tokens (green) instead of a damage number and return early (mirrors the click/highlight handlers).
	if not is_valid and _bc._creature_has_research_ability(attacker) \
			and target != attacker and target.controller_is_player == attacker.controller_is_player \
			and target.definition.card_class == Constants.CardClass.ICON and not target.is_untargetable():
		_preview_research_buff(attacker, target)
		return
	if not is_valid:
		return

	var attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
	var target_pos: Vector2 = _bc._game_board.get_card_global_center(target)
	if attacker_pos == Vector2.ZERO or target_pos == Vector2.ZERO:
		return

	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(attacker):
		var forward_arrows: Array[Dictionary] = []
		for hit: Dictionary in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").forward_preview(_bc.match_manager.board_state, true):
			forward_arrows.append({"source": hit.attacker, "from_global": _bc._game_board.get_card_global_center(hit.attacker), "to_global": _bc._game_board.get_card_global_center(hit.target), "damage": 0, "element": int(hit.outcome.element), "attack_type": int(hit.attacker.get_active_attack_type())})
		_apply_hover_preview(forward_arrows, [], "COMMAND", target_pos)
		return

	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_adjacent_heal(attacker):
		var area_arrows: Array[Dictionary] = []
		var area_hits: Array[Dictionary] = []
		for recipient: TCGCardInstance in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").adjacent_heal_targets(attacker, _bc.match_manager.board_state):
			var outcome: AttackPreview = _bc.match_manager.preview_attack(attacker, recipient)
			var position: Vector2 = _bc._game_board.get_card_global_center(recipient)
			area_arrows.append({"source": attacker, "from_global": attacker_pos, "to_global": position,
				"damage": outcome.damage, "element": Constants.ElementType.HEAL})
			area_hits.append({"creature": recipient, "pos": position, "amount": outcome.damage,
				"is_heal": outcome.is_heal, "element": Constants.ElementType.HEAL})
		_apply_hover_preview(area_arrows, area_hits)
		return
	var preview: AttackPreview = _bc.match_manager.preview_attack(attacker, target)
	var element: Constants.ElementType = preview.element
	# Damage type drives the tracer silhouette (melee bar / dart run / spell wave), matching the
	# committed hit. Heal tracers below deliberately leave it off and keep the classic arrow.
	var attack_type: int = int(attacker.get_active_attack_type())
	var arrows: Array[Dictionary] = []
	# Per-creature hit list, parallel to the tracers: drives the red/green square highlights and
	# the large floating preview numbers. Each: { creature, pos, amount, is_heal }.
	var hits: Array[Dictionary] = []

	# Heals use the green HEAL color and show the capped (over-heal-trimmed) amount;
	# immune hits draw a 0-damage line (the overlay omits the number) so the player
	# still sees "no effect". This also covers ROTBORN transmuting poison into healing.
	if preview.is_heal:
		arrows.append({
			"source": attacker, "from_global": attacker_pos, "to_global": target_pos,
			"damage": preview.dealt, "element": Constants.ElementType.HEAL,
		})
		hits.append({"creature": target, "pos": target_pos, "amount": preview.dealt, "is_heal": true})

		# Warn when a HEAL-element attack restores an enemy's HP instead of dealing damage.

		_apply_hover_preview(arrows, hits, HEAL_ENEMY_WARNING if preview.heals_enemy else "", target_pos)
		return

	# Momentum copies a landed hit straight back; a surviving formed Recruit cancels it.
	var momentum_chain: Array[Dictionary] = []
	if attacker.has_keyword(&"MOMENTUM") and preview.damage > 0:
		var killed_pos: Dictionary = _bc.match_manager.board_state.find_card_position(target)
		momentum_chain = EffectMomentum.preview_chain(
			attacker, target, preview.damage, _bc.match_manager.board_state, killed_pos, not preview.kills
		)

	# Show the primary post-resistance punch, even when the target has fewer HP.
	var primary_damage: int = preview.damage
	arrows.append({
		"source": attacker, "from_global": attacker_pos, "to_global": target_pos,
		"damage": primary_damage, "element": element, "attack_type": attack_type,
	})
	hits.append({"creature": target, "pos": target_pos, "amount": primary_damage, "is_heal": false, "element": element})

	# SPLASH preview — floor(full damage/2) onto each creature adjacent to the target, then that
	# creature's OWN resistance chain, mirroring _resolve_splash_damage: splash is a real hit of the
	# attack's element, so a fire-resistant or undead neighbour previews the reduced number it will
	# actually take (0 when it is outright immune).
	var full_dmg: int = preview.damage
	if preload("res://icons_tcg/scripts/effects/area_geometry.gd").pattern(attacker) > 0 and full_dmg > 0:
		var shape: int = preload("res://icons_tcg/scripts/effects/area_geometry.gd").pattern(attacker)
		var splash_damage: int = int(full_dmg * float(attacker.get_keyword_pct(&"SPLASH")) / 100.0) if shape == 1 else full_dmg
		if splash_damage > 0:
			var splash_melee: bool = attacker.get_active_attack_type() == Constants.AttackType.MELEE
			for entry: Dictionary in preload("res://icons_tcg/scripts/effects/area_geometry.gd").attack_entries(_bc.match_manager.board_state, attacker, target, _bc.area_direction(target)):
				var adj: TCGCardInstance = entry.creature
				if adj == target: continue
				var raw := maxi(0, splash_damage - int(entry.distance) * attacker.get_active_ability().sweep_decay) if shape == 2 and attacker.get_active_ability() != null else splash_damage
				var adj_pos: Vector2 = _bc._game_board.get_card_global_center(adj)
				if adj_pos == Vector2.ZERO:
					continue
				var adj_resolved: Dictionary = adj.resolve_incoming_damage(element, raw, splash_melee, attacker.get_active_attack_type())
				var adj_immune: bool = bool(adj_resolved.get("immune", false)) or int(adj_resolved.get("heal", 0)) > 0
				var adj_damage: int = 0 if adj_immune else int(adj_resolved.get("damage", 0))
				arrows.append({
					"source": attacker, "from_global": attacker_pos if shape == 3 else target_pos, "to_global": adj_pos,
					"damage": adj_damage, "element": element, "attack_type": attack_type,
				})
				hits.append({"creature": adj, "pos": adj_pos, "amount": adj_damage, "is_heal": false, "element": element})

	# MOMENTUM preview — draw the chain hops resolved above.
	var hop_from: Vector2 = target_pos
	for hop: Dictionary in momentum_chain:
		var hop_target: TCGCardInstance = hop.get("target")
		if hop_target == null:
			continue
		var hop_to: Vector2 = _bc._game_board.get_card_global_center(hop_target)
		if hop_to == Vector2.ZERO:
			continue
		var hop_damage: int = hop.get("damage", 0)
		arrows.append({
			"source": attacker, "from_global": target_pos if hop.get("possible", false) else hop_from, "to_global": hop_to,
			"damage": hop_damage, "element": element, "attack_type": attack_type,
		})
		hits.append({"creature": hop_target, "pos": hop_to, "amount": hop_damage, "is_heal": false, "element": element})
		hop_from = hop_to

	# PARRY/counterattack and PIP_MELEE are the reverse half of the same exchange. Draw them before
	# commit so the player can see that this target can hurt or mark the attacker in return. They run
	# beside the outgoing tracer rather than directly over it, matching the resolved parry animation.
	var return_direction: Vector2 = (attacker_pos - target_pos).normalized()
	var return_perpendicular: Vector2 = Vector2(-return_direction.y, return_direction.x)
	for component_index: int in range(preview.return_components.size()):
		var component: Dictionary = preview.return_components[component_index]
		arrows.append({
			"source": target, "from_global": target_pos, "to_global": attacker_pos,
			"damage": component["damage"], "element": component["element"],
			"attack_type": component["attack_type"],
			"offset": return_perpendicular * (20.0 + 16.0 * component_index),
		})
		hits.append({
			"creature": attacker, "pos": attacker_pos, "amount": component["damage"],
			"is_heal": false, "element": component["element"], "chance": component["chance"],
			"label_offset": Vector2(0.0, -24.0 * component_index),
		})
	if preview.return_pip_count > 0 and preview.return_pip_element >= 0 and preview.return_pip_chance > 0:
		arrows.append({
			"source": target, "from_global": target_pos, "to_global": attacker_pos,
			"damage": 0, "element": preview.return_pip_element,
			"attack_type": preview.return_pip_attack_type,
			"offset": return_perpendicular * (20.0 + 16.0 * preview.return_components.size()),
		})

	_apply_hover_preview(arrows, hits, "", target_pos)

## Pushes the computed hover preview to the overlays: translucent tracers, plus a red (damage) or
## green (healing) square highlight and a large element-/heal-coloured floating number on every
## affected creature. The square highlights override the resting attack-selection highlights and
## are recorded so clear_hover_damage_preview can restore them when the hover moves or ends.
## `warning` (optional) is a caption drawn above `warning_pos` in amber, on top of the per-creature
## numbers — today only the "HEALS ENEMY" heal-staff warning uses it.
func _apply_hover_preview(arrows: Array[Dictionary], hits: Array[Dictionary], warning: String = "", warning_pos: Vector2 = Vector2.ZERO) -> void:
	_bc._attack_arrows_overlay.set_preview_arrows(arrows)
	var number_entries: Array[Dictionary] = []
	for hit: Dictionary in hits:
		var creature: TCGCardInstance = hit["creature"]
		if creature == null:
			continue
		var is_heal: bool = hit["is_heal"]
		# Square highlight: green whenever the net result is healing (HEAL element on the living,
		# ROTBORN poison transmute, or any future damage→heal interaction), red whenever damage is
		# being applied — even when resistances/shields trim it to 0.
		_bc._game_board.highlight_valid_targets([creature], "heal_living" if is_heal else "valid_target")
		_hover_highlight_overrides.append(creature)
		# SIMPLE board cards additionally flash the exact segments the hit would take. Damage spends
		# shield before HP, so the landed amount is split the same way the engine will split it — the
		# player sees "two shield and one health", not just a number to subtract themselves.
		if not is_heal:
			_set_segment_preview(creature, int(hit["amount"]))
		# Floating number — green "+N" for healing, the element's combat-text colour for damage.
		# Mirrors the real damage/heal numbers so a hover reads exactly like the committed hit.
		var amount: int = hit["amount"]
		if amount > 0:
			if is_heal:
				number_entries.append({"global_pos": hit["pos"], "text": "+%d" % amount, "color": Color("#44FF44")})
			else:
				var hit_element: Constants.ElementType = hit["element"]
				var chance: int = int(hit.get("chance", 100))
				var damage_text: String = "-%d" % amount
				if chance > 0 and chance < 100:
					damage_text += " (%d%%)" % chance
				number_entries.append({"global_pos": hit["pos"] + hit.get("label_offset", Vector2.ZERO), "text": damage_text,
					"color": CombatTextPalette.floating_text_color(hit_element)})
	if warning != "":
		number_entries.append({
			"global_pos": warning_pos - Vector2(0.0, HEAL_ENEMY_WARNING_OFFSET),
			"text": warning,
			"color": HEAL_ENEMY_WARNING_COLOR,
			"size_multiplier": HEAL_ENEMY_WARNING_SIZE,
		})
	if _bc._floating_combat_text != null:
		_bc._floating_combat_text.set_preview_text(number_entries)

func clear_hover_damage_preview() -> void:
	_special_area.clear()
	_area_target = null
	# During the end-of-combat arrow preview there is no per-creature hover preview active, but the
	# summed face-damage number lives in the same preview-text channel. Hover-exit fires constantly as
	# the mouse crosses slots, so bail out here rather than wipe that number every time the mouse moves.
	if _bc.interaction_state == CardBattleController.InteractionState.COMBAT_ARROW_PREVIEW:
		return
	if _bc._attack_arrows_overlay != null:
		_bc._attack_arrows_overlay.clear_preview_arrows()
	if _bc._floating_combat_text != null:
		_bc._floating_combat_text.clear_preview_text()
	_restore_hover_highlight_overrides()

## Restores every slot the hover preview recolored back to its resting attack-selection
## highlight. Only meaningful while an attacker is selected (the only state that paints hover
## previews); in any other state the next transition rebuilds highlights from scratch, so we
## simply drop the bookkeeping.
func _restore_hover_highlight_overrides() -> void:
	if _hover_highlight_overrides.is_empty():
		return
	# Resting highlight to fall back to, per the state that painted the override. Attacker selection
	# and special targeting each have their own base; in any other state the next transition rebuilds
	# highlights wholesale, so an empty map (→ "none") is fine.
	var base_map: Dictionary = {}
	if _bc.match_manager != null and _bc.match_manager.board_state != null:
		if _bc.selected_attacker != null \
				and _bc.interaction_state == CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED:
			base_map = _base_attack_highlight_map(_bc.selected_attacker)
		elif _bc.interaction_state == CardBattleController.InteractionState.PLAY_CHOOSING_TARGET \
				and _bc._selected_card != null \
				and _bc._selected_card.definition.card_class == Constants.CardClass.SPECIAL:
			base_map = _base_special_highlight_map(_bc._selected_card.definition)
	for creature: TCGCardInstance in _hover_highlight_overrides:
		if creature == null:
			continue
		var base_highlight: String = String(base_map.get(creature, "none"))
		if base_highlight == "invalid_target":
			_bc._game_board.highlight_invalid_targets([creature])
		else:
			_bc._game_board.highlight_valid_targets([creature], base_highlight)
		_set_segment_preview(creature, 0)
	_hover_highlight_overrides.clear()


## Paints (or clears, at amount 0) the per-segment damage flash on `creature`'s square. Splitting
## shield-then-HP here rather than inside CardSlot keeps the slot a renderer: it is handed the two
## numbers and only has to flash them.
func _set_segment_preview(creature: TCGCardInstance, amount: int) -> void:
	if _bc._game_board == null:
		return
	var slot_info: Dictionary = _bc._game_board.get_slot_for_card(creature)
	if slot_info.is_empty():
		return
	var slots: Array[CardSlot] = slot_info["slots"]
	var idx: int = slot_info["index"]
	if idx < 0 or idx >= slots.size():
		return
	var shield_loss: int = mini(maxi(amount, 0), creature.current_shield)
	slots[idx].set_damage_preview(shield_loss, maxi(amount, 0) - shield_loss)

## Resting highlight type each creature carries while `card_def` (a special) is being aimed,
## mirroring _highlight_special_targets_by_type (enemy foes red, ally/heal/buff friendlies green,
## AoE hits the whole side, single/splash drop untargetables) WITHOUT touching face squares — so the
## special hover preview can restore a creature's base colour when the hover moves or clears.
func _base_special_highlight_map(card_def: CardDefinition) -> Dictionary:
	var map: Dictionary = {}
	var tt: Constants.SpecialTarget = card_def.special_target_type
	var aoe: bool = SpecialResolver.is_aoe(tt)
	if SpecialResolver.highlights_enemy_creatures(tt):
		var foes: Array[TCGCardInstance] = _bc.match_manager.board_state.get_all_creatures(false)
		for c: TCGCardInstance in (foes if aoe else _bc._targetable(foes)):
			map[c] = "valid_target"
	if SpecialResolver.highlights_ally_creatures(tt):
		var allies: Array[TCGCardInstance] = _bc.match_manager.board_state.get_all_creatures(true)
		for c: TCGCardInstance in (allies if aoe else _bc._targetable(allies)):
			map[c] = "heal_living"
	return map

## Computes the resting highlight type each creature should carry while `attacker` is selected,
## mirroring _highlight_attacker_and_targets (selected attacker, valid targets, HEAL allies, other
## attackers) WITHOUT its combat-log/graveyard side effects — so the hover preview can restore a
## creature's base colour cheaply on every hover move. Creatures absent from the map are unpainted.
func _base_attack_highlight_map(attacker: TCGCardInstance) -> Dictionary:
	var map: Dictionary = {}
	map[attacker] = "selected"
	var atk_element: Constants.ElementType = attacker.get_active_element()
	var valid_targets: Array[TCGCardInstance] = _bc.match_manager.board_state.get_valid_targets(attacker, true)
	for enemy: TCGCardInstance in _bc.match_manager.board_state.get_all_creatures(false):
		if enemy not in valid_targets:
			map[enemy] = "invalid_target"
	for target: TCGCardInstance in valid_targets:
		if atk_element == Constants.ElementType.HEAL and not target.is_undead():
			map[target] = "heal_living"
		else:
			map[target] = "valid_target"
	# HEAL element also paints friendly creatures (green for the living, red for undead).
	if atk_element == Constants.ElementType.HEAL:
		for ally: TCGCardInstance in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").friendly_heal_targets(attacker, _bc.match_manager.board_state):
			if ally == attacker or not ally.is_alive():
				continue
			map[ally] = "valid_target" if ally.is_undead() else "heal_living"
	# Other ready attackers keep their selectable paint (yellow plain / light-blue ability) — applied
	# last so it wins over any heal-ally paint, exactly as the final loop in _highlight_attacker_and_targets.
	for other: TCGCardInstance in _bc._get_player_attackers():
		if other != attacker:
			map[other] = _bc._attacker_highlight_type(other)
	return map

## Draws translucent preview tracer(s) from the caster's identity square to every creature (or
## face) the selected special would affect — single target, splash spread, or whole-side AoE.
## Shared by single-player / host (live match board) and the multiplayer client (snapshot board);
## the caller passes the board state and which side is casting. Tracers originate from the player
## square exactly like the committed special-damage arrows do.
func _update_special_hover_preview(hovered: TCGCardInstance, card: TCGCardInstance,
		board_state: TCGBoardState, caster_is_player: bool) -> void:
	clear_hover_damage_preview()
	_special_area = {"target": hovered, "card": card, "board": board_state, "side": caster_is_player, "direction": _bc.area_direction(hovered)}
	if _bc._attack_arrows_overlay == null or card == null or board_state == null:
		return
	var entries: Array[Dictionary] = SpecialResolver.get_targeting_preview(
		card.definition, hovered, board_state, caster_is_player, _bc.area_direction(hovered))
	if entries.is_empty():
		return
	var origin: Vector2 = _bc._game_board.get_identity_global_center(caster_is_player)
	if origin == Vector2.ZERO:
		return
	var default_element: Constants.ElementType = _special_preview_element(card)
	# Damage type driving each tracer's silhouette. Heal / buff tracers stay on the classic arrow
	# (-1), so only the damaging entries pick up the special's melee-bar / dart-run / spell-wave look.
	var default_attack_type: int = _special_preview_attack_type(card)

	# Per-creature damage/heal outcome (host / single-player only — a live match manager is needed to
	# resolve the square-highlight restoration). Lets each affected creature get a green (heal) or
	# element-coloured (damage) tracer, a red/green square, and a floating number — the same treatment
	# the creature-attack hover uses. Viewers keep the simpler single-colour tracers below.
	var preview_by_creature: Dictionary = {}
	if not _bc.is_viewer:
		for p: Dictionary in SpecialResolver.get_special_preview(card.definition, hovered, board_state, caster_is_player, _bc.area_direction(hovered)):
			if not p.get("face", false) and p.has("creature"):
				preview_by_creature[p["creature"]] = p

	var arrows: Array[Dictionary] = []
	var number_entries: Array[Dictionary] = []
	for entry: Dictionary in entries:
		var to_pos: Vector2
		var tracer_element: Constants.ElementType = default_element
		var tracer_type: int = -1 if default_element == Constants.ElementType.HEAL else default_attack_type
		if entry.get("face", false):
			to_pos = _bc._game_board.get_identity_global_center(bool(entry["is_player"]))
			if to_pos == Vector2.ZERO:
				continue
		else:
			var creature: TCGCardInstance = entry["creature"] as TCGCardInstance
			to_pos = _bc._game_board.get_card_global_center(creature)
			if to_pos == Vector2.ZERO:
				continue
			if preview_by_creature.has(creature):
				var hit: Dictionary = preview_by_creature[creature]
				if hit.get("is_buff", false):
					# Buff special: green tracer (default_element is already HEAL for ally buffs) and a
					# green square, with one stat-coloured "+N" token per buffed stat (multiple tokens
					# for multi-stat buffs like Iron Chef / War Drums). Untracked stats show no token.
					_bc._game_board.highlight_valid_targets([creature], "heal_living")
					_hover_highlight_overrides.append(creature)
					tracer_type = -1
					var buff_segments: Array[Dictionary] = _buff_preview_segments(hit["buffs"])
					if not buff_segments.is_empty():
						number_entries.append({"global_pos": to_pos, "segments": buff_segments})
				else:
					var is_heal: bool = hit["is_heal"]
					var hit_element: Constants.ElementType = hit.get("element", default_element)
					tracer_element = Constants.ElementType.HEAL if is_heal else hit_element
					tracer_type = -1 if is_heal else default_attack_type
					# Square highlight: green for healing (incl. ROTBORN transmute), red for damage. Tracked
					# in _hover_highlight_overrides and restored to the selection-time paint on hover clear.
					_bc._game_board.highlight_valid_targets([creature], "heal_living" if is_heal else "valid_target")
					_hover_highlight_overrides.append(creature)
					var amount: int = hit["amount"]
					# Same segment flash the creature-attack hover paints: a SPECIAL that deals damage
					# has to show which shield and health cells it takes, or Simple board cards go dark
					# for exactly the effects that are hardest to read off a number.
					if not is_heal:
						_set_segment_preview(creature, amount)
					if amount > 0:
						if is_heal:
							number_entries.append({"global_pos": to_pos, "text": "+%d" % amount, "color": Color("#44FF44")})
						else:
							number_entries.append({"global_pos": to_pos, "text": ("-%d/%d upkeep" % [int(hit.upkeep_damage[0]), int(hit.upkeep_damage[1])]) if hit.get("delayed", false) else "-%d" % amount, "color": CombatTextPalette.floating_text_color(hit_element)})
					elif int(hit.get("stacks", 0)) > 0:
						# Stacks-only special (Blight Spores): there is no damage number to show, so
						# preview the element stacks it applies instead, in that element's colour.
						# Named by the element itself ("+1 Poison") rather than the generic "pip"
						# wording — the pip count is already the number, and the element is the part
						# the player needs to read off the tracer.
						number_entries.append({
							"global_pos": to_pos,
							"text": "+%d %s" % [int(hit["stacks"]), Constants.ElementType.keys()[hit_element].capitalize()],
							"color": CombatTextPalette.floating_text_color(hit_element),
						})
		arrows.append({"source": card, "from_global": origin, "to_global": to_pos, "damage": int(preview_by_creature.get(entry.get("creature"),{}).get("amount",0)),
			"element": tracer_element, "attack_type": tracer_type})
	if card.definition.id == &"tf_special_forest_stampede":
		for hit: Dictionary in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").forward_preview(board_state, caster_is_player, true):
			arrows.append({"source": hit.attacker, "from_global": _bc._game_board.get_card_global_center(hit.attacker), "to_global": _bc._game_board.get_card_global_center(hit.target), "damage": 0, "element": int(hit.outcome.element), "attack_type": int(hit.attacker.get_active_attack_type())})
	if not arrows.is_empty():
		_bc._attack_arrows_overlay.set_preview_arrows(arrows)
	if _bc._floating_combat_text != null and not number_entries.is_empty():
		_bc._floating_combat_text.set_preview_text(number_entries)

## Tracer color for a special preview: beneficial (ally / self) specials read green (HEAL); all
## others use the special's own attack element so the preview matches the committed damage arrow.
func _special_preview_element(card: TCGCardInstance) -> Constants.ElementType:
	var tt: Constants.SpecialTarget = card.definition.special_target_type
	if tt in [Constants.SpecialTarget.ALL_ALLIES, Constants.SpecialTarget.SINGLE_ALLY,
			Constants.SpecialTarget.SPLASH_ALLY, Constants.SpecialTarget.SELF_PLAYER]:
		return Constants.ElementType.HEAL
	# A SPECIAL card's element lives on its special_ability — NOT attack_ability — so reading it
	# via get_active_element() (which resolves through attack/defense abilities) always fell back
	# to PHYSICAL/tan. Read the special's own ability element so the tracer matches the card data.
	var special_ability: CardAbility = card.definition.get_special_ability()
	if special_ability != null:
		return special_ability.element
	return Constants.ElementType.PHYSICAL

## Damage type for a special preview's tracer silhouette, read off the card's own `special_ability`
## for the same reason the element is (`attack_ability` is null on a SPECIAL, so get_active_attack_type()
## would report MELEE and draw every spell as a bar). A special with no ability at all reads as SPELL.
## Mirrors BattleResultsPresenter._tracer_attack_type so the preview matches the committed tracer.
func _special_preview_attack_type(card: TCGCardInstance) -> int:
	var special_ability: CardAbility = card.definition.get_special_ability()
	return int(special_ability.attack_type) if special_ability != null else int(Constants.AttackType.SPELL)

## Previews what equipping the selected gear onto the hovered creature would grant: a tracer from the
## player's identity square plus stat-coloured "+N" tokens (HP green, DMG red, SHD blue, SPD purple,
## anything else white) for every stat the gear boosts — several tokens at once for multi-stat gear.
## A healing consumable (e.g. Hearty Mead) shows a green "+N" heal; an offensive poison potion shows
## a poison "-N" on the enemy it's thrown at; REGENERATE gear shows a green per-turn "+N/turn" (it
## never expires, so there is no total to promise). No-op (and clears) when the hovered square isn't a
## legal equip target. Host / single-player only (the hover dispatch already excludes viewers).
func _update_gear_hover_preview(creature: TCGCardInstance) -> void:
	clear_hover_damage_preview()
	if _bc._attack_arrows_overlay == null or _bc._selected_card == null or creature == null:
		return
	# can_equip_gear validates the authored slot — mirrors _highlight_equip_targets.
	if not creature.is_alive() or not creature.can_equip_gear(_bc._selected_card) \
			or not creature.is_targetable_by(true):
		return
	var gear_def: CardDefinition = _bc._selected_card.definition
	var ga: CardAbility = gear_def.get_gear_ability()
	# The potion's recurring effect, if any — the same dict the engine applies each turn, so the
	# preview promises exactly what apply_consumable_upkeep() will deliver.
	var per_turn: Dictionary = PotionEffect.per_turn_effect(gear_def)
	var is_poison_potion: bool = PotionEffect.is_offensive_poison(gear_def)
	# Gear equips onto the player's own creatures; only an offensive poison potion may target an enemy
	# (mirrors _highlight_equip_targets / the equip click handler).
	if not creature.controller_is_player and not is_poison_potion:
		return

	var origin: Vector2 = _bc._game_board.get_identity_global_center(true)
	var to_pos: Vector2 = _bc._game_board.get_card_global_center(creature)
	if origin == Vector2.ZERO or to_pos == Vector2.ZERO:
		return

	var tracer_element: Constants.ElementType = Constants.ElementType.HEAL
	var segments: Array[Dictionary] = []
	# Per-turn potion effects show the TOTAL the potion will deliver over its whole duration, so the
	# preview number matches what the player ends up with rather than a single tick.
	var procs: int = Constants.POTION_DURATION_TURNS
	if is_poison_potion:
		# Offensive consumable: poison-coloured "-N" for the stacks it will apply to the target.
		tracer_element = Constants.ElementType.POISON
		var stacks: int = int(per_turn.get("amount", 0)) * procs
		if stacks > 0:
			segments.append({"text": "-%d" % stacks, "color": CombatTextPalette.floating_text_color(Constants.ElementType.POISON)})
	else:
		# Stat buffs come straight off the gear's Stats section (+ any gear-ability health_modifier).
		var buff_list: Array = _gear_buff_list(gear_def)
		# A spell-damage potion grants its damage_modifier only while the holder attacks with the
		# SPELL type — mirror that gate (see TCGCardInstance.get_effective_attack) so the preview
		# only promises the +N when the target is actually a spell attacker in its active stance.
		if ga != null and ga.attack_type == Constants.AttackType.SPELL and ga.damage_modifier > 0 \
				and creature.get_active_attack_type() == Constants.AttackType.SPELL:
			buff_list.append({"stat": "attack", "amount": ga.damage_modifier})
		segments = _buff_preview_segments(buff_list)
		# A healing potion (plain HEAL or MAX_HEAL) delivers its amount every turn — show the total.
		# Run it through the same Living-type matrix the engine uses so an undead target is promised
		# the damage it will actually take, not a heal it will never get.
		var heal_kind: StringName = per_turn.get("kind", &"")
		if heal_kind == PotionEffect.KIND_HEAL or heal_kind == PotionEffect.KIND_MAX_HEAL:
			var heal_amt: int = int(per_turn["amount"]) * procs
			if heal_kind == PotionEffect.KIND_MAX_HEAL and creature.has_keyword(&"DOUBLE_HEALING"):
				heal_amt *= Constants.CHEF_MASTERY_HEAL_MULT
			var effective_heal: int = HealResolver.resolve_heal(heal_amt, creature.get_effective_living_type())
			if effective_heal > 0:
				segments.append({"text": "+%d" % effective_heal, "color": Color("#44FF44")})
			elif effective_heal < 0:
				segments.append({"text": "-%d" % -effective_heal, "color": Color("#000000")})
		# REGENERATE gear (Misha's Amulet, Efficiency Engine, Branded Apron) heals every turn for as
		# long as it stays equipped, so unlike a potion there is no finite total to promise — the
		# token is per-turn. Gated on can_heal() exactly as the upkeep tick is, so hovering it over an
		# undead creature promises nothing rather than a heal it will never receive.
		var regen: int = TCGUpkeepResolver.gear_regen_per_turn(gear_def)
		if regen > 0 and creature.can_heal():
			segments.append({"text": "+%d/turn" % regen, "color": Color("#44FF44")})

	var arrows: Array[Dictionary] = [
		{"source": ga, "from_global": origin, "to_global": to_pos, "damage": 0, "element": tracer_element}]
	_bc._attack_arrows_overlay.set_preview_arrows(arrows)
	if _bc._floating_combat_text != null and not segments.is_empty():
		var number_entries: Array[Dictionary] = [{"global_pos": to_pos, "segments": segments}]
		_bc._floating_combat_text.set_preview_text(number_entries)

## The stat buffs a gear card grants its holder, drawn from the gear's Stats section plus any
## health_modifier on its gear ability (the same sources _apply_gear_stat_bonuses uses). Each entry
## is { stat, amount } for _buff_preview_segments; only non-zero stats are listed.
func _gear_buff_list(gear_def: CardDefinition) -> Array:
	var list: Array = []
	if gear_def.attack != 0:
		list.append({"stat": "attack", "amount": gear_def.attack})
	if gear_def.defense != 0:
		list.append({"stat": "defense", "amount": gear_def.defense})
	if gear_def.speed != 0:
		list.append({"stat": "speed", "amount": gear_def.speed})
	var hp_gain: int = gear_def.hp
	var ga: CardAbility = gear_def.get_gear_ability()
	if ga != null and ga.health_modifier != 0:
		hp_gain += ga.health_modifier
	if hp_gain != 0:
		list.append({"stat": "hp", "amount": hp_gain})
	return list

## The permanent stat grant a AMPLIFY (Tutelage) Scholar's attack ability bestows on the Icon it
## empowers — each entry { stat, amount } for _buff_preview_segments; only non-zero stats listed.
## Mirrors TCGMatchManager._resolve_research_attack so the hover preview matches the committed result.
func _research_buff_list(ability: CardAbility) -> Array:
	var list: Array = []
	if ability == null:
		return list
	if ability.damage_modifier > 0:
		list.append({"stat": "attack", "amount": ability.damage_modifier})
	if ability.shield_modifier > 0:
		list.append({"stat": "defense", "amount": ability.shield_modifier})
	if ability.speed_modifier > 0:
		list.append({"stat": "speed", "amount": ability.speed_modifier})
	if ability.health_modifier > 0:
		list.append({"stat": "hp", "amount": ability.health_modifier})
	return list

## Hover preview for a AMPLIFY "attack" on a friendly Icon: green tracer + green square + the
## stat-coloured "+N" grant tokens (reusing _buff_preview_segments), matching the committed result.
func _preview_research_buff(attacker: TCGCardInstance, target: TCGCardInstance) -> void:
	var attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
	var target_pos: Vector2 = _bc._game_board.get_card_global_center(target)
	if attacker_pos == Vector2.ZERO or target_pos == Vector2.ZERO:
		return
	_bc._attack_arrows_overlay.set_preview_arrows([{
		"source": attacker, "from_global": attacker_pos, "to_global": target_pos,
		"damage": 1, "element": Constants.ElementType.HEAL,
	}])
	_bc._game_board.highlight_valid_targets([target], "heal_living")
	_hover_highlight_overrides.append(target)
	var segments: Array[Dictionary] = _buff_preview_segments(_research_buff_list(attacker.definition.attack_ability))
	if _bc._floating_combat_text != null and not segments.is_empty():
		_bc._floating_combat_text.set_preview_text([{"global_pos": target_pos, "segments": segments}])

## Builds the stat-coloured "+N" tokens for a buff hover preview. `buffs` is the SPECIAL_PREVIEW /
## gear stat list (each { stat, amount, is_percent? }); a special/gear that buffs several stats at
## once yields several tokens, drawn side by side by FloatingCombatText. Non-positive amounts are
## skipped. Returns [] when nothing previewable remains (caller then shows no number).
func _buff_preview_segments(buffs: Array) -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	for b: Dictionary in buffs:
		var amount: int = int(b["amount"])
		if amount <= 0:
			continue
		var token: String = ("+%d%%" % amount) if b.get("is_percent", false) else ("+%d" % amount)
		segments.append({"text": token, "color": _buff_stat_color(String(b["stat"]))})
	return segments

## Colour for a buff-preview "+N" token, by the stat being buffed (matching the board stat bar:
## HP green, DMG red, SHD blue, SPD purple). Anything else — dodge chance, resistances, etc. — is
## white. Mirrors the stat names passed to TCGCardInstance.apply_buff().
func _buff_stat_color(stat: String) -> Color:
	match stat:
		"attack":
			return Constants.STAT_COLORS.dmg
		"defense", "shield":
			return Constants.STAT_COLORS.shd
		"hp":
			return Constants.STAT_COLORS.hp
		"speed":
			return Constants.STAT_COLORS.spd
		_:
			return Color.WHITE

func update_area_direction() -> void:
	if not _special_area.is_empty() and _special_area.target != null and _special_area.card != null:
		var ability: CardAbility = _special_area.card.definition.get_special_ability()
		if ability != null and ability.damage_pattern == 2 and _bc.area_direction(_special_area.target) != int(_special_area.direction):
			_update_special_hover_preview(_special_area.target, _special_area.card, _special_area.board, _special_area.side)

	if _area_target == null or not _area_target.is_alive() or _bc.selected_attacker == null: return
	if _bc.interaction_state != CardBattleController.InteractionState.COMBAT_ATTACKER_SELECTED: return
	var direction := _bc.area_direction(_area_target)
	if direction != _area_direction: _update_hover_damage_preview(_area_target)
