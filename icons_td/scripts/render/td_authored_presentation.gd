## TD-facing adapter for CardAbility's presentation-only authoring fields.
## Simulation owners pass this small value object through hit_landed; render/audio
## presenters never need to inspect a card or invoke TCG rules.
class_name TDAuthoredPresentation
extends RefCounted

const PRESET_CONTEXT: StringName = &"icons_td"
const TracerConfiguration = preload("res://shared/vfx/tracer_configuration.gd")

static func from_ability(ability: CardAbility, element: int = -1) -> Dictionary:
	var resolved_element: int = element if element >= 0 else (int(ability.element) if ability != null else int(Constants.ElementType.PHYSICAL))
	var visual: Dictionary = TracerConfiguration.resolve(ability, resolved_element)
	visual["cast_sound_id"] = ability.cast_sound_id if ability != null else &""
	visual["spawn_sound_id"] = ability.spawn_sound_id if ability != null else &""
	return visual

static func for_special(card: CardDefinition, element: int = -1) -> Dictionary:
	return from_ability(card.get_special_ability() if card != null else null, element)
