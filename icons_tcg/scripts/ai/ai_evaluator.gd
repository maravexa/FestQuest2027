## AIEvaluator — board state evaluation utilities used by the AI scorer.
## Aware of creature state, element stacks, and front/back row structure.
class_name AIEvaluator
extends RefCounted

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


## What `attacker` swinging at `target` would ACTUALLY land, for target scoring behind the
## `preview_targeting` feature. Returns {"damage": int, "kills": bool, "dodge": float, "heals": bool}.
##
## ⚠ MIRROR of TCGMatchManager.preview_attack()'s deterministic chain — keep the two in step. The AI
## cannot call that method (it holds a board_state, not a match manager, and the manager does not
## hand itself to the seat), so this assembles the SAME shared primitives in the same order:
## DamagePipeline.offense_modifiers → the HEAL branches → resolve_incoming_damage (which is itself
## DamagePipeline.defense_modifiers) → transmutation_ward_conversion → pool math. The modifier TABLES
## are never restated here — only the order of the calls — so a rule change inside DamagePipeline
## reaches this automatically; what would drift is a new BRANCH added to preview_attack.
##
## Every call is verified side-effect-free: DamagePipeline is pure static maths,
## resolve_incoming_damage returns a Dictionary without touching the instance, and
## transmutation_ward_conversion only reports what a ward WOULD eat. No RNG is drawn — DODGE is
## returned as a probability for the caller to weight, never rolled.
static func expected_damage(
	attacker: TCGCardInstance,
	target: TCGCardInstance,
	board_state: TCGBoardState
) -> Dictionary:
	var element: Constants.ElementType = attacker.get_active_element()
	var raw: int = attacker.get_effective_attack() \
		+ board_state.get_element_attack_bonus(attacker.controller_is_player, int(element))

	var scratch_events: Array[Dictionary] = []
	raw = DamagePipeline.offense_modifiers(attacker, target, raw, scratch_events)

	var miss: Dictionary = {"damage": 0, "kills": false, "dodge": 0.0, "heals": false}

	# A CLEANSE rides the HEAL element to borrow its targeting but strips stacks instead of hitting.
	var ability: CardAbility = attacker.get_active_ability()
	if ability != null and ability.keyword == &"CLEANSE":
		return miss

	# HEAL into a living body is not an attack at all; the AI steers those with its own heal
	# targeting, so as a COMBAT target this scores as landing nothing.
	if element == Constants.ElementType.HEAL and not target.is_undead():
		var healed: Dictionary = miss.duplicate()
		healed["heals"] = true
		return healed

	# HEAL vs undead is 150% true damage, unless HEAL_IMMUNE makes them immune to it.
	if element == Constants.ElementType.HEAL and target.is_undead():
		raw = 0 if target.has_keyword(&"HEAL_IMMUNE") else DamagePipeline.heal_vs_undead_damage(attacker, raw)

	var attack_type: int = attacker.get_active_attack_type()
	var is_melee: bool = attack_type == Constants.AttackType.MELEE
	var resolved: Dictionary = target.resolve_incoming_damage(element, raw, is_melee, attack_type)

	# ROTBORN transmuting poison into healing, and outright immunities, both land nothing.
	if int(resolved.get("heal", 0)) > 0 or bool(resolved.get("immune", false)):
		return miss

	var final_dmg: int = int(resolved.get("damage", 0))
	final_dmg = maxi(0, final_dmg - target.transmutation_ward_conversion(final_dmg))
	var pool: int = target.current_shield + target.current_hp
	return {
		"damage": final_dmg,
		"kills": pool > 0 and final_dmg >= pool,
		"dodge": target.get_dodge_chance(),
		"heals": false,
	}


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
## Everything the enemy BUILT UP is profit when it comes off — gear, stat accruals, overheal,
## overshield, timed buffs. But the same reset also clears every element stack, stun and freeze that
## WE put there (TCGCardInstance.dispel_to_spawn_state clears both halves), and round 38 measured
## that giving-back half as a genuine loss rather than a rounding error. So the two halves are
## summed with opposite signs and a target can score NEGATIVE — meaning "do not aim the dispel here".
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
		# Only the stack types that actually deal tick damage count (fire, storm, sanguine, and
		# poison on a target it can hurt): poison on an immune Undead or a ROTBORN was being
		# penalized despite doing nothing (or healing), and the control stacks (frost/hex/shred)
		# already show up through the stats this score reads — hex lowers get_effective_attack,
		# a frozen creature takes the ×0.5 below — so counting them here double-charged them.
		var damaging_stacks: int = card.element_stacks.get(Constants.ElementType.FIRE, 0) \
			+ card.element_stacks.get(Constants.ElementType.STORM, 0) \
			+ card.element_stacks.get(Constants.ElementType.SANGUINE, 0)
		if not card.is_immune_to_poison() and not card.transmutes_poison():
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

## Evaluates priority of targeting a creature with high element stacks.
## Creatures whose damaging stacks will kill them by themselves are a wasted target — the ticks
## finish the job for free. Tick math mirrors EffectElements.resolve_element_ticks /
## resolve_poison_tick exactly: burn and storm deal ceil(stacks × 0.5) each per round
## (BURN_TICK_DAMAGE / STORM_TICK_DAMAGE), poison deals a full point per pip
## (POISON_TICK_DAMAGE) — and deals NOTHING to a poison-immune Undead, while a ROTBORN is
## HEALED by it. The old read counted burn at double its real rate, ignored storm entirely,
## and called immune poison lethal (docs/0.5_BALANCE_AUDIT.md §6 A5).
static func evaluate_element_target_priority(target: TCGCardInstance) -> float:
	var burn: int = target.element_stacks.get(Constants.ElementType.FIRE, 0)
	var storm: int = target.element_stacks.get(Constants.ElementType.STORM, 0)
	var poison: int = target.element_stacks.get(Constants.ElementType.POISON, 0)
	if target.transmutes_poison() or target.is_immune_to_poison():
		poison = 0
	var tick_damage: int = ceili(float(burn) * Constants.BURN_TICK_DAMAGE) \
		+ ceili(float(storm) * Constants.STORM_TICK_DAMAGE) \
		+ ceili(float(poison) * Constants.POISON_TICK_DAMAGE)
	if tick_damage > 0 and tick_damage >= target.current_hp:
		return -5.0  # Will die to ticks, don't waste an attack
	return 0.0
