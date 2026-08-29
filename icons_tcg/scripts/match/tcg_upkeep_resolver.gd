## TCGUpkeepResolver — start-of-turn per-creature upkeep healing for the TCG
## match engine: MAX_HEAL, REGENERATE, FORAGE, SCAVENGER,
## AURA_FARM, and the MENDING team-heal aura. Pure board mutation plus stats
## recording — it emits no signals, so the match manager calls it directly
## from the DRAW phase.
## (The END-phase element/poison ticks stay in TCGMatchManager: their math
## already lives in EffectElements and the manager's loops are pure
## signal-emission bookkeeping whose interleaving must not change.)
class_name TCGUpkeepResolver
extends RefCounted


## The HP this creature will actually REGAIN at the start of its controller's next turn, from the
## same keyword set run_healing_keywords() pays out: MAX_HEAL, REGENERATE, FORAGE / SCAVENGER, a
## neighbour's SCAVENGER spill, and the side's MENDING aura.
##
## Kept in this file, and built out of the same helpers the payout uses, so the projection and the
## payout cannot drift — that is the whole reason it is not a second implementation somewhere in the
## UI. Drives the HP bar's regeneration dashes (see StatSegmentBar).
##
## Two deliberate clamps:
##   • routed through the shared Living-type matrix, so an UNDEAD projects 0 rather than a heal that
##     would in fact burn it (the bar marks cells that come BACK, and that is not one);
##   • capped at the room actually left under max_hp, because heal_up_to_max discards the surplus.
##     Overheal (AURA_FARM, an `overheals` forager's overflow) is deliberately not projected: it
##     lands ABOVE the cap rather than refilling an empty cell.
##
## FIRE's suppression is then taken off the capped total — one HP per pip, the mirror of STORM's
## shield-recharge block. It is subtracted ONCE here and spent from a per-turn budget in the payout
## (TCGCardInstance.heal_suppression_remaining), so the two agree however the engine splits the
## healing across sources.
static func project_upkeep_heal(board_state: TCGBoardState, is_player: bool,
		card: TCGCardInstance) -> int:
	if card == null or card.definition == null or not card.is_alive():
		return 0
	if card.creature_state == Constants.CreatureState.PORTAL:
		return 0

	var raw: int = 0
	# MAX_HEAL short-circuits its own card's other heals exactly as the payout loop's `continue`
	# does — but not the two board-wide sources below, which are paid in separate passes.
	if card.has_active_stance_keyword(&"MAX_HEAL"):
		raw += maxi(card.max_hp - card.current_hp, 0)
	else:
		var regen_ability: CardAbility = find_active_regenerate_ability(card)
		var has_regen: bool = regen_ability != null or (&"REGENERATE" in card.definition.keywords)
		if has_regen and card.can_heal():
			raw += regenerate_amount(regen_ability)
		if card.has_active_stance_keyword(&"FORAGE"):
			raw += forage_amount(find_active_keyword_ability(card, &"FORAGE"))
		elif card.has_active_stance_keyword(&"SCAVENGER"):
			raw += 1

	if board_state != null:
		# A busking neighbour pays this creature +1 (SCAVENGER's adjacency spill).
		for neighbour: TCGCardInstance in board_state.get_adjacent_creatures(card):
			if neighbour.creature_state == Constants.CreatureState.PORTAL:
				continue
			if neighbour.has_active_stance_keyword(&"SCAVENGER"):
				raw += 1
		# MENDING is +1 per singing ally, to everyone on the side including the singers.
		for ally: TCGCardInstance in board_state.get_all_creatures(is_player):
			if ally.creature_state == Constants.CreatureState.PORTAL:
				continue
			if ally.has_active_stance_keyword(&"MENDING"):
				raw += 1

	if raw <= 0:
		return 0
	# definition.living_type, not the effective one — matching what the payout loop reads.
	var effective: int = HealResolver.resolve_heal(raw, card.definition.living_type)
	if effective <= 0:
		return 0
	# Cap at the room left FIRST, then take FIRE's suppression off what would actually have landed —
	# the same order heal_up_to_max applies them in, which is what keeps this exact rather than
	# approximately right (subtracting the pips before the cap over-reports on a nearly-full body).
	var capped: int = mini(effective, maxi(card.max_hp - card.current_hp, 0))
	return maxi(capped - card.element_stacks.get(Constants.ElementType.FIRE, 0), 0)


