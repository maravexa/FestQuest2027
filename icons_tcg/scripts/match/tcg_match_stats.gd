## TCGMatchStats — typed per-match statistics for post-game display and
## lifetime-stat folding. Replaces the untyped match_stats Dictionary that
## lived on TCGMatchManager: every counter is a typed field with a recording
## method, and to_dict() reproduces the exact legacy key spelling for the
## Dictionary consumers (StatsMgr.record_match_stats, PostGameController,
## the LAN conclude payload, and _flip_stats_for_player's player_/opponent_
## key-prefix swap).
class_name TCGMatchStats
extends RefCounted

var player_damage_dealt: int = 0
var opponent_damage_dealt: int = 0
var player_creatures_spawned: int = 0
var opponent_creatures_spawned: int = 0
var player_specials_used: int = 0
var opponent_specials_used: int = 0
var total_turns: int = 0
# Lifetime-stat detail (folded into StatsMgr at match end). Damage broken out
# by ElementType (enum int) and creatures slain broken out by Rarity /
# CardClass (enum int), split into the player's kills (enemy) and losses (ally).
var player_damage_by_element: Dictionary = {}
var opponent_damage_by_element: Dictionary = {}
var enemy_slain_by_rarity: Dictionary = {}
var enemy_slain_by_class: Dictionary = {}
var ally_slain_by_rarity: Dictionary = {}
var ally_slain_by_class: Dictionary = {}
# Elemental effects applied (by ElementType int): inflicted on enemies vs taken by the player.
var elements_inflicted: Dictionary = {}
var elements_taken: Dictionary = {}
# Creatures raised from a graveyard, split and bucketed like the slain tallies.
var enemy_resurrected_by_rarity: Dictionary = {}
var enemy_resurrected_by_class: Dictionary = {}
var ally_resurrected_by_rarity: Dictionary = {}
var ally_resurrected_by_class: Dictionary = {}
# Total HP healed onto the player's own creatures, and total HP damage the
# player's own creatures prevented through resistances/immunities.
var player_healing: int = 0
var opponent_healing: int = 0
var player_damage_resisted: int = 0
var opponent_damage_resisted: int = 0
# Gear the player equipped, keyed by gear subclass (lower-case string → count).
var gear_equipped_by_subclass: Dictionary = {}
## Opponent-side twin used by symmetric simulation telemetry. The legacy unprefixed bucket remains
## player-only for StatsMgr compatibility.
var opponent_gear_equipped_by_subclass: Dictionary = {}
## Identity-square damage is separate from the historical creature-damage counters above.
var player_face_damage_dealt: int = 0
var opponent_face_damage_dealt: int = 0
var player_deckout_damage_taken: int = 0
var opponent_deckout_damage_taken: int = 0
## Economy ledger. Banked-at-end is sampled only for turns that reach END; a lethal PLAY phase has
## no completed turn-end sample.
var player_sp_spent: int = 0
var opponent_sp_spent: int = 0
var player_sp_banked_at_turn_end: int = 0
var opponent_sp_banked_at_turn_end: int = 0
var player_turn_ends_recorded: int = 0
var opponent_turn_ends_recorded: int = 0
var player_paid_draws: int = 0
var opponent_paid_draws: int = 0
## Low-cardinality terminal telemetry; numeric leaves fold through the simulator's generic merger.
var end_causes: Dictionary = {}
var first_move_outcomes: Dictionary = {
	"games": 0, "first_mover_wins": 0, "second_mover_wins": 0, "timeouts": 0,
}
# Dodges, stuns (in turns lost), and gear steals, split into the player's
# side (self) and the opponent's side (enemy).
var dodges_self: int = 0
var dodges_enemy: int = 0
var stuns_self: int = 0
var stuns_enemy: int = 0
var steals_self: int = 0
var steals_enemy: int = 0
# Gear DESTROYED (wrecked out of play, not stolen), split the same way: "self" is gear the player
# destroyed, "enemy" is gear the player lost. See record_gear_destroyed for the three sources.
var gear_destroyed_self: int = 0
var gear_destroyed_enemy: int = 0

# Per-turn board samples, one entry per turn plus a final end-of-match sample — the time series the
# post-game review charts ("how much board did each side actually hold?"). Each entry is
# { "turn": int, "atk": int, "hp": int, "shield": int, "count": int, "face_hp": int }.
#
# Kept as TWO side-prefixed arrays rather than one array of two-sided rows so the LAN client's
# player_/opponent_ key swap (multiplayer_battle_view_controller._flip_stats_for_player) reorients
# them for free — a prefix flip cannot reach inside an array of dictionaries.
var player_board_timeline: Array = []
var opponent_board_timeline: Array = []


