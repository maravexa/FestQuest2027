## AIPlayScorer — per-turn action scoring for AI decision-making.
## Supports front/back row board structure, spawn point economy,
## summoning sickness awareness, and element stack awareness.
class_name AIPlayScorer
extends RefCounted

# ---------------------------------------------------------------------------
# Whole-side special valuation (see _board_value_bonus)
# ---------------------------------------------------------------------------
# Calibrated against the flat base of 5.0 that every special starts from, so a well-aimed special
# roughly doubles its score and a wasted one falls below the "spawn a creature instead" line.

## Returned when a non-targeted special would affect nothing at all — an AoE with no enemies on the
## board, a buff with no allies, a heal on an undamaged side. It doubles as the "unplayable"
## sentinel: _score_special drops such a special from the plan entirely rather than merely ranking
## it last, because a penalty is only a preference and the personalities with a large enough
## special bonus (CONTROL +3, COUNTERSTEAL +4) simply outbid it and burned the card on an empty board.
const NO_TARGET_PENALTY: float = -8.0
## Per point of previewed AoE damage (post-resist, per the shared preview).
const DAMAGE_PER_POINT: float = 0.5
## Per point of previewed healing, already trimmed for over-heal.
const HEAL_PER_POINT: float = 0.4
## Per spawn point a special grants into the CURRENT pool (Blood Ritual). Sits between healing and
## damage on the same per-point scale: a point of SP buys board, but only if there is a card in hand
## worth spending it on, so it is not priced above a point of face damage.
const SP_PER_POINT: float = 0.45
## What giving a body away costs, priced off its OFFENCE only — its HP is the payout, so charging for
## HP as well would bill the same stat twice and make every healthy body look expensive.
## Weighted above SP_PER_POINT on purpose: attack and HP correlate, so a lighter weight let the
## biggest Icon outrank an ordinary trader simply by paying more SP — the exact misplay this pick
## exists to prevent. At this weight only genuinely low-attack bodies price out as worth cashing in.
const SACRIFICE_ATTACK_WEIGHT: float = 1.2
## Flat cost of losing a body at all, whatever its stats: a board presence, a blocker and a future
## swing. Without it the AI trades a spare wall for a trickle of SP it may not even spend.
const SACRIFICE_BODY_COST: float = 1.0
## Per friendly body a stat buff would actually land on.
const BUFF_PER_BODY: float = 1.2
## Per point of enemy effective attack on the board, for damage-RESISTANCE buffs only — their value
## is what they prevent, which is a function of incoming damage rather than of your own board size.
const RESIST_PER_ENEMY_DAMAGE: float = 0.35
## Per body a whole-side special touches when its outcome carries NO previewable number — the
## stun / dispel / recall / resurrect family, which is deliberately absent from
## SpecialResolver.SPECIAL_PREVIEW because there is no damage or heal figure to show the player.
## Without this they scored NO_TARGET_PENALTY against a full board and the AI refused to cast them.
const UNPREVIEWABLE_PER_BODY: float = 1.5
## Per element pip a special applies, expressed in the same currency as DAMAGE_PER_POINT. A poison
## pip ticks POISON_TICK_DAMAGE (1.0) once per round and is unresisted, so it is priced as slightly
## MORE than a point of instant damage — the damage arrives late but bypasses shields entirely.
const STACK_PIP_VALUE: float = 0.6

# ---------------------------------------------------------------------------
# Single-target special valuation (see _pick_single_target)
# ---------------------------------------------------------------------------

## Added when the previewed damage would finish the chosen target outright (through its shield).
const SINGLE_TARGET_KILL_BONUS: float = 4.0
## Weight on a SPEED grant's payoff when the AI decides where to hang it. A grant of +N SPD buys the
## receiver N extra swings, so it is priced as N x that creature's own swing_value() — which is why
## the AI concentrates every speed source it holds on ONE body instead of spreading them.
##
## Deliberately below 1.0: a speed grant is worth its swings only if the creature survives to take
## them, and it does nothing at all on a turn the receiver has no target.
const SPEED_GRANT_WEIGHT: float = 0.55

## Weight on the ALLIES' swing values when pricing a side-wide SPEED buff (Horn of Fury, Feral Rage).
## Lower than SPEED_GRANT_WEIGHT per point because a side-wide buff cannot choose its receivers —
## it pays out across whatever is on the board, big hitters and 1-damage chaff alike.
const SPEED_BUFF_PER_SWING: float = 0.35

## Gear is persistent investment, so an Icon gets the default edge over a Minion when both are
## legal receivers. Explicit synergies (speed on a much stronger hitter, Scraphunter engines) can
## still outbid this rather than being flattened into a hard rule.
const ICON_GEAR_PRIORITY_BONUS: float = 2.5

## Forest Stampede turns each surviving defender's stance bonus off before the following combat
## wave. Price that setup separately from its three damage so the AI leads with it when defenders
## are actually braced, including a single high-value defender below the generic AoE hold floor.
const FOREST_STAMPEDE_DEFENDER_VALUE: float = 1.5

## Weight on the candidate's threat score when comparing otherwise-equal targets. Deliberately small
## against DAMAGE_PER_POINT so a lethal or high-damage hit still outranks "the scariest body".
const THREAT_TIEBREAK_WEIGHT: float = 0.15

## Applied to equipping a HEAL-element weapon while the far side has no undead body to point it at.
## Large enough to drive the equip under MIN_ACTION_SCORE from the 8.0 ceiling a DEFENSIVE awake
## equip reaches (3.0 base + 2.0 awake + 3.0 gear_flat_adjust), so the plan DROPS the action rather
## than merely ranking it low — the same reasoning as NO_TARGET_PENALTY's comment above.
const HEAL_WEAPON_WRONG_TARGET_PENALTY: float = -12.0
## Per targetable UNDEAD body on the far side, for that same weapon: there the heal reverses into
## 150% damage (Constants.HealEffMatrix), which is a real upgrade over a physical swing.
const HEAL_WEAPON_PER_UNDEAD: float = 1.0

# ---------------------------------------------------------------------------
# Execution quality by difficulty tier
# ---------------------------------------------------------------------------

## An action scored below this is dropped from the plan rather than played. The apply loop in
## TCGMatchManager executes every action it is handed, so without this cut every "don't play this"
## penalty the scorers compute — NO_TARGET_PENALTY, the -10 for an empty source graveyard, the -10
## for a single-target special with nothing to aim at — only ever reordered the plan and the card
## was played anyway. 0.0 is the natural line: every action that does something lands positive, and
## only the penalised ones fall through it.
##
## Note this cut runs BEFORE the spawn-point budget pass, so a Common (0-cost) support card that
## scored negative is still dropped — being free is not a reason to play a card that does nothing.
const MIN_ACTION_SCORE: float = 0.0

## Score charged per spawn point a Gear or Special costs. Matches the 1.5-per-point slope the spawn
## side already uses (see _score_spawn's `(3 - cost) * 1.5`), so a point is worth the same wherever
## it is spent. Deliberately a penalty anchored at zero rather than a cheapness bonus: a Common
## support card costs 0 points and so scores exactly as it did before the support ladder existed,
## which keeps this change a cost mechanic rather than a rewrite of the AI's card preferences.
const SUPPORT_COST_WEIGHT: float = 1.5

## Lower tiers sample the top three (Common) or two (Odd/Rare) viable choices.
## Exotic/Tournament execution always takes the highest score.
static func choice_width(tier: int) -> int:
	return 3 if tier <= 1 else (2 if tier < 4 else 1)

static func ranked_choice_index(tier: int, count: int, rng: RandomNumberGenerator) -> int:
	var width: int = mini(choice_width(tier), count)
	if width <= 1 or rng == null:
		return 0
	return rng.randi_range(0, width - 1)

## From this tier upward the AI evaluates single-target specials properly (see _pick_single_target).
## Below it the pick stays naive — the leftmost valid body — which is a readable, exploitable tell
## and exactly the kind of execution gap a low tier is meant to have.
const SMART_SPECIAL_TARGET_TIER: int = 3

# ---------------------------------------------------------------------------
# Board-clearing AoE: the momentum brake (see _aoe_momentum_adjust)
# ---------------------------------------------------------------------------
# Whole-enemy-side specials exist for ONE design reason: the original game had no SPECIAL class at
# all, and playtesting showed that whoever built early board momentum simply won. Arrow Volley,
# Thunderstorm and their per-guild siblings were added as the counter — the answer to being run
# over, not a damage filler. The scorer used to value them purely by previewed damage, so the AI
# fired its only sweeper into the first one or two bodies it saw and had nothing left when the
# board actually got away from it. These constants make it hold the card until being overwhelmed
# is the situation it is answering.

## Fewer enemy bodies than this and a board-clearing AoE is deliberately held rather than spent.
## Two is the floor at which a sweeper beats a single-target answer.
const AOE_MIN_ENEMY_BODIES: int = 2
## Charged against an AoE cast below that floor. Large enough to push a typical sweeper under
## MIN_ACTION_SCORE (base 5.0 − support cost + a one-body damage bonus), so the card is HELD rather
## than merely deprioritised — the plan is executed verbatim, so a preference would still spend it.
const AOE_HOLD_PENALTY: float = 6.0
## Per body of enemy board ADVANTAGE (their live bodies minus ours). This is the "interrupt their
## momentum" term: the further behind on board the AI is, the more a sweeper is worth relative to
## adding one more body of its own. It is what makes a second sweeper in the same turn — the
## "double tap" that clears the commons outright — outbid a spawn when the AI is genuinely buried.
const AOE_MOMENTUM_WEIGHT: float = 1.6

