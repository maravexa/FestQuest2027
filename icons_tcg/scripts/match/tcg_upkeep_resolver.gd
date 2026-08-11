## TCGUpkeepResolver — start-of-turn per-creature upkeep healing for the TCG
## match engine: TRANSMUTATION_WARD, MAX_HEAL, REGENERATE, FORAGE, SCAVENGER,
## AURA_FARM, and the MENDING team-heal aura. Pure board mutation plus stats
## recording — it emits no signals, so the match manager calls it directly
## from the DRAW phase.
## (The END-phase element/poison ticks stay in TCGMatchManager: their math
## already lives in EffectElements and the manager's loops are pure
## signal-emission bookkeeping whose interleaving must not change.)
class_name TCGUpkeepResolver
extends RefCounted


## Processes per-turn healing keywords for the side whose turn is starting.
static func run_healing_keywords(board_state: TCGBoardState, is_player: bool, stats: TCGMatchStats) -> void:
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.PORTAL:
			continue

		# TRANSMUTATION_WARD: +1 HP per turn. If already at full HP → raise max HP by 1 (and fill
		# the new point). A passive ability (always active, not stance-gated), so it stacks with the
		# witch's own MAX_HEAL defense ability below rather than short-circuiting the loop.
		if card.has_active_stance_keyword(&"TRANSMUTATION_WARD"):
			if card.current_hp >= card.max_hp:
				card.max_hp += 1
				card.current_hp = card.max_hp
			else:
				card.current_hp += 1
				stats.record_healing(card, 1)

		# MAX_HEAL: if at full HP → increase max_hp. If below → heal to max.
		# Routed through TCGCardInstance.resolve_max_heal so it obeys the shared Living-type matrix
		# (Invariant #1) like every other heal — an undead carrier is burned by its own max-heal
		# rather than topped up. Potency is the HP it would restore, floored at 1 so a creature
		# already at full still has something to grow its cap with. No-op for every card shipping
		# today: all MAX_HEAL carriers are LIVING, for whom the matrix multiplier is 1.0.
		# CHEF_MASTERY is deliberately NOT applied here — the keyword has never doubled.
		if card.has_active_stance_keyword(&"MAX_HEAL"):
			var max_heal: Dictionary = card.resolve_max_heal(maxi(card.max_hp - card.current_hp, 1))
			if int(max_heal["healed"]) > 0:
				stats.record_healing(card, int(max_heal["healed"]))
			continue

		# REGENERATE: heal N HP per turn, where N is the carrying ability's damage_modifier
		# (e.g. Misha's Amulet regenerates 3). Defaults to 1 when unspecified. Reads from the
		# creature's own abilities (stance-aware) or equipped gear. Skips undead (can_heal()).
		var regen_ability: CardAbility = find_active_regenerate_ability(card)
		var has_regen: bool = regen_ability != null or (&"REGENERATE" in card.definition.keywords)
		if has_regen and card.can_heal():
			var regen_amount: int = regenerate_amount(regen_ability)
			var regen_heal: int = mini(regen_amount, card.max_hp - card.current_hp)
			if regen_heal > 0:
				card.current_hp += regen_heal
				stats.record_healing(card, regen_heal)

		# Healing keywords — use HealResolver for type interaction (damages undead)
		var heal_amount: int = 0
		if card.has_active_stance_keyword(&"FORAGE"):
			heal_amount = 2
		elif card.has_active_stance_keyword(&"SCAVENGER"):
			heal_amount = 1

		if heal_amount > 0:
			var effective: int = HealResolver.resolve_heal(heal_amount, card.definition.living_type)
			if effective > 0:
				stats.record_healing(card, mini(effective, card.max_hp - card.current_hp))
				card.current_hp = mini(card.current_hp + effective, card.max_hp)
			elif effective < 0:
				card.take_true_damage(-effective)

		# AURA_FARM: +1 max HP per turn (also heals the new HP point)
		if card.has_active_stance_keyword(&"AURA_FARM"):
			card.max_hp += 1
			card.current_hp += 1

	# MENDING — team heal aura (e.g. Minstrel Libby's Healing Melody). Each friendly
	# creature with an ACTIVE MENDING ability (stance-gated, so a defense-ability MENDING
	# only triggers while in DEFENSE stance) heals every friendly creature +1 HP at the
	# start of the turn. Healing only — it never raises max HP. Routed through HealResolver
	# so undead are damaged per the shared heal-type matrix.
	var mending_sources: int = 0
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.PORTAL:
			continue
		if card.has_active_stance_keyword(&"MENDING"):
			mending_sources += 1
	if mending_sources > 0:
		for card: TCGCardInstance in board_state.get_all_creatures(is_player):
			if card.creature_state == Constants.CreatureState.PORTAL:
				continue
			var mend_effective: int = HealResolver.resolve_heal(mending_sources, card.definition.living_type)
			if mend_effective > 0:
				stats.record_healing(card, mini(mend_effective, card.max_hp - card.current_hp))
				card.current_hp = mini(card.current_hp + mend_effective, card.max_hp)
			elif mend_effective < 0:
				card.take_true_damage(-mend_effective)


