## WeaponShopGenerator — rolls random weapon permutations across ALL melee families for the dockside
## weapons vendor (a dev/test tool: the panel shows 50 unique offers + a Refresh button to re-roll).
##
## Each offer is a plain Dictionary { weapon_type, components{slot->component_id}, name, price } — the
## vendor previews it via WeaponAssembler and, on purchase, grants it via BlacksmithManager.grant().
## Components are keyed by SLOT (handle/blade/guard, haft/side1, long_haft/side1/side2, pole/end1/end2) and
## the option pool is resolved per slot via BlacksmithDatabase.class_for_slot (side1/2->head, end1/2->end),
## so the assembler's slot-aware mounting (side2 mirror, end2 butt) works. Deterministic from a seed.
##
## Names derive from the chosen STRIKER (blade/head/end) — its composition picks the adjective and its
## archetype the noun ("Silver Zweihander", "Obsidian Glaive of the Tides", "Iron Mace") — with a generic
## family fallback for striker-less builds (a bare-pole "Quarterstaff").
class_name WeaponShopGenerator

## The melee families the vendor offers (excludes the ranged families + the arrow ammo family).
const MELEE_FAMILIES: Array[StringName] = [
	&"single_blade", &"double_blade", &"single_hafted", &"double_hafted", &"polearm"]

## Chance an optional slot (guard / side2 / end1 / end2) is rolled in.
const OPTIONAL_CHANCE: float = 0.75

## Composition suffix set (last id token), shared by the namer + pricing.
const COMPOSITIONS: Array[String] = ["wood", "iron", "steel", "gold", "silver", "obsidian"]
## Slots that carry a damage profile (the "striker"), in naming-preference order.
const STRIKER_SLOTS: Array[String] = ["blade", "side1", "end1", "side2", "end2"]

const PRICE_BASE: int = 120
const COMPOSITION_VALUE: Dictionary = {
	"wood": 0, "iron": 25, "steel": 60, "gold": 70, "silver": 80, "obsidian": 90,
}

const ADJ: Dictionary = {
	"wood": ["Oaken", "Timberwrought", "Wayfarer's"],
	"iron": ["Iron", "Tempered", "Grey"],
	"steel": ["Steel", "Honed", "Keen"],
	"gold": ["Gilded", "Golden", "Aureate"],
	"silver": ["Silver", "Argent", "Moonlit"],
	"obsidian": ["Obsidian", "Onyx", "Shadowforged"],
}
const EPITHET: Array[String] = [
	"of the Tides", "of the Dock", "of the Deep", "of the Isles", "of the Gale", "of Saltwind",
]
const FAMILY_NOUN: Dictionary = {
	&"single_blade": "Blade", &"double_blade": "Greatblade", &"single_hafted": "Axe",
	&"double_hafted": "Pollaxe", &"polearm": "Polearm",
}