# ---------------------------------------------------------------------------
# AoE volley planning (feature "aoe_combo" — see AIFeatures)
# ---------------------------------------------------------------------------
# Specials cost 1 SP flat against a 4-point pool, so a deck can fire three or four whole-board
# AoEs in ONE turn (Furious Conflagration: Blizzard + Firestorm + Thunderstorm). Valued one card at a
# time, that volley never assembles: each individual sweeper reads as "chips 2 damage per body"
# and loses to a spawn, while two sweepers that DO fire are both priced against the pre-cast
# board, so the second one lands on corpses. These constants make the scorer read the volley as
# one decision: kills (not chip) are what an AoE is for, sweepers that jointly wipe a board fire
# together, and a sweeper whose marginal effect is overkill is HELD.

## Added per enemy body the previewed damage would finish outright (through its shield). The AoE
## sibling of SINGLE_TARGET_KILL_BONUS, priced lower per body because a sweeper's kills arrive in
## bulk — three of these outbid one single-target kill, as they should.
const AOE_KILL_BONUS: float = 2.5
## Added to EVERY sweeper in a joint volley whose combined, sequentially-simulated damage kills
## AOE_COMBO_MIN_KILLS+ bodies (or the whole enemy board). This is what lifts the volley's members
## over the spawns as a group, so they fire in the same turn instead of dribbling out one per turn.
const AOE_COMBO_BONUS: float = 3.0
## Joint kills at or above this count as a board wipe worth assembling.
const AOE_COMBO_MIN_KILLS: int = 3
## A sweeper whose MARGINAL value — simulated against the board as the volley's earlier members
## leave it — falls below this is dropped from the plan: firing the third Blizzard into a board the
## first two already cleared burns the tier's momentum answer on corpses.
const AOE_WASTE_EPSILON: float = 1.0

# ---------------------------------------------------------------------------
# Overextension awareness (feature "aoe_threat" — see AIThreatModel)
# ---------------------------------------------------------------------------

## Own live bodies at or above this before a spawn can be dampened for overextension at all —
## below it, board presence is worth the exposure.
const OVEREXTEND_BODY_FLOOR: int = 4
## Charged against spawning ANOTHER body the opponent's remaining one-turn AoE volley would kill,
## while this side is already at/above the floor and not behind on board. Scaled by how many
## sweepers the volley actually holds. A dampener, not a refusal — a strong body still spawns.
const OVEREXTEND_SPAWN_PENALTY: float = 2.0

# ---------------------------------------------------------------------------
# Move mixing (feature "mix")
# ---------------------------------------------------------------------------

## Uniform score jitter (±) applied per action from the seat's own RNG before the plan is sorted.
## Near-equal actions trade places between games; clearly-separated ones never do (typical
## meaningful score gaps in this file are 1.5+). Applied AFTER the MIN_ACTION_SCORE cut, so jitter
## reorders real options but never resurrects an action the scorers judged not worth playing.
const MIX_JITTER: float = 0.6

## Scores all play-phase actions and returns them sorted by priority.
## Each entry: {type: String, card: TCGCardInstance, card_index: int,
##              target: TCGCardInstance, row: Constants.BoardRow, slot: int, score: float}
##
## `side` is the seat being scored for: `false` (the default) is the opponent seat, the only seat
## a single-player match runs the AI on. `true` scores for the player seat, which is what an
## AI-vs-AI match needs (tools/tcg_sim/). Everything downstream reads the side off the card being
## scored, so nothing here has to be told twice.
##
## `rng` is the calling seat's own generator (AIController.rng). It must never touch the engine's
## global RNG: planning choices must not perturb shuffle/dodge/proc ordering. It is optional only
## for callers with no controller; every in-engine call passes one.
##
## `features` is the seat's AIFeatures switchboard (null = all on, matching the shipped default).
##
## Actions scoring below MIN_ACTION_SCORE are dropped, not merely deprioritised: the returned plan
## is executed verbatim by TCGMatchManager, so this is the only place a card can be held back.
static func score_play_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	spawn_points: int,
	## Specials this side has already cast this turn. Kept in the signature (the manager and the
	## controller both pass it, and TCGMatchManager still tracks it for the stats screen) but no
	## longer gates anything — see the SPECIAL branch below.
	_specials_played: int,
	mode: Constants.AIPersonalityMode,
	tier: int,
	side: bool = false,
	rng: RandomNumberGenerator = null,
	features: AIFeatures = null
) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	var f: AIFeatures = features if features != null else AIFeatures.all_on()

	# SP_GAIN no longer discounts a card (0.5.7) — it pays a point into the refresh, so it is already
	# inside `spawn_points` by the time the plan is scored and needs no mirroring here.

	# Incoming-AoE model (feature "aoe_threat"), computed once per plan: what the opponent's
	# unspent sweepers could do to this side in one turn. Feeds the overextension dampener below.
	var burst: Dictionary = {}
	if f.aoe_threat:
		burst = AIThreatModel.incoming_aoe_burst(board_state, side)

	var blight_planned := false
	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		if card.definition.id == &"sl_special_blight_spores" and blight_planned: continue
		match card.definition.card_class:
			Constants.CardClass.ICON, Constants.CardClass.MINION:
				var action: Dictionary = _score_spawn(card, i, board_state, spawn_points, mode)
				if not action.is_empty():
					if f.aoe_threat:
						action["score"] = float(action["score"]) \
							+ _overextension_adjust(card, board_state, side, burst)
					actions.append(action)
			Constants.CardClass.GEAR:
				if board_state.spawn_cost_for(card, side) <= spawn_points:
					var gear_actions: Array[Dictionary] = _score_gear(card, i, board_state, mode)
					actions.append_array(gear_actions)
			Constants.CardClass.SPECIAL:
				# No per-turn Special cap any more — spawn points are the only limit, exactly as for
				# Gear above. The scorer used to refuse a second Special via `specials_played`, which
				# survived the cap's removal from the engine and left the AI playing to a rule the
				# player is no longer bound by.
				if board_state.spawn_cost_for(card, side) <= spawn_points:
					var action: Dictionary = _score_special(card, i, board_state, mode, tier, f)
					if not action.is_empty():
						actions.append(action)
						if card.definition.id == &"sl_special_blight_spores": blight_planned = true

	# Drop everything the scorers judged not worth playing. Holding a card for a turn where it does
	# something is a real option, and this is where the AI exercises it.
	var playable: Array[Dictionary] = []
	var best_empty_board_spawn: Dictionary = {}
	for action: Dictionary in actions:
		if board_state.get_creature_count(side) == 0 and action.get("type", "") == "spawn" \
				and (best_empty_board_spawn.is_empty() \
				or float(action["score"]) > float(best_empty_board_spawn["score"])):
			best_empty_board_spawn = action
		if float(action["score"]) >= MIN_ACTION_SCORE:
			playable.append(action)
	# Personality restraint may make every body score below zero (most notably COUNTERSTEAL's
	# flat spawn penalty plus summoning sickness). With an empty board that can deadlock two AIs:
	# neither presents a target, both keep a full hand, and their bank grows forever. Preserve the
	# best affordable body as a neutral fallback in that one state. Once a side has board presence,
	# its ordinary personality threshold applies unchanged.
	if not best_empty_board_spawn.is_empty():
		var has_playable_spawn: bool = playable.any(func(action: Dictionary) -> bool:
			return action.get("type", "") == "spawn")
		if not has_playable_spawn:
			best_empty_board_spawn["score"] = MIN_ACTION_SCORE
			playable.append(best_empty_board_spawn)
	actions = playable

	# Move mixing (feature "mix"): a little seeded jitter so near-equal options trade places
	# between games. After the cut above on purpose — variety among real options, never a
	# resurrected no-op — and from the seat's own rng, so sweeps stay reproducible.
	if f.mix and rng != null and tier < 4:
		for action: Dictionary in actions:
			action["score"] = float(action["score"]) + rng.randf_range(-MIX_JITTER, MIX_JITTER)

	# Sort by score descending
	actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])

	# Joint AoE volley planning (feature "aoe_combo"): value the plan's sweepers as ONE volley —
	# drop the overkill members, and lift the group over the spawns when together they wipe the
	# board. Runs after the sort (it walks the plan in cast order) and re-sorts what it changed.
	if f.aoe_combo:
		actions = _plan_aoe_volley(actions, board_state, side)

	# Sample each priority from the remaining best few, so degradation also affects later plays.
	var ranked: Array[Dictionary] = []
	while not actions.is_empty():
		var pick: int = ranked_choice_index(tier, actions.size(), rng)
		ranked.append(actions[pick])
		actions.remove_at(pick)
	actions = ranked

	# A plan is scored against one board snapshot. Without a cross-action guard it can choose Gear
	# for a body and then choose that same body as Blood Ritual fuel later in the plan. Drop only that
	# self-cancelling investment before fitting the budget, so the wasted play cannot reserve SP.
	actions = _avoid_investing_in_planned_sacrifices(actions)
	var fitted: Array[Dictionary] = _fit_to_budget(actions, spawn_points, board_state, side)
	# Grave Robbing resolves against the LIVE hand and graveyards. Reserve its budget at its scored
	# priority, but execute it after every other selected play so spawned/equipped cards have vacated
	# the maximum number of hand slots and replacement gear has reached a graveyard.
	return _move_grave_robbing_last(fitted)


static func _avoid_investing_in_planned_sacrifices(actions: Array[Dictionary]) -> Array[Dictionary]:
	var sacrificed: Array[TCGCardInstance] = []
	for action: Dictionary in actions:
		var card: TCGCardInstance = action.get("card") as TCGCardInstance
		if String(action.get("type", "")) == "special" and card != null \
				and card.definition != null and _is_sacrifice_special(card.definition):
			var target: TCGCardInstance = action.get("target") as TCGCardInstance
			if target != null:
				sacrificed.append(target)
	if sacrificed.is_empty():
		return actions
	var kept: Array[Dictionary] = []
	for action: Dictionary in actions:
		if String(action.get("type", "")) == "equip" \
				and sacrificed.has(action.get("target") as TCGCardInstance):
			continue
		kept.append(action)
	return kept

