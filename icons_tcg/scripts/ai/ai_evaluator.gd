## AIEvaluator — board state evaluation utilities used by the AI scorer.
## Aware of creature state, element stacks, and front/back row structure.
class_name AIEvaluator
extends RefCounted

const AttackOutcome = preload("res://icons_tcg/scripts/effects/attack_outcome.gd")

## Threat score shared by target selection, board evaluation, and special
## targeting: attack weighted double relative to remaining HP. Single source
## of truth — this formula was previously copy-pasted in three places.
##
## The HP term is EFFECTIVE hp (hp + shield): a shield is an absorbing buffer in front of HP, so a
## shielded body takes proportionally more damage to remove and is proportionally more of a problem.
## Reading raw HP here made every shield invisible to the three profiles that target by threat.
static func calculate_threat_score(
	creature: TCGCardInstance,
	attack_weight: float = 2.0,
	hp_weight: float = 1.0
) -> float:
	return float(creature.get_effective_attack()) * attack_weight \
		+ float(creature.current_hp + creature.current_shield) * hp_weight


## Direct-hit damage for combat scoring, conditional on landing. Useful healing is
## handled by the AI's separate heal targeting and contributes no combat damage.
static func expected_damage(
	attacker: TCGCardInstance,
	target: TCGCardInstance,
	board_state: TCGBoardState
) -> Dictionary:
	var outcome: Dictionary = AttackOutcome.predict(attacker, target, board_state)
	return {
		"damage": 0 if outcome["is_heal"] else outcome["damage"],
		"kills": outcome["kills"],
		"dodge": outcome["dodge"] if outcome["allows_returns"] else 0.0,
		"heals": outcome["is_heal"] and outcome["element"] == Constants.ElementType.HEAL,
	}


## A local counterattack trade in the committed stance, without RNG or state mutation.
## A living parrier uses normal damage and dodge rules. Elemental wards retain their
## independent reaction on lethal hits. Shields absorb both before HP is threatened.
static func acceptable_counter_trade(
	attacker: TCGCardInstance, target: TCGCardInstance, board_state: TCGBoardState
) -> bool:
	if attacker.get_active_attack_type() != Constants.AttackType.MELEE \
			or attacker.get_active_element() == Constants.ElementType.HEAL:
		return true
	var parry: CardAbility = target.find_active_ability_with_keyword(&"PARRY")
	var ward: CardAbility = target.find_active_ability_with_keyword(&"PIP_MELEE")
	if parry == null and (ward == null or ward.get_keyword_count(0) <= 0):
		return true
	var hit: Dictionary = expected_damage(attacker, target, board_state)
	var chance: float = 0.0
	var counter_damage: int = 0
	if parry != null and not bool(hit["kills"]):
		var counter: Dictionary = expected_damage(target, attacker, board_state)
		if not bool(counter["heals"]):
			counter_damage = int(counter["damage"])
			chance = clampf(float(parry.get_keyword_pct(100)) / 100.0, 0.0, 1.0) * (1.0 - float(counter["dodge"]))
	var ward_damage: int = 0
	if ward != null and ward.get_keyword_count(0) > 0:
		var resolved: Dictionary = attacker.resolve_incoming_damage(ward.element, ward.get_keyword_count(0),
			ward.attack_type == Constants.AttackType.MELEE, ward.attack_type)
		ward_damage = int(resolved.get("damage", 0))
		ward_damage = maxi(0, ward_damage - attacker.transmutation_ward_conversion(ward_damage))
	if ward_damage == 0 and (counter_damage == 0 or chance == 0.0):
		return true
	if bool(hit["heals"]) or int(hit["damage"]) <= 0:
		return false
	var returned: int = counter_damage + ward_damage
	var hp_loss: int = mini(attacker.current_hp, maxi(0, returned - attacker.current_shield))
	var ward_hp_loss: int = mini(attacker.current_hp, maxi(0, ward_damage - attacker.current_shield))
	var expected_hp_loss: float = hp_loss * chance + ward_hp_loss * (1.0 - chance)
	var pool: int = attacker.current_hp + attacker.current_shield
	var death_chance: float = (chance if returned >= pool else 0.0) + ((1.0 - chance) if ward_damage >= pool else 0.0)
	if bool(hit["kills"]):
		return death_chance == 0.0 or calculate_threat_score(target) >= calculate_threat_score(attacker)
	return death_chance < 0.5 and expected_hp_loss < float(attacker.current_hp) * 0.5


