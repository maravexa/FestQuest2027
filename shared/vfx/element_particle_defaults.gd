class_name ElementParticleDefaults
extends RefCounted
## Shipped impact presets for core elements. Empty/custom CardAbility values resolve through here.

const IMPACT_BY_ELEMENT := {
	Constants.ElementType.FIRE: "iconic_elements_flame_scatter",
	Constants.ElementType.STORM: "iconic_elements_spark_scatter",
	Constants.ElementType.FROST: "iconic_elements_frost_scatter",
	Constants.ElementType.POISON: "core_element_poison_cloud",
	Constants.ElementType.MAGIC: "common_magic_cast",
	Constants.ElementType.PHYSICAL: "common_dust_impact",
	Constants.ElementType.HEAL: "common_healing_aura",
	Constants.ElementType.SANGUINE: "core_element_sanguine_drain",
	Constants.ElementType.HEX: "core_element_hex_spiral",
	Constants.ElementType.SHRED: "common_hit_sparks",
}

static func impact_for(element: int, authored: StringName = &"") -> StringName:
	if authored != &"":
		return authored
	return StringName(str(IMPACT_BY_ELEMENT.get(element, "")))
