## TCGBoardState — tracks the current state of a match in progress.
## Match-scoped: created fresh each game, never persisted.
## Board has spatial layout: front row (9 slots) and back row (4 slots) per side.
class_name TCGBoardState
extends RefCounted

const FRONT_ROW_SIZE: int = Constants.FRONT_ROW_SIZE
const BACK_ROW_SIZE: int = Constants.BACK_ROW_SIZE

## Each authoritative board owns one engine RNG; AI planning owns separate streams.
var match_rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Authoritative HP changes resolve in order. Once a player reaches zero, later effects cannot
## defeat the other player or revive the loser. Display/replay snapshots are read-only history.
var _defeated_side: int = -1
var _is_display_board: bool = false

func bind_card(card: TCGCardInstance) -> void:
	if card == null:
		return
	card.match_rng = match_rng
	if card.definition != null:
		match card.definition.card_class:
			Constants.CardClass.ICON:
				card.targetable_while_spawning = icons_targetable_while_spawning
			Constants.CardClass.MINION:
				card.targetable_while_spawning = minions_targetable_while_spawning
	for gear: TCGCardInstance in [card.equipped_weapon, card.equipped_shield_gear,
			card.equipped_armor, card.equipped_amulet, card.equipped_consumable]:
		if gear != null:
			gear.match_rng = match_rng


func shuffle_cards(cards: Array) -> void:
	for side: bool in [true, false]:
		if is_same(cards, get_deck(side)):
			clear_deck_reveal(side)
	for index: int in range(cards.size() - 1, 0, -1):
		var other: int = match_rng.randi_range(0, index)
		var card: Variant = cards[index]
		cards[index] = cards[other]
		cards[other] = card

# ---------------------------------------------------------------------------
# Player side
#
# Board rows are deliberately untyped Arrays: each element is either null
# (empty slot) or a TCGCardInstance (occupied slot). Godot's typed arrays
# cannot express per-element nullability (Array[TCGCardInstance] forbids
# null entries), so the rows stay untyped — do not "fix" this by typing them.
# ---------------------------------------------------------------------------
var player_front_row: Array = []  ## Size FRONT_ROW_SIZE, entries are TCGCardInstance or null
var player_back_row: Array = []   ## Size BACK_ROW_SIZE, entries are TCGCardInstance or null
var player_hand: Array[TCGCardInstance] = []
var player_graveyard: Array[TCGCardInstance] = []
var player_deck: Array[TCGCardInstance] = []  ## Shuffled draw pile
var player_hp: int = Constants.PLAYER_MAX_HP:
	set(value):
		player_hp = _accepted_hp(true, value)
var player_max_hp: int = Constants.PLAYER_MAX_HP  ## Identity-square max HP (editable in sandbox)
var player_shield: int = 0  ## Player-level shield from gear/specials

# ---------------------------------------------------------------------------
# Opponent side
# ---------------------------------------------------------------------------
var opponent_front_row: Array = []
var opponent_back_row: Array = []
var opponent_hand: Array[TCGCardInstance] = []
var opponent_graveyard: Array[TCGCardInstance] = []
var opponent_deck: Array[TCGCardInstance] = []
var opponent_hp: int = Constants.PLAYER_MAX_HP:
	set(value):
		opponent_hp = _accepted_hp(false, value)
var opponent_max_hp: int = Constants.PLAYER_MAX_HP  ## Identity-square max HP (editable in sandbox)
var opponent_shield: int = 0

## Private card knowledge, indexed by the side that earned the reveal.
var _revealed_enemy_top: Dictionary = {}


func reveal_enemy_deck_top(viewer_is_player: bool) -> TCGCardInstance:
	var deck: Array[TCGCardInstance] = get_deck(not viewer_is_player)
	var card: TCGCardInstance = deck.back() if not deck.is_empty() else null
	_revealed_enemy_top[viewer_is_player] = card
	return card


func get_revealed_enemy_deck_top(viewer_is_player: bool) -> TCGCardInstance:
	var card: TCGCardInstance = _revealed_enemy_top.get(viewer_is_player)
	if _is_display_board:
		return card
	var deck: Array[TCGCardInstance] = get_deck(not viewer_is_player)
	return card if card != null and not deck.is_empty() and deck.back() == card else null


func clear_deck_reveal(deck_is_player: bool) -> void:
	_revealed_enemy_top.erase(not deck_is_player)

## Match-scoped hand, income and regeneration settings copied from TCGMatchRules during setup.
var max_hand_size: int = Constants.MAX_HAND_SIZE
## Compatibility property for older tools; exhaustion is always five direct HP.
var deckout_damage: int = Constants.DECKOUT_DAMAGE:
	set(_value):
		deckout_damage = Constants.DECKOUT_DAMAGE
var spawn_points_per_turn: int = Constants.SPAWN_POINTS_PER_TURN
var icons_targetable_while_spawning: bool = false
var minions_targetable_while_spawning: bool = false
var attack_shield_regen_rate: float = 1.0
var defense_shield_regen_rate: float = 2.0

## Card-class SP discounts earned from the stance each side held at its latest turn start.
## `{side -> {CardClass -> reduction}}`; the active side's entry is replaced once per DRAW phase.
var turn_spawn_cost_reductions: Dictionary = {true: {}, false: {}}
## Narrow turn-start price auras, stored as `{amount, card_class, faction?, subclass?}` rows. Kept
## beside the class-wide dictionary so existing broad reductions stay a single O(1) lookup while
## Recruit Imperial / Recruit Skeleton can filter only their intended Minions.
var turn_spawn_cost_reduction_scopes: Dictionary = {true: [], false: []}
## Human-readable source rows captured beside the numeric snapshot for the identity popup/LAN view.
var turn_spawn_cost_reduction_effects: Dictionary = {true: [], false: []}

## Timed Special effects owned by a SIDE rather than by the creatures present when the card was
## cast. Entries are stored under the side they affect and use doubled game-turns, matching ordinary
## temporary buffs. `place_creature()` is the universal inheritance seam.
var board_auras: Dictionary = {true: [], false: []}
var _next_board_aura_id: int = 1

## The match-aware price of a card for `side`, floored at zero. Static deck metrics intentionally
## continue to use the printed price; all live-play consumers use this one turn snapshot.
var recruit_savings_remaining: Dictionary = {true: 2, false: 2}

