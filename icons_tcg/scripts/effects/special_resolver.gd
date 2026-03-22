## SpecialResolver — central handler for special card effects.
## Resolves targeting, splash damage with radius/decay, and buff/heal specials.
## Returns result dictionaries — the caller (match manager) handles death and signals.
class_name SpecialResolver
extends RefCounted


## Infer the target type for a special card from its definition fields.
## Checks the explicit special_target_type first, then falls back to description inference.
static func get_target_type(card_def: CardDefinition) -> Constants.SpecialTarget:
	# If the card has an explicitly set special_target_type (non-default), use it.
	# Default is ALL_ENEMIES (0), so we also check splash_radius to detect explicit splash.
	if card_def.splash_radius > 0:
		# Has splash data — determine enemy vs ally splash
		var splash_desc := _get_combined_description(card_def)
		if "ally" in splash_desc or "allies" in splash_desc or "heal" in splash_desc or "restore" in splash_desc or "buff" in splash_desc:
			return Constants.SpecialTarget.SPLASH_ALLY
		return Constants.SpecialTarget.SPLASH_ENEMY

	# Check if the card_def has a non-default special_target_type set explicitly
	# We use a heuristic: if special_target_type != ALL_ENEMIES, it was set intentionally
	if card_def.special_target_type != Constants.SpecialTarget.ALL_ENEMIES:
		return card_def.special_target_type

	# Infer from description and card data
	var desc := _get_combined_description(card_def)
	var card_id := str(card_def.id).to_lower()

	# Healing specials
	if "heal" in desc or "restore" in desc:
		if "all" in desc:
			return Constants.SpecialTarget.ALL_ALLIES
		return Constants.SpecialTarget.SINGLE_ALLY

	# Buff specials
	if "buff" in desc or "fortify" in desc or "shield wall" in desc or "conscription" in desc:
		return Constants.SpecialTarget.ALL_ALLIES
	if "fortify" in card_id or "shield_wall" in card_id or "conscription" in card_id:
		return Constants.SpecialTarget.ALL_ALLIES

	# Bounce/Recall
	if "recall" in card_id or "bounce" in desc:
		return Constants.SpecialTarget.SINGLE_ENEMY

	# Steal
	if "steal" in desc or "loot" in desc:
		return Constants.SpecialTarget.SINGLE_ENEMY

	# Resurrect
	if "resurrect" in desc or "necromancy" in card_id:
		return Constants.SpecialTarget.SINGLE_ALLY

	# Stun
	if "stun" in desc:
		return Constants.SpecialTarget.SINGLE_ENEMY

	# Splash keywords
	if "splash" in desc or "explosion" in desc or "bomb" in card_id:
		return Constants.SpecialTarget.SPLASH_ENEMY

	# Explicit AoE damage
	if "all enem" in desc or "volley" in card_id or "bombard" in card_id or "siege" in card_id:
		return Constants.SpecialTarget.ALL_ENEMIES

	# Single target damage
	if "target" in desc or "one enemy" in desc or "one creature" in desc:
		return Constants.SpecialTarget.SINGLE_ENEMY

	# Default: ALL_ENEMIES for damage specials
	return Constants.SpecialTarget.ALL_ENEMIES