## Finds the active REGENERATE ability for a creature, so its heal amount can be read.
## Creature abilities are stance-aware (passive_ability + top-level always; attack_ability only in
## ATTACK stance; defense_ability only in DEFENSE stance), mirroring has_active_stance_keyword().
## Equipped gear (e.g. Misha's Amulet) is always active regardless of stance.
static func find_active_regenerate_ability(card: TCGCardInstance) -> CardAbility:
	var def: CardDefinition = card.definition
	if def.passive_ability != null and def.passive_ability.keyword == &"REGENERATE":
		return def.passive_ability
	if card.stance == Constants.Stance.ATTACK:
		if def.attack_ability != null and def.attack_ability.keyword == &"REGENERATE":
			return def.attack_ability
	else:
		if def.defense_ability != null and def.defense_ability.keyword == &"REGENERATE":
			return def.defense_ability
	for gear: Variant in [card.equipped_weapon, card.equipped_shield_gear, card.equipped_armor, card.equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null:
			continue
		var gear_ability: CardAbility = find_gear_regenerate_ability(gear_card.definition)
		if gear_ability != null:
			return gear_ability
	return null

## The REGENERATE ability carried by one piece of GEAR, or null. Gear is never stance-gated, so all
## three ability slots a gear card may fill are eligible. Shared by the upkeep scan above and by the
## preview panels, so "which ability counts" is answered in exactly one place.
static func find_gear_regenerate_ability(gear_def: CardDefinition) -> CardAbility:
	if gear_def == null:
		return null
	for ability: Variant in [gear_def.get_gear_ability(), gear_def.defense_ability, gear_def.passive_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null and ab.keyword == &"REGENERATE":
			return ab
	return null

## HP one REGENERATE ability restores per turn: its damage_modifier, floored at 1 so an ability that
## leaves the modifier unset (nc_branded_apron) still regenerates. A null ability — a creature that
## carries the bare `REGENERATE` keyword with no ability behind it — also regenerates 1.
## The tick above and every preview call this, so the amount cannot drift between them.
static func regenerate_amount(ability: CardAbility) -> int:
	if ability == null:
		return 1
	return maxi(1, ability.damage_modifier)

## HP a piece of gear regenerates on its wearer each turn, or 0 when it carries no REGENERATE.
##
## This is what the PREVIEW panels ask. A gear's regeneration lives on a keyword ability, NOT in its
## `hp` stat or its ability's `health_modifier` — and those two static fields are the only sources
## every preview's +HP figure reads, so without this a regenerating amulet renders with no HP
## indicator at all (Misha's Amulet, whose stats are all zero, showed a completely blank gear row).
##
## Wearer-agnostic by design, like every other figure on a gear row: it reports what the GEAR does.
## An undead wearer is skipped at the tick (TCGCardInstance.can_heal), not hidden from the preview.
static func gear_regen_per_turn(gear_def: CardDefinition) -> int:
	var ability: CardAbility = find_gear_regenerate_ability(gear_def)
	if ability == null:
		return 0
	return regenerate_amount(ability)