func spawn_cost_for(card: TCGCardInstance, side: bool) -> int:
	if card == null or card.definition == null:
		return 0
	var by_class: Dictionary = turn_spawn_cost_reductions.get(side, {})
	var reduction: int = int(by_class.get(card.definition.card_class, 0))
	for raw: Variant in turn_spawn_cost_reduction_scopes.get(side, []):
		var scope: Dictionary = raw as Dictionary
		if int(scope.get("card_class", -1)) != card.definition.card_class:
			continue
		if scope.has("faction") and int(scope["faction"]) != card.definition.faction:
			continue
		if scope.has("subclass") \
				and str(scope["subclass"]).to_lower() != card.definition.subclass.to_lower():
			continue
		reduction += int(scope.get("amount", 0))
	if card.definition.season == Constants.Season.S25 and card.definition.spawn_point_cost > 0 and card.definition.card_class == Constants.CardClass.MINION:
		reduction = mini(reduction, int(recruit_savings_remaining.get(side, 2)))
		return maxi(card.get_spawn_cost() - reduction, 1)
	return maxi(card.get_spawn_cost() - reduction, 0)

## Consume savings only after a successful paid deployment or Restless Bones activation.
func consume_recruit_savings(card: TCGCardInstance, side: bool, live_price: int) -> void:
	if card.definition.season != Constants.Season.S25 or card.definition.spawn_point_cost <= 0 or card.definition.card_class != Constants.CardClass.MINION:
		return
	var saved: int = maxi(0, card.get_spawn_cost() - live_price)
	recruit_savings_remaining[side] = maxi(0, int(recruit_savings_remaining.get(side, 2)) - saved)

# ---------------------------------------------------------------------------
# Elemental surge (the Mages Guild sweep trio)
# ---------------------------------------------------------------------------

## ELEMENTAL SURGE — a flat, per-side, per-ELEMENT attack bonus that lasts only the turn it is
## granted. `{side: bool -> {ElementType(int) -> bonus}}`.
##
## Blizzard / Firestorm / Thunderstorm each grant +1 to their own element, so a Blizzard makes every
## FROST attack the casting side makes that turn hit for one more — the Novice Frost Mage's attack
## stance, both of a Frost Elemental's, both of Ice Mage Ram's, and anyone swinging a frost staff.
## It keys on the RESOLVED attack element, so gear that overrides a creature's element moves it into
## (or out of) the surge automatically, with no per-card list to maintain.
##
## Deliberately NOT a creature buff: the trio buffs an ELEMENT, not a set of bodies, so a creature
## spawned after the cast is covered and a creature that changes element mid-turn stops being. Both
## are properties a per-creature buff could not express.
##
## Cleared for a side at the end of that side's own turn (TCGMatchManager._execute_end_phase).
var element_attack_bonus: Dictionary = {true: {}, false: {}}
var element_chance_bonus: Dictionary = {true: {}, false: {}}

func add_element_chance_bonus(side: bool, element: int, amount: int) -> void:
	var by_element: Dictionary = element_chance_bonus[side]
	by_element[element] = int(by_element.get(element, 0)) + amount

func get_element_chance_bonus(side: bool, element: int) -> int:
	return int((element_chance_bonus[side] as Dictionary).get(element, 0))



## Adds `amount` to `side`'s bonus for `element` this turn. Stacks — two Blizzards in one turn are
## +2 FROST, which is the whole point of holding a second copy.
func add_element_attack_bonus(side: bool, element: int, amount: int) -> void:
	var by_element: Dictionary = element_attack_bonus[side]
	by_element[element] = int(by_element.get(element, 0)) + amount


## `side`'s current flat bonus for attacks resolving as `element`. 0 when no surge is live.
func get_element_attack_bonus(side: bool, element: int) -> int:
	return int((element_attack_bonus[side] as Dictionary).get(element, 0))


## Drops every surge `side` is holding — called when that side's turn ends.
func clear_element_attack_bonus(side: bool) -> void:
	(element_attack_bonus[side] as Dictionary).clear()
	(element_chance_bonus[side] as Dictionary).clear()

# ---------------------------------------------------------------------------
# Initialization
# ---------------------------------------------------------------------------

func _init() -> void:
	match_rng.randomize()
	player_front_row.resize(FRONT_ROW_SIZE)
	player_front_row.fill(null)
	player_back_row.resize(BACK_ROW_SIZE)
	player_back_row.fill(null)
	opponent_front_row.resize(FRONT_ROW_SIZE)
	opponent_front_row.fill(null)
	opponent_back_row.resize(BACK_ROW_SIZE)
	opponent_back_row.fill(null)

# ---------------------------------------------------------------------------
# Row accessors
# ---------------------------------------------------------------------------

## Internal row access. Does NOT invalidate the creature cache, because everything inside this
## class either only reads the row or invalidates explicitly at the point it writes. Every call
## site in here uses these two; the public pair below is for outside callers.
func _front(is_player: bool) -> Array:
	return player_front_row if is_player else opponent_front_row

func _back(is_player: bool) -> Array:
	return player_back_row if is_player else opponent_back_row

## Hands out a LIVE reference to the row. Callers can and do write through it — the rules and
## AoE-targeting verifiers seed boards with `get_front_row(false)[0] = card` — and a write that way
## cannot notify us, so asking for the reference conservatively drops the creature cache. Reads pay
## one rebuild for this; correctness is not negotiable against a cache that exists to save a walk.
func get_front_row(is_player: bool) -> Array:
	invalidate_creature_cache()
	return _front(is_player)

func get_back_row(is_player: bool) -> Array:
	invalidate_creature_cache()
	return _back(is_player)

func get_hand(is_player: bool) -> Array[TCGCardInstance]:
	return player_hand if is_player else opponent_hand

func get_deck(is_player: bool) -> Array[TCGCardInstance]:
	return player_deck if is_player else opponent_deck

func get_graveyard(is_player: bool) -> Array[TCGCardInstance]:
	return player_graveyard if is_player else opponent_graveyard

# ---------------------------------------------------------------------------
# HP management
# ---------------------------------------------------------------------------

## -1 while both players are alive; otherwise 1 for the player side or 0 for its opponent.
func get_defeated_side() -> int:
	return _defeated_side

func _accepted_hp(is_player: bool, value: int) -> int:
	if not _is_display_board:
		# The first lethal change owns the result, but a committed attack volley keeps
		# resolving so its overkill remains visible in the final board/review.
		if value <= 0 and _defeated_side == -1:
			_defeated_side = int(is_player)
	return value

func get_hp(is_player: bool) -> int:
	return player_hp if is_player else opponent_hp

func get_max_hp(is_player: bool) -> int:
	return player_max_hp if is_player else opponent_max_hp

func set_max_hp(is_player: bool, value: int) -> void:
	if is_player:
		player_max_hp = value
	else:
		opponent_max_hp = value

func set_hp(is_player: bool, value: int) -> void:
	if is_player:
		player_hp = value
	else:
		opponent_hp = value