## Processes per-turn healing keywords for the side whose turn is starting.
static func run_healing_keywords(board_state: TCGBoardState, is_player: bool, stats: TCGMatchStats) -> void:
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.PORTAL:
			continue

		# TRANSMUTATION_WARD is NOT here any more. It was a flat +1 HP per turn, which made the
		# witches tick upward whether or not anything was happening to them; it is now a conversion
		# applied to incoming damage (TCGCardInstance._apply_transmutation_ward) — 1 point of every
		# damage source becomes 1 HP, growing max HP when the creature is already full. The ward
		# only pays out when the witch is actually being hit, which is what "ward" should mean.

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
			var regen_heal: int = card.heal_up_to_max(regen_amount)
			# Overflow past the cap becomes overheal when the granting ability asks for it (the
			# Enchanted Earth Corset), matching what `overheals` does on the FORAGE path below. Left
			# off, a regenerator still tops up to full and stops, exactly as Misha's Amulet always has.
			if regen_ability != null and regen_ability.overheals and regen_heal < regen_amount:
				card.add_overheal(regen_amount - regen_heal,
					regen_ability.ability_name if regen_ability.ability_name != "" else "Regenerate",
					EffectSource.GEAR)
				regen_heal = regen_amount
			if regen_heal > 0:
				stats.record_healing(card, regen_heal)

		# Healing keywords — use HealResolver for type interaction (damages undead).
		#
		# FORAGE's amount is read from the carrying ability's damage_modifier, falling back to the
		# historical 2 when it authors none. Every Gourmet forager leaves the field at 0 and so keeps
		# healing 2; the Trashfighter Ranger authors a 1. `overheals` on the same ability decides
		# whether the surplus stops at max HP or overflows into overheal — a property of the ability,
		# not of the keyword, so one guild's forager can overflow while another's tops up.
		var heal_amount: int = 0
		var heal_ability: CardAbility = null
		if card.has_active_stance_keyword(&"FORAGE"):
			heal_ability = find_active_keyword_ability(card, &"FORAGE")
			heal_amount = forage_amount(heal_ability)
		elif card.has_active_stance_keyword(&"SCAVENGER"):
			heal_amount = 1

		if heal_amount > 0:
			_apply_upkeep_heal(card, heal_amount, stats,
				heal_ability != null and heal_ability.overheals)

		# SCAVENGER spills to the neighbours (the Common Bard's "Pan Handle"): the same +1 HP the
		# carrier heals itself is also paid to each ALIVE creature directly beside it. Adjacency is
		# same side / same row / one slot either way (TCGBoardState.get_adjacent_creatures), and
		# because Minions are always spawned to the FRONT row and Icons to the BACK, a Minion
		# carrier's neighbours are always Minions — "adjacent minions" needs no class filter.
		# Stance-gated like the self-heal above: Pan Handle is a DEFENSE ability, so a busking bard
		# in ATTACK stance pays nobody. Routed through the same HealResolver path, so the shared
		# Living-type matrix applies to the neighbours too (Invariant #1) and an undead neighbour is
		# burned rather than topped up. Two adjacent carriers each pay the other, which is intended.
		if card.has_active_stance_keyword(&"SCAVENGER"):
			for neighbour: TCGCardInstance in board_state.get_adjacent_creatures(card):
				if neighbour.creature_state == Constants.CreatureState.PORTAL:
					continue
				_apply_upkeep_heal(neighbour, 1, stats)

		# AURA_FARM: +1 HP of cap growth per turn. Granted as OVERHEAL rather than a bigger printed
		# maximum (see TCGCardInstance.overheal) — it still adds a point of body every upkeep, but
		# damage erodes it and healing does not put it back.
		if card.has_active_stance_keyword(&"AURA_FARM"):
			card.add_overheal(1, "Aura Farm", "SELF")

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
				stats.record_healing(card, card.heal_up_to_max(mend_effective))
			elif mend_effective < 0:
				card.take_true_damage(-mend_effective)