static func _move_grave_robbing_last(actions: Array[Dictionary]) -> Array[Dictionary]:
	var ordinary: Array[Dictionary] = []
	var robberies: Array[Dictionary] = []
	for action: Dictionary in actions:
		var card: TCGCardInstance = action.get("card") as TCGCardInstance
		if card != null and card.definition.id == &"sl_special_grave_robbing":
			robberies.append(action)
		else:
			ordinary.append(action)
	ordinary.append_array(robberies)
	return ordinary

## Trims a scored, ordered plan to what the turn's spawn points can actually pay for.
##
## Every class now costs points, so a plan is no longer a free list of wishes: without this the AI
## would hand TCGMatchManager three actions worth 5 points, have the apply loop silently drop the
## last two, and never get the chance to spend those points on something it could afford. Greedy in
## plan order, so the highest-scoring actions reserve their points first and cheap actions fill the
## remainder — which is also why this runs AFTER tier-dependent priority sampling, letting a degraded AI
## commit its points to the worse action exactly as it committed its priority to it.
##
## The same card can appear more than once (`_score_gear` emits one action per candidate target).
## Those duplicates are the plan's fallbacks — the apply loop skips an equip whose target died or
## went untargetable earlier in the same phase and takes the next one — so they are KEPT, but a
## card is charged only the first time it appears. It can only ever be played once: the apply loop
## looks it up by identity in the hand, and after it resolves it is gone.
static func _fit_to_budget(
	actions: Array[Dictionary],
	spawn_points: int,
	board_state: TCGBoardState,
	side: bool
) -> Array[Dictionary]:
	var affordable: Array[Dictionary] = []
	var budget: int = spawn_points
	var charged: Array[TCGCardInstance] = []
	for action: Dictionary in actions:
		var card: TCGCardInstance = action.get("card")
		if card == null:
			continue
		if charged.has(card):
			affordable.append(action)  # A fallback target for a card already paid for.
			continue
		var cost: int = board_state.spawn_cost_for(card, side)
		if cost > budget:
			continue
		budget -= cost
		charged.append(card)
		affordable.append(action)
	return affordable

## Scores spawning a creature.
static func _score_spawn(
	card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	spawn_points: int,
	mode: Constants.AIPersonalityMode
) -> Dictionary:
	var cost: int = board_state.spawn_cost_for(card, card.controller_is_player)
	# One price now. SP_GAIN stopped discounting cards in 0.5.7 and pays into the refresh instead,
	# so `spawn_points` already carries its point and the gate is a plain comparison again.
	if cost > spawn_points:
		return {}

	# Determine row: Icons → back, Minions → front
	var target_row: Constants.BoardRow = Constants.BoardRow.FRONT
	if card.definition.card_class == Constants.CardClass.ICON:
		target_row = Constants.BoardRow.BACK

	# Slot policy is resolved against the live board when this action executes.
	var slot: int = board_state.get_first_empty_slot(card.controller_is_player, target_row)
	if slot < 0:
		return {}

	var base_score: float = AIEvaluator.evaluate_card_value(card, board_state, mode)

	# Spawn cost efficiency: cheaper = better per point, measured against the most expensive body
	# in the game (an Icon). Deliberately anchored to SPAWN_COST_ICON rather than to
	# SPAWN_POINTS_PER_TURN: the pool size is a balance lever that moves between rounds, and
	# tying this to it would silently re-weight every spawn against every support card each time
	# the pool changed. The Icon cost is the fixed ceiling this term was calibrated against.
	base_score += float(Constants.SPAWN_COST_ICON - cost) * 1.5

	# Summoning sickness penalty: freshly spawned creatures can't act immediately
	var sickness: int = Constants.SUMMON_SICKNESS.get(card.definition.card_class, 1)
	base_score -= float(sickness) * 2.0

	# Personality adjustments for spawning (see AIPersonalityProfile)
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	if cost <= 1:
		base_score += profile.spawn_cheap_bonus
	if card.definition.card_class == Constants.CardClass.ICON:
		base_score += profile.spawn_icon_bonus
	base_score += float(card.current_defense) * profile.spawn_defense_weight
	base_score += profile.spawn_flat_adjust

	return {
		"type": "spawn",
		"card": card,
		"card_index": hand_index,
		"target": null,
		"row": target_row,
		"slot": slot,
		"score": base_score,
	}

