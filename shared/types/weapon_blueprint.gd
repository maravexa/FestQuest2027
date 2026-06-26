## WeaponBlueprint — an assembled weapon: a weapon family/template plus the chosen WeaponComponent per
## class. This is the Blacksmith's output (a saved dev variant, or a player-forged weapon) and the
## equippable unit: WeaponBlueprintRegistry serves it, EquipmentData treats it as a weapon, and
## PlayerAvatar builds its visual through WeaponAssembler.
##
## Components are stored as { class(String) -> component_id(String) } so the assembler can resolve each
## piece through WeaponComponentRegistry. The whole assembly is mounted to the hand and sized by
## `model_height` exactly like a one-piece Equipment weapon GLB (the split kept source coords, so an
## assembled weapon's bounds match the original it was derived from). Stats are stubbed this round
## (the aggregation hook for a later pass).
##
## Authored as .tres under res://shared/data/weapons/blueprints/ (core) and served by
## WeaponBlueprintRegistry; player-forged blueprints are registered at runtime + saved by
## BlacksmithManager. Versioned like the other data resources.
class_name WeaponBlueprint
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## sword / axe / spear / hammer / bow (keys into BlacksmithDatabase.WEAPON_TEMPLATES).
@export var weapon_type: StringName = &""

@export_group("Equip")
## EquipmentData.Slot value (WEAPON = 0, TWO_HANDED = 10). Stored as int to avoid an ff27 dependency
## from shared/.
@export var slot: int = 0
## Attachment-point name PlayerAvatar mounts the assembly to (RightHand for held weapons).
@export var attach: StringName = &"RightHand"

@export_group("Components")
## class(String) -> component_id(String), e.g. { "handle": "sword_handle_wood", "blade":
## "sword_blade_iron" }. Optional classes (guard / grip) may be absent.
@export var components: Dictionary = {}

@export_group("Mount fit")
## Target world height the whole assembly is uniform-scaled to (ModelMeshBuilder fit), mirrors an
## EquipmentData weapon's model_height.
@export var model_height: float = 0.8
@export var model_pos: Vector3 = Vector3.ZERO
@export var model_scale: float = 1.0

@export_group("Stats (stub)")
@export var attack_bonus: int = 0
@export var defense_bonus: int = 0


## The component ids this blueprint references, in a stable class order (handle first, grip last) — so
## disassembly and the assembler iterate deterministically.
const CLASS_ORDER: Array[StringName] = [&"handle", &"bow", &"guard", &"blade", &"head", &"string", &"grip"]

func ordered_component_ids() -> Array[String]:
	var out: Array[String] = []
	for cls: StringName in CLASS_ORDER:
		var key: String = String(cls)
		if components.has(key) and str(components[key]) != "":
			out.append(str(components[key]))
	# Append any classes not in CLASS_ORDER (forward-compat), in dictionary order.
	for key: Variant in components:
		var cid: String = str(components[key])
		if cid != "" and not out.has(cid):
			out.append(cid)
	return out


## Migration stub (mirrors the other data resources). No shape changes yet; every field defaults safely.
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
