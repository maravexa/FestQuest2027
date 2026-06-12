## PlayerVitals — the overworld player's health and active food/herb effects.
##
## This is the target of the cooking/eating loop: eating a FOOD item restores flat health
## (food_health); eating a HERB — or a herb-infused meal — also applies that herb's effect
## for a duration. Effects tick in real-time overworld seconds. Surfaced by the overworld
## HUD and persisted by FF27SaveManager.
extends Node

signal health_changed(current_health: int, max_health: int)
signal effects_changed()
@warning_ignore("unused_signal")
signal ate(item_id: String, health_restored: int)

const DEFAULT_MAX_HEALTH: int = 100

var max_health: int = DEFAULT_MAX_HEALTH
var current_health: int = DEFAULT_MAX_HEALTH

## Active effects. Each: {effect_id, label, potency, duration, elapsed, accum}.
## "regen" heals potency HP per second; "vigor"/"resist" are tracked timed buffs surfaced
## on the HUD (their combat application is layer-specific and wired where combat lives).
var _effects: Array[Dictionary] = []


func _ready() -> void:
	current_health = max_health
	health_changed.emit(current_health, max_health)


func _process(delta: float) -> void:
	if _effects.is_empty():
		return
	var expired: bool = false
	for effect: Dictionary in _effects:
		effect["elapsed"] = float(effect.get("elapsed", 0.0)) + delta
		if effect.get("effect_id", "") == "regen":
			var accum: float = float(effect.get("accum", 0.0)) + float(effect.get("potency", 0)) * delta
			var whole: int = int(accum)
			if whole > 0:
				accum -= float(whole)
				heal(whole)
			effect["accum"] = accum
		if float(effect["elapsed"]) >= float(effect.get("duration", 0.0)):
			effect["_expired"] = true
			expired = true
	if expired:
		_effects = _effects.filter(func(e: Dictionary) -> bool: return not e.get("_expired", false))
		effects_changed.emit()


func heal(amount: int) -> void:
	if amount <= 0:
		return
	var before: int = current_health
	current_health = mini(max_health, current_health + amount)
	if current_health != before:
		health_changed.emit(current_health, max_health)


func damage(amount: int) -> void:
	if amount <= 0:
		return
	var before: int = current_health
	current_health = maxi(0, current_health - amount)
	if current_health != before:
		health_changed.emit(current_health, max_health)


func set_max_health(value: int) -> void:
	max_health = maxi(1, value)
	current_health = mini(current_health, max_health)
	health_changed.emit(current_health, max_health)


## Applies (or refreshes) a timed effect. A second helping of the same effect refreshes
## its timer and keeps the stronger potency rather than stacking.
func apply_effect(effect_id: String, potency: int, duration: float) -> void:
	if effect_id.is_empty() or duration <= 0.0:
		return
	var label: String = ItemDatabase.HERB_EFFECTS.get(effect_id, {}).get("label", effect_id.capitalize())
	for effect: Dictionary in _effects:
		if effect.get("effect_id", "") == effect_id:
			effect["potency"] = maxi(int(effect.get("potency", 0)), potency)
			effect["duration"] = duration
			effect["elapsed"] = 0.0
			effects_changed.emit()
			return
	_effects.append({
		"effect_id": effect_id,
		"label": label,
		"potency": potency,
		"duration": duration,
		"elapsed": 0.0,
		"accum": 0.0
	})
	effects_changed.emit()


func get_active_effects() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for effect: Dictionary in _effects:
		out.append(effect.duplicate())
	return out


## Eats one of an item from the inventory: FOOD restores health, HERB (or a herb-infused
## meal) also applies its effect. Returns false if the item is missing or not edible.
func eat(item_id: String) -> bool:
	if InventoryManager.get_quantity(item_id) < 1:
		return false
	var item: Dictionary = ItemDatabase.get_item(item_id)
	if item.is_empty():
		return false
	var category: int = item.get("category", -1)
	if category != ItemDatabase.Category.FOOD and category != ItemDatabase.Category.HERB:
		return false

	InventoryManager.remove_item(item_id, 1)
	var healed: int = int(item.get("food_health", 0))
	if healed > 0:
		heal(healed)

	var effect_id: String = item.get("herb_effect", "")
	if not effect_id.is_empty():
		var data: Dictionary = ItemDatabase.HERB_EFFECTS.get(effect_id, {})
		apply_effect(effect_id, int(data.get("potency", 0)), float(data.get("duration", 0.0)))

	ate.emit(item_id, healed)
	return true


func serialize() -> Dictionary:
	var effects: Array = []
	for effect: Dictionary in _effects:
		effects.append({
			"effect_id": effect.get("effect_id", ""),
			"potency": int(effect.get("potency", 0)),
			"remaining": float(effect.get("duration", 0.0)) - float(effect.get("elapsed", 0.0))
		})
	return {"max_health": max_health, "current_health": current_health, "effects": effects}


func deserialize(data: Dictionary) -> void:
	max_health = int(data.get("max_health", DEFAULT_MAX_HEALTH))
	current_health = int(data.get("current_health", max_health))
	_effects.clear()
	for saved: Dictionary in data.get("effects", []):
		apply_effect(String(saved.get("effect_id", "")), int(saved.get("potency", 0)), float(saved.get("remaining", 0.0)))
	health_changed.emit(current_health, max_health)
