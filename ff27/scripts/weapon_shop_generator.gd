## WeaponShopGenerator — rolls random "single_blade" weapon permutations for the dockside weapons vendor.
##
## Each offer is a plain Dictionary { weapon_type, components{class->component_id}, name, price } — the
## vendor panel previews it via WeaponAssembler and, on purchase, grants it via BlacksmithManager.grant().
## Everything is deterministic from a seed (project convention: shops don't reroll on save/reload).
##
## Names are LOOSELY composition-based: the blade's tint picks the adjective, the blade style the noun,
## and a present guard occasionally adds a flourish — e.g. "Obsidian Dagger", "Gilded Saber of the Tides",
## "The Corsair Cutlass". Pricing scales with the tints used (obsidian/gold cost more) + the blade style.
class_name WeaponShopGenerator

const FAMILY: StringName = &"single_blade"

## Chance an optional class is rolled into a generated weapon.
const GUARD_CHANCE: float = 0.85
const GRIP_CHANCE: float = 0.35

## Per-tint price weight (summed across the chosen handle/guard/blade) and the per-blade-style bonus.
const TINT_VALUE: Dictionary = {"wood": 0, "iron": 25, "gold": 70, "obsidian": 90}
const STYLE_BONUS: Dictionary = {"sword": 40, "knife": 20, "dagger": 0}
const PRICE_BASE: int = 120

const ADJ: Dictionary = {
	"wood": ["Oaken", "Timberwrought", "Wayfarer's"],
	"iron": ["Iron", "Tempered", "Grey"],
	"gold": ["Gilded", "Golden", "Aureate"],
	"obsidian": ["Obsidian", "Onyx", "Shadowforged"],
}
const BLADE_NOUN: Dictionary = {
	"sword": ["Sword", "Blade", "Saber"],
	"dagger": ["Dagger", "Dirk", "Stiletto"],
	"knife": ["Knife", "Shiv", "Kris"],
}
const GUARD_WORD: Dictionary = {
	"basic": ["Sentinel", "Ward"],
	"cutlass": ["Corsair", "Cutlass"],
	"wide": ["Bulwark", "Broadguard"],
}
const EPITHET: Array[String] = [
	"of the Tides", "of the Dock", "of the Deep", "of the Isles", "of the Gale", "of Saltwind",
]


## `count` deterministic weapon offers for the given seed. Each: { weapon_type, components, name, price }.
static func generate(seed_value: int, count: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + 5171
	var offers: Array[Dictionary] = []
	for i in range(count):
		var comps: Dictionary = _roll_components(rng)
		if comps.is_empty():
			continue   # registry not loaded / no single_blade parts
		offers.append({
			"weapon_type": FAMILY,
			"components": comps,
			"name": _compose_name(rng, comps),
			"price": _price(comps, rng),
		})
	return offers


## Picks one random component per required class (handle, blade) and rolls the optional guard / grip.
static func _roll_components(rng: RandomNumberGenerator) -> Dictionary:
	var comps: Dictionary = {}
	for cls: StringName in [&"handle", &"blade"]:
		var pick: WeaponComponent = _pick(cls, rng)
		if pick == null:
			return {}
		comps[String(cls)] = String(pick.id)
	if rng.randf() < GUARD_CHANCE:
		var g: WeaponComponent = _pick(&"guard", rng)
		if g != null:
			comps["guard"] = String(g.id)
	if rng.randf() < GRIP_CHANCE:
		var gr: WeaponComponent = _pick(&"grip", rng)
		if gr != null:
			comps["grip"] = String(gr.id)
	return comps


static func _pick(cls: StringName, rng: RandomNumberGenerator) -> WeaponComponent:
	var options: Array[WeaponComponent] = WeaponComponentRegistry.by_class(cls, FAMILY)
	if options.is_empty():
		return null
	return options[rng.randi() % options.size()]


# ── Naming ───────────────────────────────────────────────────────────────────────────────────────

## The tint suffix of an sb_* id ("sb_blade_sword_obsidian" -> "obsidian"), or "" if unknown.
static func _tint_of(component_id: String) -> String:
	var parts: PackedStringArray = component_id.split("_")
	var last: String = parts[parts.size() - 1] if parts.size() > 0 else ""
	return last if TINT_VALUE.has(last) else ""


## The style token of a guard/blade id ("sb_blade_sword_obsidian" -> "sword"), or "" for the handle.
static func _style_of(component_id: String) -> String:
	var parts: PackedStringArray = component_id.split("_")
	# sb_<class>_<style>_<tint> => style is parts[2]; sb_handle_<tint> has no style.
	if parts.size() >= 4:
		return parts[2]
	return ""


static func _compose_name(rng: RandomNumberGenerator, comps: Dictionary) -> String:
	var blade_id: String = str(comps.get("blade", ""))
	var blade_tint: String = _tint_of(blade_id)
	var blade_style: String = _style_of(blade_id)
	var adj: String = _one(ADJ.get(blade_tint, ["Wandering"]), rng)
	var noun: String = _one(BLADE_NOUN.get(blade_style, ["Blade"]), rng)
	var has_guard: bool = comps.has("guard")
	var guard_style: String = _style_of(str(comps.get("guard", ""))) if has_guard else ""

	var roll: int = rng.randi() % 5
	if roll == 0:
		return "%s %s %s" % [adj, noun, _one(EPITHET, rng)]
	if roll == 1 and has_guard:
		return "The %s %s" % [_one(GUARD_WORD.get(guard_style, ["Guarded"]), rng), noun]
	if roll == 2 and has_guard:
		return "%s %s" % [adj, _one(GUARD_WORD.get(guard_style, ["Ward"]), rng)]
	return "%s %s" % [adj, noun]


static func _one(arr: Array, rng: RandomNumberGenerator) -> String:
	if arr.is_empty():
		return ""
	return str(arr[rng.randi() % arr.size()])


# ── Pricing ──────────────────────────────────────────────────────────────────────────────────────

static func _price(comps: Dictionary, rng: RandomNumberGenerator) -> int:
	var total: int = PRICE_BASE
	for cls: Variant in comps:
		total += int(TINT_VALUE.get(_tint_of(str(comps[cls])), 0))
	total += int(STYLE_BONUS.get(_style_of(str(comps.get("blade", ""))), 0))
	total += rng.randi_range(0, 40)
	return int(round(total / 5.0)) * 5   # round to the nearest 5 credits