## Scores equipping gear on existing creatures.
static func _score_gear(
	gear_card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> Array[Dictionary]:
	# Health Poison is a "potion"-subclass GEAR whose ability applies POISON stacks to the
	# creature it's attached to. Unlike every other potion it is a DEBUFF, so the AI must aim
	# it at ENEMY creatures — equipping it on its own would poison itself. All other gear
	# (buffs/heals) targets the AI's own creatures as before.
	if _is_offensive_poison_potion(gear_card):
		return _score_offensive_potion(gear_card, hand_index, board_state, mode)

	var results: Array[Dictionary] = []
	var creatures: Array[TCGCardInstance] = board_state.get_all_creatures(gear_card.controller_is_player)
	# Non-Common gear costs a point — a Common minion's worth of tempo. Charged once here rather
	# than per candidate target, since every action below is the same card at the same price.
	var cost_penalty: float = float(board_state.spawn_cost_for(
		gear_card, gear_card.controller_is_player)) * SUPPORT_COST_WEIGHT
	# HEAL-element weapons are scored against the far side's LIVING TYPES — the one element whose
	# sign depends on what it hits. A property of the board, not of the receiver, so it is computed
	# once here rather than per candidate.
	var heal_weapon_adjust: float = _heal_weapon_adjust(gear_card, board_state)
	var has_recovery: bool = _has_gear_recovery_engine(board_state, gear_card.controller_is_player)

	for creature: TCGCardInstance in creatures:
		if not creature.can_equip_gear(gear_card):
			continue
		if creature.creature_state == Constants.CreatureState.PORTAL:
			continue  # Don't gear portal creatures
		if not creature.is_targetable_by(false):
			continue  # UNTARGETABLE (e.g. Burrow) — gear can't be equipped on it

		var score: float = 3.0  # Base gear value
		var displaced: TCGCardInstance = creature.get_gear_in_slot_for(gear_card)
		if displaced != null:
			var value_delta: float = _gear_value(gear_card) - _gear_value(displaced)
			# Replacements are real plays now, but don't churn a stronger item into the grave without
			# a recovery engine. Grave Robbing in hand or RECYCLE on board turns that displaced card
			# into future material, making a near-sidegrade strategically worthwhile.
			if value_delta < 0.0 and not has_recovery:
				continue
			score += value_delta - 1.0
			if has_recovery:
				score += 1.5
		# Awake creatures benefit more from gear
		if creature.creature_state == Constants.CreatureState.AWAKE:
			score += 2.0
		if creature.definition.card_class == Constants.CardClass.ICON:
			score += ICON_GEAR_PRIORITY_BONUS

		# SPEED grants are the one gear category whose value depends almost entirely on WHO wears it:
		# +1 SPD on a 4-damage poison-stacking Icon is a whole extra swing plus a whole extra pip,
		# and on a 1-damage chaff body it is nearly nothing. Pricing it by the receiver's own
		# swing_value() is what makes the AI stack every speed source it holds onto the same creature
		# — each successive grant is scored against that same high value, so the second and third
		# pieces prefer the body already carrying the first.
		var speed_grant: int = speed_grant_of(gear_card.definition)
		if speed_grant > 0:
			score += float(speed_grant) * swing_value(creature) * SPEED_GRANT_WEIGHT
		# Bonehunters and Scraphunters are scaling anchors. Keeping gear on them preserves the
		# permanent overshield they accumulate and concentrates support on the field's engine.
		if creature.has_keyword(&"OVERSHIELD_ON_DEATH") \
				or creature.has_keyword(&"OVERSHIELD_ON_GEAR_BREAK"):
			score += 2.5

		# Personality adjustment (ALL_IN skips gear, DEFENSIVE prioritizes it)
		score += AIPersonalityProfile.for_mode(mode).gear_flat_adjust
		score -= cost_penalty
		score += heal_weapon_adjust

		var action: Dictionary = {
			"type": "equip",
			"card": gear_card,
			"card_index": hand_index,
			"target": creature,
			"row": Constants.BoardRow.FRONT,
			"slot": 0,
			"score": score,
			"expected_slot_gear": displaced,
		}
		if displaced != null:
			action["replaces"] = displaced
		results.append(action)

	return results

static func _gear_value(gear: TCGCardInstance) -> float:
	if gear == null or gear.definition == null:
		return 0.0
	var def: CardDefinition = gear.definition
	var value: float = float(def.attack + def.hp + def.defense + def.speed)
	var ability: CardAbility = def.get_gear_ability()
	if ability != null:
		value += float(absi(ability.damage_modifier) + absi(ability.health_modifier)
			+ absi(ability.shield_modifier) + absi(ability.speed_modifier))
		if ability.keyword != &"":
			value += 2.0
	return value

static func _has_gear_recovery_engine(board_state: TCGBoardState, side: bool) -> bool:
	for card: TCGCardInstance in board_state.get_hand(side):
		if card.definition.id == &"sl_special_grave_robbing":
			return true
	for creature: TCGCardInstance in board_state.get_all_creatures(side):
		if creature.has_intrinsic_keyword(&"RECYCLE"):
			return true
	return false

## True when equipping `gear_def` would make its wearer ATTACK with the HEAL element. Mirrors the
## weapon override in TCGCardInstance.get_element_for_stance exactly: only the WEAPON slot overrides
## the wearer's natural element, and only with a non-PHYSICAL gear-ability element.
static func _grants_heal_attack(gear_def: CardDefinition) -> bool:
	if gear_def == null or gear_def.subclass.to_lower() != "weapon":
		return false
	var ability: CardAbility = gear_def.get_gear_ability()
	return ability != null and ability.element == Constants.ElementType.HEAL

## Reject a HEAL weapon when it leaves no useful Undead attack target.
## This is a hard rejection so personality bonuses cannot turn harmful enemy healing into a preferred equip.

static func _heal_weapon_adjust(gear_card: TCGCardInstance, board_state: TCGBoardState) -> float:
	if not _grants_heal_attack(gear_card.definition):
		return 0.0
	var undead_targets: int = 0
	for enemy: TCGCardInstance in board_state.get_all_creatures(not gear_card.controller_is_player):
		if not enemy.is_targetable_by(false):
			continue
		if enemy.is_undead():
			undead_targets += 1
	if undead_targets == 0:
		return HEAL_WEAPON_WRONG_TARGET_PENALTY
	return float(undead_targets) * HEAL_WEAPON_PER_UNDEAD


## True if this gear is an offensive POISON-element potion (Health Poison): a debuff the AI
## should attach to enemy creatures, not its own. Delegates to PotionEffect so the AI, the player
## UI, the hover preview and the equip path can never disagree about what counts as one.
static func _is_offensive_poison_potion(gear_card: TCGCardInstance) -> bool:
	if gear_card.definition.card_class != Constants.CardClass.GEAR:
		return false
	return PotionEffect.is_offensive_poison(gear_card.definition)

## Scores attaching an offensive poison potion to ENEMY creatures — the creatures on the seat
## opposite the potion's own controller. ROTBORN (heals from poison), UNDEAD (poison-immune), and
## ANTIDOTE (blocks poison stacks) targets are skipped — the potion would be wasted on them.
static func _score_offensive_potion(
	gear_card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var ga: CardAbility = gear_card.definition.get_gear_ability()
	var stacks: int = ga.damage_modifier if ga != null else 1
	var cost_penalty: float = float(board_state.spawn_cost_for(
		gear_card, gear_card.controller_is_player)) * SUPPORT_COST_WEIGHT

	for enemy: TCGCardInstance in board_state.get_all_creatures(not gear_card.controller_is_player):
		if not enemy.can_equip_gear(gear_card):
			continue
		if enemy.creature_state == Constants.CreatureState.PORTAL:
			continue
		if not enemy.is_targetable_by(false):
			continue  # UNTARGETABLE (e.g. Burrow) — the potion can't be attached to it
		if enemy.transmutes_poison() or enemy.is_immune_to_element_stacks(Constants.ElementType.POISON) \
				or enemy.resists_element_via_antidote(Constants.ElementType.POISON):
			continue  # ROTBORN heals from poison, undead are immune, ANTIDOTE blocks it — no value

		# Poison is true damage that bypasses shields, so value scales with the stack count and
		# with how much HP the target has to grind through. Already-poisoned targets are worth
		# a little less (the new stacks just extend an existing clock).
		var score: float = 4.0 + float(stacks)
		score += float(enemy.current_hp) * 0.25
		var existing: int = enemy.element_stacks.get(Constants.ElementType.POISON, 0)
		score -= float(existing) * 0.5

		# Damage-over-time fits patient archetypes; ALL_IN would rather burst directly.
		score += AIPersonalityProfile.for_mode(mode).potion_dot_adjust
		score -= cost_penalty

		results.append({
			"type": "equip",
			"card": gear_card,
			"card_index": hand_index,
			"target": enemy,
			"row": Constants.BoardRow.FRONT,
			"slot": 0,
			"score": score,
		})

	return results

## Scores playing a special card. `tier` gates the quality of the single-target pick only
## (see SMART_SPECIAL_TARGET_TIER); the valuation itself is the same at every tier.
## `features` gates the AoE kill valuation (see AOE_KILL_BONUS) — null = all on.
static func _score_special(
	card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode,
	tier: int = 4,
	features: AIFeatures = null
) -> Dictionary:
	var f: AIFeatures = features if features != null else AIFeatures.all_on()
	var score: float = 5.0
	# The seat casting this special, and the seat it is being cast against.
	var own_side: bool = card.controller_is_player
	var enemy_side: bool = not own_side
	if card.definition.id == &"sl_special_blight_spores" and (int(board_state.pending_sp_penalty.get(enemy_side, 0)) > 0 or board_state.side_is_protected(enemy_side)):
		return {}
	if board_state.side_is_protected(own_side) and SpecialResolver.outgoing_damage_special(card.definition):
		return {}
	if card.definition.id in [&"mg_special_blizzard", &"mg_special_firestorm", &"mg_special_thunderstorm"] and (board_state.side_is_protected(enemy_side) or str((board_state.environments.get(enemy_side, {}) as Dictionary).get("id", "")) == str(card.definition.id)):
		return {}

	# A Rare/Exotic special costs a point on top of the one-special-per-turn cap; the rest are free
	# and this is a no-op for them. Applied before the early `return {}` arms so it can never make
	# an unplayable special look playable — those return regardless.
	score -= float(board_state.spawn_cost_for(card, own_side)) * SUPPORT_COST_WEIGHT

	# Personality adjustment — Control and Countersteal value specials highly;
	# the swarm bonus lets Countersteal hold steal specials until the opponent
	# commits creatures to the board.
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	score += profile.special_flat_adjust
	if profile.special_swarm_threshold > 0:
		var enemy_count: int = board_state.get_creature_count(enemy_side)
		if enemy_count >= profile.special_swarm_threshold:
			score += profile.special_swarm_bonus

	# Spawn-point economy specials (0.5.10): the SP they grant is priced at the same 1.5-per-point
	# slope every other SP in this file trades at (SUPPORT_COST_WEIGHT), summed over the effect's
	# turns — Conscription is 3 gross points of tempo, War Drums adds 2 on top of its buffs. Id-keyed like
	# the Mass Dispel arm below, because the value lives in the manager's SP books, not in any
	# preview the generic paths can read.
	if card.definition.id == &"sl_special_blight_spores":
		score += 2.0 * SUPPORT_COST_WEIGHT
	if card.definition.id == &"s26_ra_special_blood_empress_reserve":
		score += 3.0 * SUPPORT_COST_WEIGHT
	elif card.definition.id == &"il_special_conscription":
		score += 3.0 * SUPPORT_COST_WEIGHT
	elif card.definition.id == &"bc_special_war_drums":
		score += 3.0 * SUPPORT_COST_WEIGHT

	# Graveyard-source specials are unplayable if no valid creature exists in the source graveyard:
	# the resolver would raise nothing and the card would be burned for a guaranteed no-op. This is
	# a hard skip rather than a penalty because a penalty is only a preference — a personality with
	# a big enough special bonus (COUNTERSTEAL's flat +4 plus its +3 swarm bonus) simply outbid it.
	if not SpecialResolver.graveyard_has_valid_source(card.definition, board_state, own_side):
		return {}
	if card.definition.id == &"sl_special_grave_robbing":
		var effective_hand_size: int = board_state.get_hand(own_side).size() - 1
		var open_slots: int = board_state.max_hand_size - effective_hand_size
		if open_slots <= 0:
			return {}
		var available_gear: int = 0
		for grave_side: bool in [true, false]:
			for grave_card: TCGCardInstance in board_state.get_graveyard(grave_side):
				if grave_card.definition.card_class == Constants.CardClass.GEAR:
					available_gear += 1
		# More recovered cards make the special more valuable, while final execution ordering below
		# still waits until the other chosen plays have opened every possible hand slot.
		score += float(mini(open_slots, available_gear)) * 1.5

	# Resurrection requires space in the destination row; the resolver has no cross-row fallback.

	if _resurrect_would_no_op(card.definition, board_state, own_side):
		return {}

	# Mass Dispel (0.6.0) wrecks every piece of gear on the ENEMY board and does nothing else, so its
	# value is exactly the gear it destroys. Scored explicitly because the generic ALL_ENEMIES path
	# below reads the damage preview, and this card previews no damage at all — it would score a
	# flat per-body bonus and fire into a gearless field as readily as into an assembled one, which
	# is the same defect the board-awareness block below exists to fix for buffs and AoEs.
	#
	# Hard-skips when the enemy board carries no gear, matching the empty-graveyard gate above:
	# the card is unplayable there, not merely unattractive (§6 A6).
	#
	# It no longer picks a side — the reset behaviour that made "dispel my own board" a real play
	# is gone, and wrecking your own gear never is.
	var mass_dispel_side: bool = own_side
	if card.definition.id == &"mg_special_mass_dispel":
		var wreckable: int = 0
		for c: TCGCardInstance in board_state.get_all_creatures(enemy_side):
			if not c.is_alive():
				continue
			for g: Variant in [c.equipped_weapon, c.equipped_shield_gear, c.equipped_armor,
					c.equipped_amulet]:
				if g != null:
					wreckable += 1
		if wreckable == 0:
			return {}  # Nothing on the enemy board to wreck.
		# 2.0 a piece: a DISPEL destroys the card outright, so it is worth double what the old reset
		# scored gear at (that handed it back to its owner's hand to replay).
		score += float(wreckable) * 2.0

	# Determine best target for targeted specials
	var target_type: Constants.SpecialTarget = SpecialResolver.get_target_type(card.definition)
	var best_target: TCGCardInstance = null
	# The optional single-instance graveyard pick is threaded to the plan as "aux_target" and passed
	# through by the apply loop. No shipped AI special sets one: Regrowth leaves it null to take the
	# resolver's automatic best creature, and Grave Robbing's null path fills with best gear.
	var aux_target: TCGCardInstance = null

	# Score ALL_ALLIES and ALL_ENEMIES against affected creatures.
	# Player-identity targets need separate scoring because they have no affected creature set.

	if target_type in [Constants.SpecialTarget.ALL_ALLIES, Constants.SpecialTarget.ALL_ENEMIES]:
		var board_bonus: float = _board_value_bonus(card.definition, board_state, own_side, f)
		if board_bonus <= NO_TARGET_PENALTY:
			return {}  # Affects nothing on this board — unplayable, not merely unattractive.
		score += board_bonus

	if card.definition.id == &"tf_special_forest_stampede":
		var braced_enemies: int = 0
		for enemy: TCGCardInstance in board_state.get_all_creatures(enemy_side):
			if enemy != null and enemy.is_alive() and enemy.can_be_targeted_by(own_side) \
					and enemy.stance == Constants.Stance.DEFENSE:
				braced_enemies += 1
		score += float(braced_enemies) * FOREST_STAMPEDE_DEFENDER_VALUE

	# Board-clearing sweepers are the momentum answer, not a damage filler — hold them until the
	# board is actually getting away from this side. Applied to every whole-enemy-side special
	# (damage, mass stun, dispel): each is a way to interrupt an opponent's snowball.
	if target_type in [Constants.SpecialTarget.ALL_ENEMIES, Constants.SpecialTarget.SPLASH_ENEMY]:
		score += _aoe_momentum_adjust(board_state, own_side)

	# ALL_EITHER_SIDE: the click names a side, so restrict the candidate pick below to that side.
	# Any living creature on it will do — the resolver reads only which team the target stands on.
	if target_type == Constants.SpecialTarget.ALL_EITHER_SIDE:
		var side_pick: TCGCardInstance = null
		for c: TCGCardInstance in board_state.get_all_creatures(mass_dispel_side):
			if c.is_alive() and c.can_be_targeted():
				side_pick = c
				break
		if side_pick == null:
			return {}  # Nothing clickable on the chosen side.
		return {
			"type": "special",
			"card": card,
			"card_index": hand_index,
			"target": side_pick,
			"row": Constants.BoardRow.FRONT,
			"slot": 0,
			"score": score,
		}


	var footprint := card.definition.get_special_ability()
	if footprint != null and footprint.damage_pattern > 0 and SpecialResolver.is_targeted(target_type):
		var best_area := -1.0; var best_direction := 1
		for candidate: TCGCardInstance in board_state.get_all_creatures(enemy_side):
			if not candidate.can_be_targeted_by(own_side): continue
			for direction in [1, -1] if footprint.damage_pattern == 2 else [1]:
				var value := 0.0
				for entry: Dictionary in SpecialResolver.get_special_preview(card.definition, candidate, board_state, own_side, direction):
					if not entry.get("is_heal", false): value += float(entry.get("amount", 0))
				if value > best_area: best_area = value; best_target = candidate; best_direction = direction
		if best_target == null: return {}
		return {"type": "special", "card": card, "card_index": hand_index, "target": best_target,
			"area_direction": best_direction, "row": Constants.BoardRow.FRONT, "slot": 0, "score": score + best_area * DAMAGE_PER_POINT}
	if SpecialResolver.is_targeted(target_type):
		var candidates: Array[TCGCardInstance]
		if SpecialResolver.targets_both_sides(target_type):
			# Either side is valid — enemies first so they win the default pick below.
			candidates = board_state.get_all_creatures(enemy_side)
			candidates.append_array(board_state.get_all_creatures(own_side))
		else:
			candidates = board_state.get_all_creatures(
				enemy_side if SpecialResolver.targets_enemy_side(target_type) else own_side)
		# UNTARGETABLE (e.g. Burrow): a single-target special can't be aimed at it, so drop
		# untargetable creatures from the candidate pool before scoring/picking.
		var targetable: Array[TCGCardInstance] = []
		for c: TCGCardInstance in candidates:
			if c.can_be_targeted_by(own_side):
				targetable.append(c)
		candidates = targetable
		if candidates.is_empty():
			# Nothing legal to aim at — the resolver's `if target:` arms would do nothing at all,
			# so this is unplayable rather than merely unattractive (see the graveyard skip above).
			return {}
		else:
			best_target = candidates[0]  # Fallback: the leftmost valid body
			# Both-sides specials (e.g. Recall): bounce the enemy's highest-threat creature
			if SpecialResolver.targets_both_sides(target_type):
				var best_threat: float = -1.0
				for candidate: TCGCardInstance in board_state.get_all_creatures(enemy_side):
					if candidate.is_untargetable():
						continue
					var threat: float = AIEvaluator.calculate_threat_score(candidate)
					if threat > best_threat:
						best_threat = threat
						best_target = candidate

			# Sacrifice target selection runs at every tier to account for the value of the creature surrendered.

			elif _is_sacrifice_special(card.definition):
				var sac: Dictionary = _pick_sacrifice_target(candidates)
				best_target = sac["target"]
				score += float(sac["bonus"])
			# Single-target specials: evaluate the board instead of firing at whoever stands in
			# slot 0. Gated by tier — a low-tier AI keeps the naive, readable pick.
			elif target_type in [Constants.SpecialTarget.SINGLE_ENEMY, Constants.SpecialTarget.SINGLE_ALLY] \
					and tier >= SMART_SPECIAL_TARGET_TIER:
				var pick: Dictionary = _pick_single_target(
					card.definition, candidates, board_state, own_side,
					target_type == Constants.SpecialTarget.SINGLE_ENEMY
				)
				best_target = pick["target"]
				score += float(pick["bonus"])
			# For splash, pick the target that maximizes total splash damage — counting a KILL as
			# worth AOE_KILL_BONUS on top of its damage (feature "aoe_combo"), so a banded scroll
			# aims at the cluster it can actually clear rather than the one it can merely singe.
			if target_type in [Constants.SpecialTarget.SPLASH_ENEMY, Constants.SpecialTarget.SPLASH_ALLY]:
				var best_splash_value: float = 0.0
				var best_splash_kills: int = 0
				for candidate: TCGCardInstance in candidates:
					var preview: Array[Dictionary] = SpecialResolver.get_splash_preview(
						candidate, card.definition, board_state, own_side
					)
					var splash_value: float = 0.0
					var splash_kills: int = 0
					for entry: Dictionary in preview:
						var dmg: int = int(entry.get("damage", 0))
						splash_value += float(dmg)
						if f.aoe_combo and dmg > 0:
							var victim: TCGCardInstance = _creature_at(
								board_state, not own_side, entry.get("row", Constants.BoardRow.FRONT), int(entry.get("slot", -1)))
							if victim != null and dmg >= victim.current_hp + victim.current_shield:
								splash_kills += 1
								splash_value += AOE_KILL_BONUS / DAMAGE_PER_POINT  # same currency as damage here
					if splash_value > best_splash_value:
						best_splash_value = splash_value
						best_splash_kills = splash_kills
						best_target = candidate
				# Bonus score for splash hitting multiple targets, plus the chosen footprint's kills.
				if best_splash_value > 0.0:
					var preview: Array[Dictionary] = SpecialResolver.get_splash_preview(
						best_target, card.definition, board_state, own_side
					)
					score += preview.size() * 1.5  # Bonus per target hit
					if f.aoe_combo:
						score += float(best_splash_kills) * AOE_KILL_BONUS

	return {
		"type": "special",
		"card": card,
		"card_index": hand_index,
		"target": best_target,
		"aux_target": aux_target,
		"row": Constants.BoardRow.FRONT,
		"slot": 0,
		"score": score,
	}

## Picks the body a SINGLE_ENEMY / SINGLE_ALLY special should be aimed at, and returns how much
## that pick is worth on top of the flat base score:
##   {"target": TCGCardInstance, "bonus": float}
##
## Built on the same non-destructive SpecialResolver.get_special_preview() the hover UI and the
## whole-side valuation use, so the AI aims at exactly what the player is shown a card will do.
## Damage and healing are valued per point on the shared scale; a hit that finishes the target
## through its shield takes SINGLE_TARGET_KILL_BONUS on top. Specials whose outcome carries no
## previewable number (single-target stuns, dispels, steals) fall back to threat, which is the
## right read for that family anyway — stun the scariest body.
##
## Enemy picks are additionally discounted by AIEvaluator.evaluate_element_target_priority: a
## creature already carrying lethal burn/poison stacks will die to ticks, so spending the turn's one
## special on it buys nothing.
static func _pick_single_target(
	card_def: CardDefinition,
	candidates: Array[TCGCardInstance],
	board_state: TCGBoardState,
	own_side: bool,
	hostile: bool
) -> Dictionary:
	var best: TCGCardInstance = candidates[0]
	var best_rank: float = -INF
	var best_bonus: float = 0.0

	for candidate: TCGCardInstance in candidates:
		var preview: Array[Dictionary] = SpecialResolver.get_special_preview(
			card_def, candidate, board_state, own_side
		)
		var bonus: float = 0.0
		for entry: Dictionary in preview:
			if entry.get("face", false) or entry.get("creature") != candidate:
				continue
			if entry.get("is_buff", false):
				bonus += BUFF_PER_BODY
				continue

			# Score damage and healing from the caster's perspective, including Living-type conversions.

			var to_ally: bool = candidate.controller_is_player == own_side
			var amount: int = int(entry.get("amount", 0))
			if entry.get("is_heal", false):
				bonus += float(amount) * HEAL_PER_POINT * (1.0 if to_ally else -1.0)
			elif to_ally:
				bonus -= float(amount) * DAMAGE_PER_POINT
			else:
				bonus += float(amount) * DAMAGE_PER_POINT
				if amount >= candidate.current_hp + candidate.current_shield:
					bonus += SINGLE_TARGET_KILL_BONUS
			bonus += float(entry.get("expected_stacks", entry.get("stacks", 0))) * STACK_PIP_VALUE * (-1.0 if to_ally else 1.0)

		# Ranking is the payoff plus a small board-reading tie-break, so two targets a card treats
		# identically are separated by what removing (or saving) them is worth.
		var rank: float = bonus
		if hostile:
			rank += AIEvaluator.calculate_threat_score(candidate) * THREAT_TIEBREAK_WEIGHT
			rank += AIEvaluator.evaluate_element_target_priority(candidate)
		else:
			# Allies: the most damaged body gains the most from a heal or a shield.
			rank += float(candidate.max_hp - candidate.current_hp) * THREAT_TIEBREAK_WEIGHT

		if rank > best_rank:
			best_rank = rank
			best = candidate
			best_bonus = bonus

	return {"target": best, "bonus": best_bonus}

## Score adjustment applied to a board-clearing AoE, expressing "save it until you are being
## overwhelmed". Two terms:
##   • below AOE_MIN_ENEMY_BODIES live enemy bodies the card is HELD (a flat penalty big enough to
##     drop it from the plan) — spending the tier's answer to a swarm on one body is how the AI
##     used to end up empty-handed at turn 10;
##   • at or above that floor it gains AOE_MOMENTUM_WEIGHT per body of ENEMY BOARD ADVANTAGE, so
##     the value tracks how far behind this side actually is rather than raw enemy count. A deck
##     that is even on board does not need a sweeper; one facing 5 bodies against its 1 does.
## Because the bonus scales with the deficit, a second sweeper in the same turn clears
## MIN_ACTION_SCORE and outbids a spawn exactly when the AI is buried — the intended "double tap"
## that wipes the commons — without the AI double-tapping an even board.
static func _aoe_momentum_adjust(board_state: TCGBoardState, own_side: bool) -> float:
	var enemy_bodies: int = board_state.get_creature_count(not own_side)
	if enemy_bodies < AOE_MIN_ENEMY_BODIES:
		return -AOE_HOLD_PENALTY
	var deficit: int = enemy_bodies - board_state.get_creature_count(own_side)
	return float(maxi(0, deficit)) * AOE_MOMENTUM_WEIGHT


## Joint volley pass over an already-sorted plan (feature "aoe_combo"). The individual scorers
## price each ALL_ENEMIES sweeper against the CURRENT board, so two sweepers in one plan are both
## paid for the same kills — the first one's corpses are still "targets" to the second. This pass
## replays the plan's sweepers in cast order against a simulated, dwindling enemy pool:
##
##   • a sweeper whose MARGINAL value (capped damage + kills + live pips) falls below
##     AOE_WASTE_EPSILON is removed from the plan — held for a board it can actually hit;
##   • if the kept volley jointly kills AOE_COMBO_MIN_KILLS+ bodies (or the whole enemy board),
##     every member takes AOE_COMBO_BONUS, lifting the volley over the spawns as a group so it
##     fires in ONE turn — the saved-up alpha strike — instead of dribbling out one sweeper a turn.
##
## Uses the same get_special_preview() the individual valuation uses, so the two can never disagree
## about per-body numbers; the pool tracks effective HP (hp + shield), matching every kill test in
## this file. Banded SPLASH scrolls are deliberately NOT folded in — their footprint depends on the
## aim point, and their kill valuation happens in the splash branch of _score_special.
static func _plan_aoe_volley(
	actions: Array[Dictionary],
	board_state: TCGBoardState,
	own_side: bool
) -> Array[Dictionary]:
	var volley_positions: Array[int] = []
	for k: int in range(actions.size()):
		var action: Dictionary = actions[k]
		if String(action.get("type", "")) != "special":
			continue
		var card: TCGCardInstance = action.get("card")
		if card == null or card.definition == null:
			continue
		if AIThreatModel.estimated_aoe_damage(card.definition, board_state, own_side) <= 0:
			continue
		volley_positions.append(k)
	if volley_positions.size() < 2:
		return actions  # Nothing joint to plan — the individual valuation already said it all.

	# Remaining effective HP per targetable enemy body, keyed by instance.
	var pool: Dictionary = {}
	for enemy: TCGCardInstance in board_state.get_all_creatures(not own_side):
		if enemy != null and enemy.is_alive() and enemy.can_be_targeted_by(own_side):
			pool[enemy] = enemy.current_hp + enemy.current_shield
	if pool.is_empty():
		return actions

	var total_kills: int = 0
	var kept_positions: Array[int] = []
	var dropped: Array[int] = []
	for k: int in volley_positions:
		var card: TCGCardInstance = actions[k]["card"]
		var preview: Array[Dictionary] = SpecialResolver.get_special_preview(
			card.definition, null, board_state, own_side)
		var marginal: float = 0.0
		var kills: int = 0
		for entry: Dictionary in preview:
			if entry.get("face", false) or entry.get("is_buff", false) or entry.get("is_heal", false):
				continue
			var victim: TCGCardInstance = entry.get("creature")
			if victim == null or not pool.has(victim):
				continue
			var remaining: int = int(pool[victim])
			if remaining <= 0:
				continue  # Already dead in the simulation — this hit is pure overkill.
			var amount: int = int(entry.get("amount", 0))
			marginal += float(mini(amount, remaining)) * DAMAGE_PER_POINT
			marginal += float(entry.get("expected_stacks", entry.get("stacks", 0))) * STACK_PIP_VALUE
			if amount >= remaining:
				kills += 1
				marginal += AOE_KILL_BONUS
			pool[victim] = remaining - amount
		if marginal < AOE_WASTE_EPSILON:
			dropped.append(k)
		else:
			kept_positions.append(k)
			total_kills += kills

	var pool_size: int = pool.size()
	var is_wipe: bool = total_kills >= AOE_COMBO_MIN_KILLS \
		or (total_kills >= pool_size and pool_size >= AOE_MIN_ENEMY_BODIES)
	if kept_positions.size() >= 2 and is_wipe:
		for k: int in kept_positions:
			actions[k]["score"] = float(actions[k]["score"]) + AOE_COMBO_BONUS

	if dropped.is_empty() and not (kept_positions.size() >= 2 and is_wipe):
		return actions  # Nothing changed — keep the original order untouched.
	var out: Array[Dictionary] = []
	for k: int in range(actions.size()):
		if k not in dropped:
			out.append(actions[k])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])
	return out


