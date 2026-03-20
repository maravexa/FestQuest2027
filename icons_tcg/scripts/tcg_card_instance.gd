## TCGCardInstance — a runtime card with mutable state.
## Wraps an immutable CardDefinition with current HP, buffs, debuffs,
## equipped gear, and owner/controller tracking.
class_name TCGCardInstance
extends RefCounted

## The immutable card template this instance is based on.
var definition: CardDefinition = null

## Current and maximum hit points.
var current_hp: int = 0
var max_hp: int = 0

## Current combat stats (may be modified by buffs/debuffs).
var current_attack: int = 0
var current_defense: int = 0

## Active buffs: Array of {buff_id: StringName, stat: String, amount: int, turns_remaining: int}
var buffs: Array[Dictionary] = []

## Gear card instances equipped in slots.
var equipped_gear: Array = []

## True if this card was stolen via CounterSteal.
var is_stolen: bool = false

## Original owner (does not change on steal).
var owner_is_player: bool = true

## Current controller (changes on steal).
var controller_is_player: bool = true

# ---------------------------------------------------------------------------
# Factory
# ---------------------------------------------------------------------------

## Creates a new TCGCardInstance from a CardDefinition.
static func from_definition(card_def: CardDefinition, is_player: bool) -> TCGCardInstance:
	var inst: TCGCardInstance = TCGCardInstance.new()
	inst.definition = card_def
	inst.current_hp = card_def.hp
	inst.max_hp = card_def.hp
	inst.current_attack = card_def.attack
	inst.current_defense = card_def.defense
	inst.owner_is_player = is_player
	inst.controller_is_player = is_player
	return inst

# ---------------------------------------------------------------------------
# Combat
# ---------------------------------------------------------------------------

## Applies damage after defense reduction. Returns actual damage dealt.
func take_damage(amount: int) -> int:
	var effective: int = maxi(amount - current_defense, 0)
	current_hp -= effective
	return effective

## Returns true if the card still has positive HP.
func is_alive() -> bool:
	return current_hp > 0

# ---------------------------------------------------------------------------
# Buffs
# ---------------------------------------------------------------------------

## Applies a temporary stat buff (positive) or debuff (negative).
func apply_buff(stat: String, amount: int, turns: int) -> void:
	var buff: Dictionary = {
		"buff_id": &"buff_%d" % (randi() % 999999),
		"stat": stat,
		"amount": amount,
		"turns_remaining": turns,
	}
	buffs.append(buff)
	_apply_stat_modifier(stat, amount)

## Decrements turn counters on all buffs and removes expired ones.
func tick_buffs() -> void:
	var expired: Array[int] = []
	for i: int in range(buffs.size()):
		buffs[i]["turns_remaining"] -= 1
		if buffs[i]["turns_remaining"] <= 0:
			expired.append(i)
	# Remove in reverse order to keep indices valid.
	expired.reverse()
	for idx: int in expired:
		_remove_stat_modifier(buffs[idx]["stat"], buffs[idx]["amount"])
		buffs.remove_at(idx)

## Removes all buffs and resets stats to base values.
func clear_buffs() -> void:
	buffs.clear()
	current_attack = definition.attack
	current_defense = definition.defense

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _apply_stat_modifier(stat: String, amount: int) -> void:
	match stat:
		"attack":
			current_attack += amount
		"defense":
			current_defense += amount
		"hp":
			current_hp += amount
			max_hp += amount

func _remove_stat_modifier(stat: String, amount: int) -> void:
	match stat:
		"attack":
			current_attack -= amount
		"defense":
			current_defense -= amount
		"hp":
			max_hp -= amount
			current_hp = mini(current_hp, max_hp)
