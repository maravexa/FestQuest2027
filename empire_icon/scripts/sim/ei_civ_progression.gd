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

## Research now takes RESEARCH_SECONDS to finish (one node at a time), not instant.
var researching: bool = false
var research_remaining: float = 0.0
var _researching_card: CardDefinition = null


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


## 1-based civilization level (COMMON = 1 … EXOTIC = 4). This is the cap on every building's level:
## a building can only be levelled up to the current civ level, so the civilization (the command
## center) must advance before any other building can.
func civ_level() -> int:
	return EILibrary.CIV_TIERS.find(current_tier) + 1


func is_researched(card_id: StringName) -> bool:
	return _researched.has(card_id)


## Begin researching a gear node (takes RESEARCH_SECONDS). One at a time. Affordability is enforced
## by the caller (EIFactionState). Returns true if research started.
func start_research(card: CardDefinition) -> bool:
	if researching or card == null or card.card_class != Constants.CardClass.GEAR:
		return false
	if _researched.has(card.id):
		return false
	researching = true
	research_remaining = EILibrary.RESEARCH_SECONDS
	_researching_card = card
	return true


func is_researching() -> bool:
	return researching


func researching_card_id() -> StringName:
	return _researching_card.id if _researching_card != null else &""


func research_fraction() -> float:
	if not researching or EILibrary.RESEARCH_SECONDS <= 0.0:
		return 0.0
	return clampf(1.0 - research_remaining / EILibrary.RESEARCH_SECONDS, 0.0, 1.0)


## Mark a gear node researched (called when its timer completes).
func _complete_research(card: CardDefinition) -> void:
	if card == null or _researched.has(card.id):
		return
	_researched[card.id] = true
	research_changed.emit()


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
	if researching:
		research_remaining -= delta
		if research_remaining <= 0.0:
			researching = false
			var done: CardDefinition = _researching_card
			_researching_card = null
			_complete_research(done)
	if not leveling:
		return
	level_remaining -= delta
	if level_remaining <= 0.0:
		leveling = false
		current_tier = _target_tier
		_target_tier = -1
		tier_changed.emit(current_tier)
		levelup_finished.emit(current_tier)
