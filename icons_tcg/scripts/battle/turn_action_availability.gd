## TurnActionAvailability -- one side's remaining PLAY-phase choices.
##
## Shared by the authoritative/local battle controller and the LAN viewer so auto-end cannot
## disagree between Quickplay, Campaign, and Multiplayer. An action means a combat action that can
## presently be directed somewhere, or an affordable hand card with a legal destination.
class_name TurnActionAvailability
extends RefCounted


static func has_actions(board_state: TCGBoardState, hand: Array,
		side: bool, spawn_points: int, paid_draw_available: bool = false) -> bool:
	return combat_action_count(board_state, side, spawn_points) > 0 \
		or playable_card_count(board_state, hand, side, spawn_points) > 0 \
		or restless_bones_count(board_state, side, spawn_points) > 0 \
		or paid_draw_available


static func restless_bones_count(
	board_state: TCGBoardState, side: bool, spawn_points: int
) -> int:
	return GraveyardResolver.restless_bones_candidates(board_state, side, spawn_points).size()


static func combat_action_count(board_state: TCGBoardState, side: bool,
		spawn_points: int = 0) -> int:
	if board_state == null:
		return 0
	var count: int = 0
	var enemies: Array[TCGCardInstance] = board_state.get_all_creatures(not side)
	var face_blocked: bool = board_state.has_face_blocker(not side)
	for creature: TCGCardInstance in board_state.get_all_creatures(side):
		if creature == null or not creature.is_alive() or not creature.can_act_in_combat():
			continue
		# A legal creature target is a real swing. A surfaceable burrower counts too when an
		# exposed enemy exists: changing stance is precisely how it reaches that swing.
		if creature.can_attack() and not board_state.get_valid_targets(creature, side).is_empty():
			count += 1
			continue
		if creature.can_surface_to_attack() and _has_targetable_enemy(enemies, side):
			count += 1
			continue
		# A spawning back-row creature is protected but does not screen its player. The shared
		# row-aware blocker query keeps local, AI, and LAN turn assistance on the same rule.
		if not face_blocked and _can_damage_face_in_either_stance(creature):
			count += 1
			continue
		if _has_nondamage_action(creature, board_state, side, spawn_points):
			count += 1
	return count


static func playable_card_count(board_state: TCGBoardState, hand: Array,
		side: bool, spawn_points: int) -> int:
	if board_state == null:
		return 0
	var count: int = 0
	for card: TCGCardInstance in hand:
		if card == null or card.definition == null \
				or board_state.spawn_cost_for(card, side) > spawn_points:
			continue
		if _card_has_destination(card, board_state, side):
			count += 1
	return count


static func _card_has_destination(card: TCGCardInstance, board_state: TCGBoardState,
		side: bool) -> bool:
	match card.definition.card_class:
		Constants.CardClass.ICON:
			return board_state.get_first_empty_slot(side, Constants.BoardRow.BACK) >= 0
		Constants.CardClass.MINION:
			return board_state.get_first_empty_slot(side, Constants.BoardRow.FRONT) >= 0
		Constants.CardClass.GEAR:
			return _gear_has_target(card, board_state, side)
		Constants.CardClass.SPECIAL:
			return _special_has_target(SpecialResolver.get_target_type(card.definition), board_state, side)
	return false


static func _gear_has_target(gear: TCGCardInstance, board_state: TCGBoardState, side: bool) -> bool:
	var candidates: Array[TCGCardInstance] = board_state.get_all_creatures(side)
	if PotionEffect.is_offensive_poison(gear.definition):
		candidates.append_array(board_state.get_all_creatures(not side))
	for target: TCGCardInstance in candidates:
		if target == null or not target.is_alive() or not target.is_targetable_by(side):
			continue
		if not target.can_equip_gear(gear):
			continue
		# Occupied slots remain legal destinations: the old piece will be discarded and replaced.
		return true
	return false


static func _special_has_target(target_type: Constants.SpecialTarget,
		board_state: TCGBoardState, side: bool) -> bool:
	if SpecialResolver.targets_self_face(target_type) or SpecialResolver.targets_enemy_face(target_type):
		return true
	# Whole-side specials are committed by clicking anywhere on the relevant half of the board,
	# including empty space. Their legal destination therefore exists even when that side has no
	# creatures (the resolver may still affect its identity or simply spend the card).
	if SpecialResolver.is_whole_side(target_type):
		return SpecialResolver.highlights_ally_creatures(target_type) \
			or SpecialResolver.highlights_enemy_creatures(target_type)
	var accepted: Array[TCGCardInstance] = []
	if SpecialResolver.highlights_ally_creatures(target_type):
		accepted.append_array(board_state.get_all_creatures(side))
	if SpecialResolver.highlights_enemy_creatures(target_type):
		accepted.append_array(board_state.get_all_creatures(not side))
	for target: TCGCardInstance in accepted:
		if target != null and target.is_alive() and target.is_targetable_by(side):
			return true
	return false


static func _has_targetable_enemy(enemies: Array[TCGCardInstance], side: bool) -> bool:
	for enemy: TCGCardInstance in enemies:
		if enemy != null and enemy.is_alive() and enemy.can_be_targeted_by(side):
			return true
	return false


static func _can_damage_face_in_either_stance(creature: TCGCardInstance) -> bool:
	return creature.get_element_for_stance(Constants.Stance.ATTACK) != Constants.ElementType.HEAL \
		or creature.get_element_for_stance(Constants.Stance.DEFENSE) != Constants.ElementType.HEAL


static func _has_nondamage_action(creature: TCGCardInstance, board_state: TCGBoardState,
		side: bool, spawn_points: int) -> bool:
	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(creature, Constants.Stance.ATTACK) and preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").can_command(creature, board_state): return true
	if creature.has_intrinsic_keyword(&"RAISE_DEAD"):
		if GraveyardResolver.can_place_conjured_creature(
				board_state, side, not side, spawn_points):
			return true
	if creature.has_intrinsic_keyword(&"RECYCLE") \
			and GraveyardResolver.can_receive_recycled_card(board_state, side) \
			and GraveyardResolver.can_recycle_from_graveyard(board_state, false):
		return true
	if creature.can_heal_in_any_stance():
		for ally: TCGCardInstance in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").friendly_heal_targets(creature, board_state):
			if ally.is_alive() \
					and Constants.resolve_heal_multiplier("heal", ally.get_effective_living_type()) > 0.0 \
					and ally.current_hp < ally.max_hp:
				return true
	if AttackerCapabilities.creature_has_research_ability(creature):
		for ally: TCGCardInstance in board_state.get_all_creatures(side):
			if ally != creature and ally.is_alive() \
					and ally.definition.card_class == Constants.CardClass.ICON \
					and ally.is_targetable_by(side):
				return true
	if AttackerCapabilities.creature_has_cannibalize_ability(creature):
		for ally: TCGCardInstance in board_state.get_all_creatures(side):
			if AttackerCapabilities.is_cannibalize_target(creature, ally):
				return true
	return false