## Per gear card a dispel would destroy. The heaviest term by design: gear is a CARD, drawn and paid
## for, and the reset sends it to its owner's graveyard rather than back to hand.
const DISPEL_PER_GEAR: float = 3.0
## Per point of overheal / overshield the reset clamps away. These are the eroding buffers the
## HP-growth and corpse-armour keywords accrue, and they are exactly what "above the maximum" means.
const DISPEL_PER_OVER_POINT: float = 1.0
## Per point of accrued bonus attack / shield reset to printed (BLOODLUST and OVERSHIELD_ON_DEATH stacks,
## stat buffs). Attack is worth more than shield for the same reason threat weights it double.
const DISPEL_PER_BONUS_ATK: float = 0.8
const DISPEL_PER_BONUS_SHD: float = 0.5
## Per timed buff entry, plus the two flag buffs (dodge, damage-resist) the reset clears.
const DISPEL_PER_BUFF: float = 1.5
## Element stacks carry no term at all: DISPEL is "everything but stacks" and leaves them on the
## target (see TCGCardInstance.dispel_to_spawn_state), so aiming a reset at a burning, poisoned
## enemy costs the caster nothing. Subtracting stacks is CLEANSE's effect, not this one's.
## Stun and freeze ARE still cleared, and those are control WE applied — handed back by the reset.
const DISPEL_PER_OWN_CONTROL: float = -2.0
## A dispel only redirects a swing when it is worth at least this much — roughly one gear card.
## Below it the ordinary profile target rule wins, because the swing's damage still has to land
## somewhere useful.
const DISPEL_MIN_VALUE: float = 3.0

## Net value of dispelling `target`, from the DISPELLER's point of view.
##
## DISPEL is the one effect whose value is not monotone in "how much state is on the target".
## Gear, stat accruals, overheal, overshield, and timed buffs are gains when removed.
## Clearing stun and freeze can benefit the enemy, so those terms subtract value.
## Element stacks survive dispel and contribute nothing to this score.
##
## Mirrors what the reset actually touches; `TCGBoardState.has_dispellable_state()` is the boolean
## twin of this function and the two must move together.
static func dispel_value(target: TCGCardInstance) -> float:
	if target == null:
		return 0.0
	var value: float = 0.0
	for gear: TCGCardInstance in [
		target.equipped_weapon, target.equipped_shield_gear, target.equipped_armor,
		target.equipped_amulet, target.equipped_consumable,
	]:
		if gear != null:
			value += DISPEL_PER_GEAR
	value += float(target.overheal) * DISPEL_PER_OVER_POINT
	value += float(target.overshield) * DISPEL_PER_OVER_POINT
	value += float(maxi(target.bonus_attack, 0)) * DISPEL_PER_BONUS_ATK
	value += float(maxi(target.bonus_shield, 0)) * DISPEL_PER_BONUS_SHD
	value += float(target.buffs.size()) * DISPEL_PER_BUFF
	if target.dodge_buff_active:
		value += DISPEL_PER_BUFF
	if target.damage_resist_buff_active:
		value += DISPEL_PER_BUFF
	if target.is_stunned:
		value += DISPEL_PER_OWN_CONTROL
	if target.is_frozen:
		value += DISPEL_PER_OWN_CONTROL
	return value


## Evaluates the overall board advantage for a given side.
## Positive = advantage, negative = disadvantage.
## Accounts for creature state (sleeping creatures contribute less).
static func evaluate_board_advantage(board_state: TCGBoardState, is_player_perspective: bool) -> float:
	var own_score: float = _evaluate_side(board_state, is_player_perspective)
	var opp_score: float = _evaluate_side(board_state, not is_player_perspective)
	return own_score - opp_score

