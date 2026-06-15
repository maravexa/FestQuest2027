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


func _init() -> void:
	economy = EIEconomy.new()
	civ = EICivProgression.new()
	god = EIGodAbilities.new()


## Build card pools for a guild. hero_deck is an Array[CardDefinition] (may be empty → auto-fill).
func configure(faction_id: int, player_owned: bool, hero_deck: Array) -> void:
	faction = faction_id
	is_player = player_owned
	_classify_cards()
	_hero_deck = _resolve_hero_deck(hero_deck)
	civ.init_gear(_gear_cards)
	god.init_from_specials(faction, _special_cards)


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
		if card != null and card.faction == faction and (card.rarity == Constants.Rarity.RARE or card.rarity == Constants.Rarity.EXOTIC):
			out.append(card)
	# Auto-fill from the guild's rare/exotic icons until we have HERO_DECK_SIZE.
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

func try_spawn_villager() -> bool:
	if hq == null or not is_instance_valid(hq):
		return false
	# One timed task per building: the command center can't spawn while it is researching a gear node
	# or advancing the civilization (those own its single progress bar).
	if civ.is_researching() or civ.leveling:
		return false
	var cost: int = EILibrary.pop_cost_for(Constants.Rarity.COMMON)
	if not economy.has_pop_room(cost) or not economy.spend(EILibrary.VILLAGER_COST):
		return false
	economy.add_pop_used(cost)
	hq.enqueue(villager_card(), EILibrary.VILLAGER_BUILD_TIME, cost)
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


## Research the next un-researched gear node of the current tier (used by a building's queued-research
## task firing when production ends). Returns true if research started.
func try_research_next() -> bool:
	for c in civ.gear_for_tier(civ.current_tier):
		if not civ.is_researched(c.id):
			return try_research(c)
	return false


func try_research(card: CardDefinition) -> bool:
	if card == null or card.card_class != Constants.CardClass.GEAR:
		return false
	if card.rarity != civ.current_tier or civ.is_researched(card.id):
		return false
	if civ.is_researching():
		return false
	# The command center can't research while it is spawning a villager (one progress bar at a time).
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		return false
	if not economy.spend(EILibrary.gear_research_cost(card.rarity)):
		return false
	return civ.start_research(card)


func try_start_level_up() -> bool:
	if not civ.can_start_level_up():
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
	# Spawn clear of the command center's footprint (it's larger now) so the hero isn't inside it.
	var off: float = 3.0
	if hq != null and is_instance_valid(hq) and hq.def != null:
		off = hq.def.footprint + 2.5
	var pos: Vector3 = global_hq_pos() + Vector3(0.0, 0.0, off)
	world.spawn_unit(card, faction, is_player, pos)
	_heroes_summoned += 1
	hero_summoned.emit(card)


func global_hq_pos() -> Vector3:
	if hq != null and is_instance_valid(hq):
		return hq.global_position
	return Vector3.ZERO