## Dampener on spawning ANOTHER body into a live enemy multi-AoE burst (feature "aoe_threat").
## Applies only while this side is already wide (OVEREXTEND_BODY_FLOOR+) and not behind on board —
## a side losing the board race must keep developing regardless — and only to a body the modeled
## one-turn volley would actually kill. Scaled by how many sweepers the volley holds, capped at
## the full penalty. This is the "don't feed the board wipe" half of the AoE awareness; the
## post-combat stance brace (TCGMatchManager._brace_against_aoe) is the other half.
static func _overextension_adjust(
	card: TCGCardInstance,
	board_state: TCGBoardState,
	own_side: bool,
	burst: Dictionary
) -> float:
	if not AIThreatModel.burst_is_live(burst):
		return 0.0
	var own_count: int = board_state.get_creature_count(own_side)
	if own_count < OVEREXTEND_BODY_FLOOR:
		return 0.0
	if own_count < board_state.get_creature_count(not own_side):
		return 0.0
	# Hand instances rest in DEFENSE stance with their shield synced, so this is the effective HP
	# the body would present to a sweep the turn it lands.
	if int(burst.get("burst_damage", 0)) < card.current_hp + card.current_shield:
		return 0.0
	var risk_scale: float = clampf(float(int(burst.get("burst_copies", 0))) / 3.0, 0.5, 1.0)
	return -OVEREXTEND_SPAWN_PENALTY * risk_scale


