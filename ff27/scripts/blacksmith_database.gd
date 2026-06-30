## BlacksmithDatabase — static config for the Blacksmith: the weapon TEMPLATES (which component classes
## each weapon type uses, plus how the assembled weapon mounts) and the DISASSEMBLY map (which existing
## gear breaks down into which components). Pure data, mirrors RecipeDatabase.
##
## The component ids referenced here must match the WeaponComponent .tres ids written by
## tools/blender/register_weapon_components.py.
class_name BlacksmithDatabase

## weapon_type -> {
##   classes:  { required: [class…], optional: [class…] },   # which component slots this type has
##   slot:     EquipmentData.Slot,                            # equip slot for the assembled weapon
##   attach:   StringName,                                    # mount point (RightHand)
##   model_height: float,                                     # whole-assembly fit height
##   hands:    int,                                           # 1 = one-handed (WEAPON), 2 = two-handed (TWO_HANDED)
## }
## Invariant: hands == 2 ⟺ slot == TWO_HANDED (the offhand lock keys off the slot — see EquipmentMgr).
##
## Held-grip nudge (WeaponBlueprint.model_pos) baked into every assembled weapon so the assembly's grip
## lines up with the hand bone. Tuned on the one-handed blades and reused for the two-handed weapons —
## they all mount RightHand with the same grip convention, so the same hand offset applies. Shared by
## the editor (Save-to-Core), the forge path, and the save-restore default so all three stay in lockstep.
const HELD_GRIP_NUDGE: Vector3 = Vector3(0.09, -0.02, -0.06)