## Resolve a special card's effect.
## Returns a Dictionary with: targets_hit, total_damage, total_healed, special_effect, splash_pattern
static func resolve_special(
	card: TCGCardInstance,
	target: TCGCardInstance,
	board_state: TCGBoardState,
	is_player: bool
) -> Dictionary:
	var card_def := card.definition
	var target_type := get_target_type(card_def)
	var results := {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "",
		"splash_pattern": [] as Array[Dictionary],
	}

	var base_damage: int = 0
	var base_heal: int = 0
	var element: Constants.ElementType = Constants.ElementType.MAGIC

	if card_def.attack_ability:
		base_damage = card_def.attack_ability.damage_modifier
		element = card_def.attack_ability.element
	if card_def.defense_ability:
		base_heal = card_def.defense_ability.shield_modifier

	match target_type:
		Constants.SpecialTarget.ALL_ENEMIES:
			results = _resolve_all_enemies(base_damage, element, board_state, is_player)

		Constants.SpecialTarget.SINGLE_ENEMY:
			if target:
				results = _resolve_single_damage(target, base_damage, element)

		Constants.SpecialTarget.ALL_ALLIES:
			results = _resolve_all_allies(card_def, base_heal, base_damage, board_state, is_player)

		Constants.SpecialTarget.SINGLE_ALLY:
			if target:
				results = _resolve_single_heal(target, base_heal)

		Constants.SpecialTarget.SPLASH_ENEMY:
			if target:
				var radius: int = card_def.splash_radius if card_def.splash_radius > 0 else 1
				var decay: int = card_def.splash_decay
				results = _resolve_splash_damage(target, base_damage, element, radius, decay, board_state, is_player)

		Constants.SpecialTarget.SPLASH_ALLY:
			if target:
				var radius: int = card_def.splash_radius if card_def.splash_radius > 0 else 1
				var decay: int = card_def.splash_decay
				results = _resolve_splash_heal(target, base_heal, radius, decay, board_state, is_player)

		Constants.SpecialTarget.SELF_PLAYER:
			if base_heal > 0:
				board_state.damage_player(is_player, -base_heal)  # Negative damage = heal
			results["special_effect"] = "self_player"

		Constants.SpecialTarget.ENEMY_PLAYER:
			board_state.damage_player(not is_player, base_damage)
			results["total_damage"] = base_damage
			results["special_effect"] = "player_damage"

	return results


## Returns true if this special target type requires the player to pick a target.
static func is_targeted(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ENEMY,
		Constants.SpecialTarget.SINGLE_ALLY,
		Constants.SpecialTarget.SPLASH_ENEMY,
		Constants.SpecialTarget.SPLASH_ALLY,
	]


## Returns true if the targeted special targets the enemy side.
static func targets_enemy_side(target_type: Constants.SpecialTarget) -> bool:
	return target_type in [
		Constants.SpecialTarget.SINGLE_ENEMY,
		Constants.SpecialTarget.SPLASH_ENEMY,
	]


## Calculate a splash damage preview for UI hover display.
## Returns Array[Dictionary] with {slot, row, distance, damage} for each affected creature.
static func get_splash_preview(
	center_target: TCGCardInstance,
	card_def: CardDefinition,
	board_state: TCGBoardState,
	is_player: bool
) -> Array[Dictionary]:
	var preview: Array[Dictionary] = []
	var target_type := get_target_type(card_def)

	var base_value: int = 0
	if target_type == Constants.SpecialTarget.SPLASH_ENEMY and card_def.attack_ability:
		base_value = card_def.attack_ability.damage_modifier
	elif target_type == Constants.SpecialTarget.SPLASH_ALLY and card_def.defense_ability:
		base_value = card_def.defense_ability.shield_modifier

	if base_value <= 0:
		return preview

	var radius: int = card_def.splash_radius if card_def.splash_radius > 0 else 1
	var decay: int = card_def.splash_decay

	var center_pos: Dictionary = board_state.find_card_position(center_target)
	if center_pos.is_empty():
		return preview

	var is_enemy_splash: bool = (target_type == Constants.SpecialTarget.SPLASH_ENEMY)
	var target_side: bool = (not is_player) if is_enemy_splash else is_player

	var row_array: Array
	if center_pos["row"] == Constants.BoardRow.FRONT:
		row_array = board_state.get_front_row(target_side)
	else:
		row_array = board_state.get_back_row(target_side)

	var center_slot: int = center_pos["slot"]

	for distance: int in range(0, radius + 1):
		var value_at_distance: int = maxi(0, base_value - (decay * distance))
		if value_at_distance <= 0:
			break

		var slots_to_check: Array[int] = []
		if distance == 0:
			slots_to_check.append(center_slot)
		else:
			if center_slot - distance >= 0:
				slots_to_check.append(center_slot - distance)
			if center_slot + distance < row_array.size():
				slots_to_check.append(center_slot + distance)

		for slot: int in slots_to_check:
			if row_array[slot] != null:
				preview.append({
					"slot": slot,
					"row": center_pos["row"],
					"distance": distance,
					"damage": value_at_distance,
				})

	return preview


