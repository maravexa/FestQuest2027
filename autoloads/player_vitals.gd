## PlayerVitals — the overworld player's health, stamina, magic and active food/herb effects.
##
## Three Skyrim-style vital pools drive the HUD bars: health (red), stamina (green) and magic
## (blue). Health is the eating/combat pool (see below); stamina and magic are spendable pools that
## passively regenerate over time, ready to back sprinting / casting systems.
##
## This is also the target of the cooking/eating loop: eating a FOOD item restores flat health
## (food_health); eating a HERB — or a herb-infused meal — also applies that herb's effect
## for a duration. Effects tick in real-time overworld seconds. Surfaced by the overworld
## HUD and persisted by FF27SaveManager.
extends Node

signal health_changed(current_health: int, max_health: int)
signal stamina_changed(current_stamina: int, max_stamina: int)
signal magic_changed(current_magic: int, max_magic: int)
signal effects_changed()
## Emitted once when health crosses to 0 (the transition, not every hit at 0). Drives the overworld
## death → "You Died" → respawn flow. Cleared implicitly by revive_full() restoring health.
signal died()
@warning_ignore("unused_signal")
signal ate(item_id: String, health_restored: int)

const DEFAULT_MAX_HEALTH: int = 100
const DEFAULT_MAX_STAMINA: int = 100
const DEFAULT_MAX_MAGIC: int = 100
## Passive per-second regeneration (Skyrim-style: stamina and magicka steadily refill when idle).
## Stamina regenerates at half its old rate; magic at a fifth of its old rate — both pools are spent by
## combat now (melee = stamina, spells = magic), so they refill deliberately slowly.
const STAMINA_REGEN_PER_SEC: float = 6.0
const MAGIC_REGEN_PER_SEC: float = 1.2

var max_health: int = DEFAULT_MAX_HEALTH
var current_health: int = DEFAULT_MAX_HEALTH
var max_stamina: int = DEFAULT_MAX_STAMINA
var current_stamina: int = DEFAULT_MAX_STAMINA
var max_magic: int = DEFAULT_MAX_MAGIC
var current_magic: int = DEFAULT_MAX_MAGIC
## Float accumulators so fractional per-frame regen isn't lost to int truncation.
var _stamina_accum: float = 0.0
var _magic_accum: float = 0.0
## Passive HEALTH regen accumulator (Life / Sustain perks; 0 HP/sec unless a perk grants it).
var _health_accum: float = 0.0
## When true, passive stamina/magic/health regen is paused — set while the player is underwater so
## the swim drain actually depletes the stamina pool (and then health) instead of being
## cancelled out by the steady refill.
var _regen_suppressed: bool = false
## Dynamic per-frame multiplier on INCOMING damage, pushed by the player controller: 1.0 normally,
## a Might BLOCK_MITIGATION factor while guarding, or 0.0 during a roll with the ROLL_IFRAMES perk.
## Multiplied on top of the always-on DAMAGE_TAKEN armor mult in damage().
var _incoming_scale: float = 1.0

## Active effects. Each: {effect_id, label, potency, duration, elapsed, accum}.
## "regen" heals potency HP per second; "vigor"/"resist" are tracked timed buffs surfaced
## on the HUD (their combat application is layer-specific and wired where combat lives).
var _effects: Array[Dictionary] = []


func _ready() -> void:
	current_health = max_health
	current_stamina = max_stamina
	current_magic = max_magic
	health_changed.emit(current_health, max_health)
	stamina_changed.emit(current_stamina, max_stamina)
	magic_changed.emit(current_magic, max_magic)


func _process(delta: float) -> void:
	_regen(delta)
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
	# Cheat: rhinotank / godmode — the health bar can't be chipped.
	if CheatState.health_infinite():
		return
	# Skill mitigation: the always-on DAMAGE_TAKEN armor mult (Might/Sustain/Magic ward) times the dynamic
	# _incoming_scale the controller pushes (block mitigation while guarding, 0 during a roll-dodge).
	amount = int(round(amount * SkillEffects.get_mult(SkillEffectDef.Channel.DAMAGE_TAKEN) * _incoming_scale))
	if amount <= 0:
		return
	var before: int = current_health
	current_health = maxi(0, current_health - amount)
	if current_health != before:
		health_changed.emit(current_health, max_health)
		# Fire the death event exactly on the 0 transition (before != 0, so a second hit while already
		# down doesn't re-emit — the guard above is only passed on a real change).
		if current_health == 0:
			died.emit()


## Restores all pools to full and clears active effects — used by the respawn flow after a death, so
## the retried player starts fresh without a save reload.
func revive_full() -> void:
	current_health = max_health
	current_stamina = max_stamina
	current_magic = max_magic
	_health_accum = 0.0
	_stamina_accum = 0.0
	_magic_accum = 0.0
	_effects.clear()
	effects_changed.emit()
	health_changed.emit(current_health, max_health)
	stamina_changed.emit(current_stamina, max_stamina)
	magic_changed.emit(current_magic, max_magic)


func set_max_health(value: int) -> void:
	max_health = maxi(1, value)
	current_health = mini(current_health, max_health)
	health_changed.emit(current_health, max_health)


# ── Stamina & magic ────────────────────────────────────────────────────────────────
#
# Two spendable pools that passively refill. Spending fails (returns false) when the pool is
# short, so callers can gate sprinting / casting on having enough.

