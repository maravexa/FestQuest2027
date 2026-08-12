## AIBurrowPlanner — decides when the AI surfaces a BURROW creature to attack, when it dives
## back under, and which of its own creatures it is willing to trade away for board space.
## Split out of AIController so the risk math lives in one testable place and is shared by the
## combat loop (surfacing) and the stance chooser (expendable creatures swing all-out).
##
## Why this exists: every creature spawns in DEFENSE stance, and a burrowed creature reports
## can_attack() == false, so the AI combat loop used to skip it outright — a Trashfighters
## Scraphopper would sit underground for the entire match, never attacking and never trading,
## while the player's board grew. The AI now evaluates surfacing on every combat phase.
class_name AIBurrowPlanner
extends RefCounted

# ---------------------------------------------------------------------------
# Tuning
# ---------------------------------------------------------------------------

## Surface outright at or above this score.
const SURFACE_THRESHOLD: float = 4.0
## Stay underground at or below this score.
const SURFACE_HOLD_THRESHOLD: float = -2.0
## Between the two thresholds the call is a coin flip — this is the "every now and then"
## risk-taking that keeps a burrowed creature from being 100% predictable to the player.
const SURFACE_MAYBE_CHANCE: float = 0.35

## A swing that kills something outright is the main reason to come up.
const KILL_BONUS: float = 5.0
## Nothing on the enemy board to block: surfacing is free damage to the player's face.
const FREE_FACE_BONUS: float = 5.0
## Per point of damage the creature would put on the board across all its swings.
const DAMAGE_WEIGHT: float = 0.75
## Applied when a single enemy swing would kill the creature once it leaves the burrow.
const LETHAL_RISK_PENALTY: float = -4.0
## Per point of the biggest enemy hit when that hit would NOT be lethal.
const RISK_WEIGHT: float = 0.5
## A creature must be worth less than this fraction of the card it is blocking before the AI
## writes it off as a sacrifice.
const EXPENDABLE_MARGIN: float = 0.9

# ---------------------------------------------------------------------------
# Burrow state
# ---------------------------------------------------------------------------

## True when the creature is underground right now (BURROW active in its current stance).
static func is_burrowed(creature: TCGCardInstance) -> bool:
	return creature.has_active_stance_keyword(&"BURROW")

## True when switching to ATTACK stance would actually lift this creature's BURROW.
##
## BURROW carried top-level, on the passive ability, or on the attack ability stays active in
## ATTACK stance, so such a creature can never surface — asking it to would spin the combat
## loop without it ever landing a hit. Only a BURROW on the defense_ability (Scraphopper's
## "Burrow", the shipped case) is stance-gated and can be shed.
static func can_release_burrow(creature: TCGCardInstance) -> bool:
	var def: CardDefinition = creature.definition
	if def == null:
		return false
	if &"BURROW" in def.keywords:
		return false
	if def.passive_ability != null and def.passive_ability.keyword == &"BURROW":
		return false
	if def.attack_ability != null and def.attack_ability.keyword == &"BURROW":
		return false
	return def.defense_ability != null and def.defense_ability.keyword == &"BURROW"

# ---------------------------------------------------------------------------
# Surfacing
# ---------------------------------------------------------------------------