# ---------------------------------------------------------------------------
# Recording
# ---------------------------------------------------------------------------

## Samples both sides' board totals for the timeline. Called at the top of every turn (before the
## draw resolves, so the entry reads as "what stood at the start of turn N") and once more when the
## match ends. Effective stats, not printed ones: gear and auras are part of what a side actually
## fielded, and effective is what the card faces showed the player.
func record_board_sample(turn: int, board_state: TCGBoardState) -> void:
	if board_state == null:
		return
	player_board_timeline.append(_side_sample(turn, board_state, true))
	opponent_board_timeline.append(_side_sample(turn, board_state, false))


static func _side_sample(turn: int, board_state: TCGBoardState, side: bool) -> Dictionary:
	var atk: int = 0
	var hp: int = 0
	var shield: int = 0
	var count: int = 0
	# Stance occupancy — how many of the side's bodies stand in ATTACK stance at the sample point.
	# The audit's §4 reporting list called for this counter twice (two rounds of stance hypotheses
	# died for want of it); it is also what lets the flow analytics tell a punished overextension
	# (a wipe landing on an ATTACK-stance board) from an ordinary trade.
	var atk_stance: int = 0
	for creature: TCGCardInstance in board_state.get_all_creatures(side):
		if creature == null or not creature.is_alive():
			continue
		atk += creature.get_effective_attack()
		hp += creature.current_hp
		shield += creature.current_shield
		count += 1
		if creature.stance == Constants.Stance.ATTACK:
			atk_stance += 1
	return {
		"turn": turn, "atk": atk, "hp": hp, "shield": shield, "count": count,
		"atk_stance": atk_stance,
		"face_hp": maxi(board_state.player_hp if side else board_state.opponent_hp, 0),
	}

## Records landed damage: side total plus the per-element bucket.
func record_damage_dealt(attacker_is_player: bool, element: Constants.ElementType, dealt: int) -> void:
	if attacker_is_player:
		player_damage_dealt += dealt
		_record_damage_by_element(player_damage_by_element, element, dealt)
	else:
		opponent_damage_dealt += dealt
		_record_damage_by_element(opponent_damage_by_element, element, dealt)


## Records a creature spawn for the given side (true = player).
func record_spawn(side: bool) -> void:
	if side:
		player_creatures_spawned += 1
	else:
		opponent_creatures_spawned += 1


## Records a special card play for the given side (true = player).
func record_special_used(side: bool) -> void:
	if side:
		player_specials_used += 1
	else:
		opponent_specials_used += 1


## Records gear steals attributed directly to a side (e.g. Steal specials).
func record_steals_for_side(side: bool, count: int) -> void:
	if count <= 0:
		return
	if side:
		steals_self += count
	else:
		steals_enemy += count


## Folds a creature's death into the per-match slain tallies, once per
## creature. Opponent-controlled deaths are the player's kills ("enemy");
## player-controlled deaths are the player's losses ("ally"). Bucketed by
## Rarity and CardClass; only ICON / MINION are counted.
func record_creature_slain(card: TCGCardInstance) -> void:
	if card.slain_counted or card.definition == null:
		return
	var card_class: int = card.definition.card_class
	if card_class != Constants.CardClass.ICON and card_class != Constants.CardClass.MINION:
		return
	card.slain_counted = true
	var rarity: int = card.definition.rarity
	if card.controller_is_player:
		_bump(ally_slain_by_rarity, rarity)
		_bump(ally_slain_by_class, card_class)
	else:
		_bump(enemy_slain_by_rarity, rarity)
		_bump(enemy_slain_by_class, card_class)


## Tallies creatures raised from a graveyard. A resolver result reports
## "resurrect" and lists the raised creature(s) — now on the resurrector's
## board — in targets_hit. Bucketed by Rarity and CardClass and split by
## side, mirroring the slain tallies. board_state is needed to confirm the
## raised creature actually landed on the board.
func count_resurrections(results: Dictionary, board_state: TCGBoardState) -> void:
	if results.get("special_effect", "") != "resurrect":
		return
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null or creature.definition == null:
			continue
		var card_class: int = creature.definition.card_class
		if card_class != Constants.CardClass.ICON and card_class != Constants.CardClass.MINION:
			continue
		if board_state.find_card_position(creature).is_empty():
			continue
		var rarity: int = creature.definition.rarity
		if creature.controller_is_player:
			_bump(ally_resurrected_by_rarity, rarity)
			_bump(ally_resurrected_by_class, card_class)
		else:
			_bump(enemy_resurrected_by_rarity, rarity)
			_bump(enemy_resurrected_by_class, card_class)


