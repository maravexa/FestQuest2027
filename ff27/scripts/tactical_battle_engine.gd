## TacticalBattleEngine — BG3-lite grid combat for FF27.
## 8×8 to 12×12 grid, turn order by Speed stat.
## Each unit: Move → Action or Action → Move per turn.
class_name TacticalBattleEngine
extends Node

signal battle_ended(player_won: bool)
signal turn_order_changed(units: Array)
signal resources_dropped(resource_list: Array)
signal datashards_earned(shard_list: Array)

## All units (player + enemy) in turn order.
var _turn_order: Array[TacticalUnit] = []

## Current turn index.
var _current_turn_idx: int = 0

## The active encounter data.
var encounter: TacticalEncounter = null

## Sets up the battle grid. Stub — Phase 9.
func setup(enc: TacticalEncounter, player_units: Array[TacticalUnit]) -> void:
	encounter = enc
	_turn_order.clear()
	_turn_order.append_array(player_units)

## Sorts units into turn order by Speed (descending).
func _build_turn_order(all_units: Array[TacticalUnit]) -> void:
	_turn_order = all_units.duplicate()
	_turn_order.sort_custom(func(a: TacticalUnit, b: TacticalUnit) -> bool:
		return a.speed > b.speed
	)
	turn_order_changed.emit(_turn_order)

## Returns the unit whose turn it currently is.
func get_current_unit() -> TacticalUnit:
	if _turn_order.is_empty():
		return null
	return _turn_order[_current_turn_idx % _turn_order.size()]

## Advances to the next unit's turn.
func advance_turn() -> void:
	_current_turn_idx += 1

## Resolves ability use by one unit against a target. Stub — Phase 9.
func execute_ability(attacker: TacticalUnit, ability: TacticalAbility, target: TacticalUnit) -> void:
	pass

## Called at battle end to generate loot. Resources are immediate; shards are deferred.
func resolve_loot() -> void:
	if encounter == null:
		return
	resources_dropped.emit(encounter.resource_drops)
	var shards: Array = []
	for i: int in range(encounter.datashard_count):
		var shard: Datashard = Datashard.new()
		shard.rarity = LootRoller.roll_datashard_rarity(encounter.difficulty_tier)
		shard.contains_card = LootRoller.roll_loot_gate(0.5)
		shard.source = "battle"
		shards.append(shard)
	datashards_earned.emit(shards)

## Ends the battle and emits result.
func end_battle(player_won: bool) -> void:
	battle_ended.emit(player_won)