## Decides whether a burrowed creature should surface into ATTACK stance and fight this
## combat phase. Called once per activation, before the creature's first swing.
##
## `rng` is the calling seat's own generator (AIController.rng). It is optional only so a caller
## that has no controller can still ask; every in-engine call passes one, because the AI must not
## draw from the engine's global RNG (which TCGMatchManager seeds for LAN reproducibility).
static func should_surface(
	attacker: TCGCardInstance,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode,
	tier: int,
	rng: RandomNumberGenerator = null
) -> bool:
	if not can_release_burrow(attacker):
		return false

	# Sacrifice mode short-circuits the risk math: the board is full, better creatures are
	# stuck in hand, and this one is worth less than what it is blocking. It is a stall body
	# holding a slot hostage, so it swings regardless of how the trade goes — dying is the
	# point, and it adds damage on the way out.
	if is_expendable(attacker, board_state, mode):
		return true

	var score: float = AIPersonalityProfile.for_mode(mode).surface_bias

	var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, attacker.controller_is_player)
	var damage: int = surfaced_attack(attacker)
	var swings: int = maxi(1, surfaced_speed(attacker))

	if targets.is_empty():
		# Undefended player: surfacing converts a stall body into face damage.
		score += FREE_FACE_BONUS
	else:
		for target: TCGCardInstance in targets:
			if damage >= target.current_hp + target.current_shield:
				score += KILL_BONUS
				break
	score += float(damage * swings) * DAMAGE_WEIGHT

	# Retaliation risk — but only for a creature that would be stuck above ground. Diving back
	# under costs a combat sub-turn, so a multi-swing burrower (Scraphopper is speed 2 in ATTACK
	# stance) hits once and re-buries itself inside the same combat phase and is never exposed on
	# the player's turn. A single-swing burrower has no spare sub-turn: coming up means eating the
	# whole enemy board's attention, which is what the risk term prices in.
	if swings <= 1:
		var incoming: int = biggest_enemy_hit(board_state, attacker.controller_is_player)
		if incoming > 0:
			if incoming >= surfaced_toughness(attacker):
				score += LETHAL_RISK_PENALTY
			else:
				score -= float(incoming) * RISK_WEIGHT

	# Lower difficulty tiers read the board less reliably and hide more often.
	if tier <= 2:
		score -= float(3 - tier)

	if score >= SURFACE_THRESHOLD:
		return true
	if score <= SURFACE_HOLD_THRESHOLD:
		return false
	return (rng.randf() if rng != null else randf()) < SURFACE_MAYBE_CHANCE

## Decides whether a surfaced creature spends its REMAINING combat sub-turns diving back
## under instead of swinging again. Called after each swing, only while sub-turns are left.
##
## The safe default is to take one swing and re-burrow with the second — that is the whole
## value of a multi-attack burrower (Scraphopper attacks at speed 2 in ATTACK stance thanks
## to Fury). Two cases keep it up: a sacrifice creature (it is trading itself away anyway),
## and a swing that would kill something outright (a dead attacker can't retaliate, which is
## better protection than the burrow).
static func should_reburrow(
	attacker: TCGCardInstance,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> bool:
	if not can_release_burrow(attacker):
		return false
	if is_expendable(attacker, board_state, mode):
		return false
	# Undefended player: keep swinging at the face. Whatever the player spawns in reply lands
	# asleep, so there is little to hide from next turn anyway.
	var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, attacker.controller_is_player)
	if targets.is_empty():
		return false
	# The creature is already in ATTACK stance here, so effective attack needs no adjustment.
	var damage: int = attacker.get_effective_attack()
	for target: TCGCardInstance in targets:
		if damage >= target.current_hp + target.current_shield:
			return false
	return true

# ---------------------------------------------------------------------------
# Sacrifice / board space
# ---------------------------------------------------------------------------