## Evaluates total value of one side's board.
static func _evaluate_side(board_state: TCGBoardState, is_player: bool) -> float:
	var total: float = 0.0
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		var card_score: float = calculate_threat_score(card)
		# Creature state modifiers
		match card.creature_state:
			Constants.CreatureState.PORTAL:
				card_score *= 0.3  # Portal — face-down, untargetable, not yet contributing
			Constants.CreatureState.SLEEPING:
				card_score *= 0.6  # Sleeping — face-up, can be targeted but can't attack
			Constants.CreatureState.AWAKE:
				card_score *= 1.0

		# Element stack awareness — a creature carrying DAMAGING stacks is partly dead already.
		# Only the stack types that actually deal tick damage count (fire, storm, and
		# poison on a target it can hurt): poison on an immune Undead or a ROTBORN was being
		# penalized despite doing nothing (or healing), and the control stacks (frost/hex/shred)
		# already show up through the stats this score reads — hex lowers get_effective_attack,
		# a frozen creature takes the ×0.5 below — so counting them here double-charged them.
		var damaging_stacks: int = card.element_stacks.get(Constants.ElementType.FIRE, 0) \
			+ card.element_stacks.get(Constants.ElementType.STORM, 0)
		if not card.is_immune_to_element_stacks(Constants.ElementType.POISON) and not card.transmutes_poison():
			damaging_stacks += card.element_stacks.get(Constants.ElementType.POISON, 0)
		if damaging_stacks > 0:
			card_score -= float(damaging_stacks) * 1.5

		# Frozen/stunned creatures lose value
		if card.is_frozen or card.is_stunned:
			card_score *= 0.5

		total += card_score

	# HP advantage matters
	total += float(board_state.get_hp(is_player)) * 0.5
	total += float(board_state.get_creature_count(is_player)) * 3.0
	return total

## Evaluates a single card's value given the board state and personality mode.
## Considers summoning sickness and spawn cost. Per-mode weights come from
## the AIPersonalityProfile registry.
static func evaluate_card_value(
	card: TCGCardInstance,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> float:
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	var base: float = float(card.current_attack + card.current_defense + card.current_hp) / 3.0

	base += float(card.current_attack) * profile.value_attack_weight
	base += float(card.current_defense) * profile.value_defense_weight
	base += float(card.current_hp) * profile.value_hp_weight
	if profile.value_enemy_count_weight != 0.0:
		var enemy_count: int = board_state.get_board_count(not card.controller_is_player)
		base += float(enemy_count) * profile.value_enemy_count_weight

	# Speed contributes to combat turns
	base += float(card.current_speed) * 1.0

	return base

## Evaluates the value of a heal effect given board compositions.
## Uses HealEffMatrix dot product for type-aware scoring.
static func evaluate_heal_value(
	_card: TCGCardInstance,
	own_board_vec: Vector3,
	opponent_board_vec: Vector3
) -> float:
	var heal_row: Vector3 = Constants.HealEffMatrix["heal"]
	var ally_value: float = TypeVectorMath.heal_effectiveness(heal_row, own_board_vec)
	var enemy_value: float = -TypeVectorMath.heal_effectiveness(heal_row, opponent_board_vec)
	return ally_value + enemy_value * 1.5

## Storm may arc away; its stack count is not guaranteed self-damage when pricing a target.
## Evaluate the remaining imminent elemental damage using living-type rules.

static func evaluate_element_target_priority(target: TCGCardInstance) -> float:
	var burn: int = target.element_stacks.get(Constants.ElementType.FIRE, 0)
	var poison: int = target.element_stacks.get(Constants.ElementType.POISON, 0)
	if target.transmutes_poison() or target.is_immune_to_element_stacks(Constants.ElementType.POISON):
		poison = 0
	var tick_damage: int = ceili(float(burn) * Constants.BURN_TICK_DAMAGE) \
		+ ceili(float(poison) * Constants.POISON_TICK_DAMAGE)
	if tick_damage > 0 and tick_damage >= target.current_hp:
		return -5.0  # Will die to ticks, don't waste an attack
	return 0.0

static func momentum_value(attacker: TCGCardInstance, target: TCGCardInstance, board: TCGBoardState) -> float:
	if board == null or not attacker.has_keyword(&"MOMENTUM"): return 0.0
	var primary: Dictionary = AttackOutcome.predict(attacker, target, board)
	if primary.is_heal or int(primary.damage) <= 0: return 0.0
	var value := 0.0
	for hop: Dictionary in EffectMomentum.preview_chain(attacker, target, int(primary.damage), board, board.find_card_position(target), not bool(primary.kills)):
		var recipient: TCGCardInstance = hop.target
		value += float(hop.damage) * (1.0 - float(primary.dodge)) * (1.0 - recipient.get_dodge_chance())
	return value
