## AIBurrowPlanner — decides when the AI surfaces a UNTARGETABLE creature to attack, when it dives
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

## Surfacing to SCREEN — the defensive half of the decision (see should_surface_to_screen).
##
## Untargetability protects the creature; it does not protect the side. A board where every body is
## burrowed presents the enemy with no legal creature targets at all, so the front-row-first rule
## sends every enemy swing straight at the face. Below a health fraction this bad, a burrowed body is
## worth more standing in the way than it is worth alive.
const SCREEN_HP_FRACTION: float = 0.45
## …or, regardless of fraction, once the face would not survive this many more turns of the incoming
## board. Two, so the AI stands up on the turn BEFORE lethal rather than the turn of it.
const SCREEN_LETHAL_TURNS: int = 2
## Score added when screening is warranted. Larger than LETHAL_RISK_PENALTY on purpose: losing the
## creature is the accepted price, so the risk term must not be able to talk the AI back underground.
const SCREEN_BONUS: float = 9.0

# ---------------------------------------------------------------------------
# Burrow state
# ---------------------------------------------------------------------------

## True when the creature is underground right now (UNTARGETABLE active in its current stance).
static func is_burrowed(creature: TCGCardInstance) -> bool:
	return creature.has_active_stance_keyword(&"UNTARGETABLE")

## True when switching to ATTACK stance would actually lift this creature's UNTARGETABLE.
##
## MIRRORS TCGCardInstance._stance_slots_grant EXACTLY, and must keep doing so. That resolver's rule
## is: if the ATTACK or DEFENSE slot claims a keyword, the STANCE decides and the top-level
## `keywords` array is not consulted at all; only when neither slot claims it do the passive slot and
## the printed array answer, and both of those are stance-blind.
##
## So UNTARGETABLE is releasable in exactly one shape — claimed by the defense slot and not by the attack
## slot. Everything else is either always-on (nothing to shed) or unaffected by standing up.
##
## The earlier version of this function tested the printed `keywords` array FIRST and bailed out if
## UNTARGETABLE appeared there. That reads as a reasonable safety check and is wrong, because the engine
## does not consult the array once a slot has claimed the keyword. A card printing UNTARGETABLE in its
## keywords array *and* on its defense slot — a redundant but entirely legal authoring choice — is
## stance-gated as far as combat is concerned, while this function called it unshakeable. The AI then
## refused to surface it, ever: `should_surface` returns false on the first line, the combat loop
## breaks out of the activation, and the creature spends the whole match underground contributing
## nothing. That is the whole of the 30-point Trashfighters Fury collapse in the r061 sweep — one
## keyword added to a printed list, and a planner that read the list before the slots.
static func can_release_burrow(creature: TCGCardInstance) -> bool:
	var def: CardDefinition = creature.definition
	if def == null:
		return false
	# Active in ATTACK stance too, so surfacing sheds nothing — never ask it to.
	if def.attack_ability != null and def.attack_ability.keyword == &"UNTARGETABLE":
		return false
	return def.defense_ability != null and def.defense_ability.keyword == &"UNTARGETABLE"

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

	# Screening short-circuits the risk math for the opposite reason sacrifice does: the creature is
	# not coming up to deal damage, it is coming up to BE a target. Checked before the offensive
	# scoring because none of those terms describe what it is being asked to do.
	if should_surface_to_screen(attacker, board_state):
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

## True when this burrowed creature should stand up purely to BE HIT — a meat shield in front of the
## face and the Icons behind it.
##
## The mechanic this exists to answer: UNTARGETABLE makes a creature untargetable, and the front-row-first
## targeting rule sends an attacker at the face only when it has NO legal creature target. A side
## whose whole board is underground has therefore made itself an empty board as far as the enemy is
## concerned — it takes the full incoming swing total to the face every turn while its creatures
## watch, untouched and untouchable. That is a losing use of untargetability, and it is exactly the
## behaviour reported from live play: a full row of Scraphoppers hiding while the player is chipped
## out from under them.
##
## Two triggers, either sufficient:
##   • the face is already below SCREEN_HP_FRACTION of its maximum;
##   • the incoming board would end the match within SCREEN_LETHAL_TURNS at its current output.
##
## Both are gated on there being nothing else to hit — a side that still has a targetable body up is
## already screening with it, and there is no reason to spend a second one.
static func should_surface_to_screen(attacker: TCGCardInstance, board_state: TCGBoardState) -> bool:
	if board_state == null:
		return false
	var side: bool = attacker.controller_is_player
	# Is anyone OTHER THAN THIS CREATURE standing in the way? If so the enemy already has a target
	# and there is no reason to spend a second body.
	#
	# The exclusion is what makes this function answer correctly in both directions. Asked while
	# burrowed it changes nothing (a burrowed creature is not a target anyway). Asked by a creature
	# that has ALREADY surfaced — which is how should_reburrow uses it — it is the difference between
	# "is anything screening?" (trivially yes: me) and the question actually being asked, "if I dive
	# back under, is anything left?"
	if not screen_targets(board_state, side, attacker).is_empty():
		return false
	var incoming: int = incoming_face_damage(board_state, side)
	if incoming <= 0:
		return false            # Nothing on the board can reach the face — stay hidden.
	var hp: int = board_state.get_hp(side)
	var max_hp: int = maxi(board_state.get_max_hp(side), 1)
	if float(hp) / float(max_hp) <= SCREEN_HP_FRACTION:
		return true
	return hp <= incoming * SCREEN_LETHAL_TURNS