## The creature standing on (side, row, slot), or null. Used by the splash kill valuation, whose
## preview reports positions rather than instances.
static func _creature_at(
	board_state: TCGBoardState,
	side: bool,
	row: Constants.BoardRow,
	slot: int
) -> TCGCardInstance:
	if slot < 0:
		return null
	var row_array: Array = board_state.get_front_row(side) if row == Constants.BoardRow.FRONT \
		else board_state.get_back_row(side)
	if slot >= row_array.size():
		return null
	return row_array[slot] as TCGCardInstance

## The sacrifice family: SINGLE_ALLY specials whose "target" is a body the caster destroys for a
## payoff. Kept as an explicit id list, matching the resolver's own per-card dispatch.
const _SACRIFICE_SPECIAL_IDS: Array[StringName] = [&"sl_special_blood_ritual"]

static func _is_sacrifice_special(card_def: CardDefinition) -> bool:
	return card_def.id in _SACRIFICE_SPECIAL_IDS

## Picks the friendly body a sacrifice special (Blood Ritual) should feed on, at EVERY tier:
##   {"target": TCGCardInstance, "bonus": float}
##
## Blood Ritual converts the sacrifice's CURRENT HP into spawn points for THIS turn, so the payoff
## scales with the body's remaining HP — the opposite of the heal-flavoured "most damaged ally first"
## rule _pick_single_target applies, which would feed the ritual a dying body and bank almost nothing.
##
## The body is priced by its OFFENCE, not its HP. HP is the payout, so billing it again as the loss
## would make every healthy body look expensive and push the pick back onto near-dead ones. Charging
## attack instead is what stops the obvious misplay: an 8 HP Icon pays the most SP on paper, but it is
## also the board's best swing, and trading it for one turn of tempo is a loss. A chunky low-attack
## body that has already done its work is the card's intended fuel, and the flat body cost keeps the
## AI from cashing in a spare wall for SP it has nothing to spend on.
##
## No enemy is involved any more, so an empty enemy board no longer makes the card unplayable.
static func _pick_sacrifice_target(candidates: Array[TCGCardInstance]) -> Dictionary:
	var best: TCGCardInstance = candidates[0]
	var best_rank: float = -INF
	for candidate: TCGCardInstance in candidates:
		var payoff: float = float(candidate.current_hp) * SP_PER_POINT
		# hp_weight 0.0: price the body by what it hits for, never by the HP it is about to cash in.
		var loss: float = AIEvaluator.calculate_threat_score(candidate, SACRIFICE_ATTACK_WEIGHT, 0.0) \
			+ SACRIFICE_BODY_COST
		var rank: float = payoff - loss
		if rank > best_rank:
			best_rank = rank
			best = candidate
	return {"target": best, "bonus": best_rank}

