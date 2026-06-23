## TDEnemyPool — resolves wave creatures from the shared S25 card database.
##
## Wave tables reference enemy *rarity tiers*, never specific card ids, so they never drift against
## card-file renames. This owns that resolution: it buckets every S25 MINION by rarity and collects
## the ICONs (used as bosses) once at match start, then hands the engine a CardDefinition per wave
## entry. Kept apart from TDEngine so the sim doesn't carry CardDatabase querying, and so swapping
## the creature source (a different season, a modded pool) is a one-file change.
class_name TDEnemyPool
extends RefCounted

## The season IconsTD draws its creeps from (scoped to S25 per design).
const SEASON: Array = [Constants.Season.S25]

var _minion_pool_by_rarity: Dictionary = {}   # Rarity → Array[CardDefinition]
var _icon_pool: Array[CardDefinition] = []

## Builds the minion (by rarity) and icon pools from the season's card pool. Call once at setup.
##
## `faction` (a Constants.GuildFaction; -1 = any) locks a level to a single guild's creeps so a map
## fields one faction end to end. If the requested faction has no S25 creatures (a stripped/modded
## pool) the build retries unfiltered so a level never spawns nothing.
func build(faction: int = -1) -> void:
	_collect(faction)
	if faction >= 0 and _minion_pool_by_rarity.is_empty() and _icon_pool.is_empty():
		_collect(-1)

## Buckets every S25 MINION (by rarity) and collects the ICONs, optionally filtered to one guild.
func _collect(faction: int) -> void:
	_minion_pool_by_rarity.clear()
	_icon_pool.clear()
	var all: Array = CardDatabase.query(SEASON, [], &"")
	for card: CardDefinition in all:
		if card == null:
			continue
		if faction >= 0 and int(card.faction) != faction:
			continue
		match card.card_class:
			Constants.CardClass.MINION:
				var bucket: Array = _minion_pool_by_rarity.get(card.rarity, [])
				bucket.append(card)
				_minion_pool_by_rarity[card.rarity] = bucket
			Constants.CardClass.ICON:
				_icon_pool.append(card)

## Picks a creature definition for a wave entry. Bosses draw from the Icon pool; normal creeps draw
## from the minion pool at the requested rarity, falling back to the nearest non-empty minion bucket,
## then to any creature. Returns null only when the pools are entirely empty.
func pick(rarity: int, is_boss: bool) -> CardDefinition:
	if is_boss and not _icon_pool.is_empty():
		return _icon_pool[randi() % _icon_pool.size()]
	var bucket: Array = _minion_pool_by_rarity.get(rarity, [])
	if not bucket.is_empty():
		return bucket[randi() % bucket.size()]
	# Fall back to the nearest non-empty minion bucket, then any creature.
	for r: int in [Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC]:
		var b: Array = _minion_pool_by_rarity.get(r, [])
		if not b.is_empty():
			return b[randi() % b.size()]
	if not _icon_pool.is_empty():
		return _icon_pool[randi() % _icon_pool.size()]
	return null