## Tallies an elemental effect landing on a creature: inflicted on enemies vs
## taken by the player, keyed by ElementType int.
func record_element_effect(target: TCGCardInstance, element: Constants.ElementType) -> void:
	if target.controller_is_player:
		_bump(elements_taken, int(element))
	else:
		_bump(elements_inflicted, int(element))


## Records positive HP restored to either side's creatures. The legacy player_healing field keeps
## its original player-only meaning; opponent_healing is its simulation-facing twin.
func record_healing(card: TCGCardInstance, amount: int) -> void:
	if card != null:
		record_healing_for_side(card.controller_is_player, amount)


func record_healing_for_side(side: bool, amount: int) -> void:
	if amount <= 0:
		return
	if side:
		player_healing += amount
	else:
		opponent_healing += amount


## Records positive HP damage prevented by either side's resistances/immunities. The legacy
## player_damage_resisted field keeps its original player-only meaning.
func record_resisted(card: TCGCardInstance, amount: int) -> void:
	if card != null:
		record_resisted_for_side(card.controller_is_player, amount)


func record_resisted_for_side(side: bool, amount: int) -> void:
	if amount <= 0:
		return
	if side:
		player_damage_resisted += amount
	else:
		opponent_damage_resisted += amount


## Tallies a successful gear equip by side. The unprefixed legacy bucket remains player-only.
func record_gear_equipped(gear_subclass: String, side: bool = true) -> void:
	if gear_subclass == "":
		return
	var bucket: Dictionary = gear_equipped_by_subclass if side else opponent_gear_equipped_by_subclass
	bucket[gear_subclass] = int(bucket.get(gear_subclass, 0)) + 1


func record_face_damage(attacker_is_player: bool, amount: int) -> void:
	if amount <= 0:
		return
	if attacker_is_player:
		player_face_damage_dealt += amount
	else:
		opponent_face_damage_dealt += amount


func record_deckout_damage(victim_is_player: bool, amount: int) -> void:
	if amount <= 0:
		return
	if victim_is_player:
		player_deckout_damage_taken += amount
	else:
		opponent_deckout_damage_taken += amount


func record_sp_spent(side: bool, amount: int) -> void:
	if amount <= 0:
		return
	if side:
		player_sp_spent += amount
	else:
		opponent_sp_spent += amount


func record_turn_end_economy(side: bool, banked: int) -> void:
	if side:
		player_sp_banked_at_turn_end += maxi(banked, 0)
		player_turn_ends_recorded += 1
	else:
		opponent_sp_banked_at_turn_end += maxi(banked, 0)
		opponent_turn_ends_recorded += 1


func record_paid_draw(side: bool) -> void:
	if side:
		player_paid_draws += 1
	else:
		opponent_paid_draws += 1


func record_match_outcome(cause: String, player_won: bool, player_went_first: bool) -> void:
	var cause_key: String = cause if not cause.is_empty() else "unknown"
	end_causes[cause_key] = int(end_causes.get(cause_key, 0)) + 1
	first_move_outcomes["games"] = int(first_move_outcomes["games"]) + 1
	# Retained for legacy telemetry records; live matches have no turn-limit outcome.
	if cause_key == "turn_limit":
		first_move_outcomes["timeouts"] = int(first_move_outcomes["timeouts"]) + 1
	elif player_won == player_went_first:
		first_move_outcomes["first_mover_wins"] = int(first_move_outcomes["first_mover_wins"]) + 1
	else:
		first_move_outcomes["second_mover_wins"] = int(first_move_outcomes["second_mover_wins"]) + 1


## Records a dodge. A player-controlled dodger counts as "self".
func record_dodge(dodger: TCGCardInstance) -> void:
	if dodger != null and dodger.controller_is_player:
		dodges_self += 1
	else:
		dodges_enemy += 1


## Records a stun, measured in turns lost. A player-controlled victim counts as "self".
func record_stun(victim: TCGCardInstance, turns: int = 1) -> void:
	if turns <= 0:
		return
	if victim != null and victim.controller_is_player:
		stuns_self += turns
	else:
		stuns_enemy += turns


## Records a gear steal. A player-controlled thief counts as "self".
func record_steal(thief: TCGCardInstance, count: int = 1) -> void:
	if count <= 0:
		return
	if thief != null and thief.controller_is_player:
		steals_self += count
	else:
		steals_enemy += count


