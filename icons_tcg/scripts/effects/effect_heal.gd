## EffectHeal — heal effect handler for the Icons TCG engine.
## Uses HealResolver from shared utils — never duplicates the matrix logic.
## Checks creature.can_heal() — undead returns false for defensive heal.
## Offensive healing against undead: heal amount becomes 150% damage per game rules.
class_name EffectHeal
extends RefCounted

## Resolves a heal effect on a single target.
## Returns {success: bool, actual_amount: int, description: String}.
static func resolve(
	base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	_board_state: TCGBoardState
) -> Dictionary:
	# Check if this is offensive heal (targeting enemy) vs friendly heal
	var is_offensive: bool = source.controller_is_player != target.controller_is_player

	if is_offensive and target.is_undead():
		# Offensive healing against undead: 150% damage. Use the shared tuning constant (same value)
		# rather than a bare literal. NOTE: this generic-effect path keeps int() truncation and does
		# not apply CHEF_MASTERY — it is intentionally distinct from the attack path's
		# DamagePipeline.heal_vs_undead_damage() (which doubles then ceils); do not merge them blindly.
		var damage: int = int(float(base_power) * Constants.HEAL_VS_UNDEAD_MULT)
		var result: Dictionary = target.take_damage(damage)
		return {
			"success": true,
			"actual_amount": result["hp_lost"],
			"description": "Heal scorches %s (Undead) for %d" % [target.definition.card_name, result["hp_lost"]],
		}

	# Use HealResolver for standard heal interaction
	var amount: int = HealResolver.resolve_heal(base_power, target.definition.living_type, false)
	if amount == 0:
		return {
			"success": false,
			"actual_amount": 0,
			"description": "%s is immune to heal" % target.definition.card_name,
		}
	if amount > 0:
		# Check can_heal — undead on own side still can't be healed
		if not target.can_heal():
			return {
				"success": false,
				"actual_amount": 0,
				"description": "%s cannot be healed (Undead)" % target.definition.card_name,
			}
		# Healing — clamp to max_hp.
		var healed: int = mini(amount, target.max_hp - target.current_hp)
		target.current_hp += healed
		return {
			"success": true,
			"actual_amount": healed,
			"description": "%s heals %s for %d" % [source.definition.card_name, target.definition.card_name, healed],
		}
	else:
		# Negative = damage to Undead (from HealResolver matrix).
		var damage: int = absi(amount)
		var result: Dictionary = target.take_damage(damage)
		return {
			"success": true,
			"actual_amount": result["hp_lost"],
			"description": "Heal damages %s (Undead) for %d" % [target.definition.card_name, result["hp_lost"]],
		}

## Resolves AoE heal on all creatures on a board side.
static func resolve_aoe(
	base_power: int,
	source: TCGCardInstance,
	board_state: TCGBoardState,
	target_is_player: bool
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var targets: Array[TCGCardInstance] = board_state.get_all_creatures(target_is_player)
	for target: TCGCardInstance in targets:
		results.append(resolve(base_power, source, target, board_state))
	return results
