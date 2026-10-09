## TD-facing adapter for CardAbility's presentation-only authoring fields.
## Simulation owners pass this small value object through hit_landed; render/audio
## presenters never need to inspect a card or invoke TCG rules.
class_name TDAuthoredPresentation
extends RefCounted

const PRESET_CONTEXT: StringName = &"icons_td"
const ElementDefaults = preload("res://shared/vfx/element_particle_defaults.gd")

static func from_ability(ability: CardAbility) -> Dictionary:
	if ability == null:
		return {
			"tracer_particle_id": &"",
			"impact_particle_id": &"",
			"sound_effect_id": &"",
		}
	return {
		"tracer_particle_id": ability.tracer_particle_id,
		"impact_particle_id": ability.impact_particle_id,
		"sound_effect_id": ability.sound_effect_id,
	}

static func for_special(card: CardDefinition) -> Dictionary:
	return from_ability(card.get_special_ability() if card != null else null)

## ADR 0068's empty impact means the element default; resolve it before the
## context-specific lookup because the shared overlay treats empty as no preset.
static func resolved_impact(authored: StringName, element: int) -> StringName:
	return ElementDefaults.impact_for(element, authored)
