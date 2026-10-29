class_name ElementParticleDefaults
extends RefCounted
## Shipped automatic tracer/impact presets for core elements. Explicit CardAbility values win.

const GENERIC_TRACER := "core_element_generic_beam"

const TRACER_BY_ELEMENT := {
	Constants.ElementType.FIRE: "iconic_elements_flame_beam",
	Constants.ElementType.STORM: "common_lightning_bolt",
	Constants.ElementType.FROST: "iconic_elements_frost_beam",
}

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
	return &"common_element_impact" if element != Constants.ElementType.NONE else &""

## Icons TCG keeps the readable damage tracer as the glowing base. Fire, Storm and Frost layer
## dedicated authored accents over it; every other real element uses one element-tinted mote beam.
static func tracer_for(element: int, authored: StringName = &"") -> StringName:
	if authored != &"":
		return authored
	if element == Constants.ElementType.NONE:
		return &""
	return StringName(str(TRACER_BY_ELEMENT.get(element, GENERIC_TRACER)))