## True when a resurrection special would be re-buried for a guaranteed no-op: the body the
## resolver's value-pick would raise belongs to a row (Minions → front, Icons → back) that is
## already full on the caster's side, and resurrect_from_graveyard() has no cross-row fallback.
## Mirrors the resolver's pick WITHOUT its spawn-point filter (the scorer prices the card, not the
## raise) — when the SP filter would shift the pick to a different-row body this gate can be wrong
## in either direction, which is acceptable: it exists to stop the common guaranteed no-op, not to
## re-implement the resolver.
static func _resurrect_would_no_op(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	own_side: bool
) -> bool:
	# Necromancy only fills the front rank with Common Minions. Source eligibility is checked before
	# this function, so an open front slot is enough to guarantee at least one successful raise.
	if card_def.id == &"sl_special_necromancy":
		return board_state.get_first_empty_slot(own_side, Constants.BoardRow.FRONT) < 0
	var source_sides: Array[bool]
	if card_def.id == &"tf_special_regrowth":
		source_sides = [own_side]
	else:
		# Grave Robbing left this list in 0.5.10 — it steals GEAR to hand now, no board row needed.
		return false
	var best: TCGCardInstance = null
	var best_value: int = -1
	for source_is_player: bool in source_sides:
		for card: TCGCardInstance in board_state.get_graveyard(source_is_player):
			var cc: Constants.CardClass = card.definition.card_class
			if cc == Constants.CardClass.SPECIAL or cc == Constants.CardClass.GEAR:
				continue
			var val: int = card.definition.attack + card.definition.hp + card.definition.defense
			if val > best_value:
				best_value = val
				best = card
	if best == null:
		return false  # Empty graveyard is graveyard_has_valid_source's gate, not this one.
	var row: Constants.BoardRow = Constants.BoardRow.FRONT
	if best.definition.card_class == Constants.CardClass.ICON:
		row = Constants.BoardRow.BACK
	return board_state.get_first_empty_slot(own_side, row) < 0

## How much a whole-side (ALL_ALLIES / ALL_ENEMIES) special is worth against the CURRENT board,
## as a delta on the flat base score. Built on SpecialResolver.get_special_preview(), the same
## non-destructive resolver the hover UI uses, so the AI values a special at exactly what the player
## is shown it will do — they cannot drift apart.
##
## The shape of the answer:
##   * nothing affected            → a hard penalty; holding the card is strictly better than
##                                   burning it on an empty board
##   * damage / heal specials      → scaled by the total previewed amount, which already accounts
##                                   for per-creature resists, immunities and over-heal trimming
##   * buff specials               → scaled by how many bodies actually receive the buff
##   * defensive (resist) buffs    → additionally scaled by how much the ENEMY board can actually
##                                   hit for, so a damage-resistance special is worth something
##                                   against a loaded board and near-nothing against an empty one
##
## Numeric profiles supply resolver and preview values. Whole effect families remain
## absent from it because they have no number to show: board-wide stuns (Showstopper, Mass Yawn),
## dispels (Mass Dispel) and the steal/resurrect specials. Valuing those off the same table read
## them as "affects nothing" and handed them NO_TARGET_PENALTY against a full enemy board, so the AI
## systematically refused to cast them. They are therefore valued structurally — by the bodies the
## resolver's own targeting set says they touch — and only cards the table actually describes take
## the numeric path below.
static func _board_value_bonus(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	own_side: bool,
	features: AIFeatures = null
) -> float:
	var f: AIFeatures = features if features != null else AIFeatures.all_on()
	if card_def.id == &"mg_special_arcane_barrier":
		if board_state.side_is_protected(own_side):
			return NO_TARGET_PENALTY
		var incoming := 0.0
		var outgoing := 0.0
		for foe: TCGCardInstance in board_state.get_all_creatures(not own_side):
			if foe.is_alive() and not foe.environment_protected:
				incoming += foe.get_effective_attack() * foe.get_effective_speed()
		for ally: TCGCardInstance in board_state.get_all_creatures(own_side):
			if ally.is_alive():
				outgoing += ally.get_effective_attack() * ally.get_effective_speed()
		return incoming * 0.35 - outgoing * 0.2 if incoming > 0.0 else NO_TARGET_PENALTY
	if card_def.id == &"sl_special_blight_spores" and (board_state.get_creature_count(not own_side) == 0 or board_state.side_is_protected(own_side)):
		return 0.0
	if not SpecialResolver.SPECIAL_PREVIEW.has(card_def.id):
		return _unpreviewable_board_value(card_def, board_state, own_side)

	var preview: Array[Dictionary] = SpecialResolver.get_special_preview(card_def, null, board_state, own_side)
	var affected: int = 0
	var benefit: float = 0.0
	var is_buff: bool = false
	# Buffed bodies are counted PER SIDE. Almost every buff special is friendly-only, but Eclipse
	# empowers every Shadow Legion / Undead body on BOTH boards — counting them blind would have the
	# AI paying a spawn point to hand the opponent +2/+2 and calling it value.
	var buffed_allies: int = 0
	var buffed_foes: int = 0
	var repeat_count: int = maxi(1, int(SpecialResolver.effect_profile(card_def).get("repeat_count", 1)))
	for entry: Dictionary in preview:
		if entry.get("face", false):
			continue
		affected += 1
		if entry.get("is_buff", false):
			is_buff = true
			var buffed: TCGCardInstance = entry.get("creature")
			if buffed != null and buffed.controller_is_player != own_side:
				buffed_foes += 1
			else:
				buffed_allies += 1
			continue

		# Evaluate each AoE recipient separately: healing enemies and damaging allies count against the caster.

		var creature: TCGCardInstance = entry.get("creature")
		var to_ally: bool = creature != null and creature.controller_is_player == own_side
		var amount: float = float(int(entry.get("amount", 0)) * repeat_count)
		if entry.get("is_heal", false):
			benefit += amount * HEAL_PER_POINT * (1.0 if to_ally else -1.0)
		else:
			benefit += amount * DAMAGE_PER_POINT * (-1.0 if to_ally else 1.0)
			# Kills, not chip, are what a sweeper is for (feature "aoe_combo"): a body the previewed
			# hit finishes outright — through its shield, so an over-committed board still braced in
			# ATTACK stance (no defense-ability shield up) reads as exactly the wipe target it is —
			# is worth AOE_KILL_BONUS on top of its damage. This is the term that makes "hold the
			# sweeper until it clears three bodies" outbid "chip four" without any explicit rule.
			if f.aoe_combo and not entry.get("delayed", false) and not to_ally and creature != null \
					and int(amount) >= creature.current_hp + creature.current_shield:
				benefit += AOE_KILL_BONUS
		# Element pips carry their own value — for a stacks-only special they are the ENTIRE
		# payload, so without this the card sums to zero benefit and reads as unplayable.
		benefit += float(entry.get("expected_stacks", entry.get("stacks", 0))) * STACK_PIP_VALUE * (-1.0 if to_ally else 1.0)
		benefit += float(int(entry.get("cleansed", 0))) * STACK_PIP_VALUE * (1.0 if to_ally else -1.0)

	# Specials resolve before combat. Value an AoE that opens wounded targets for this
	# turn's ready Blood in the Water bodies, not sleeping creatures or shield-only chip.
	if f.aoe_combo:
		benefit += blood_in_water_setup_bonus(card_def, board_state, own_side)

	# Elemental surges also reward matching attacks still available this turn.
	if card_def.id in [&"mg_special_blizzard", &"mg_special_firestorm", &"mg_special_thunderstorm"]:
		var surge: CardAbility = card_def.get_special_ability()
		for ally: TCGCardInstance in board_state.get_all_creatures(own_side):
			if not ally.is_alive() or not ally.can_attack() or ally.get_active_element() != surge.element:
				continue
			var scale: float = 0.5 if ally.get_effective_speed() > 1 else 1.0
			var extra_pips: float = float(surge.elemental_chance_bonus) / 100.0 * scale * int(ally.get_active_proc(board_state).stacks)
			benefit += ally.combat_turns_remaining * (SpecialResolver.SURGE_BONUS * DAMAGE_PER_POINT + extra_pips * STACK_PIP_VALUE)
			affected += 1

	# Feast's HEAL pulse has a second, independent payload: every enemy loses three combat turns.
	# Price it even when all living bodies are already at full HP, otherwise the numeric preview
	# would make the AI ignore the card's defining food-coma half.
	var enemy_stun_turns: int = int(SpecialResolver.effect_profile(card_def).get("enemy_stun_turns", 0))
	var enemy_bodies: int = 0
	if enemy_stun_turns > 0:
		for foe: TCGCardInstance in board_state.get_all_creatures(not own_side):
			if foe != null and foe.is_alive():
				enemy_bodies += 1
		benefit += float(enemy_bodies * enemy_stun_turns) * UNPREVIEWABLE_PER_BODY

	if affected == 0 and enemy_bodies == 0:
		return NO_TARGET_PENALTY

	if is_buff:
		# Net bodies, for the same reason the damage/heal accounting above is side-aware: a buff
		# landing on the opponent is worth exactly as much against the caster as one landing on its
		# own board is worth for it.
		var net_bodies: int = buffed_allies - buffed_foes
		if net_bodies <= 0:
			return NO_TARGET_PENALTY
		var bonus: float = float(net_bodies) * BUFF_PER_BODY
		# A side-wide SPEED buff is worth the swings it buys, not the bodies it touches — the same
		# argument the resist branch below makes about incoming damage. Without this the Horn of Fury
		# priced identically on a board of three 1-damage chaff bodies and on one holding a geared-up
		# hitter, so the AI never learned to sound it at the moment the combo was live.
		var speed_buff: int = _speed_buff_of(card_def)
		if speed_buff > 0:
			var swings: float = 0.0
			for ally: TCGCardInstance in board_state.get_all_creatures(own_side):
				if ally != null and ally.is_alive():
					swings += swing_value(ally)
			bonus += float(speed_buff) * swings * SPEED_BUFF_PER_SWING
		# A pure damage-resistance buff (Fortify / Arcane Barrier) is only worth what it prevents,
		# so weight it by the incoming threat rather than by body count alone.
		if _is_resist_buff(card_def):
			var threat: float = 0.0
			for foe: TCGCardInstance in board_state.get_all_creatures(not own_side):
				if foe != null and foe.is_alive():
					threat += float(foe.get_effective_attack())
			bonus += threat * RESIST_PER_ENEMY_DAMAGE
		return bonus

	# Damage / heal: value the net previewed benefit. Over-heal is already trimmed out by the
	# preview, so a heal cast on a full-health board correctly scores near zero — and a special
	# whose net effect helps the OTHER side (all-ROTBORN board vs a poison AoE) is unplayable.
	if benefit <= 0.0:
		return NO_TARGET_PENALTY
	return benefit

