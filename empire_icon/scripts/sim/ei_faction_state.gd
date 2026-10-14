## EIFactionState — everything that belongs to one side in a match: its economy, civ-tier/tech
## progression, god abilities, card pools (villagers/fighters/heroes/gear/specials filtered to the
## guild), hero deck, and the high-level actions (spawn villager, recruit fighter, research a tech
## node, purchase a level-up, summon a hero). Unit/building membership lives on EIWorld; this class
## owns decisions and resources, not the scene nodes.
class_name EIFactionState
extends RefCounted

signal hero_summoned(card: CardDefinition)

var faction: int = 0
var is_player: bool = false
var world = null  # EIWorld
var hq = null     # EIBuilding command center

var economy: EIEconomy = null
var civ: EICivProgression = null
var god: EIGodAbilities = null

## Pools, all filtered to this guild + S25.
var _units_by_rarity: Dictionary = {}  # rarity → Array[CardDefinition] (ICON/MINION)
var _gear_cards: Array = []
var _special_cards: Array = []
## Hero Icon cards (rare/exotic), in summon order.
var _hero_deck: Array = []
var _heroes_summoned: int = 0

## Population-cap bonus already granted by completed POP_CAP research (so the delta is applied once).
var _research_pop_bonus: int = 0

## Cached faction-wide research aggregates (recomputed on every research completion in
## reapply_research_all → _recompute_research_aggregates, so the per-frame consumers below read a
## cached value instead of re-scanning the whole tree each tick):
##   _deposit_bonus   — +N added to every deposited resource stack (Efficient Processing).
##   _farm_food_bonus — flat food added to each farm harvest cycle (Scarecrows/Fertilizer/Root Cellar).
##   _farm_cycle_mult — multiplier on the farm harvest interval (Guild Planting ×0.8 = a faster cycle).
##   _aura_move_bonus — move-speed fraction a friendly camp/CC aura grants units inside it (Roads).
##   _aura_carry_mult — carry-capacity multiplier a friendly camp/CC aura grants units inside it (Carts).
## The two TIERED upgrades (farm food, aura move) take the MAX completed magnitude — the higher tier
## REPLACES the lower (e.g. Root Cellar's +60 supersedes Fertilizer's +30), matching the design's
## escalating per-level numbers rather than summing them.
var _deposit_bonus: int = 0
var _farm_food_bonus: int = 0
var _farm_cycle_mult: float = 1.0
var _aura_move_bonus: float = 0.0
var _aura_carry_mult: float = 1.0


func _init() -> void:
	economy = EIEconomy.new()
	civ = EICivProgression.new()
	god = EIGodAbilities.new()


## Build guild pools. Player heroes come from a validated owned roster; AI keeps its guild defaults.
func configure(faction_id: int, player_owned: bool, hero_deck: Array) -> void:
	faction = faction_id
	is_player = player_owned
	_classify_cards()
	_hero_deck = _resolve_hero_deck(hero_deck)
	# God abilities are research-gated (start locked, researched at the command center) when the faction
	# authored god-unlock research; otherwise they fall back to the legacy per-civ-tier reveal.
	god.init_from_specials(faction, _special_cards, _has_god_unlock_research())


func _classify_cards() -> void:
	_units_by_rarity.clear()
	_gear_cards.clear()
	_special_cards.clear()
	var all: Array = CardDatabase.query([Constants.Season.S25], [], &"")
	for card in all:
		if card == null or card.faction != faction:
			continue
		match card.card_class:
			Constants.CardClass.GEAR:
				_gear_cards.append(card)
			Constants.CardClass.SPECIAL:
				_special_cards.append(card)
			Constants.CardClass.ICON, Constants.CardClass.MINION:
				if not _units_by_rarity.has(card.rarity):
					_units_by_rarity[card.rarity] = []
				_units_by_rarity[card.rarity].append(card)
	# Order specials by rarity so the COMMON-tier abilities unlock first.
	_special_cards.sort_custom(func(a, b): return a.rarity < b.rarity)


func _resolve_hero_deck(requested: Array) -> Array:
	var out: Array = []
	for card in requested:
		if card != null and card.faction == faction and card.card_class == Constants.CardClass.ICON and (card.rarity == Constants.Rarity.RARE or card.rarity == Constants.Rarity.EXOTIC) and card not in out and out.size() < EmpireIconSaveManager.HERO_DECK_SIZE:
			out.append(card)
	if is_player:
		return out
	# Preserve AI auto-fill from the guild pool.
	var pool: Array = []
	pool.append_array(_units_by_rarity.get(Constants.Rarity.RARE, []))
	pool.append_array(_units_by_rarity.get(Constants.Rarity.EXOTIC, []))
	for card in pool:
		if out.size() >= EmpireIconSaveManager.HERO_DECK_SIZE:
			break
		if card not in out:
			out.append(card)
	return out