## `side`'s creatures that the ENEMY can currently legally attack. Empty means the enemy's next swing
## goes to the face. Asked through can_be_targeted_by so it answers the same question the targeting
## code does — UNTARGETABLE, UNTARGETABLE, STEALTH, UNTARGETABLE_UNTIL_LAST and sleeping Icons all count as "not there".
##
## `exclude` drops one creature from the count — the one deciding whether IT should be the screen.
static func screen_targets(board_state: TCGBoardState, side: bool,
		exclude: TCGCardInstance = null) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	for creature: TCGCardInstance in board_state.get_all_creatures(side):
		if creature == exclude or not creature.is_alive():
			continue
		if creature.creature_state == Constants.CreatureState.PORTAL:
			continue
		if creature.can_be_targeted_by(not side):
			out.append(creature)
	return out


## Total damage the enemy board would put into `side`'s face next turn if nothing blocked it: every
## live enemy's ATTACK-stance output, times the swings it would get. The opponent is free to flip
## stance before swinging, so the ATTACK-stance projection is the honest one to plan against.
static func incoming_face_damage(board_state: TCGBoardState, side: bool) -> int:
	var total: int = 0
	for enemy: TCGCardInstance in board_state.get_all_creatures(not side):
		if not enemy.is_alive():
			continue
		if enemy.creature_state == Constants.CreatureState.PORTAL:
			continue
		total += surfaced_attack(enemy) * maxi(1, surfaced_speed(enemy))
	return total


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
	# Screening: it came up to be a target and diving would undo that on the same turn. Re-asked
	# rather than remembered, because the swings it just took may have cleared the board that made
	# screening necessary — in which case it dives as usual.
	if should_surface_to_screen(attacker, board_state):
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
## so it is added here for a creature still sitting in DEFENSE. Mirrors the AMPLIFY
## exception in TCGCardInstance.get_effective_attack (a Scholar's modifier is a grant to an
## ally, not self-damage).
static func surfaced_attack(creature: TCGCardInstance) -> int:
	var total: int = creature.get_effective_attack()
	if creature.stance != Constants.Stance.ATTACK:
		var ability: CardAbility = creature.definition.attack_ability
		if ability != null and ability.keyword != &"EMPOWER_ICON":
			total += ability.damage_modifier
	return maxi(total, 0)

## Projected combat sub-turns once the creature is in ATTACK stance: swap the defense ability's
## contribution for the attack ability's. An estimate only — the frost/floor clamping inside
## get_effective_speed is applied before this adjustment, which is close enough for scoring.
##
## Two things move across a stance flip, and reading only the first was a real bug. The authored
## `speed_modifier` field is the obvious one. The other is the SPEED KEYWORDS, which are stance-gated
## exactly like every other slot keyword: FURY (+1) and HERDSTRIKE (+current HP) sit in an ability
## slot, so a creature whose attack slot carries one is slower in DEFENSE than it will be the moment
## it stands up — and this function is asked the question precisely while it is still crouched.
##
## Scraphopper is the case that caught it. Its attack slot carried Fury (+1 as an authored modifier)
## and was projected at 2 swings; when that slot was re-tuned to Herdstrike (+1 per HP, a keyword) the
## projection silently fell to 1 — which flipped `should_surface`'s `swings <= 1` branch on, charged
## the full retaliation penalty against every surfacing decision, and left the whole deck underground
## for the match. The card had in fact become FASTER surfaced, not slower.
static func surfaced_speed(creature: TCGCardInstance) -> int:
	var total: int = creature.get_effective_speed()
	if creature.stance == Constants.Stance.ATTACK:
		return maxi(total, 0)
	var def: CardDefinition = creature.definition
	if def == null:
		return maxi(total, 0)
	if def.attack_ability != null:
		total += def.attack_ability.speed_modifier
	if def.defense_ability != null:
		total -= def.defense_ability.speed_modifier
	total += _stance_speed_keyword_delta(creature, def.attack_ability)
	total -= _stance_speed_keyword_delta(creature, def.defense_ability)
	return maxi(total, 0)


## Sub-turns a slot's speed KEYWORD is worth to this creature, or 0 when the slot carries none.
## Mirrors the HERDSTRIKE arm of TCGCardInstance.get_effective_speed — the two must agree,
## because this function exists to predict that one across a stance the creature is not in yet.
##
## Only the slot-borne case is answered. A speed keyword printed top-level (or on the passive slot)
## is stance-blind, so it is already inside get_effective_speed's answer and adding it again here
## would double-count it.
static func _stance_speed_keyword_delta(creature: TCGCardInstance, ability: CardAbility) -> int:
	if ability == null:
		return 0
	match ability.keyword:
		&"HERDSTRIKE":
			return creature.current_hp
		_:
			return 0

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