## Records gear leaving play DESTROYED — the three ways a piece is wrecked rather than moved:
## a DISABLE_GEAR (keyword or "Scrap the Rig"), a DISPEL, and the gear still worn by a creature when it
## is slain. Steals are deliberately NOT counted here: the card survives, in someone else's hand.
##
## `owner_is_player` is the owner of the DESTROYED piece — the side that lost it — so credit goes to
## the other side. Attributing by owner rather than by killer is what lets one counter serve all
## three sources: a death has no single "destroyer" to name (a poison tick, a splash, an upkeep) and
## a dispel's caster is not always the piece's opposite number, but the loser is unambiguous in
## every case. Ownership is the LIVE field, so a piece PICKPOCKET flipped mid-match and then wrecked
## counts against whoever held it at the end, which is the side that actually lost value.
func record_gear_destroyed(owner_is_player: bool, count: int = 1) -> void:
	if count <= 0:
		return
	if owner_is_player:
		gear_destroyed_enemy += count
	else:
		gear_destroyed_self += count


# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

## Snapshot as a Dictionary with the exact legacy key spelling. Consumed by
## StatsMgr, PostGameController, and serialized into the LAN conclude payload
## (where _flip_stats_for_player swaps the player_/opponent_ prefixes and
## _self/_enemy suffixes — key names must never drift).
func to_dict() -> Dictionary:
	return {
		"player_damage_dealt": player_damage_dealt,
		"opponent_damage_dealt": opponent_damage_dealt,
		"player_creatures_spawned": player_creatures_spawned,
		"opponent_creatures_spawned": opponent_creatures_spawned,
		"player_specials_used": player_specials_used,
		"opponent_specials_used": opponent_specials_used,
		"total_turns": total_turns,
		"player_damage_by_element": player_damage_by_element,
		"opponent_damage_by_element": opponent_damage_by_element,
		"enemy_slain_by_rarity": enemy_slain_by_rarity,
		"enemy_slain_by_class": enemy_slain_by_class,
		"ally_slain_by_rarity": ally_slain_by_rarity,
		"ally_slain_by_class": ally_slain_by_class,
		"elements_inflicted": elements_inflicted,
		"elements_taken": elements_taken,
		"enemy_resurrected_by_rarity": enemy_resurrected_by_rarity,
		"enemy_resurrected_by_class": enemy_resurrected_by_class,
		"ally_resurrected_by_rarity": ally_resurrected_by_rarity,
		"ally_resurrected_by_class": ally_resurrected_by_class,
		"player_healing": player_healing,
		"opponent_healing": opponent_healing,
		"player_damage_resisted": player_damage_resisted,
		"opponent_damage_resisted": opponent_damage_resisted,
		"gear_equipped_by_subclass": gear_equipped_by_subclass,
		"opponent_gear_equipped_by_subclass": opponent_gear_equipped_by_subclass,
		"player_face_damage_dealt": player_face_damage_dealt,
		"opponent_face_damage_dealt": opponent_face_damage_dealt,
		"player_deckout_damage_taken": player_deckout_damage_taken,
		"opponent_deckout_damage_taken": opponent_deckout_damage_taken,
		"player_sp_spent": player_sp_spent,
		"opponent_sp_spent": opponent_sp_spent,
		"player_sp_banked_at_turn_end": player_sp_banked_at_turn_end,
		"opponent_sp_banked_at_turn_end": opponent_sp_banked_at_turn_end,
		"player_turn_ends_recorded": player_turn_ends_recorded,
		"opponent_turn_ends_recorded": opponent_turn_ends_recorded,
		"player_paid_draws": player_paid_draws,
		"opponent_paid_draws": opponent_paid_draws,
		"end_causes": end_causes,
		"first_move_outcomes": first_move_outcomes,
		"dodges_self": dodges_self,
		"dodges_enemy": dodges_enemy,
		"stuns_self": stuns_self,
		"stuns_enemy": stuns_enemy,
		"steals_self": steals_self,
		"steals_enemy": steals_enemy,
		"gear_destroyed_self": gear_destroyed_self,
		"gear_destroyed_enemy": gear_destroyed_enemy,
		"player_board_timeline": player_board_timeline,
		"opponent_board_timeline": opponent_board_timeline,
	}


## Adds positive damage to a {ElementType(int) → total} bucket.
static func _record_damage_by_element(bucket: Dictionary, element: Constants.ElementType, amount: int) -> void:
	if amount <= 0:
		return
	bucket[int(element)] = int(bucket.get(int(element), 0)) + amount


## Increments a {key(int) → count} bucket by one.
static func _bump(bucket: Dictionary, key: int) -> void:
	bucket[key] = int(bucket.get(key, 0)) + 1