## Passively refills stamina and magic toward their maxima. Accumulators carry the fractional
## remainder so a small per-frame gain isn't lost to int truncation. Signals only on a whole change.
func _regen(delta: float) -> void:
	if _regen_suppressed:
		return
	# Skill perks (Sloth: Second Wind / Lazy River; Pride: Focused Mind / Meditation) scale passive regen.
	var stam_rate: float = STAMINA_REGEN_PER_SEC * SkillEffects.get_mult(SkillEffectDef.Channel.STAMINA_REGEN)
	var magic_rate: float = MAGIC_REGEN_PER_SEC * SkillEffects.get_mult(SkillEffectDef.Channel.MAGIC_REGEN)
	if current_stamina < max_stamina:
		_stamina_accum += stam_rate * delta
		var gained: int = int(_stamina_accum)
		if gained > 0:
			_stamina_accum -= float(gained)
			restore_stamina(gained)
	if current_magic < max_magic:
		_magic_accum += magic_rate * delta
		var mag_gained: int = int(_magic_accum)
		if mag_gained > 0:
			_magic_accum -= float(mag_gained)
			restore_magic(mag_gained)
	# Passive HEALTH regen — 0 HP/sec unless a Life/Sustain perk grants it (get_add, a flat HP/sec rate).
	var hp_rate: float = SkillEffects.get_add(SkillEffectDef.Channel.HEALTH_REGEN)
	if hp_rate > 0.0 and current_health < max_health:
		_health_accum += hp_rate * delta
		var hp_gained: int = int(_health_accum)
		if hp_gained > 0:
			_health_accum -= float(hp_gained)
			heal(hp_gained)


## Pauses (or resumes) passive stamina/magic regen. Used by the swimming system to let the
## underwater drain deplete the pools — passing the same value repeatedly is cheap and safe.
func set_regen_suppressed(value: bool) -> void:
	_regen_suppressed = value


## Sets the dynamic incoming-damage multiplier (see _incoming_scale). Pushed each frame by the player
## controller: 1.0 normally, a block-mitigation factor while guarding, or 0.0 during a roll-dodge.
func set_incoming_scale(value: float) -> void:
	_incoming_scale = maxf(0.0, value)


## Spends `amount` stamina, returning false (and spending nothing) when there isn't enough.
func spend_stamina(amount: int) -> bool:
	if amount <= 0:
		return true
	# Cheat: stimout / godmode — stamina never drains (spend always succeeds).
	if CheatState.stamina_infinite():
		return true
	if current_stamina < amount:
		return false
	current_stamina -= amount
	stamina_changed.emit(current_stamina, max_stamina)
	return true


## Spends `amount` magic, returning false (and spending nothing) when there isn't enough.
func spend_magic(amount: int) -> bool:
	if amount <= 0:
		return true
	# Cheat: poweroverwhelming / godmode — the magick bar never drains (spend always succeeds).
	if CheatState.magick_infinite():
		return true
	if current_magic < amount:
		return false
	current_magic -= amount
	magic_changed.emit(current_magic, max_magic)
	return true


func restore_stamina(amount: int) -> void:
	if amount <= 0:
		return
	var before: int = current_stamina
	current_stamina = mini(max_stamina, current_stamina + amount)
	if current_stamina != before:
		stamina_changed.emit(current_stamina, max_stamina)


func restore_magic(amount: int) -> void:
	if amount <= 0:
		return
	var before: int = current_magic
	current_magic = mini(max_magic, current_magic + amount)
	if current_magic != before:
		magic_changed.emit(current_magic, max_magic)


func set_max_stamina(value: int) -> void:
	max_stamina = maxi(1, value)
	current_stamina = mini(current_stamina, max_stamina)
	stamina_changed.emit(current_stamina, max_stamina)


func set_max_magic(value: int) -> void:
	max_magic = maxi(1, value)
	current_magic = mini(current_magic, max_magic)
	magic_changed.emit(current_magic, max_magic)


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
	# Gluttony perks: Gourmand/Feast scale food healing; Overindulge/Herbalist scale herb potency/duration.
	var healed: int = int(round(int(item.get("food_health", 0)) * SkillEffects.get_mult(SkillEffectDef.Channel.FOOD_HEAL)))
	if healed > 0:
		heal(healed)

	var effect_id: String = item.get("herb_effect", "")
	if not effect_id.is_empty():
		var data: Dictionary = ItemDatabase.HERB_EFFECTS.get(effect_id, {})
		var potency: int = int(round(int(data.get("potency", 0)) * SkillEffects.get_mult(SkillEffectDef.Channel.HERB_POTENCY)))
		var duration: float = float(data.get("duration", 0.0)) * SkillEffects.get_mult(SkillEffectDef.Channel.HERB_DURATION)
		apply_effect(effect_id, potency, duration)

	# Gluttony "Well Fed": eating any food grants a short health-regen buff on top.
	if SkillEffects.has_flag(SkillEffectDef.Channel.WELL_FED):
		apply_effect("regen", 4, 8.0)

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
	return {
		"max_health": max_health, "current_health": current_health,
		"max_stamina": max_stamina, "current_stamina": current_stamina,
		"max_magic": max_magic, "current_magic": current_magic,
		"effects": effects,
	}


func deserialize(data: Dictionary) -> void:
	max_health = int(data.get("max_health", DEFAULT_MAX_HEALTH))
	current_health = int(data.get("current_health", max_health))
	max_stamina = int(data.get("max_stamina", DEFAULT_MAX_STAMINA))
	current_stamina = int(data.get("current_stamina", max_stamina))
	max_magic = int(data.get("max_magic", DEFAULT_MAX_MAGIC))
	current_magic = int(data.get("current_magic", max_magic))
	_effects.clear()
	for saved: Dictionary in data.get("effects", []):
		apply_effect(String(saved.get("effect_id", "")), int(saved.get("potency", 0)), float(saved.get("remaining", 0.0)))
	health_changed.emit(current_health, max_health)
	stamina_changed.emit(current_stamina, max_stamina)
	magic_changed.emit(current_magic, max_magic)
