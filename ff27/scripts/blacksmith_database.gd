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
const WEAPON_TEMPLATES: Dictionary = {
	&"sword": {
		"classes": {"required": [&"handle", &"blade"], "optional": [&"guard", &"grip"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.8,
	},
	# Single-Blade: the hand-authored one-handed set (centred-origin handle + basic/cutlas/wide guards +
	# dagger/knife/sword blades seated onto the guard via per-blade sockets). Its own type so its
	# coordinate convention never mixes with the split-coords Sword parts above.
	&"single_blade": {
		"classes": {"required": [&"handle", &"blade"], "optional": [&"guard", &"grip"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.8,
	},
	&"axe": {
		"classes": {"required": [&"handle", &"head"], "optional": [&"grip"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.55,
	},
	&"spear": {
		"classes": {"required": [&"handle", &"head"], "optional": [&"grip"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.8,
	},
	&"hammer": {
		"classes": {"required": [&"handle", &"head"], "optional": [&"grip"]},
		"slot": EquipmentData.Slot.TWO_HANDED, "attach": &"RightHand", "model_height": 1.25,
	},
	&"bow": {
		"classes": {"required": [&"bow", &"string"], "optional": [&"grip"]},
		"slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.9,
	},
}

## Existing equipment item_id -> the component ids it yields when disassembled at the Blacksmith. Only
## the fantasy melee/bow weapons break down this round; everything else is non-disassemblable.
const DISASSEMBLY: Dictionary = {
	"sword":         ["sword_handle_wood", "sword_guard_standard", "sword_blade_iron"],
	"axe_small":     ["axe_handle_wood", "axe_head_iron"],
	"spear":         ["spear_handle_wood", "spear_head_iron"],
	"hammer_double": ["hammer_handle_wood", "hammer_head_iron"],
	"hunting_bow":   ["bow_hunting", "bowstring_hunter"],
	"claymore":      ["sword_handle_iron", "sword_guard_cutlas", "sword_blade_iron"],
	"axe_double":    ["hammer_handle_iron", "axe_head_gold"],
	"dagger":        ["sword_handle_wood", "sword_blade_iron"],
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
