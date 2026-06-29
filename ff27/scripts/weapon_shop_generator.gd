## WeaponShopGenerator — rolls random "single_blade" weapon permutations for the dockside weapons vendor.
##
## Each offer is a plain Dictionary { weapon_type, components{class->component_id}, name, price } — the
## vendor panel previews it via WeaponAssembler and, on purchase, grants it via BlacksmithManager.grant().
## Everything is deterministic from a seed (project convention: shops don't reroll on save/reload).
##
## Names are LOOSELY composition-based: the blade's COMPOSITION (wood/iron/gold/obsidian/silver/steel)
## picks the adjective, the blade ARCHETYPE the noun, and a present guard occasionally adds a flourish —
## e.g. "Obsidian Cutlass", "Gilded Rapier of the Tides", "The Corsair Falchion". Pricing scales with the
## composition (silver/obsidian/gold cost more) + the blade archetype.
class_name WeaponShopGenerator

const FAMILY: StringName = &"single_blade"

## Chance the optional guard is rolled into a generated weapon.
const GUARD_CHANCE: float = 0.85

## Per-composition price weight + the per-blade-archetype bonus.
const COMPOSITION_VALUE: Dictionary = {
	"wood": 0, "iron": 25, "steel": 60, "gold": 70, "silver": 80, "obsidian": 90,
}
const ARCHETYPE_BONUS: Dictionary = {
	"cutlass": 30, "hanger": 15, "saber": 35, "backsword": 30, "broadsword": 45,
	"rapier": 40, "smallsword": 20, "falchion": 35, "estoc": 40,
}
const PRICE_BASE: int = 120

const ADJ: Dictionary = {
	"wood": ["Oaken", "Timberwrought", "Wayfarer's"],
	"iron": ["Iron", "Tempered", "Grey"],
	"steel": ["Steel", "Honed", "Keen"],
	"gold": ["Gilded", "Golden", "Aureate"],
	"silver": ["Silver", "Argent", "Moonlit"],
	"obsidian": ["Obsidian", "Onyx", "Shadowforged"],
}
const BLADE_NOUN: Dictionary = {
	"cutlass": ["Cutlass", "Saber"],
	"hanger": ["Hanger", "Cutter"],
	"saber": ["Saber", "Sabre"],
	"backsword": ["Backsword", "Broadblade"],
	"broadsword": ["Broadsword", "Greatblade"],
	"rapier": ["Rapier", "Foil"],
	"smallsword": ["Smallsword", "Court Blade"],
	"falchion": ["Falchion", "Cleaver"],
	"estoc": ["Estoc", "Tuck"],
}
const GUARD_WORD: Dictionary = {
	"cross": ["Sentinel", "Ward"],
	"knuckle": ["Corsair", "Bowguard"],
	"shell": ["Shellguard", "Tideward"],
	"swept": ["Duelist", "Swept"],
	"cup": ["Cupward", "Bell"],
	"basket": ["Highlander", "Basket"],
	"naval_bowl": ["Admiral", "Bowguard"],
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


## Picks one random component per required class (handle, blade) and rolls the optional guard.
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
	return comps


static func _pick(cls: StringName, rng: RandomNumberGenerator) -> WeaponComponent:
	var options: Array[WeaponComponent] = WeaponComponentRegistry.by_class(cls, FAMILY)
	if options.is_empty():
		return null
	return options[rng.randi() % options.size()]


# ── Naming ───────────────────────────────────────────────────────────────────────────────────────

## The composition of a blade id ("blade_cutlass_obsidian" -> "obsidian"), or "" if not a 3-token blade.
static func _composition_of(blade_id: String) -> String:
	var parts: PackedStringArray = blade_id.split("_")
	if parts.size() >= 3 and parts[0] == "blade":
		return parts[parts.size() - 1]
	return ""


## The blade archetype ("blade_cutlass_obsidian" -> "cutlass"). Blade archetypes are single-token.
static func _blade_archetype(blade_id: String) -> String:
	var parts: PackedStringArray = blade_id.split("_")
	return parts[1] if parts.size() >= 2 else ""


## The guard archetype ("guard_naval_bowl" -> "naval_bowl"). May be multi-token, so strip the prefix.
static func _guard_archetype(guard_id: String) -> String:
	return guard_id.trim_prefix("guard_")


static func _compose_name(rng: RandomNumberGenerator, comps: Dictionary) -> String:
	var blade_id: String = str(comps.get("blade", ""))
	var blade_comp: String = _composition_of(blade_id)
	var blade_arch: String = _blade_archetype(blade_id)
	var adj: String = _one(ADJ.get(blade_comp, ["Wandering"]), rng)
	var noun: String = _one(BLADE_NOUN.get(blade_arch, ["Blade"]), rng)
	var has_guard: bool = comps.has("guard")
	var guard_arch: String = _guard_archetype(str(comps.get("guard", ""))) if has_guard else ""

	var roll: int = rng.randi() % 5
	if roll == 0:
		return "%s %s %s" % [adj, noun, _one(EPITHET, rng)]
	if roll == 1 and has_guard:
		return "The %s %s" % [_one(GUARD_WORD.get(guard_arch, ["Guarded"]), rng), noun]
	if roll == 2 and has_guard:
		return "%s %s" % [adj, _one(GUARD_WORD.get(guard_arch, ["Ward"]), rng)]
	return "%s %s" % [adj, noun]


static func _one(arr: Array, rng: RandomNumberGenerator) -> String:
	if arr.is_empty():
		return ""
	return str(arr[rng.randi() % arr.size()])


# ── Pricing ──────────────────────────────────────────────────────────────────────────────────────

static func _price(comps: Dictionary, rng: RandomNumberGenerator) -> int:
	var blade_id: String = str(comps.get("blade", ""))
	var total: int = PRICE_BASE
	total += int(COMPOSITION_VALUE.get(_composition_of(blade_id), 0))
	total += int(ARCHETYPE_BONUS.get(_blade_archetype(blade_id), 0))
	total += rng.randi_range(0, 40)
	return int(round(total / 5.0)) * 5   # round to the nearest 5 credits