# ---------------------------------------------------------------------------
# Card selection helpers
# ---------------------------------------------------------------------------

func villager_card() -> CardDefinition:
	var commons: Array = _units_by_rarity.get(Constants.Rarity.COMMON, [])
	if not commons.is_empty():
		return commons[0]
	return _synth_villager()


func fighter_card() -> CardDefinition:
	var odds: Array = _units_by_rarity.get(Constants.Rarity.ODD, [])
	if not odds.is_empty():
		return odds[_heroes_summoned % odds.size()]
	# Fall back to any unit card.
	for rarity in [Constants.Rarity.RARE, Constants.Rarity.COMMON]:
		var arr: Array = _units_by_rarity.get(rarity, [])
		if not arr.is_empty():
			return arr[0]
	return _synth_villager()


## Synthesize a generic common villager when the guild has no COMMON card authored.
func _synth_villager() -> CardDefinition:
	var c := CardDefinition.new()
	c.id = StringName("ei_villager_%d" % faction)
	c.card_name = "Villager"
	c.season = Constants.Season.S25
	c.rarity = Constants.Rarity.COMMON
	c.card_class = Constants.CardClass.MINION
	c.faction = faction
	c.hp = 25
	c.attack = 2
	c.defense = 0
	c.speed = 3
	return c


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

## Spawn a villager FROM a specific command center (the one whose popup was used), so a second command
## center spawns its own villagers instead of routing them to the first/default HQ. `cc` defaults to the
## default HQ (the bottom-bar / AI path). The villager queues — and is produced — at `cc`.
func try_spawn_villager(cc = null) -> bool:
	var center = cc if cc != null and is_instance_valid(cc) else hq
	if center == null or not is_instance_valid(center) or not center.is_command_center():
		return false
	# One timed task per building: the DEFAULT HQ also hosts research + the civ level-up, so it can't
	# spawn while one of those owns its single progress bar. A non-default command center only produces
	# villagers, so it is never blocked by faction-wide research/leveling.
	if center == hq and (civ.is_researching() or civ.leveling):
		return false
	var cost: int = EILibrary.pop_cost_for(Constants.Rarity.COMMON)
	if not economy.has_pop_room(cost) or not economy.spend(EILibrary.VILLAGER_COST):
		return false
	economy.add_pop_used(cost)
	center.enqueue(villager_card(), EILibrary.VILLAGER_BUILD_TIME, cost)
	return true


## The barracks roster: up to three of the guild's Odd minions (level-gated at the barracks).
func barracks_units() -> Array:
	var odds: Array = _units_by_rarity.get(Constants.Rarity.ODD, [])
	return odds.slice(0, mini(odds.size(), 3))


## Summon a specific Odd minion at a barracks (replaces command-center recruiting). The caller
## (barracks popup / AI) is responsible for the level gate; cost + pop are charged here.
func try_summon_fighter(card: CardDefinition, barracks) -> bool:
	if card == null or barracks == null or not is_instance_valid(barracks):
		return false
	# can_produce() blocks summoning while the barracks is mid level-up (one progress bar at a time).
	if not barracks.is_barracks() or not barracks.can_produce():
		return false
	var cost: int = EILibrary.pop_cost_for(Constants.Rarity.ODD)
	if not economy.has_pop_room(cost) or not economy.spend(EILibrary.FIGHTER_COST):
		return false
	economy.add_pop_used(cost)
	barracks.enqueue(card, EILibrary.FIGHTER_BUILD_TIME, cost)
	return true


## Summon a water unit (ship) at a dock. Cost + population are charged here; the caller (dock popup /
## AI) supplies the ship def + dock. Returns true on success.
func try_spawn_ship(sdef: EIShipDef, dock) -> bool:
	if sdef == null or dock == null or not is_instance_valid(dock):
		return false
	# can_produce() blocks summoning while the dock is mid level-up (one progress bar at a time).
	if not dock.is_dock() or not dock.can_produce():
		return false
	# The dock gates its three ships by level — a level-1 dock builds only the light boat.
	if dock.level < EILibrary.ship_unlock_level(sdef.id):
		return false
	if not economy.has_pop_room(sdef.pop_cost) or not economy.spend(sdef.cost):
		return false
	economy.add_pop_used(sdef.pop_cost)
	dock.enqueue_ship(sdef, sdef.build_time, sdef.pop_cost)
	return true