# ---------------------------------------------------------------------------
# Internal resolution methods
# ---------------------------------------------------------------------------

static func _get_combined_description(card_def: CardDefinition) -> String:
	var desc := ""
	if card_def.attack_ability:
		desc += card_def.attack_ability.description.to_lower()
	if card_def.class_ability:
		desc += " " + card_def.class_ability.description.to_lower()
	if card_def.defense_ability:
		desc += " " + card_def.defense_ability.description.to_lower()
	return desc


## ALL_ENEMIES — damage every enemy creature.
static func _resolve_all_enemies(
	damage: int,
	element: Constants.ElementType,
	board_state: TCGBoardState,
	is_player: bool
) -> Dictionary:
	var enemies: Array[TCGCardInstance] = board_state.get_all_creatures(not is_player)
	var results := {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "aoe_damage",
		"splash_pattern": [] as Array[Dictionary],
	}

	for enemy: TCGCardInstance in enemies:
		var dmg_result: Dictionary = enemy.take_damage(damage)
		results["targets_hit"].append({
			"creature": enemy,
			"damage": damage,
			"distance": 0,
			"result": dmg_result,
		})
		results["total_damage"] += damage

		# Apply element stacks if applicable
		if element in Constants.STACKING_ELEMENTS:
			enemy.apply_element_stack(element, 1)

	return results


## SINGLE_ENEMY — damage one target.
static func _resolve_single_damage(
	target: TCGCardInstance,
	damage: int,
	element: Constants.ElementType
) -> Dictionary:
	var dmg_result: Dictionary = target.take_damage(damage)

	if element in Constants.STACKING_ELEMENTS:
		target.apply_element_stack(element, 1)

	return {
		"targets_hit": [{
			"creature": target,
			"damage": damage,
			"distance": 0,
			"result": dmg_result,
		}] as Array[Dictionary],
		"total_damage": damage,
		"total_healed": 0,
		"special_effect": "single_damage",
		"splash_pattern": [] as Array[Dictionary],
	}


## SPLASH_ENEMY — damage a target + adjacent creatures with radius and decay.
static func _resolve_splash_damage(
	center_target: TCGCardInstance,
	base_damage: int,
	element: Constants.ElementType,
	radius: int,
	decay: int,
	board_state: TCGBoardState,
	is_player: bool
) -> Dictionary:
	var results := {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "splash_damage",
		"splash_pattern": [] as Array[Dictionary],
	}

	var center_pos: Dictionary = board_state.find_card_position(center_target)
	if center_pos.is_empty():
		return results

	var row_array: Array
	if center_pos["row"] == Constants.BoardRow.FRONT:
		row_array = board_state.get_front_row(not is_player)
	else:
		row_array = board_state.get_back_row(not is_player)

	var center_slot: int = center_pos["slot"]

	# Build splash targets: center + outward in both directions
	var splash_targets: Array[Dictionary] = []

	for distance: int in range(0, radius + 1):
		var damage_at_distance: int = maxi(0, base_damage - (decay * distance))
		if damage_at_distance <= 0:
			break

		if distance == 0:
			splash_targets.append({
				"creature": center_target,
				"distance": 0,
				"damage": damage_at_distance,
			})
		else:
			# Left neighbor
			var left_slot: int = center_slot - distance
			if left_slot >= 0 and row_array[left_slot] != null:
				splash_targets.append({
					"creature": row_array[left_slot],
					"distance": distance,
					"damage": damage_at_distance,
				})
			# Right neighbor
			var right_slot: int = center_slot + distance
			if right_slot < row_array.size() and row_array[right_slot] != null:
				splash_targets.append({
					"creature": row_array[right_slot],
					"distance": distance,
					"damage": damage_at_distance,
				})

	# Apply damage to each splash target
	for splash: Dictionary in splash_targets:
		var creature: TCGCardInstance = splash["creature"]
		var splash_damage: int = splash["damage"]

		var dmg_result: Dictionary = creature.take_damage(splash_damage)
		var creature_pos: Dictionary = board_state.find_card_position(creature)
		results["targets_hit"].append({
			"creature": creature,
			"damage": splash_damage,
			"distance": splash["distance"],
			"result": dmg_result,
		})
		results["total_damage"] += splash_damage
		results["splash_pattern"].append({
			"slot": creature_pos.get("slot", -1),
			"row": creature_pos.get("row", Constants.BoardRow.FRONT),
			"distance": splash["distance"],
			"damage": splash_damage,
		})

		# Element stacks on all splash targets
		if element in Constants.STACKING_ELEMENTS:
			creature.apply_element_stack(element, 1)

	return results


