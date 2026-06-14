## EIGodAbilities — the player-deity's 8 god abilities, sourced from the faction's SPECIAL cards.
##
## Two abilities unlock per civilization tier (COMMON→EXOTIC = 8 total → keys 1–8). Each has a
## 120-second cooldown. Casting applies an area damage (enemies) or heal (friendlies) at a ground
## point, reusing the world's radius query. The targeting reticle/preview is owned by
## EIAbilityTargeter; this class owns the data, cooldowns, and effect resolution.
class_name EIGodAbilities
extends RefCounted

signal cooldowns_changed
signal unlocked_changed(count: int)

const SLOT_COUNT: int = 8
const ABILITIES_PER_TIER: int = 2

var faction: int = 0
## EIGodAbilityDef per slot (size up to SLOT_COUNT).
var slots: Array[EIGodAbilityDef] = []
## Remaining cooldown per slot (seconds).
var _cooldown: Array[float] = []
## How many slots are currently unlocked (grows with civ tier).
var unlocked_count: int = 0


func init_from_specials(faction_id: int, special_cards: Array) -> void:
	faction = faction_id
	slots.clear()
	_cooldown.clear()
	var idx: int = 0
	for card in special_cards:
		if idx >= SLOT_COUNT:
			break
		if card == null or card.card_class != Constants.CardClass.SPECIAL:
			continue
		slots.append(_make_def(card, idx))
		_cooldown.append(0.0)
		idx += 1
	# Start with the COMMON tier's two abilities unlocked.
	unlocked_count = mini(ABILITIES_PER_TIER, slots.size())


func _make_def(card: CardDefinition, slot_index: int) -> EIGodAbilityDef:
	var d := EIGodAbilityDef.new()
	d.card_id = card.id
	d.display_name = card.card_name
	var ability: CardAbility = card.get_special_ability()
	var element: int = ability.element if ability != null else Constants.ElementType.PHYSICAL
	d.element = element
	var dmg: int = card.attack
	if ability != null:
		dmg += ability.damage_modifier
	d.power = maxi(abs(dmg) * 4 + 15, 15)
	d.is_heal = element == Constants.ElementType.HEAL \
		or card.special_target_type == Constants.SpecialTarget.ALL_ALLIES \
		or card.special_target_type == Constants.SpecialTarget.SINGLE_ALLY \
		or card.special_target_type == Constants.SpecialTarget.SPLASH_ALLY
	d.radius = 5.0 + float(maxi(card.splash_radius, 0)) * 2.0
	d.cooldown = 120.0
	# Two per tier, in slot order.
	d.unlock_tier = EILibrary.CIV_TIERS[mini(slot_index / ABILITIES_PER_TIER, EILibrary.CIV_TIERS.size() - 1)]
	return d


## Called on each civ level-up to reveal the next two abilities.
func unlock_for_tier(tier: int) -> void:
	var tier_idx: int = EILibrary.CIV_TIERS.find(tier)
	if tier_idx < 0:
		return
	var target: int = mini((tier_idx + 1) * ABILITIES_PER_TIER, slots.size())
	if target > unlocked_count:
		unlocked_count = target
		unlocked_changed.emit(unlocked_count)


func is_unlocked(slot: int) -> bool:
	return slot >= 0 and slot < unlocked_count


func get_def(slot: int) -> EIGodAbilityDef:
	if slot < 0 or slot >= slots.size():
		return null
	return slots[slot]


func can_cast(slot: int) -> bool:
	return is_unlocked(slot) and slot < _cooldown.size() and _cooldown[slot] <= 0.0


func cooldown_remaining(slot: int) -> float:
	if slot < 0 or slot >= _cooldown.size():
		return 0.0
	return maxf(_cooldown[slot], 0.0)


## Cast slot at a ground point. world must expose apply_area_effect(faction, pos, def).
## Returns true if the cast went off.
func cast(slot: int, world, target_pos: Vector3) -> bool:
	if not can_cast(slot):
		return false
	var d: EIGodAbilityDef = slots[slot]
	if world != null and world.has_method("apply_area_effect"):
		world.apply_area_effect(faction, target_pos, d)
	_cooldown[slot] = d.cooldown
	cooldowns_changed.emit()
	return true


func tick(delta: float) -> void:
	var any: bool = false
	for i in range(_cooldown.size()):
		if _cooldown[i] > 0.0:
			_cooldown[i] = maxf(_cooldown[i] - delta, 0.0)
			any = true
	if any:
		cooldowns_changed.emit()
