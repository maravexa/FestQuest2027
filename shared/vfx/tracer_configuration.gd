extends RefCounted
const Beam = preload("res://shared/vfx/beam_parameters.gd")
const Defaults = preload("res://shared/vfx/element_particle_defaults.gd")
static func resolve(ability: Resource, element: int) -> Dictionary:
 return {"shape":ability.projectile_shape if ability != null else 0,
 "vfx_scale":clampf(ability.vfx_scale,0.05,4.0) if ability != null else 1.0,
 "tracer_particle_id":Defaults.tracer_for(element,ability.tracer_particle_id if ability != null else &""),
 "impact_particle_id":Defaults.impact_for(element,ability.impact_particle_id if ability != null else &""),
 "sound_effect_id":ability.sound_effect_id if ability != null else &"", "tracer_options":Beam.read(ability)}
static func ability_for(source: Object) -> Resource:
 if not is_instance_valid(source):return null
 if source is CardAbility:return source
 if source.get("definition") != null and source.definition.card_class==Constants.CardClass.SPECIAL:return source.definition.get_special_ability()
 return source.get_active_ability() if source.has_method("get_active_ability") else null
