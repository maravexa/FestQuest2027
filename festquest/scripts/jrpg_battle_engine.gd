## JRPGBattleEngine — turn-based Pokemon-style battle engine for FestQuest.
## Party levels up only on boss defeat (no XP grinding).
class_name JRPGBattleEngine
extends Node

signal battle_ended(player_won: bool)
signal turn_started(member: JRPGPartyMember)
signal loot_resolved(card: CardDefinition)

## The active party (up to 5 members).
var party: Array[JRPGPartyMember] = []

## The current enemy encounter.
var encounter: Resource = null

## Current turn index.
var _turn_index: int = 0

## Sets up the battle with the given party and encounter.
func setup(party_members: Array[JRPGPartyMember], enc: Resource) -> void:
	party = party_members
	encounter = enc
	_turn_index = 0

## Begins the battle. Stub — Phase 6.
func start_battle() -> void:
	pass

## Executes an ability by a party member against a target. Stub — Phase 6.
func execute_ability(member: JRPGPartyMember, ability: JRPGAbility, target: Resource) -> void:
	pass

## Resolves loot at battle end using the encounter's loot resolver.
func resolve_loot() -> CardDefinition:
	if encounter == null:
		return null
	if encounter.has_method("resolve"):
		return encounter.resolve(CardDatabase)
	return null

## Ends the battle and emits the result signal.
func end_battle(player_won: bool) -> void:
	battle_ended.emit(player_won)
