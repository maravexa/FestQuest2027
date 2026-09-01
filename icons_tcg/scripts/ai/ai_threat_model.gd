## AIThreatModel — what the OPPONENT can still do to this side, priced from public information.
##
## The first (and so far only) threat it models is the multi-AoE burst: specials cost 1 SP flat and
## the pool is SPAWN_POINTS_PER_TURN (4), so a deck holding enough sweepers can fire three or four
## whole-board AoEs in a single turn — Elemental Storm's Blizzard + Firestorm + Thunderstorm is the
## canonical wipe. The AI used to have no concept of this: it spawned wide into a loaded deck and
## ended its combat with every body left in ATTACK stance (no defense-ability shield), which is
## exactly the board a saved-up volley erases. Consumers:
##
##   • AIPlayScorer — dampens overextending spawns while a burst is live (feature "aoe_threat"),
##     and uses estimated_aoe_damage() to drive the joint volley pass (feature "aoe_combo");
##   • TCGMatchManager._brace_against_aoe — braces ATTACK-stance bodies after combat.
##
## What counts as "knowable": the opponent's DECK LIST and their public graveyard. Copies are
## counted over deck + hand POOLED — mathematically identical to (starting list − graveyard − board),
## so no draw-order or hand information leaks. Full-deck-list knowledge is the standard the AI
## design already grants (docs/AI_LOGIC.md, AIDeckAnalyzer runs over the whole deck at match start).
class_name AIThreatModel
extends RefCounted

## A burst below this many castable sweepers is ordinary removal, not the saved-up volley this
## model exists to warn about — one AoE is a fact of life every board accepts.
const BURST_MIN_COPIES: int = 2

## Per-body damage assumed for an ALL_ENEMIES damage special that carries no SPECIAL_PREVIEW number
## and no dynamic formula below. There are none in S25 today; this keeps a future unpreviewed
## sweeper visible to the threat model instead of invisible (the round-37 lesson: a mechanic the
## AI cannot see returns ~0 from every sweep no matter how strong it is).
const UNPREVIEWED_AOE_DAMAGE: int = 3


## Instant per-body damage an ALL_ENEMIES special would deal, BEFORE per-target resists — a threat
## estimate, not a resolver mirror. 0 for anything that is not a whole-enemy-side damage special
## (stun sweepers, buffs, single-target cards). Element pips are deliberately excluded: they are
## delayed damage and the burst question is "what dies THIS turn".
static func estimated_aoe_damage(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	caster_side: bool
) -> int:
	if card_def == null or card_def.card_class != Constants.CardClass.SPECIAL:
		return 0
	if card_def.special_target_type != Constants.SpecialTarget.ALL_ENEMIES:
		return 0
	var profile: Dictionary = SpecialResolver.SPECIAL_PREVIEW.get(card_def.id, {})
	if profile.has("damage"):
		return int(profile["damage"])
	# Dynamic damage: Forest Stampede scales with the caster's own live board (see its resolver
	# arm — 3 + herd/4, counted before any damage resolves).
	if card_def.id == &"tf_special_forest_stampede":
		var herd: int = 0
		for ally: TCGCardInstance in board_state.get_all_creatures(caster_side):
			if ally != null and ally.is_alive():
				herd += 1
		@warning_ignore("integer_division")
		return 3 + herd / 4
	# Heals, buffs, and the stun/dispel family have no damage entry and deal none.
	if profile.has("heal") or profile.get("heal_to_full", false) or profile.has("buffs"):
		return 0
	if _is_known_nondamage_aoe(card_def.id):
		return 0
	return UNPREVIEWED_AOE_DAMAGE


## ALL_ENEMIES specials that genuinely deal no damage: board-wide stuns and the tempo-only casts.
## Kept as an explicit list so the UNPREVIEWED_AOE_DAMAGE fallback above only ever fires for a card
## nobody has classified yet.
static func _is_known_nondamage_aoe(id: StringName) -> bool:
	return id in [
		&"bc_special_showstopper",
		&"s26_mf_special_mass_yawn",
	]


## The opponent's remaining single-turn AoE volley against `own_side`, from public information:
##   { "copies": int,        # unspent ALL_ENEMIES damage sweepers (deck + hand, by card id)
##     "burst_copies": int,  # how many could legally fire in ONE turn (SP pool / 1 SP each)
##     "burst_damage": int } # summed per-body damage of the strongest such volley, pre-resist
##
## Cheap: one pass over the opponent's deck + hand, called at most a few times per turn.
static func incoming_aoe_burst(board_state: TCGBoardState, own_side: bool) -> Dictionary:
	var enemy_side: bool = not own_side
	var damages: Array[int] = []
	for pile: Array in [board_state.get_deck(enemy_side), board_state.get_hand(enemy_side)]:
		for inst: TCGCardInstance in pile:
			if inst == null or inst.definition == null:
				continue
			var dmg: int = estimated_aoe_damage(inst.definition, board_state, enemy_side)
			if dmg > 0:
				damages.append(dmg)
	damages.sort()
	damages.reverse()
	var burst_copies: int = mini(damages.size(), Constants.SPAWN_POINTS_PER_TURN)
	var burst_damage: int = 0
	for i: int in range(burst_copies):
		burst_damage += damages[i]
	return {"copies": damages.size(), "burst_copies": burst_copies, "burst_damage": burst_damage}


## True when the modeled burst is worth reacting to at all (see BURST_MIN_COPIES).
static func burst_is_live(burst: Dictionary) -> bool:
	return int(burst.get("burst_copies", 0)) >= BURST_MIN_COPIES


## Keywords whose value STANDS between turns while their carrier holds ATTACK stance: the
## side-wide broadcast auras (AuraCalculator.compute_broadcasts) and the DESPAWN spawn-point tax.
## has_printed_stance_keyword / has_keyword are stance-aware, so bracing such a carrier switches
## the effect off for the whole opponent turn — a trade the post-combat AoE brace must not make on
## its own (the standing value is a judgment call, not a shield count).
const ATTACK_STANCE_STANDING_KEYWORDS: Array[StringName] = [
	&"DESPAWN", &"VALOR", &"COMMAND", &"INSPIRATION", &"INSPIRE", &"RALLY",
	&"TENURE", &"MAGNUM_OPUS",
]


## True when `creature`'s printed ATTACK ability carries a standing effect the brace would turn
## off. Gear-granted keywords are never stance-gated and passives are always live, so only the
## attack-slot ability matters here.
static func has_attack_stance_standing_effect(creature: TCGCardInstance) -> bool:
	if creature == null or creature.definition == null or creature.definition.attack_ability == null:
		return false
	return creature.definition.attack_ability.keyword in ATTACK_STANCE_STANDING_KEYWORDS