## Returns unshielded damage, including overkill for the existing combat/stat contract.
## Exhaustion bypasses shield. The first lethal change fixes the defeated side, while any
## already-committed volley may continue driving HP below zero for presentation and review.
func damage_player(is_player: bool, amount: int, bypass_shield: bool = false) -> int:
	if side_is_protected(is_player):
		return 0
	if amount <= 0:
		return 0
	var shield: int = player_shield if is_player else opponent_shield
	var absorbed: int = 0 if bypass_shield else mini(shield, amount)
	var remaining: int = amount - absorbed
	if is_player:
		player_shield -= absorbed
	else:
		opponent_shield -= absorbed
	set_hp(is_player, get_hp(is_player) - remaining)
	return remaining

# ---------------------------------------------------------------------------
# Slot queries
# ---------------------------------------------------------------------------

## Returns indices of occupied slots in the front row.
func get_occupied_front_slots(is_player: bool) -> Array[int]:
	var row: Array = _front(is_player)
	var result: Array[int] = []
	for i: int in range(row.size()):
		if row[i] != null:
			result.append(i)
	return result

## Returns indices of occupied slots in the back row.
func get_occupied_back_slots(is_player: bool) -> Array[int]:
	var row: Array = _back(is_player)
	var result: Array[int] = []
	for i: int in range(row.size()):
		if row[i] != null:
			result.append(i)
	return result

## Returns the first empty slot index in the given row, or -1 if full.
func get_first_empty_slot(is_player: bool, row: Constants.BoardRow) -> int:
	var slots: Array = _front(is_player) if row == Constants.BoardRow.FRONT else _back(is_player)
	for i: int in range(slots.size()):
		if slots[i] == null:
			return i
	return -1

## Chooses a spawn slot using a spacing strategy, returning the slot index or -1 if full.
## prefer_adjacent (FORMATION-style adjacency auras): hug existing allies, ideally
## landing between two so the bonus is maximised. Otherwise spread out — fill every-other
## slot first (avoiding splash-damage clusters) before backfilling the gaps.
func get_spawn_slot(is_player: bool, row: Constants.BoardRow, prefer_adjacent: bool) -> int:
	var slots: Array = _front(is_player) if row == Constants.BoardRow.FRONT else _back(is_player)
	var size: int = slots.size()

	var empty: Array[int] = []
	for i: int in range(size):
		if slots[i] == null:
			empty.append(i)
	if empty.is_empty():
		return -1

	if prefer_adjacent:
		# FORMATION-style: maximise occupied neighbours (prefer sitting between two allies).
		var best_slot: int = -1
		var best_adj: int = -1
		for i: int in empty:
			var adj: int = _count_occupied_neighbors(slots, i)
			if adj > best_adj:
				best_adj = adj
				best_slot = i
		# No allies to hug yet — seed centrally so later formation cards cluster on both sides.
		if best_adj <= 0:
			@warning_ignore("integer_division")
			return _nearest_empty_to(slots, size / 2)
		return best_slot

	# Spaced strategy: every-other slots first (evens, then odds).
	var order: Array[int] = []
	for i: int in range(0, size, 2):
		order.append(i)
	for i: int in range(1, size, 2):
		order.append(i)

	# First pass: only slots with no occupied neighbour (genuine spacing).
	for i: int in order:
		if slots[i] == null and _count_occupied_neighbors(slots, i) == 0:
			return i
	# Second pass: backfill remaining gaps, still in every-other order.
	for i: int in order:
		if slots[i] == null:
			return i
	return -1

## Counts occupied immediate neighbours (slot-1, slot+1) of an index within a row array.
static func _count_occupied_neighbors(slots: Array, index: int) -> int:
	var count: int = 0
	if index > 0 and slots[index - 1] != null:
		count += 1
	if index < slots.size() - 1 and slots[index + 1] != null:
		count += 1
	return count

## Returns the empty slot closest to target (expanding outward), or -1 if none.
static func _nearest_empty_to(slots: Array, target: int) -> int:
	if target >= 0 and target < slots.size() and slots[target] == null:
		return target
	for dist: int in range(1, slots.size()):
		var left: int = target - dist
		if left >= 0 and slots[left] == null:
			return left
		var right: int = target + dist
		if right < slots.size() and slots[right] == null:
			return right
	return -1

# ---------------------------------------------------------------------------
# Creature placement and removal
# ---------------------------------------------------------------------------

## Places a creature in the specified row and slot. Returns true on success.
func place_creature(card: TCGCardInstance, row: Constants.BoardRow, slot: int, is_player: bool) -> bool:
	var slots: Array = _front(is_player) if row == Constants.BoardRow.FRONT else _back(is_player)
	if slot < 0 or slot >= slots.size():
		push_warning("TCGBoardState.place_creature: slot %d out of range for row %d" % [slot, row])
		return false
	if slots[slot] != null:
		push_warning("TCGBoardState.place_creature: slot %d already occupied" % slot)
		return false
	bind_card(card)
	slots[slot] = card
	card.environment_protected = side_is_protected(is_player)
	card.storm_regen_tax = 0
	_sync_board_auras(card, is_player)
	invalidate_creature_cache()
	return true

## Finds and removes a card from any row on either side, setting its slot to null.
func remove_from_board(card: TCGCardInstance) -> void:
	for row: Array in [player_front_row, player_back_row, opponent_front_row, opponent_back_row]:
		for i: int in range(row.size()):
			if row[i] == card:
				row[i] = null
				card.environment_protected = false
				card.storm_regen_tax = 0
				card.clear_board_auras()
				invalidate_creature_cache()
				return

## Registers a side-wide timed Special. When `apply_existing` is true, existing occupants adopt the
## resolver's immediate payload into this board-owned record without applying its numbers twice;
## every later placement receives the exact time left.
func add_board_aura(
	affected_side: bool,
	casting_side: bool,
	source_name: String,
	effects: Array,
	turns: int,
	filter: String = "all",
	apply_existing: bool = false
) -> Dictionary:
	if turns <= 0 or effects.is_empty():
		return {}
	var aura: Dictionary = {
		"id": "board_aura_%d" % _next_board_aura_id,
		"source": source_name,
		"source_kind": EffectSource.SPECIAL,
		"affected_side": affected_side,
		"casting_side": casting_side,
		"effects": effects.duplicate(true),
		"ticks_remaining": turns * 2,
		"filter": filter,
	}
	_next_board_aura_id += 1
	(board_auras[affected_side] as Array).append(aura)
	if apply_existing:
		for creature: TCGCardInstance in get_all_creatures(affected_side):
			if creature.is_alive() and _matches_board_aura_filter(creature, filter) \
					and creature.is_targetable_by(casting_side):
				creature.adopt_board_aura(aura)
	return aura