## SPLASH_ALLY — heal a target + adjacent allies with radius and decay.
static func _resolve_splash_heal(
	center_target: TCGCardInstance,
	base_heal: int,
	radius: int,
	decay: int,
	board_state: TCGBoardState,
	is_player: bool
) -> Dictionary:
	var results := {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "splash_heal",
		"splash_pattern": [] as Array[Dictionary],
	}

	var center_pos: Dictionary = board_state.find_card_position(center_target)
	if center_pos.is_empty():
		return results

	var row_array: Array
	if center_pos["row"] == Constants.BoardRow.FRONT:
		row_array = board_state.get_front_row(is_player)
	else:
		row_array = board_state.get_back_row(is_player)

	var center_slot: int = center_pos["slot"]

	for distance: int in range(0, radius + 1):
		var heal_at_distance: int = maxi(0, base_heal - (decay * distance))
		if heal_at_distance <= 0:
			break

		var slots_to_check: Array[int] = []
		if distance == 0:
			slots_to_check.append(center_slot)
		else:
			if center_slot - distance >= 0:
				slots_to_check.append(center_slot - distance)
			if center_slot + distance < row_array.size():
				slots_to_check.append(center_slot + distance)

		for slot: int in slots_to_check:
			var creature: TCGCardInstance = row_array[slot] as TCGCardInstance
			if creature != null and creature.can_heal():
				var actual_heal: int = mini(heal_at_distance, creature.max_hp - creature.current_hp)
				if actual_heal > 0:
					creature.current_hp += actual_heal
					results["targets_hit"].append({
						"creature": creature,
						"healed": actual_heal,
						"distance": distance,
					})
					results["total_healed"] += actual_heal

	return results


## ALL_ALLIES — buff or heal all friendly creatures.
static func _resolve_all_allies(
	card_def: CardDefinition,
	heal_amount: int,
	damage_buff: int,
	board_state: TCGBoardState,
	is_player: bool
) -> Dictionary:
	var allies: Array[TCGCardInstance] = board_state.get_all_creatures(is_player)
	var results := {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "buff",
		"splash_pattern": [] as Array[Dictionary],
	}

	for ally: TCGCardInstance in allies:
		# Healing component
		if heal_amount > 0 and ally.can_heal():
			var actual_heal: int = mini(heal_amount, ally.max_hp - ally.current_hp)
			if actual_heal > 0:
				ally.current_hp += actual_heal
				results["total_healed"] += actual_heal

		# Shield buff component
		if card_def.defense_ability and card_def.defense_ability.shield_modifier > 0:
			ally.current_shield += card_def.defense_ability.shield_modifier

		# Damage buff component (temporary)
		if damage_buff > 0:
			ally.buffs.append({
				"id": str(card_def.id) + "_buff",
				"stat": "attack",
				"amount": damage_buff,
				"turns_remaining": 2,
			})

		results["targets_hit"].append({"creature": ally})

	return results


## SINGLE_ALLY — heal one target.
static func _resolve_single_heal(
	target: TCGCardInstance,
	heal_amount: int
) -> Dictionary:
	var results := {
		"targets_hit": [] as Array[Dictionary],
		"total_damage": 0,
		"total_healed": 0,
		"special_effect": "single_heal",
		"splash_pattern": [] as Array[Dictionary],
	}

	if not target.can_heal():
		return results

	var actual_heal: int = mini(heal_amount, target.max_hp - target.current_hp)
	if actual_heal > 0:
		target.current_hp += actual_heal
		results["targets_hit"].append({"creature": target, "healed": actual_heal})
		results["total_healed"] = actual_heal

	return results
