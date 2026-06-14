## EICivProgression — one faction's tech-tree research state and civilization-tier ladder.
##
## Gear cards form the tech tree, grouped by rarity tier. You advance the civilization tier
## (COMMON → ODD → RARE → EXOTIC) only after researching EVERY gear node of the current tier,
## then purchasing the level-up (the purchase/cost lives in EIFactionState; here we own the
## 30-second timer and the researched set). Each completed level-up unlocks the next tier's
## units, summons a hero, and unlocks two more god abilities (handled by listeners).
class_name EICivProgression
extends RefCounted

signal tier_changed(tier: int)
signal research_changed
signal levelup_started(target_tier: int)
signal levelup_finished(tier: int)

var current_tier: int = Constants.Rarity.COMMON

## card_id → true for every researched gear node.
var _researched: Dictionary = {}
## tier (rarity int) → Array[CardDefinition] of gear in that tier.
var _gear_by_tier: Dictionary = {}

var leveling: bool = false
var level_remaining: float = 0.0
var _target_tier: int = -1


func init_gear(gear_cards: Array) -> void:
	_gear_by_tier.clear()
	for card in gear_cards:
		if card == null:
			continue
		var tier: int = card.rarity
		if not _gear_by_tier.has(tier):
			_gear_by_tier[tier] = []
		_gear_by_tier[tier].append(card)


func gear_for_tier(tier: int) -> Array:
	return _gear_by_tier.get(tier, [])


func is_researched(card_id: StringName) -> bool:
	return _researched.has(card_id)


## Mark a gear node researched. (Affordability is enforced by the caller, EIFactionState.)
func research(card: CardDefinition) -> bool:
	if card == null or card.card_class != Constants.CardClass.GEAR:
		return false
	if _researched.has(card.id):
		return false
	_researched[card.id] = true
	research_changed.emit()
	return true


## True once every gear node of the current tier has been researched (and the tier has ≥1 node).
func all_current_tier_researched() -> bool:
	var gear: Array = gear_for_tier(current_tier)
	if gear.is_empty():
		return true  # No gear in this tier → nothing to gate the level-up.
	for card in gear:
		if not _researched.has(card.id):
			return false
	return true


func can_start_level_up() -> bool:
	if leveling:
		return false
	if EILibrary.next_tier(current_tier) < 0:
		return false
	return all_current_tier_researched()


func start_level_up() -> bool:
	if not can_start_level_up():
		return false
	_target_tier = EILibrary.next_tier(current_tier)
	leveling = true
	level_remaining = EILibrary.LEVEL_UP_SECONDS
	levelup_started.emit(_target_tier)
	return true


func level_up_fraction() -> float:
	if not leveling:
		return 0.0
	return clampf(1.0 - level_remaining / EILibrary.LEVEL_UP_SECONDS, 0.0, 1.0)


func tick(delta: float) -> void:
	if not leveling:
		return
	level_remaining -= delta
	if level_remaining <= 0.0:
		leveling = false
		current_tier = _target_tier
		_target_tier = -1
		tier_changed.emit(current_tier)
		levelup_finished.emit(current_tier)
