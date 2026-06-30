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
## }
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
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.8,
	},
	&"axe": {
		"classes": {"required": [&"handle", &"head"], "optional": []},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.55,
	},
	&"spear": {
		"classes": {"required": [&"handle", &"head"], "optional": []},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.8,
	},
	&"hammer": {
		"classes": {"required": [&"handle", &"head"], "optional": []},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.25,
	},
	&"bow": {
		"classes": {"required": [&"bow", &"string"], "optional": []},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.9,
	},
}

## Existing equipment item_id -> the component ids it yields when disassembled at the Blacksmith. Only
## the fantasy melee/bow weapons break down this round; everything else is non-disassemblable.
const DISASSEMBLY: Dictionary = {
	"sword":         ["handle_leather", "guard_cross", "blade_cutlass_iron"],
	"axe_small":     ["axe_handle_wood", "axe_head_iron"],
	"spear":         ["spear_handle_wood", "spear_head_iron"],
	"hammer_double": ["hammer_handle_wood", "hammer_head_iron"],
	"hunting_bow":   ["bow_hunting", "bowstring_hunter"],
	"claymore":      ["handle_iron_pommel", "guard_knuckle", "blade_broadsword_steel"],
	"axe_double":    ["hammer_handle_iron", "axe_head_gold"],
	"dagger":        ["handle_wire", "blade_smallsword_iron"],
}


## The template for `weapon_type`, or {} when unknown.
static func template(weapon_type: StringName) -> Dictionary:
	return WEAPON_TEMPLATES.get(weapon_type, {})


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
