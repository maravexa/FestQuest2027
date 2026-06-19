## EIGodAbilities — the player-deity's 8 god abilities, sourced from the faction's SPECIAL cards.
##
## Up to 8 abilities (keys 1–8), each with a 120-second cooldown. Casting applies an area damage
## (enemies) or heal (friendlies) at a ground point, reusing the world's radius query. The targeting
## reticle/preview is owned by EIAbilityTargeter; this class owns the data, cooldowns, and resolution.
##
## Unlocking has two modes (chosen by init_from_specials' `gated`):
##   • RESEARCH-GATED — when the faction authored UNLOCK_GOD_ABILITY research (two SPECIAL nodes per civ
##     level on the command center). Abilities start LOCKED; researching a special's node reveals it
##     (unlock_by_card_id). This is the authored path the Research Tree Editor builds.
##   • LEGACY (fallback) — a faction with no god-unlock research keeps the original behaviour: the
##     COMMON tier's two start unlocked and two more reveal per civ level-up (unlock_for_tier), so the
##     shipped guilds still get their abilities without authored research.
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
## Per-slot unlocked flag (parallel to `slots`) — the source of truth for is_unlocked().
var _unlocked: Array[bool] = []
## When true, abilities start LOCKED and are revealed ONLY by researching their SPECIAL card at the
## command center (EIFactionState drives unlock_by_card_id on research completion). When false — a
## faction that authored no god-unlock research, i.e. the shipped default — they fall back to the legacy
## per-civ-tier reveal so the built-in guilds keep their god abilities. Set by init_from_specials.
var research_gated: bool = false
## Cached count of unlocked slots (recomputed on every change; handy for "X / 8"-style reads).
var unlocked_count: int = 0


## Build the ability slots from the faction's SPECIAL cards. `gated` makes them research-gated (all
## start locked); otherwise the COMMON tier's two start unlocked and the rest reveal per civ level-up.
func init_from_specials(faction_id: int, special_cards: Array, gated: bool = false) -> void:
	faction = faction_id
	research_gated = gated
	slots.clear()
	_cooldown.clear()
	_unlocked.clear()
	var idx: int = 0
	for card in special_cards:
		if idx >= SLOT_COUNT:
			break
		if card == null or card.card_class != Constants.CardClass.SPECIAL:
			continue
		slots.append(_make_def(card, idx))
		_cooldown.append(0.0)
		_unlocked.append(false)
		idx += 1
	# Research-gated → everything starts locked (researched at the command center). Otherwise fall back
	# to the legacy reveal: start with the COMMON tier's two abilities unlocked.
	if not research_gated:
		_unlock_first(ABILITIES_PER_TIER)
	_recount()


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


## Legacy per-tier reveal (only used when NOT research_gated): reveal the first (tier_idx+1)·2 abilities
## on each civ level-up. Research-gated factions ignore this — their abilities unlock via research.
func unlock_for_tier(tier: int) -> void:
	var tier_idx: int = EILibrary.CIV_TIERS.find(tier)
	if tier_idx < 0:
		return
	var before: int = unlocked_count
	_unlock_first((tier_idx + 1) * ABILITIES_PER_TIER)
	_recount()
	if unlocked_count > before:
		unlocked_changed.emit(unlocked_count)


## Research-gated reveal: unlock the ability slot whose SPECIAL card matches `card_id` (the card a
## completed research item was seeded from). Idempotent; no-op when no slot matches / already unlocked.
func unlock_by_card_id(card_id: StringName) -> void:
	if card_id == &"":
		return
	for i in range(slots.size()):
		if slots[i] != null and slots[i].card_id == card_id and i < _unlocked.size() and not _unlocked[i]:
			_unlocked[i] = true
			_recount()
			unlocked_changed.emit(unlocked_count)
			return


## Mark the first `n` slots unlocked (legacy/fallback path). Never re-locks an already-unlocked slot.
func _unlock_first(n: int) -> void:
	for i in range(mini(n, _unlocked.size())):
		_unlocked[i] = true


## Recompute the cached unlocked_count from the per-slot flags.
func _recount() -> void:
	var c: int = 0
	for u in _unlocked:
		if u:
			c += 1
	unlocked_count = c


func is_unlocked(slot: int) -> bool:
	return slot >= 0 and slot < _unlocked.size() and _unlocked[slot]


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