## True when the AI should treat this creature as a trade-away: its row is full, a stronger
## creature is stranded in hand behind it, and this one is worth meaningfully less than what
## it is blocking. Such a creature stops playing for survival — it swings in ATTACK stance to
## squeeze out damage, and clearing the slot by dying is a win, not a loss.
static func is_expendable(
	creature: TCGCardInstance,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> bool:
	var blocked_value: float = best_blocked_hand_value(board_state, mode, creature.controller_is_player)
	if blocked_value <= 0.0:
		return false  # Nothing stranded in hand — no reason to throw anything away.
	var own_value: float = AIEvaluator.evaluate_card_value(creature, board_state, mode)
	return own_value < blocked_value * EXPENDABLE_MARGIN

## Value of the best creature stranded in `side`'s hand because its row is full (0.0 when
## nothing is blocked). Minions need a front-row slot, Icons a back-row slot, matching the
## row choice in AIPlayScorer._score_spawn. Spawn points are deliberately ignored: points
## refresh every turn, board space does not, so space is the constraint worth trading for.
## `side` is the seat the AI is playing (false = the opponent seat, the only seat a
## single-player match ever runs the AI on).
static func best_blocked_hand_value(
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode,
	side: bool = false
) -> float:
	var best: float = 0.0
	for card: TCGCardInstance in board_state.get_hand(side):
		var row: Constants.BoardRow = Constants.BoardRow.FRONT
		match card.definition.card_class:
			Constants.CardClass.ICON:
				row = Constants.BoardRow.BACK
			Constants.CardClass.MINION:
				row = Constants.BoardRow.FRONT
			_:
				continue  # Gear and specials don't need a board slot.
		if board_state.get_spawn_slot(side, row, false) >= 0:
			continue  # There is still room for this one — it isn't blocked.
		best = maxf(best, AIEvaluator.evaluate_card_value(card, board_state, mode))
	return best

# ---------------------------------------------------------------------------
# Stat projection helpers
# ---------------------------------------------------------------------------

## Projected attack once the creature is in ATTACK stance. get_effective_attack() only folds
## in the attack ability's damage_modifier while the creature is actually in ATTACK stance,
## so it is added here for a creature still sitting in DEFENSE. Mirrors the RESEARCH
## exception in TCGCardInstance.get_effective_attack (a Scholar's modifier is a grant to an
## ally, not self-damage).
static func surfaced_attack(creature: TCGCardInstance) -> int:
	var total: int = creature.get_effective_attack()
	if creature.stance != Constants.Stance.ATTACK:
		var ability: CardAbility = creature.definition.attack_ability
		if ability != null and ability.keyword != &"RESEARCH":
			total += ability.damage_modifier
	return maxi(total, 0)

## Projected combat sub-turns once the creature is in ATTACK stance: swap the defense
## ability's speed modifier for the attack ability's (Scraphopper's Fury is +1, taking it from
## one swing to two). An estimate only — the frost/floor clamping inside get_effective_speed
## is applied before this adjustment, which is close enough for scoring.
static func surfaced_speed(creature: TCGCardInstance) -> int:
	var total: int = creature.get_effective_speed()
	if creature.stance != Constants.Stance.ATTACK:
		var def: CardDefinition = creature.definition
		if def.attack_ability != null:
			total += def.attack_ability.speed_modifier
		if def.defense_ability != null:
			total -= def.defense_ability.speed_modifier
	return maxi(total, 0)

## Projected effective HP once the creature is above ground: current HP plus the shield it would
## still be carrying. A defense ability's shield_modifier is shed on the way up (switch_stance
## reduces current_shield by the delta), so a creature whose shell comes from its defense stance
## is more fragile surfaced than its current numbers suggest. Floored at 1 so the lethality test
## never reads a creature as already dead.
static func surfaced_toughness(creature: TCGCardInstance) -> int:
	var total: int = creature.current_hp + creature.current_shield
	if creature.stance != Constants.Stance.ATTACK:
		var ability: CardAbility = creature.definition.defense_ability
		if ability != null:
			total -= ability.shield_modifier
	return maxi(total, 1)

## Biggest single hit the opposing board could land on `side` next turn — the yardstick for
## how dangerous it is to leave the burrow. Uses each enemy's ATTACK-stance potential, since
## the opponent is free to flip stance before swinging. `side` is the seat the AI is playing
## (false = the opponent seat), so the enemies are the other seat's creatures.
static func biggest_enemy_hit(board_state: TCGBoardState, side: bool = false) -> int:
	var worst: int = 0
	for enemy: TCGCardInstance in board_state.get_all_creatures(not side):
		if not enemy.is_alive():
			continue
		worst = maxi(worst, surfaced_attack(enemy))
	return worst