## Applies one upkeep heal to one creature through the shared Living-type matrix, capping at max HP
## and recording the healing. Extracted so the SCAVENGER/FORAGE self-heal and the SCAVENGER
## adjacency spill can never disagree about the undead interaction or the stats bookkeeping.
static func _apply_upkeep_heal(card: TCGCardInstance, amount: int, stats: TCGMatchStats,
		overheals: bool = false) -> void:
	if amount <= 0:
		return
	var effective: int = HealResolver.resolve_heal(amount, card.definition.living_type)
	if effective > 0:
		var restored: int = card.heal_up_to_max(effective)
		# Overflow: whatever the cap refused becomes overheal rather than being thrown away, so a
		# forager at full HP keeps growing instead of ticking against a ceiling. Granted through
		# add_overheal so it is the same eroding, un-healable body AURA_FARM pays in.
		if overheals and restored < effective:
			card.add_overheal(effective - restored, "Forage", EffectSource.SELF)
			restored = effective
		stats.record_healing(card, restored)
	elif effective < 0:
		card.take_true_damage(-effective)


## The per-turn HP a FORAGE ability restores: its authored `keyword_value`, or the historical 2 when
## the ability leaves it unset. Read from the keyword parameter rather than a stat field — a number
## parked in damage_modifier would also change what the forager hits for (see
## CardAbility.get_keyword_count).
static func forage_amount(ability: CardAbility) -> int:
	if ability == null:
		return 2
	return maxi(1, ability.get_keyword_count(2))


## The ACTIVE ability carrying `keyword` on this creature, stance-aware, or null. Generalised from
## find_active_regenerate_ability so FORAGE (and any future parameterised upkeep keyword) can read
## its own parameter without a second copy of the stance rules.
static func find_active_keyword_ability(card: TCGCardInstance, keyword: StringName) -> CardAbility:
	var def: CardDefinition = card.definition
	if def == null:
		return null
	if def.passive_ability != null and def.passive_ability.keyword == keyword:
		return def.passive_ability
	if card.stance == Constants.Stance.ATTACK:
		if def.attack_ability != null and def.attack_ability.keyword == keyword:
			return def.attack_ability
	else:
		if def.defense_ability != null and def.defense_ability.keyword == keyword:
			return def.defense_ability
	for gear: Variant in [card.equipped_weapon, card.equipped_shield_gear, card.equipped_armor, card.equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null or gear_card.definition == null:
			continue
		var ga: CardAbility = gear_card.definition.get_gear_ability()
		if ga != null and ga.keyword == keyword:
			return ga
	return null


## TAKE_ROOT — the Trashfighter Witches' defense ability, resolved at the END of the carrier's turn.
##
## Every combat sub-turn the creature did NOT spend becomes max(1, keyword_value) points of
## OVERHEAL. It is the defensive face of the guild's speed identity: turns are the currency in both
## directions, so bracing converts unspent speed into body, and anything that taxes those turns
## (frost pips, a stun, a rival Beacon) shrinks the payout by exactly what it took — because
## `combat_turns_remaining` was derived from an effective speed those taxes had already reduced.
##
## DEFENSE stance only, via has_active_stance_keyword: the witch has to actually be bracing.
## Overheal rather than healing, so the growth erodes under damage and cannot be topped back up.
static func run_take_root(board_state: TCGBoardState, is_player: bool) -> void:
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.PORTAL or not card.is_alive():
			continue
		if not card.has_active_stance_keyword(&"TAKE_ROOT"):
			continue
		var unspent: int = maxi(card.combat_turns_remaining, 0)
		if unspent <= 0:
			continue
		var ability: CardAbility = find_active_keyword_ability(card, &"TAKE_ROOT")
		var per_turn: int = maxi(1, ability.get_keyword_count(1)) if ability != null else 1
		card.add_overheal(per_turn * unspent,
			ability.ability_name if (ability != null and ability.ability_name != "") else "Take Root",
			EffectSource.SELF)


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
	# keyword_value FIRST, damage_modifier as the legacy fallback — the same precedence FORAGE and
	# every other parameterised keyword uses. REGENERATE read damage_modifier alone, which parked a
	# keyword parameter in a STAT field: harmless on a passive or gear slot, but on an ATTACK ability
	# it would be a real damage buff, and it made the "one stat modifier per ability" canon
	# unstatable for a card that regenerates. Existing cards are unaffected (keyword_value defaults
	# to -1, so they still read damage_modifier).
	return maxi(1, ability.get_keyword_count(ability.damage_modifier))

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