## Value of a whole-side special the preview table carries no numbers for: worth what it lands on.
## get_targeting_preview() is the resolver's own affected-set query — the same one the hover tracers
## are drawn from — and it already excludes dead and untargetable bodies, so counting it is a
## faithful "how many creatures does this actually touch" without inventing a damage figure.
static func _unpreviewable_board_value(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	own_side: bool
) -> float:
	var affected: Array[Dictionary] = SpecialResolver.get_targeting_preview(
		card_def, null, board_state, own_side
	)
	var bodies: int = 0
	for entry: Dictionary in affected:
		if not entry.get("face", false):
			bodies += 1
	if bodies == 0:
		return NO_TARGET_PENALTY
	return float(bodies) * UNPREVIEWABLE_PER_BODY

## What ONE extra combat turn from this creature is worth, in the scorer's own currency.
##
## Two components, because the Trashfighters buy speed for both reasons: the raw damage the swing
## lands, and the element stack it rolls on the way in. A poison-stacking body with a modest attack
## can be a better speed target than a bigger hitter that procs nothing, and the identity depends on
## the AI seeing that.
##
## Read in ATTACK stance via get_attack_in_stance() rather than from the creature's current stance —
## the question is what the extra turn is worth if the AI commits to using it, and it flips stance to
## attack anyway. The proc term is expected value: chance x stacks, priced at STACK_PIP_VALUE like
## every other pip in this file.
static func swing_value(creature: TCGCardInstance) -> float:
	if creature == null or not creature.is_alive():
		return 0.0
	var dmg: float = float(creature.get_attack_in_stance(Constants.Stance.ATTACK))
	var value: float = dmg * DAMAGE_PER_POINT
	var proc: Dictionary = creature.get_active_proc()
	var chance: float = float(int(proc.get("chance", 0))) / 100.0
	if chance > 0.0:
		value += chance * float(int(proc.get("stacks", 1))) * STACK_PIP_VALUE
	return value

## How much SPD a piece of gear grants its wearer: the card's own `speed` stat (Stamina Potion) plus
## its gear ability's `speed_modifier` (Fury Amulet). Both routes reach the wearer's effective speed,
## so a scorer that read only one of them would be blind to half the guild's speed package.
static func speed_grant_of(gear_def: CardDefinition) -> int:
	if gear_def == null:
		return 0
	var grant: int = gear_def.speed
	var ga: CardAbility = gear_def.get_gear_ability()
	if ga != null:
		grant += ga.speed_modifier
	return maxi(grant, 0)

## SPD a side-wide buff special hands each body it touches, read from the resolver's own preview
## table so the scorer and the tracers can never disagree about the number.
static func _speed_buff_of(card_def: CardDefinition) -> int:
	var profile: Dictionary = SpecialResolver.effect_profile(card_def)
	for b: Dictionary in profile.get("buffs", []) as Array:
		if String(b.get("stat", "")) == "speed":
			return int(b.get("amount", 0))
	return 0

static func blood_in_water_setup_bonus(card_def: CardDefinition, board_state: TCGBoardState, own_side: bool) -> float:
	if card_def.special_target_type != Constants.SpecialTarget.ALL_ENEMIES:
		return 0.0
	var wounded: int = 0
	for entry: Dictionary in SpecialResolver.get_special_preview(card_def, null, board_state, own_side):
		var target: TCGCardInstance = entry.get("creature")
		if target == null or target.controller_is_player == own_side or entry.get("is_heal", false):
			continue
		var damage: int = int(entry.get("amount", 0))
		if target.current_hp >= target.max_hp and damage > target.current_shield \
				and damage < target.current_hp + target.current_shield:
			wounded += 1
	if wounded == 0:
		return 0.0
	var followup: int = 0
	for ally: TCGCardInstance in board_state.get_all_creatures(own_side):
		if ally.can_attack() and ally.has_keyword(&"BLOOD_IN_THE_WATER"):
			followup += ally.combat_turns_remaining * ally.get_keyword_count(&"BLOOD_IN_THE_WATER")
	return float(mini(followup, wounded * 2)) * DAMAGE_PER_POINT


## True when this special's shared buff list is a damage-resistance percentage rather than
## a flat stat — the family whose value depends on incoming damage, not on board size.
static func _is_resist_buff(card_def: CardDefinition) -> bool:
	var profile: Dictionary = SpecialResolver.effect_profile(card_def)
	for b: Dictionary in profile.get("buffs", []) as Array:
		if String(b.get("stat", "")) == "resist":
			return true
	return false

## Legacy: scores all actions in old format for backward compatibility.
static func score_all_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	mode: Constants.AIPersonalityMode,
	tier: int
) -> Array[Dictionary]:
	var play_actions: Array[Dictionary] = score_play_actions(
		board_state, hand, board_state.spawn_points_per_turn, 0, mode, tier
	)
	# Convert to legacy format
	var result: Array[Dictionary] = []
	for a: Dictionary in play_actions:
		result.append({
			"action": "play_card" if a["type"] == "spawn" else a["type"],
			"card": a["card"],
			"target": a.get("target"),
			"score": a["score"],
		})
	result.append({"action": "end_turn", "card": null, "target": null, "score": -1.0})
	return result


## Live placement policy. Standard Minion slots are zero-based; Icons use their smaller row.
## Formation gains may outweigh spacing. Shared damage resolution scores correlated splash
## vulnerability rather than assuming that melee resistance protects against splash.
static func choose_spawn_slot(card: TCGCardInstance, board: TCGBoardState, side: bool,
		row: Constants.BoardRow, tier: int, rng: RandomNumberGenerator = null) -> int:
	var slots: Array = board.get_front_row(side) if row == Constants.BoardRow.FRONT else board.get_back_row(side)
	var empty: Array[int] = []
	for i: int in range(slots.size()):
		if slots[i] == null:
			empty.append(i)
	if empty.is_empty():
		return -1
	if tier <= 1:
		# Common alternates careless random placement with deliberate clustering.
		if rng == null:
			return empty[0]
		if rng.randf() < 0.5:
			var clustered: Array[int] = []
			var most: int = 0
			for i: int in empty:
				var neighbors: int = TCGBoardState._count_occupied_neighbors(slots, i)
				if neighbors > most:
					most = neighbors
					clustered.clear()
				if neighbors == most:
					clustered.append(i)
			return clustered[rng.randi_range(0, clustered.size() - 1)]
		return empty[rng.randi_range(0, empty.size() - 1)]
	var order: Array = [4, 0, 8, 2, 6, 1, 7, 3, 5] if tier >= 4 else [4, 2, 6, 0, 8, 3, 5, 1, 7]
	if slots.size() != 9:
		order = [1, 3, 0, 2] if slots.size() == 4 else []
		if order.is_empty():
			for i: int in range(slots.size()):
				order.append(i)
	if tier < 4:
		for i: int in order:
			if empty.has(i):
				return i
	var best: int = -1
	var best_score: float = -INF
	for i: int in empty:
		var score: float = -float(order.find(i)) * 0.2
		for j: int in range(slots.size()):
			var ally: TCGCardInstance = slots[j] as TCGCardInstance
			if ally == null or not ally.is_alive():
				continue
			var distance: int = absi(i - j)
			if distance == 1:
				# Value both the incoming carrier and existing carriers receiving a neighbor.
				for body: TCGCardInstance in [card, ally]:
					for keyword: StringName in [&"FORMATION", &"FERAL_GUARDIAN"]:
						if body.has_printed_stance_keyword(keyword):
							score += 0.8 * body.get_keyword_count(keyword)
			if distance <= 2:
				# Ordinary kits retain the default order; complementary resistance can improve it.
				score -= (_shared_splash_vulnerability(card, ally) - 1.0) * (1.0 if distance == 1 else 0.5)
		if score > best_score:
			best_score = score
			best = i
	return best


## A small bounded fallback threat set works even before enemy splash sources reach the board.
## Products penalize pairs vulnerable to the same damage, favoring complementary defenses.
static func _shared_splash_vulnerability(a: TCGCardInstance, b: TCGCardInstance) -> float:
	var risk: float = 0.0
	for damage_kind: Array in [
		[Constants.ElementType.PHYSICAL, Constants.AttackType.RANGED],
		[Constants.ElementType.FIRE, Constants.AttackType.SPELL],
		[Constants.ElementType.STORM, Constants.AttackType.SPELL],
		[Constants.ElementType.POISON, Constants.AttackType.SPELL]]:
		var a_damage: int = int(a.resolve_incoming_damage(damage_kind[0], 4, false, damage_kind[1]).damage)
		var b_damage: int = int(b.resolve_incoming_damage(damage_kind[0], 4, false, damage_kind[1]).damage)
		risk += float(a_damage * b_damage) / 16.0
	return risk / 4.0