## Pay for and BEGIN a building level-up (any building, capped at the civ level). The level rises
## when the building's timer completes. Returns true if the upgrade started.
func try_upgrade_building(building) -> bool:
	if building == null or not is_instance_valid(building) or not building.can_upgrade():
		return false
	if not economy.spend(building.upgrade_cost()):
		return false
	return building.start_upgrade()


## Pay for and BEGIN a camp → command-center conversion (a max-level camp upgrades into a command center
## over 60 s; see EIBuilding.start_cc_conversion / EIWorld.convert_camp_to_command_center). Returns true
## if the conversion started.
func try_convert_camp_to_cc(camp) -> bool:
	if camp == null or not is_instance_valid(camp) or not camp.can_convert_to_cc():
		return false
	if not economy.spend(EILibrary.CAMP_TO_CC_COST):
		return false
	return camp.start_cc_conversion()


## Research the next available research item (used by a building's queued-research task firing when
## production ends, and by the bottom-bar / command-center Research buttons). Returns true if it started.
func try_research_next() -> bool:
	return try_research_item(next_research_item())


## Begin researching a specific authored research item. Enforces availability (building owned at level),
## the one-task-at-a-time rule, and pays its cost. Returns true if research started.
func try_research_item(item: EIResearchItem) -> bool:
	if item == null or civ.is_researching() or civ.is_researched(item.id):
		return false
	if not _owns_subject_at_level(item):
		return false
	if not prerequisites_met(item):
		return false
	# The command center can't research while it is spawning a villager (one progress bar at a time).
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		return false
	if not economy.spend(item.effective_cost()):
		return false
	return civ.start_research(item)


# ---------------------------------------------------------------------------
# Research tree (the canonical per-building/per-level tech tree)
# ---------------------------------------------------------------------------

## Research items this faction can research RIGHT NOW: not yet researched, their building is owned at
## (or above) the required level, AND every prerequisite item has been researched. Sorted by building
## level so lower-tier nodes surface first.
func available_research_items() -> Array:
	var out: Array = []
	for it in EILibrary.faction_research_items(faction):
		if it == null or civ.is_researched(it.id):
			continue
		if _owns_subject_at_level(it) and prerequisites_met(it):
			out.append(it)
	out.sort_custom(func(a, b): return a.building_level < b.building_level)
	return out


## True when every prerequisite of `item` (the authored dependency tree — ids of same-building, lower-
## level research items) has been researched. Empty / null prerequisites are trivially met. A dangling
## prerequisite id (referencing a deleted item) can never be satisfied, so the item simply stays locked
## and out of `available_research_items` — it cannot deadlock the level-up gate, only sit unreachable.
func prerequisites_met(item: EIResearchItem) -> bool:
	if item == null or item.prerequisites.is_empty():
		return true
	for pre_id in item.prerequisites:
		if not civ.is_researched(pre_id):
			return false
	return true


func next_research_item() -> EIResearchItem:
	var avail: Array = available_research_items()
	return avail[0] if not avail.is_empty() else null


## True if the faction owns the research item's SUBJECT at (or above) its required level — a finished
## building at that building level, OR a living unit of that card at that unit level (units reach higher
## levels by earning XP, so a level-2+ unit research only unlocks once a unit has levelled that far).
func _owns_subject_at_level(item: EIResearchItem) -> bool:
	if item == null:
		return false
	if item.is_unit_subject():
		return _owns_unit_at_level(item.building_id, item.building_level)
	return _owns_building_at_level(item.building_id, item.building_level)


## True if the faction has a living (non-ship) unit of card `card_id` at level ≥ `level`.
func _owns_unit_at_level(card_id: StringName, level: int) -> bool:
	if world == null or not world.has_method("get_units"):
		return false
	for u in world.get_units(faction):
		if u == null or not is_instance_valid(u) or not u.is_alive() or u.is_ship:
			continue
		if u.definition != null and u.definition.id == card_id and u.level >= level:
			return true
	return false


## True if the faction owns a finished building of `building_id` at level ≥ `level`. The command center
## is special-cased: its "level" is the civilization level (it advances via the civ level-up, not a
## building upgrade), so a command-center research node unlocks once civ_level() reaches its level.
func _owns_building_at_level(building_id: StringName, level: int) -> bool:
	if building_id == &"command_center":
		return civ.civ_level() >= level
	if world == null or not world.has_method("get_all_buildings"):
		return false
	for b in world.get_all_buildings():
		if b == null or not is_instance_valid(b) or b.faction != faction:
			continue
		if b.def == null or b.def.id != building_id or b.under_construction:
			continue
		if b.level >= level:
			return true
	return false


