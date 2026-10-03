## Resolves season-scoped wave creatures from a named commander deck or a map's faction pool.
class_name TDEnemyPool
extends RefCounted

var _season: int = Constants.Season.S25

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
var _weights: Dictionary = {}
var _minion_pool_by_rarity: Dictionary = {}   # Rarity → Array[CardDefinition]
var _icon_pool: Array[CardDefinition] = []

func icon_candidates() -> Array[CardDefinition]:
	return _icon_pool.duplicate()

## A named opponent selects weighted pillar Minions and a single Icon commander. Otherwise,
## faction (-1 = any) selects ordinary creatures from the map's season, falling back to all guilds if empty.
func build(faction: int = -1, opponent: StringName = &"", season: int = Constants.Season.S25) -> void:
	_season = season
	_weights.clear()
	var deck: Dictionary = Opponents.describe(opponent)
	if not deck.is_empty():
		_minion_pool_by_rarity.clear()
		_icon_pool.assign([CardDatabase.get_card(deck.leader_id)])
		_weights = deck.minion_weights
		for id: StringName in _weights:
			var card: CardDefinition = CardDatabase.get_card(id)
			var bucket: Array = _minion_pool_by_rarity.get(card.rarity, [])
			bucket.append(card)
			_minion_pool_by_rarity[card.rarity] = bucket
		return
	_collect(faction)
	if faction >= 0 and _minion_pool_by_rarity.is_empty() and _icon_pool.is_empty():
		_collect(-1)

## Buckets every MINION in the map's season (by rarity) and collects the ICONs, optionally filtered to one guild.
func _collect(faction: int) -> void:
	_minion_pool_by_rarity.clear()
	_icon_pool.clear()
	var all: Array = CardDatabase.query([_season], [], &"")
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

## Commander decks use the nearest available Minion rarity, preferring the lower tier on ties.
## Ordinary faction pools retain their first-available-rarity fallback. Empty pools return null.
func pick(rarity: int, is_boss: bool, rng: RandomNumberGenerator = null) -> CardDefinition:
	if is_boss and not _icon_pool.is_empty():
		return _icon_pool[(rng.randi() if rng != null else randi()) % _icon_pool.size()]
	if not _weights.is_empty():
		var tiers: Array = _minion_pool_by_rarity.keys()
		tiers.sort_custom(func(a: int, b: int) -> bool: return absi(a - rarity) < absi(b - rarity) if absi(a - rarity) != absi(b - rarity) else a < b)
		var candidates: Array = _minion_pool_by_rarity[tiers[0]]
		var total: int = 0
		for card: CardDefinition in candidates: total += int(_weights[card.id])
		var roll: int = (rng.randi() if rng != null else randi()) % total
		for card: CardDefinition in candidates:
			roll -= int(_weights[card.id])
			if roll < 0: return card
	var bucket: Array = _minion_pool_by_rarity.get(rarity, [])
	if not bucket.is_empty():
		return bucket[(rng.randi() if rng != null else randi()) % bucket.size()]
	# Preserve ordinary-map fallback order, then fall back to an Icon.
	for r: int in [Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC]:
		var b: Array = _minion_pool_by_rarity.get(r, [])
		if not b.is_empty():
			return b[(rng.randi() if rng != null else randi()) % b.size()]
	if not _icon_pool.is_empty():
		return _icon_pool[(rng.randi() if rng != null else randi()) % _icon_pool.size()]
	return null