## One END-phase tick for every board aura. Expiry removes its contribution from every body still
## on that side; bodies already removed were cleaned by remove_from_board().
func tick_board_auras() -> void:
	for side: bool in [true, false]:
		var auras: Array = board_auras[side]
		for i: int in range(auras.size() - 1, -1, -1):
			var aura: Dictionary = auras[i]
			aura["ticks_remaining"] = int(aura.get("ticks_remaining", 0)) - 1
			if int(aura["ticks_remaining"]) <= 0:
				for creature: TCGCardInstance in get_all_creatures(side):
					creature.remove_board_aura(str(aura.get("id", "")))
				auras.remove_at(i)
			else:
				auras[i] = aura
				for creature: TCGCardInstance in get_all_creatures(side):
					creature.set_board_aura_ticks(
						str(aura.get("id", "")), int(aura.get("ticks_remaining", 0)))

func get_board_auras(side: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: Variant in board_auras.get(side, []):
		out.append((raw as Dictionary).duplicate(true))
	return out

func _sync_board_auras(card: TCGCardInstance, side: bool) -> void:
	card.clear_board_auras()
	for raw: Variant in board_auras.get(side, []):
		_apply_board_aura_to(card, raw as Dictionary)

func _apply_board_aura_to(card: TCGCardInstance, aura: Dictionary) -> void:
	if card == null or not card.is_alive() or not _matches_board_aura_filter(card, str(aura.get("filter", "all"))):
		return
	# Whole-side Specials retain their ordinary targeting contract when a body arrives later.
	if not card.is_targetable_by(bool(aura.get("casting_side", true))):
		return
	var persistent_effects: Array = []
	for raw: Variant in aura.get("effects", []):
		var effect: Dictionary = raw as Dictionary
		if str(effect.get("stat", "")) == "damage_over_time":
			# DOT counters tick only at owner upkeep. Floor is intentional: after this side has already
			# taken one upkeep, a creature spawned during that turn inherits only the future pulse(s).
			var pulses: int = floori(float(aura.get("ticks_remaining", 0)) / 2.0)
			if pulses > 0 and (card.get_dodge_chance() <= 0.0 or match_rng.randf() >= card.get_dodge_chance()):
				card.apply_damage_over_time(
					int(effect.get("element", Constants.ElementType.POISON)),
					int(effect.get("amount", 0)), pulses, str(aura.get("source", "")),
					EffectSource.SPECIAL,
					int(effect.get("attack_type", Constants.AttackType.SPELL)))
		else:
			persistent_effects.append(effect.duplicate(true))
	if not persistent_effects.is_empty():
		var creature_aura: Dictionary = aura.duplicate(true)
		creature_aura["effects"] = persistent_effects
		card.apply_board_aura(creature_aura)

static func _matches_board_aura_filter(card: TCGCardInstance, filter: String) -> bool:
	match filter:
		"spell_attackers":
			return card.definition != null and card.definition.attack_ability != null \
				and card.definition.attack_ability.attack_type == Constants.AttackType.SPELL
		"shadow_or_undead":
			return card.definition != null \
				and (card.definition.faction == Constants.GuildFaction.SHADOW_LEGION or card.is_undead())
	return true

## Removes from board and adds to the card's owner's graveyard.
func move_to_graveyard(card: TCGCardInstance) -> void:
	remove_from_board(card)
	if card.owner_is_player:
		player_graveyard.append(card)
	else:
		opponent_graveyard.append(card)

## DISPEL — resets `target` to its spawn conditions and destroys the POTION it was holding.
##
## The four permanent gear slots are NOT touched here (0.6.0). DISPEL's gear destruction now goes
## through `TCGMatchManager.destroy_gear()` like every other wreck in the game, so that one path pays
## OVERSHIELD_ON_GEAR_BREAK, emits `gear_disabled`, records the destroyed-gear stat and writes the log line —
## a DISPEL, a Mass Dispel and the DISABLE_GEAR keyword all destroy gear identically. This used to strip
## and graveyard the four slots itself, which silently bypassed all four of those.
##
## The caller must therefore destroy the permanent gear BEFORE calling this (see the DISPEL arm of
## TCGMatchManager._resolve_attack). The potion stays here because it is not reachable through
## strip_gear at all — expire_consumable is the only path that slot accepts.
##
## Returns the destroyed potion in a one-element array (empty when none), keeping the caller's
## "everything this dispel destroyed" list one concatenation rather than a special case.
##
## Lives here because the two callers — Enchanter Luke's single-target DISPEL in TCGMatchManager and
## the Mages Guild's MASS DISPEL special in SpecialResolver — must do exactly the same thing, and
## this class is the one that owns the graveyard both halves need.
##
## Gear goes to its OWNER's graveyard, not the dispelled creature's side: a piece taken by
## PICKPOCKET had its ownership flipped to the thief at steal time, and destroying it must not hand
## the victim a card back. move_to_graveyard() already routes by `owner_is_player`, so this is
## automatic rather than a special case.
##
## strip_gear() is called for the four hard slots so each piece's stat bonuses are reversed while the
## creature still holds them; the potion leaves through expire_consumable(), the only path that slot
## accepts. dispel_to_spawn_state() then hard-resets the stats, which documents what it does and does
## not touch.
func dispel_creature(target: TCGCardInstance) -> Array[TCGCardInstance]:
	var destroyed: Array[TCGCardInstance] = []
	if target == null:
		return destroyed
	var spent_potion: TCGCardInstance = target.expire_consumable()
	if spent_potion != null:
		move_to_graveyard(spent_potion)
		destroyed.append(spent_potion)
	target.dispel_to_spawn_state()
	return destroyed

## MASS RESET — respawns `target` in place and hands its gear BACK, rather than destroying it.
##
## NO SHIPPED CALLER since 0.6.0: Mass Reset became Mass Dispel and now destroys gear instead of
## returning it, so nothing in the game reaches this any more. Kept because it is a complete,
## correct board operation and the exact counterpart to dispel_creature() below — the pair documents
## the two things "unmake a creature" can mean. Delete it if a second release goes by without a user.
##
## The difference from dispel_creature() is entirely in where the gear goes: a dispel sends all five
## slots to the owner's graveyard, a reset returns them to the owner's HAND so they can be replayed.
## Overflow is the exception — a hand already at MAX_HAND_SIZE has nowhere to put a card, so the
## surplus falls to the graveyard exactly as a recall's does. That matters on a wide board: five
## geared creatures can easily produce more cards than one hand can hold.
##
## Returns {"returned": [names], "discarded": [names]} so the log can tell the two apart.
func reset_creature(target: TCGCardInstance) -> Dictionary:
	var returned: Array[String] = []
	var discarded: Array[String] = []
	if target == null:
		return {"returned": returned, "discarded": discarded}
	for slot: Variant in [target.equipped_weapon, target.equipped_shield_gear,
			target.equipped_armor, target.equipped_amulet, target.equipped_consumable]:
		var gear_card: TCGCardInstance = slot as TCGCardInstance
		if gear_card == null:
			continue
		# The potion leaves through its own path; the four permanent slots through strip_gear.
		if gear_card == target.equipped_consumable:
			if target.expire_consumable() == null:
				continue
		elif not target.strip_gear(gear_card):
			continue
		# Gear goes to whoever OWNS it — PICKPOCKET / Steal may have flipped that mid-match.
		var gear_hand: Array[TCGCardInstance] = get_hand(gear_card.owner_is_player)
		if gear_hand.size() < max_hand_size:
			gear_hand.append(gear_card)
			returned.append(gear_card.definition.card_name)
		else:
			move_to_graveyard(gear_card)
			discarded.append(gear_card.definition.card_name)
	target.respawn_to_spawn_state()
	return {"returned": returned, "discarded": discarded}

## True when `target` is carrying anything a DISPEL would actually take off it. Used to decide
## whether the dispel is worth announcing (and, for the single-target version, worth paying for).
static func has_dispellable_state(target: TCGCardInstance) -> bool:
	if target == null:
		return false
	return target.equipped_weapon != null or target.equipped_shield_gear != null \
		or target.equipped_armor != null or target.equipped_amulet != null \
		or target.equipped_consumable != null \
		or not target.buffs.is_empty() or target.dodge_buff_active or target.damage_resist_buff_active \
		or target.is_stunned or target.is_frozen \
		or target.lure_element_override >= 0 \
		or target.bonus_attack != 0 or target.bonus_shield != 0 \
		or target.overheal != 0 or target.overshield != 0

## Returns {row: Constants.BoardRow, slot: int, is_player: bool} or empty dict if not found.
func find_card_position(card: TCGCardInstance) -> Dictionary:
	for is_player: bool in [true, false]:
		var front: Array = _front(is_player)
		for i: int in range(front.size()):
			if front[i] == card:
				return {"row": Constants.BoardRow.FRONT, "slot": i, "is_player": is_player}
		var back: Array = _back(is_player)
		for i: int in range(back.size()):
			if back[i] == card:
				return {"row": Constants.BoardRow.BACK, "slot": i, "is_player": is_player}
	return {}

## Returns the alive creatures directly adjacent (slot-1, slot+1) to the given card in the same row.
## Adjacent means same side, same row, one slot to the left or right. Returns up to 2 entries.
func get_adjacent_creatures(card: TCGCardInstance) -> Array[TCGCardInstance]:
	var pos: Dictionary = find_card_position(card)
	if pos.is_empty():
		return []
	var row: Array = _front(pos["is_player"]) if pos["row"] == Constants.BoardRow.FRONT else _back(pos["is_player"])
	var result: Array[TCGCardInstance] = []
	for offset: int in [-1, 1]:
		var adj_slot: int = pos["slot"] + offset
		if adj_slot < 0 or adj_slot >= row.size():
			continue
		var adj: TCGCardInstance = row[adj_slot] as TCGCardInstance
		if adj != null and adj.is_alive():
			result.append(adj)
	return result

# ---------------------------------------------------------------------------
# Targeting
# ---------------------------------------------------------------------------

## Whether a creature currently screens `defending_player` from direct face attacks.
##
## A creature must be targetable by the opposing side to screen its player: hiding behind
## UNTARGETABLE, stealth, or another protection cannot also make the identity square unreachable.
## Row position still matters for targetable bodies: every living FRONT-row creature blocks, while
## a BACK-row creature only joins the defense once AWAKE. Standard spawning creatures are protected
## and therefore do not screen either row; custom class settings may expose them.
func has_face_blocker(defending_player: bool) -> bool:
	if side_is_protected(defending_player):
		return true
	for card: Variant in _front(defending_player):
		var creature: TCGCardInstance = card as TCGCardInstance
		if creature != null and creature.is_alive() \
				and creature.can_be_targeted_by(not defending_player):
			return true
	for card: Variant in _back(defending_player):
		var creature: TCGCardInstance = card as TCGCardInstance
		if creature != null and creature.is_alive() \
				and creature.creature_state == Constants.CreatureState.AWAKE \
				and creature.can_be_targeted_by(not defending_player):
			return true
	return false

## Returns valid attack targets for the given attacker.
## Back-rank access follows attacker-to-target line of sight; DIRECT bypasses cover.
## DIRECT attackers can target any creature on the field (bypasses front-row-first rule).
## PORTAL creatures, spawn-protected creatures, UNTARGETABLE creatures, and
## STEALTH_100 (first turn) creatures are invisible to targeting (see can_be_targeted()).
## TAUNT creatures must be targeted first if present.
## Board awareness (UNTARGETABLE_UNTIL_LAST etc.) is refreshed here so game logic and AI see correct state.
func get_valid_targets(attacker: TCGCardInstance, is_player_attacking: bool) -> Array[TCGCardInstance]:
	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(attacker):
		var commands: Array[TCGCardInstance] = []
		if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").can_command(attacker, self): commands.append(attacker)
		return commands
	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_adjacent_heal(attacker):
		return preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").adjacent_heal_targets(attacker, self)
	return get_ordinary_attack_targets(attacker, is_player_attacking)


## Enemy creature targets for a normal attack, before authored friendly-action overrides.
func get_ordinary_attack_targets(attacker: TCGCardInstance, is_player_attacking: bool, chosen_stance: int = -1) -> Array[TCGCardInstance]:
	var defending_player: bool = not is_player_attacking

	# Refresh board awareness for all defending creatures so UNTARGETABLE_UNTIL_LAST and similar
	# keyword checks in can_be_targeted() reflect the current board state, even when
	# the UI board controller hasn't had a chance to push an update (e.g. AI targeting).
	for card: TCGCardInstance in _creatures_for(defending_player):
		card.update_board_awareness(self, defending_player)

	var prior_stance: int = attacker.stance
	if chosen_stance >= 0: attacker.stance = chosen_stance
	var has_direct: bool = attacker.has_keyword(&"DIRECT")
	attacker.stance = prior_stance

	# TAUNT_ON_HIT — a transfixed attacker must spend its attack on the creature that mesmerized it.
	# Checked FIRST, ahead of both the front-row rule and DIRECT: the lock is on this one attacker
	# rather than on the board, so it overrides the row ordering and DIRECT's freedom to reach past
	# it alike. It is also re-validated here rather than trusted — the mesmerizer may have died,
	# been recalled to hand or gone untargetable since the hit that set it, and any of those breaks
	# the spell.
	if attacker.mesmerized_by != null:
		var mesmerizer: TCGCardInstance = attacker.mesmerized_by
		if mesmerizer.is_alive() and _can_attacker_target(attacker, mesmerizer) \
				and _creatures_for(defending_player).has(mesmerizer) \
				and (has_direct or preload("res://icons_tcg/scripts/effects/area_geometry.gd").has_line_of_sight(self, attacker, mesmerizer)):
			var transfixed: Array[TCGCardInstance] = [mesmerizer]
			return transfixed
		attacker.mesmerized_by = null


	var front: Array = _front(defending_player)
	var back: Array = _back(defending_player)

	var front_targets: Array[TCGCardInstance] = []
	for card in front:
		if card != null and _can_attacker_target(attacker, card):
			front_targets.append(card)

	var back_targets: Array[TCGCardInstance] = []
	for card in back:
		if card != null and _can_attacker_target(attacker, card) and (has_direct or preload("res://icons_tcg/scripts/effects/area_geometry.gd").has_line_of_sight(self, attacker, card)):
			back_targets.append(card)

	# DIRECT keyword bypasses the front-row-first rule — the attacker may target any
	# creature on the field. TAUNT still intercepts first.
	#
	# TAUNT here is the BOARD-WIDE screen ("Hold the Line": every enemy must come through this
	# creature). The per-attacker fixation the Flowdancers and the Sirens apply is TAUNT_ON_HIT, a
	# separate keyword handled above — the two shared this one before, which made a Flowdancer that
	# had hit nothing still wall off the whole board.
	if has_direct:
		var all_targets: Array[TCGCardInstance] = []
		all_targets.append_array(front_targets)
		all_targets.append_array(back_targets)
		var taunt_targets: Array[TCGCardInstance] = all_targets.filter(func(c: TCGCardInstance) -> bool: return c.has_keyword(&"TAUNT"))
		if not taunt_targets.is_empty():
			return taunt_targets
		# No TAUNT blockers — DIRECT can hit any targetable creature.
		# An empty target array does not itself authorize face damage: callers pair it with the
		# row-aware has_face_blocker() query. A protected creature cannot also screen the identity.
		return all_targets

	var visible: Array[TCGCardInstance] = front_targets + back_targets
	var taunts: Array[TCGCardInstance] = visible.filter(func(c: TCGCardInstance) -> bool: return c.has_keyword(&"TAUNT"))
	return taunts if not taunts.is_empty() else visible



## Attacker-specific target restrictions belong here, beside front-rank and DIRECT resolution, so
## the AI, player highlights, hover previews and authoritative attack request all receive the same
## legal set. Beast Whisperer is damage mitigation now, not a targeting restriction, and therefore
## belongs in DamagePipeline rather than here.
static func _can_attacker_target(attacker: TCGCardInstance, target: TCGCardInstance) -> bool:
	if target == null or not target.can_be_targeted():
		return false
	return true

# ---------------------------------------------------------------------------
# Aggregate queries
# ---------------------------------------------------------------------------

## Returns all non-null creatures on a side, both rows.
## True when something has changed that could alter an aura since the last refresh_all_auras().
## Starts true so the first refresh always runs. See mark_auras_dirty().
var _auras_dirty: bool = true

## Whether refresh_all_auras() also recomputes projected_upkeep_heal. That value is display-only
## (the HP bar's regeneration dashes) but costs an adjacency scan plus a full-side MENDING walk
## per creature per refresh, so headless callers that never draw a HP bar clear this. Leave it on
## anywhere a CardSlot can see the board.
var compute_display_projections: bool = true

## Cached occupant lists, one per side, rebuilt lazily by _creatures_for().
##
## get_all_creatures() is called ~107 places, several of them per swing (get_valid_targets, and
## _cleanup_dead_creatures walks BOTH sides after every single swing), and each call used to walk
## all FRONT+BACK slots doing null checks and typed appends. The list only changes when a creature
## enters or leaves a slot, which is rare next to how often it is read.
##
## The cache is the CONTENTS only — get_all_creatures() still returns a private duplicate, because
## callers mutate what they are handed (AIPlayScorer builds its candidate list as
## `get_all_creatures(enemy)` then append_array(own side), and CardBattleController does the same),
## and handing those a shared array would append one side's board onto the other inside the cache.
## A bulk duplicate of a handful of entries is cheaper than re-walking every slot.
var _creatures_player: Array[TCGCardInstance] = []
var _creatures_opponent: Array[TCGCardInstance] = []
var _creatures_player_valid: bool = false
var _creatures_opponent_valid: bool = false


## Drops both cached occupant lists. Called at every point a creature enters, leaves or changes
## slot, and defensively whenever a live row reference is handed out (see get_front_row()).
func invalidate_creature_cache() -> void:
	_creatures_player_valid = false
	_creatures_opponent_valid = false


## The SHARED cached occupant list for a side — internal callers only, never handed outward.
func _creatures_for(is_player: bool) -> Array[TCGCardInstance]:
	if is_player:
		if not _creatures_player_valid:
			_creatures_player = _build_creature_list(true)
			_creatures_player_valid = true
		return _creatures_player
	if not _creatures_opponent_valid:
		_creatures_opponent = _build_creature_list(false)
		_creatures_opponent_valid = true
	return _creatures_opponent


## Walks both rows front-first, left to right — the iteration order every caller has always seen.
func _build_creature_list(is_player: bool) -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for card in _front(is_player):
		if card != null:
			result.append(card)
	for card in _back(is_player):
		if card != null:
			result.append(card)
	return result


## Flags the aura caches as stale. Cheap — the actual recompute is deferred to the next
## refresh_all_auras(), which is called at the points that READ effective stats.
##
## Callers mark rather than recompute because the recompute is O(creatures²) — every creature
## re-walks the board — and the naive "refresh before every attack" version cost 123 ms/match
## against a 20 ms baseline, a 6x regression. Marking is a single bool write; the recompute then
## happens at most once per genuine change instead of once per attack.
func mark_auras_dirty() -> void:
	_auras_dirty = true

## Recompute both sides' aura bonuses and reconcile current shields after board, gear or stance changes.
## This is engine state shared by live and headless matches. Dirty tracking avoids repeated work;
## force=true refreshes display boards reconstructed from snapshots.

func refresh_all_auras(force: bool = false) -> void:
	if not _auras_dirty and not force:
		return
	_auras_dirty = false
	for is_player: bool in [true, false]:
		# One side-wide broadcast walk per side, applied per receiver — not one walk per receiver.
		var pre: Dictionary = AuraCalculator.compute_broadcasts(self, is_player)
		for creature: TCGCardInstance in _creatures_for(is_player):
			var old_effective: int = creature.get_effective_shield()
			creature.update_aura_bonuses(self, is_player, pre)
			creature.update_board_awareness(self, is_player)
			# Board-derived and display-only, cached here for the same reason the aura bonuses are:
			# the HP bar's regeneration dashes need a number that depends on the whole side (a
			# MENDING singer, a busking neighbour), and a CardSlot only ever sees one instance.
			if compute_display_projections:
				creature.projected_upkeep_heal = TCGUpkeepResolver.project_upkeep_heal(
					self, is_player, creature)
				var shield_rate: float = defense_shield_regen_rate \
					if creature.stance == Constants.Stance.DEFENSE else attack_shield_regen_rate
				creature.project_shield_upkeep(
					TCGMatchRules.shield_regen_at_rate(creature.get_effective_shield(), shield_rate))
			var new_effective: int = creature.get_effective_shield()
			if new_effective > old_effective:
				creature.current_shield += (new_effective - old_effective)
			elif new_effective < old_effective:
				# Cap includes the OVERSHIELD_ON_DEATH overshield: losing an aura must claw back the armour
				# that aura granted, never the bone armour only damage is allowed to remove.
				creature.current_shield = mini(creature.current_shield, new_effective + creature.overshield)


## Returns a PRIVATE list of the non-null creatures on a side, front row first then back, each row
## left to right. The copy is deliberate: callers append to what they get back.
func get_all_creatures(is_player: bool) -> Array[TCGCardInstance]:
	return _creatures_for(is_player).duplicate()

## Returns a Vector3i counting [Living, Undead, Mech] on the given side's board.
func get_board_type_vector(is_player: bool) -> Vector3i:
	var vec: Vector3i = Vector3i.ZERO
	for card: TCGCardInstance in _creatures_for(is_player):
		match card.definition.living_type:
			Constants.LivingType.LIVING:
				vec.x += 1
			Constants.LivingType.UNDEAD:
				vec.y += 1
			Constants.LivingType.MECH:
				vec.z += 1
	return vec

## Returns the count of non-null creatures on a side's board.
func get_creature_count(is_player: bool) -> int:
	return _creatures_for(is_player).size()

# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

## Draws into the hand up to its cap, discarding overflow to the owner's graveyard.
## An empty deck or a draw that runs dry deals five HP damage once
## per attempt, bypassing shield. A full hand cannot prevent exhaustion of an already empty deck.
## Taking the last available card is successful; the next failed attempt causes exhaustion.
## Opening deals use apply_deckout=false. A request for zero cards is a no-op.
## Returns {cards_drawn: Array[TCGCardInstance], deckout_damage_taken: int}.
func draw_cards(is_player: bool, count: int, apply_deckout: bool = true) -> Dictionary:
	var drawn: Array[TCGCardInstance] = []
	if count <= 0 or _defeated_side != -1:
		return {"cards_drawn": drawn, "deckout_damage_taken": 0}
	var deck: Array[TCGCardInstance] = get_deck(is_player)
	var hand: Array[TCGCardInstance] = get_hand(is_player)
	var exhausted: bool = deck.is_empty()
	if not apply_deckout:
		count = mini(count, maxi(max_hand_size - hand.size(), 0))
	for i: int in range(count):
		if deck.is_empty():
			exhausted = true
			break
		var card: TCGCardInstance = deck.pop_back()
		clear_deck_reveal(is_player)
		bind_card(card)
		if hand.size() < max_hand_size:
			hand.append(card)
			drawn.append(card)
		else:
			move_to_graveyard(card)
	var fatigue: int = 0
	if apply_deckout and exhausted:
		fatigue = damage_player(is_player, Constants.DECKOUT_DAMAGE, true)
	return {"cards_drawn": drawn, "deckout_damage_taken": fatigue}

## Puts `card` into `is_player`'s hand, or into its owner's graveyard when that hand is already at
## Constants.MAX_HAND_SIZE. Returns true when it landed in hand.
##
## Every path that puts a card into a hand OUTSIDE the draw step goes through here: LOOT (up to four
## pieces of gear off a single kill), PICKPOCKET, and the Steal special (up to three). Each of those
## appended unconditionally, so a full hand quietly grew past seven — and once over the cap it
## STAYED there, because the turn's refill asks for `MAX_HAND_SIZE - hand.size()`, reads a negative,
## and draws nothing to bring it back down.
##
## Overflow is DISCARDED rather than refused because by the time these callers reach here the gear
## has already been stripped off its wearer and has nowhere to go back to. Recall already had
## exactly this rule for the gear it could not fit; this generalises it.
func add_to_hand(card: TCGCardInstance, is_player: bool) -> bool:
	if card == null:
		return false
	bind_card(card)
	var hand: Array[TCGCardInstance] = get_hand(is_player)
	if hand.size() >= max_hand_size:
		move_to_graveyard(card)
		return false
	hand.append(card)
	return true

# ---------------------------------------------------------------------------
# Legacy / compatibility accessors
# ---------------------------------------------------------------------------

## Returns total attack power on a side's board.
func get_total_board_attack(is_player: bool) -> int:
	var total: int = 0
	for card: TCGCardInstance in _creatures_for(is_player):
		total += card.get_effective_attack()
	return total

## Returns total HP on a side's board.
func get_total_board_hp(is_player: bool) -> int:
	var total: int = 0
	for card: TCGCardInstance in _creatures_for(is_player):
		total += card.current_hp
	return total

## Returns creature count on a side's board (alias for get_creature_count).
func get_board_count(is_player: bool) -> int:
	return get_creature_count(is_player)

## Transfers control of a card: removes from current side's row, places on new side.
func transfer_control(card: TCGCardInstance) -> void:
	var pos: Dictionary = find_card_position(card)
	if pos.is_empty():
		return
	# Remove from current position
	var current_row: Array = _front(pos["is_player"]) if pos["row"] == Constants.BoardRow.FRONT else _back(pos["is_player"])
	current_row[pos["slot"]] = null
	# The slot is nulled directly here rather than through remove_from_board(), so the cache drop
	# has to be explicit. place_creature() below invalidates again, which is harmless.
	invalidate_creature_cache()
	# Flip controller
	card.controller_is_player = not card.controller_is_player
	# Place on new side — try same row type first
	var new_is_player: bool = card.controller_is_player
	var target_row: Constants.BoardRow = pos["row"]
	var new_slot: int = get_first_empty_slot(new_is_player, target_row)
	if new_slot < 0:
		# Try other row
		var alt_row: Constants.BoardRow = Constants.BoardRow.BACK if target_row == Constants.BoardRow.FRONT else Constants.BoardRow.FRONT
		new_slot = get_first_empty_slot(new_is_player, alt_row)
		if new_slot >= 0:
			target_row = alt_row
	if new_slot >= 0:
		place_creature(card, target_row, new_slot, new_is_player)

# ---------------------------------------------------------------------------
# Total element stacks on a side (for AI awareness)
# ---------------------------------------------------------------------------

## Returns the sum of all element stacks on creatures of a side.
func get_total_element_stacks(is_player: bool) -> Dictionary:
	var totals: Dictionary = {}
	for card: TCGCardInstance in _creatures_for(is_player):
		for element: Constants.ElementType in card.element_stacks:
			totals[element] = totals.get(element, 0) + card.element_stacks[element]
	return totals

# ---------------------------------------------------------------------------
# LAN multiplayer — per-recipient snapshot serialization
# ---------------------------------------------------------------------------

## Host: builds the `side_dict` (see net_match_bridge.gd SNAPSHOT SCHEMA) for one side of the
## board, from the perspective of a single recipient. `reveal_hand` is true only for the side the
## recipient owns (a PLAYER sees their own hand; the opponent's hand and spectators' views always
## hide hand cards, sending only the face-down count). `id_provider` is a Callable taking a
## TCGCardInstance and returning its stable per-match net id (the host assigns these).
func build_side_view(is_player: bool, reveal_hand: bool, id_provider: Callable) -> Dictionary:
	var front_views: Array = []
	for card: Variant in _front(is_player):
		front_views.append(_card_view_or_null(card as TCGCardInstance, id_provider))
	var back_views: Array = []
	for card: Variant in _back(is_player):
		back_views.append(_card_view_or_null(card as TCGCardInstance, id_provider))
	var graveyard_views: Array = []
	for card: TCGCardInstance in get_graveyard(is_player):
		# Grave Robbing and Necromancy can select exact cards from either graveyard on a LAN guest.
		# Grave cards therefore need the same stable match id as hand/board cards rather than the old
		# display-only zero placeholder.
		graveyard_views.append(card.to_net_view(int(id_provider.call(card))))
	var hand_views: Array = []
	if reveal_hand:
		for card: TCGCardInstance in get_hand(is_player):
			var view: Dictionary = card.to_net_view(int(id_provider.call(card)))
			view["spawn_cost"] = spawn_cost_for(card, is_player)
			hand_views.append(view)
	var revealed: TCGCardInstance = get_revealed_enemy_deck_top(is_player) if reveal_hand else null
	return {
		"environment": environment_view(is_player),
		"hp": get_hp(is_player),
		"shield": player_shield if is_player else opponent_shield,
		"deck_count": get_deck(is_player).size(),
		"front": front_views,
		"back": back_views,
		"graveyard": graveyard_views,
		"hand": hand_views,
		"hand_count": get_hand(is_player).size(),
		"revealed_enemy_top": revealed.to_net_view(0) if revealed != null else null,
	}

func _card_view_or_null(card: TCGCardInstance, id_provider: Callable) -> Variant:
	if card == null:
		return null
	return card.to_net_view(int(id_provider.call(card)))

## Viewer: populates one side of THIS (display-only) board from a received `side_dict`. Rows are
## rebuilt as display-only instances (see TCGCardInstance.from_net_view); the deck is padded to
## its reported size purely so the deck-count square reads correctly. The hand is NOT applied here
## (it is a separate UI strip on the viewer, not part of the board render).
func apply_display_side(is_player: bool, side: Dictionary) -> void:
	_is_display_board = true
	var environment: Variant = side.get("environment", {})
	if environment is Dictionary:
		environments[is_player] = environment.duplicate(true)
		if not (environments[is_player] as Dictionary).is_empty():
			environments[is_player]["caster_side"] = is_player if bool(environment.get("caster_on_side", false)) else not is_player
			environments[is_player].erase("caster_on_side")
	var revealed: Variant = side.get("revealed_enemy_top")
	_revealed_enemy_top[is_player] = TCGCardInstance.from_net_view(revealed, not is_player) \
		if revealed is Dictionary else null
	set_hp(is_player, int(side.get("hp", Constants.PLAYER_MAX_HP)))
	if is_player:
		player_shield = int(side.get("shield", 0))
	else:
		opponent_shield = int(side.get("shield", 0))

	_fill_display_row(_front(is_player), side.get("front", []), is_player)
	_fill_display_row(_back(is_player), side.get("back", []), is_player)

	var graveyard: Array[TCGCardInstance] = get_graveyard(is_player)
	graveyard.clear()
	for gv: Variant in side.get("graveyard", []):
		var ginst: TCGCardInstance = TCGCardInstance.from_net_view(gv as Dictionary, is_player)
		if ginst != null:
			graveyard.append(ginst)

	# Pad the deck array to the reported count so DeckSquare.update_count() reads correctly.
	var deck: Array[TCGCardInstance] = get_deck(is_player)
	deck.clear()
	var deck_count: int = int(side.get("deck_count", 0))
	for i: int in range(deck_count):
		deck.append(null)

func _fill_display_row(row: Array, views: Array, is_player: bool) -> void:
	for i: int in range(row.size()):
		if i < views.size() and views[i] != null:
			row[i] = TCGCardInstance.from_net_view(views[i] as Dictionary, is_player)
		else:
			row[i] = null
	# The viewer rebuilds whole rows from a snapshot, so every occupant can change at once.
	invalidate_creature_cache()

# Each side's mutually exclusive environment. Stat auras are an independent system.
var environments: Dictionary = {true: {}, false: {}}
## Shared with the owning manager so pure AI queries see pending resource denial.
var pending_sp_penalty: Dictionary = {true: 0, false: 0}

func side_is_protected(side: bool) -> bool:
	return str((environments.get(side, {}) as Dictionary).get("id", "")) == "mg_special_arcane_barrier"

func set_environment(side: bool, effect: Dictionary, hostile: bool = false) -> bool:
	if hostile and side_is_protected(side):
		return false
	environments[side] = effect.duplicate(true)
	refresh_environment_protection()
	return true

func refresh_environment_protection() -> void:
	for side: bool in [true, false]:
		for creature: TCGCardInstance in get_all_creatures(side):
			creature.environment_protected = side_is_protected(side)

func finish_environment_upkeep(side: bool) -> void:
	var effect: Dictionary = environments.get(side, {})
	if effect.is_empty():
		return
	effect["turns_remaining"] = int(effect["turns_remaining"]) - 1
	if int(effect["turns_remaining"]) <= 0:
		environments[side] = {}
	refresh_environment_protection()

func environment_view(side: bool) -> Dictionary:
	var effect: Dictionary = (environments.get(side, {}) as Dictionary).duplicate(true)
	if not effect.is_empty():
		effect["caster_on_side"] = bool(effect.get("caster_side", side)) == side
		effect.erase("caster_side")
	return effect