## Every effect from every completed research item (the active faction buffs).
func active_research_effects() -> Array:
	var out: Array = []
	for it in EILibrary.faction_research_items(faction):
		if it != null and civ.is_researched(it.id):
			out.append_array(it.effects)
	return out


## Apply the faction's active research buffs to one unit (called on spawn + when research completes).
func apply_research_to_unit(unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	unit.apply_research_buffs(active_research_effects())


## Re-apply research buffs to every friendly unit + refresh the faction-wide effects + god-ability
## unlocks. Connected to civ.research_changed so a completed research item takes effect immediately on
## the existing army. God unlocks run first (and don't need the world), so they apply even pre-spawn.
func reapply_research_all() -> void:
	_recompute_research_aggregates()
	_apply_god_unlocks()
	if world == null or not world.has_method("get_units"):
		return
	for u in world.get_units(faction):
		apply_research_to_unit(u)
	_apply_faction_wide_research()


# ---------------------------------------------------------------------------
# Faction-wide research aggregates (deposit / farm / camp-aura buffs)
# ---------------------------------------------------------------------------
# These effects aren't per-unit stat channels — they're consumed by the economy (deposit), the farm
# building (food / cycle), and the camp aura (positional move / carry). Recompute them ONCE per research
# completion and cache, so the per-frame consumers read a cached value instead of re-scanning the tree.

## +N added to every deposited resource stack (Efficient Processing).
func deposit_bonus() -> int:
	return _deposit_bonus

## Flat food added to each farm harvest cycle (Scarecrows/Fertilizer/Root Cellar).
func farm_food_bonus() -> int:
	return _farm_food_bonus

## Multiplier on the farm harvest interval (Guild Planting ×0.8 → a faster cycle).
func farm_cycle_mult() -> float:
	return _farm_cycle_mult

## Move-speed FRACTION a friendly camp/CC aura grants units standing inside it (Roads; 0 = none).
func aura_move_bonus() -> float:
	return _aura_move_bonus

## Carry-capacity MULTIPLIER a friendly camp/CC aura grants units gathering inside it (Carts; 1 = none).
func aura_carry_mult() -> float:
	return _aura_carry_mult


## Recompute the cached faction-wide aggregates from the currently-completed research items. Called from
## reapply_research_all (wired to civ.research_changed), so it stays current as research completes. The
## two tiered upgrades (farm food, aura move) take the MAX magnitude — the higher tier replaces the lower.
func _recompute_research_aggregates() -> void:
	var deposit_b: int = 0
	var farm_food: int = 0
	var farm_cycle: float = 1.0
	var aura_move: float = 0.0
	var aura_carry: float = 1.0
	for it in EILibrary.faction_research_items(faction):
		if it == null or not civ.is_researched(it.id):
			continue
		for e in it.effects:
			if e == null:
				continue
			match e.effect_type:
				EIResearchEffect.EffectType.DEPOSIT_BONUS:
					deposit_b += int(round(e.magnitude))
				EIResearchEffect.EffectType.FARM_FOOD_BONUS:
					farm_food = maxi(farm_food, int(round(e.magnitude)))  # tiered: higher replaces lower
				EIResearchEffect.EffectType.FARM_CYCLE_SPEED:
					if e.operation == EIResearchEffect.Operation.MULTIPLY:
						farm_cycle *= e.magnitude
					else:
						farm_cycle += e.magnitude
				EIResearchEffect.EffectType.AURA_MOVE_SPEED:
					aura_move = maxf(aura_move, e.magnitude)  # tiered: Cobblestone replaces Dirt Roads
				EIResearchEffect.EffectType.AURA_CARRY_MULT:
					if e.operation == EIResearchEffect.Operation.MULTIPLY:
						aura_carry *= e.magnitude
					else:
						aura_carry += e.magnitude
	_deposit_bonus = maxi(deposit_b, 0)
	_farm_food_bonus = maxi(farm_food, 0)
	_farm_cycle_mult = clampf(farm_cycle, 0.05, 1.0)
	_aura_move_bonus = maxf(aura_move, 0.0)
	_aura_carry_mult = maxf(aura_carry, 1.0)


## Research-gated god abilities: for every COMPLETED research item carrying an UNLOCK_GOD_ABILITY effect,
## reveal the god ability sourced from that item's SPECIAL card. Idempotent (unlock_by_card_id is a set),
## so re-running on every research_changed is safe.
func _apply_god_unlocks() -> void:
	if god == null:
		return
	for it in EILibrary.faction_research_items(faction):
		if it == null or it.source_card_id == &"" or not civ.is_researched(it.id):
			continue
		if _item_unlocks_god(it):
			god.unlock_by_card_id(it.source_card_id)


## True when a research item grants a god-ability unlock (carries an UNLOCK_GOD_ABILITY effect).
func _item_unlocks_god(item) -> bool:
	if item == null:
		return false
	for e in item.effects:
		if e != null and e.effect_type == EIResearchEffect.EffectType.UNLOCK_GOD_ABILITY:
			return true
	return false


## True when this faction's research tree contains any god-ability-unlock item (→ god abilities are
## research-gated; otherwise they fall back to the legacy per-civ-tier reveal).
func _has_god_unlock_research() -> bool:
	for it in EILibrary.faction_research_items(faction):
		if _item_unlocks_god(it):
			return true
	return false


## Faction-wide research (POP_CAP, ADD only): recompute the bonus from completed items and apply only
## the delta, so it never double-counts across repeated calls.
func _apply_faction_wide_research() -> void:
	var bonus: int = 0
	for it in EILibrary.faction_research_items(faction):
		if it == null or not civ.is_researched(it.id):
			continue
		for e in it.effects:
			if e != null and e.effect_type == EIResearchEffect.EffectType.POP_CAP and e.operation == EIResearchEffect.Operation.ADD:
				bonus += int(round(e.magnitude))
	var delta: int = bonus - _research_pop_bonus
	if delta != 0:
		economy.add_pop_cap(delta)
		_research_pop_bonus = bonus


## True once the civ can advance AND every currently-available research node has been researched (so you
## research what's unlocked before levelling). Non-blocking when the faction has no authored research.
func can_level_up() -> bool:
	if not civ.can_start_level_up():
		return false
	return available_research_items().is_empty()


func try_start_level_up() -> bool:
	if not can_level_up():
		return false
	# The command center can't advance the civ while it is spawning a villager (one progress bar).
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		return false
	var target: int = EILibrary.next_tier(civ.current_tier)
	var cost: Dictionary = EILibrary.LEVEL_UP_COST.get(target, {})
	if not economy.spend(cost):
		return false
	return civ.start_level_up()


# ---------------------------------------------------------------------------
# Hero summoning (one per civ level)
# ---------------------------------------------------------------------------

## Summon the hero assigned to a civ tier (tier index → deck slot). Called at match start for the
## COMMON tier and on each levelup_finished.
func summon_hero_for_tier(tier: int) -> void:
	var idx: int = EILibrary.CIV_TIERS.find(tier)
	if idx < 0 or idx >= _hero_deck.size():
		return
	var card: CardDefinition = _hero_deck[idx]
	if card == null or world == null or not world.has_method("spawn_unit"):
		return
	var cost: int = EILibrary.pop_cost_for(card.rarity)
	economy.add_pop_cap(cost)  # heroes never blocked by pop; grant headroom
	economy.add_pop_used(cost)
	_spawn_hero_near_hq(card)
	_heroes_summoned += 1


## Respawn a hero (its card) after it died — fresh at LEVEL 1, since spawn_unit always builds a level-1
## unit, so a death wipes all of the hero's accumulated levels/XP. Called by EIWorld once the hero's
## EILibrary.HERO_RESPAWN_SECONDS cooldown elapses. Unlike the first summon this re-charges pop_used
## ONLY: the pop-cap headroom granted at the original summon is never reclaimed on death
## (report_unit_died frees only pop_used), so adding cap again would inflate it on every respawn. It
## also does not advance _heroes_summoned — it's the same hero returning, not a new deck slot.
func respawn_hero(card: CardDefinition) -> void:
	if card == null or world == null or not world.has_method("spawn_unit"):
		return
	economy.add_pop_used(EILibrary.pop_cost_for(card.rarity))
	_spawn_hero_near_hq(card)


## Spawn a hero unit just clear of the (enlarged) command-center footprint so it never appears inside
## the HQ. Shared by the per-tier summon and the post-death respawn.
func _spawn_hero_near_hq(card: CardDefinition) -> void:
	var off: float = 3.0
	if hq != null and is_instance_valid(hq) and hq.def != null:
		off = hq.def.footprint + 2.5
	var pos: Vector3 = global_hq_pos() + Vector3(0.0, 0.0, off)
	world.spawn_unit(card, faction, is_player, pos)
	hero_summoned.emit(card)


func global_hq_pos() -> Vector3:
	if hq != null and is_instance_valid(hq):
		return hq.global_position
	return Vector3.ZERO
