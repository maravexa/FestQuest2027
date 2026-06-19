## EICivProgression — one faction's research state and civilization-tier ladder.
##
## The authored research tree (EIFactionDef.research_items, per building + level) is the canonical tech
## tree; this class owns the single-at-a-time research TIMER and the completed-research set, plus the
## civilization-tier ladder (COMMON → ODD → RARE → EXOTIC). Which items are AVAILABLE / REQUIRED before a
## level-up lives on EIFactionState (it knows the owned buildings); here we own only the timer, the
## researched set, and the 30-second tier advance. Each completed level-up unlocks the next tier's units,
## summons a hero, and unlocks two more god abilities (handled by listeners).
class_name EICivProgression
extends RefCounted

signal tier_changed(tier: int)
signal research_changed
signal levelup_started(target_tier: int)
signal levelup_finished(tier: int)

var current_tier: int = Constants.Rarity.COMMON

## research item id → true for every completed research-tree node.
var _researched: Dictionary = {}

var leveling: bool = false
var level_remaining: float = 0.0
var _target_tier: int = -1

## A research item takes its own effective_seconds() to finish (one node at a time), not instant.
var researching: bool = false
var research_remaining: float = 0.0
var _research_total: float = 0.0
var _researching_item: EIResearchItem = null


## 1-based civilization level (COMMON = 1 … EXOTIC = 4). This is the cap on every building's level:
## a building can only be levelled up to the current civ level, so the civilization (the command
## center) must advance before any other building can.
func civ_level() -> int:
	return EILibrary.CIV_TIERS.find(current_tier) + 1


func is_researched(item_id: StringName) -> bool:
	return _researched.has(item_id)


## How many research nodes are completed (for "(done/total)" captions).
func researched_count() -> int:
	return _researched.size()


## Begin researching one research item (takes its effective_seconds()). One at a time. Availability +
## affordability are enforced by the caller (EIFactionState). Returns true if research started.
func start_research(item: EIResearchItem) -> bool:
	if researching or item == null:
		return false
	if _researched.has(item.id):
		return false
	researching = true
	_research_total = maxf(item.effective_seconds(), 0.01)
	research_remaining = _research_total
	_researching_item = item
	return true


func is_researching() -> bool:
	return researching


func researching_item_id() -> StringName:
	return _researching_item.id if _researching_item != null else &""


func research_fraction() -> float:
	if not researching or _research_total <= 0.0:
		return 0.0
	return clampf(1.0 - research_remaining / _research_total, 0.0, 1.0)


## Mark a research item completed (called when its timer finishes).
func _complete_research(item: EIResearchItem) -> void:
	if item == null or _researched.has(item.id):
		return
	_researched[item.id] = true
	research_changed.emit()


## True when the civ can begin advancing a tier (not mid-level-up, not at max tier). The "all available
## research done" gate lives in EIFactionState.can_level_up(), which owns the building/availability view.
func can_start_level_up() -> bool:
	if leveling:
		return false
	if EILibrary.next_tier(current_tier) < 0:
		return false
	return true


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
			var done: EIResearchItem = _researching_item
			_researching_item = null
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