## `count` UNIQUE deterministic weapon offers for the given seed, round-robined across the melee families
## and deduped by (family + components) signature. Each: { weapon_type, components, name, price }.
static func generate(seed_value: int, count: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + 5171
	var offers: Array[Dictionary] = []
	var seen: Dictionary = {}
	var fi: int = 0
	var attempts: int = 0
	var max_attempts: int = count * 40
	while offers.size() < count and attempts < max_attempts:
		attempts += 1
		var family: StringName = MELEE_FAMILIES[fi % MELEE_FAMILIES.size()]
		fi += 1
		var comps: Dictionary = _roll_components(family, rng)
		if comps.is_empty():
			continue
		var sig: String = _signature(family, comps)
		if seen.has(sig):
			continue
		seen[sig] = true
		offers.append({
			"weapon_type": family,
			"components": comps,
			"name": _compose_name(rng, family, comps),
			"price": _price(comps, rng),
		})
	return offers


## A stable signature for dedup: family + each "slot=id" pair in sorted order.
static func _signature(family: StringName, comps: Dictionary) -> String:
	var keys: Array = comps.keys()
	keys.sort()
	var parts: PackedStringArray = PackedStringArray()
	for k: Variant in keys:
		parts.append("%s=%s" % [str(k), str(comps[k])])
	return "%s|%s" % [str(family), "|".join(parts)]


## Picks one component per required slot and rolls each optional slot; keys the dict by SLOT, resolving the
## option pool through class_for_slot (so side1/side2 draw from heads, end1/end2 from ends). {} on failure.
static func _roll_components(family: StringName, rng: RandomNumberGenerator) -> Dictionary:
	var t: Dictionary = BlacksmithDatabase.template(family)
	if t.is_empty():
		return {}
	var comps: Dictionary = {}
	for slot: StringName in t["classes"]["required"]:
		var pick: WeaponComponent = _pick(BlacksmithDatabase.class_for_slot(slot), family, rng)
		if pick == null:
			return {}
		comps[String(slot)] = String(pick.id)
	for slot: StringName in t["classes"]["optional"]:
		if rng.randf() < OPTIONAL_CHANCE:
			var g: WeaponComponent = _pick(BlacksmithDatabase.class_for_slot(slot), family, rng)
			if g != null:
				comps[String(slot)] = String(g.id)
	return comps


static func _pick(cls: StringName, family: StringName, rng: RandomNumberGenerator) -> WeaponComponent:
	var options: Array[WeaponComponent] = WeaponComponentRegistry.by_class(cls, family)
	if options.is_empty():
		return null
	return options[rng.randi() % options.size()]


# ── Naming ───────────────────────────────────────────────────────────────────────────────────────

## The chosen striker component id (blade/head/end), or "" for a striker-less build (bare-pole staff).
static func _striker_id(comps: Dictionary) -> String:
	for slot: String in STRIKER_SLOTS:
		if comps.has(slot):
			return str(comps[slot])
	return ""


## The composition suffix of a striker id ("blade_zweihander_iron" -> "iron"), or "".
static func _composition_of(sid: String) -> String:
	var parts: PackedStringArray = sid.split("_")
	if parts.size() >= 2 and COMPOSITIONS.has(parts[parts.size() - 1]):
		return parts[parts.size() - 1]
	return ""


## The archetype words of a striker id ("end_poleaxe_blade_silver" -> "poleaxe blade"): drop the class
## prefix + any composition suffix, join the middle tokens.
static func _archetype_of(sid: String) -> String:
	var parts: Array = Array(sid.split("_"))
	if not parts.is_empty():
		parts.pop_front()   # class prefix (blade/head/end)
	if not parts.is_empty() and COMPOSITIONS.has(str(parts[parts.size() - 1])):
		parts.pop_back()    # composition suffix
	return " ".join(parts)


static func _compose_name(rng: RandomNumberGenerator, family: StringName, comps: Dictionary) -> String:
	var fam_noun: String = str(FAMILY_NOUN.get(family, String(family).capitalize()))
	var sid: String = _striker_id(comps)
	if sid == "":
		# Striker-less build — a bare pole is a quarterstaff.
		return "Quarterstaff" if family == &"polearm" else fam_noun
	var adj: String = _one(ADJ.get(_composition_of(sid), ["Wandering"]), rng)
	var arch: String = _archetype_of(sid)
	var noun: String = arch.capitalize() if arch != "" else fam_noun
	if rng.randi() % 4 == 0:
		return "%s %s %s" % [adj, noun, _one(EPITHET, rng)]
	return "%s %s" % [adj, noun]


static func _one(arr: Array, rng: RandomNumberGenerator) -> String:
	if arr.is_empty():
		return ""
	return str(arr[rng.randi() % arr.size()])


# ── Pricing ──────────────────────────────────────────────────────────────────────────────────────

static func _price(comps: Dictionary, rng: RandomNumberGenerator) -> int:
	var total: int = PRICE_BASE
	total += int(COMPOSITION_VALUE.get(_composition_of(_striker_id(comps)), 0))
	total += comps.size() * 15   # more parts = pricier
	total += rng.randi_range(0, 40)
	return int(round(total / 5.0)) * 5   # round to the nearest 5 credits