const WEAPON_TEMPLATES: Dictionary = {
	# Single-Blade: the canonical one-handed type. Built from the generated low-poly archetype components
	# (handle / guard / blade); blades come in six compositions (wood/iron/gold/obsidian/silver/steel). The
	# optional procedural grip was removed 2026-06-29 — handle + guard + blade is the whole weapon now.
	&"single_blade": {
		"classes": {"required": [&"handle", &"blade"], "optional": [&"guard"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.8, "hands": 1,
	},
	# Double-Blade: a two-handed greatsword. handle / guard / blade like single_blade, but no shield (2H)
	# and an offense premium in the blade data. Phase 1J.
	&"double_blade": {
		"classes": {"required": [&"handle", &"blade"], "optional": [&"guard"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.4, "hands": 2,
	},
	# Single-Hafted: a one-handed axe / mace / hammer — a haft plus ONE head (side1) drawn from the shared
	# head pool (also usable on double_hafted). Phase 1J.
	&"single_hafted": {
		"classes": {"required": [&"haft", &"side1"], "optional": []},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.6, "hands": 1,
	},
	# Double-Hafted: a two-handed hafted weapon — a long haft plus a primary head (side1) and an OPTIONAL
	# second head (side2), heads mixable (e.g. axe + hammer = pollaxe). Shared head pool. Phase 1J.
	&"double_hafted": {
		"classes": {"required": [&"long_haft", &"side1"], "optional": [&"side2"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.6, "hands": 2,
	},
	# Polearm: two-handed reach — a pole plus a primary end attachment (end1) and an OPTIONAL rear end
	# (end2) for double-ended builds. Phase 1J.
	&"polearm": {
		"classes": {"required": [&"pole"], "optional": [&"end1", &"end2"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.9, "hands": 2,
	},
	# ── Ranged (Phase 2) ────────────────────────────────────────────────────────────────────────────
	# Firearms = handle + barrel (+ optional sights); bows = handle + limbs + string. Each family is a
	# distinct ARCHETYPE: this template fixes ASSEMBLY (classes / slot / hands / mount); the per-family
	# ranged TUNING (load capacity, reload, power, accepted ammo, misfire, special behaviour) lives in
	# RangedConstants.ARCHETYPES. Behaviour is flag-gated behind OverworldRanged (RANGED_ENABLED) — until
	# lit, a forged firearm assembles + equips as a weak melee club (no blade profile → legacy int path).
	&"pistol": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.45, "hands": 1,
	},
	&"double_barrel": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.5, "hands": 1,
	},
	&"musket": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.3, "hands": 2,
	},
	&"blunderbuss": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.1, "hands": 2,
	},
	&"hand_cannon": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.0, "hands": 2,
	},
	&"spy_musket": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.5, "hands": 2,
	},
	&"flamespitter": {
		"classes": {"required": [&"handle", &"barrel"], "optional": [&"sights"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.2, "hands": 2,
	},
	&"bow": {
		"classes": {"required": [&"handle", &"limbs", &"string"], "optional": []},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.4, "hands": 2,
	},
	# Arrows are AUTHORED here (head + shaft + optional fletching) so the Blacksmith can assemble + preview
	# them, but a FORGED arrow yields an AmmoDefinition (a consumable), not a hand-equipped weapon — the
	# forge path special-cases the arrow family (P2-G). Slot QUIVER marks it as non-hand gear.
	&"arrow": {
		"classes": {"required": [&"head", &"shaft"], "optional": [&"fletching"]},
		"slot": EquipmentData.Slot.QUIVER, "attach": &"RightHand", "model_height": 0.8, "hands": 1,
	},
	# The legacy axe / spear / hammer / bow families (split from third-party source art) were retired —
	# single_blade + the Phase 1J families (double_blade / single_hafted / double_hafted / polearm) are the
	# weapon families now.
}

## Editor TABS group the weapon types into CATEGORIES so the firearm families consolidate: within a
## firearm category the BARREL choice picks the actual weapon family (its weapon_families[0]) — e.g. the
## Pistols tab offers single + double pistol barrels and the chosen barrel decides pistol vs double_barrel.
## Melee + bow categories hold a single family (1:1 with their type). The Ammo category is special-cased by
## the editor (it builds ammo, not a hand weapon). `members[0]` is the default family when a tab opens.
const CATEGORIES: Array[Dictionary] = [
	{"key": &"single_blade", "label": "Single Blade", "members": [&"single_blade"]},
	{"key": &"double_blade", "label": "Double Blade", "members": [&"double_blade"]},
	{"key": &"single_hafted", "label": "Single Hafted", "members": [&"single_hafted"]},
	{"key": &"double_hafted", "label": "Double Hafted", "members": [&"double_hafted"]},
	{"key": &"polearm", "label": "Polearm", "members": [&"polearm"]},
	{"key": &"pistols", "label": "Pistols", "members": [&"pistol", &"double_barrel"]},
	{"key": &"musket", "label": "Musket", "members": [&"musket", &"blunderbuss"]},
	{"key": &"special", "label": "Special", "members": [&"hand_cannon", &"flamespitter", &"spy_musket"]},
	{"key": &"bow", "label": "Bow", "members": [&"bow"]},
	{"key": &"ammo", "label": "Ammo", "members": [&"arrow"]},
]


## The editor tab categories, in authored order.
static func categories() -> Array[Dictionary]:
	return CATEGORIES


## The weapon families a category groups (the default is members[0]). Empty for an unknown key.
static func category_members(key: StringName) -> Array[StringName]:
	for cat: Dictionary in CATEGORIES:
		if StringName(cat["key"]) == key:
			var out: Array[StringName] = []
			for m: StringName in cat["members"]:
				out.append(m)
			return out
	return []


## The category a weapon family belongs to (its tab), or &"" when none groups it.
static func category_of(family: StringName) -> StringName:
	for cat: Dictionary in CATEGORIES:
		if (cat["members"] as Array).has(family):
			return StringName(cat["key"])
	return &""


## Existing equipment item_id -> the component ids it yields when disassembled at the Blacksmith. The
## legacy one-piece weapons were removed, so there is nothing to break down (kept for the modding seam +
## future re-population). Everything not listed is non-disassemblable.
const DISASSEMBLY: Dictionary = {}


## Some SLOTS share one component pool: a weapon can have several head/end POSITIONS (side1/side2,
## end1/end2) all filled from a single class of part. This maps such a slot name to the component_class
## its parts actually carry, so one shared head/end record fits multiple positions. Slots not listed use
## their own name as the class (the common case: handle, guard, blade, haft, pole, …).
const SLOT_CLASS_ALIAS: Dictionary = {
	&"side1": &"head", &"side2": &"head",   # single_hafted / double_hafted heads (shared head pool)
	&"end1": &"end", &"end2": &"end",       # polearm end attachments (shared end pool)
}


## The component_class whose parts fill `slot` (the alias, or the slot name itself when not shared).
static func class_for_slot(slot: StringName) -> StringName:
	return SLOT_CLASS_ALIAS.get(slot, slot)


## The template for `weapon_type`, or {} when unknown.
static func template(weapon_type: StringName) -> Dictionary:
	return WEAPON_TEMPLATES.get(weapon_type, {})


## How many hands `weapon_type` needs (1 or 2). Defaults to 1 for unknown types.
static func hands_for(weapon_type: StringName) -> int:
	return int(template(weapon_type).get("hands", 1))


## Every weapon type, in authored order (the editor's type selector).
static func weapon_types() -> Array[StringName]:
	var out: Array[StringName] = []
	for k: StringName in WEAPON_TEMPLATES:
		out.append(k)
	return out


## The component classes (required + optional) a weapon type uses, required first.
static func classes_for(weapon_type: StringName) -> Array[StringName]:
	var t: Dictionary = template(weapon_type)
	if t.is_empty():
		return []
	var out: Array[StringName] = []
	for c: StringName in t["classes"]["required"]:
		out.append(c)
	for c: StringName in t["classes"]["optional"]:
		out.append(c)
	return out


## True when `component_class` is required (not optional) for `weapon_type`.
static func is_required(weapon_type: StringName, component_class: StringName) -> bool:
	var t: Dictionary = template(weapon_type)
	return not t.is_empty() and t["classes"]["required"].has(component_class)


## True when `item_id` (existing gear) can be broken down into components.
static func can_disassemble(item_id: String) -> bool:
	return DISASSEMBLY.has(item_id)


## The component ids `item_id` yields when disassembled (empty when not disassemblable).
static func components_from(item_id: String) -> Array:
	return DISASSEMBLY.get(item_id, [])
