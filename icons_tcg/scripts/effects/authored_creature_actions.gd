## Bespoke authored creature actions whose scope is narrower than a normal HEAL swing.
## Card text/data remain intact; all targeting, AI, preview, and commit callers use this boundary.
extends RefCounted

static func is_adjacent_healer(creature: TCGCardInstance) -> bool:
	return creature != null and creature.definition != null and creature.definition.id == &"s26_ps_luminous_medic"

static func has_adjacent_heal(creature: TCGCardInstance, chosen_stance: int = -1) -> bool:
	if not is_adjacent_healer(creature):
		return false
	var stance: int = creature.stance if chosen_stance < 0 else chosen_stance
	return creature.get_element_for_stance(stance) == Constants.ElementType.HEAL

static func adjacent_heal_amount(creature: TCGCardInstance) -> int:
	return DamagePipeline.heal_amount(creature, 1 if creature.stance == Constants.Stance.ATTACK else 2)

static func adjacent_heal_targets(creature: TCGCardInstance, board: TCGBoardState) -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for neighbour: TCGCardInstance in board.get_adjacent_creatures(creature):
		if neighbour.definition.faction == Constants.GuildFaction.PAINTED_SIRENS \
				and neighbour.is_targetable_by(creature.controller_is_player):
			result.append(neighbour)
	return result

## Ordinary healers retain their current whole-side options. The Medic only confirms
## its adjacent Siren action through one of the creatures that action will affect.
static func friendly_heal_targets(creature: TCGCardInstance, board: TCGBoardState) -> Array[TCGCardInstance]:
	if is_adjacent_healer(creature):
		return adjacent_heal_targets(creature, board)
	return board.get_all_creatures(creature.controller_is_player)

## Imperial Decree uses a committed-attack trigger and an END-boundary duration,
## so its authored INSPIRE marker is not a continuous stance aura.
static func uses_timed_inspire(creature: TCGCardInstance) -> bool:
	return creature != null and creature.definition != null and creature.definition.id == &"cb_executive_rachel"

static func grants_attack_turn_defense(creature: TCGCardInstance) -> bool:
	return uses_timed_inspire(creature) and creature.stance == Constants.Stance.ATTACK
