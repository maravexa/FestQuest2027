extends RefCounted
## Data-only per-ability presentation, layered over backward-compatible card defaults.
const KEYS := ["tracer_particle_id", "impact_particle_id", "sound_effect_id", "projectile_style"]
const STYLES := ["", "__none__", "beam", "fire_beam", "lightning_beam", "lightning_bolt"]
const STYLE_PRESETS := {"beam":"core_element_generic_beam", "fire_beam":"iconic_elements_flame_beam", "lightning_beam":"core_element_storm_beam", "lightning_bolt":"common_lightning_bolt"}

static func key_for(event: Dictionary, card: Dictionary) -> String:
 if str(event.get("type", "")) == "attack_target":return "__attack__"
 var key:=canonical(str(event.get("skill_id", event.get("ability_name",event.get("skill", "")))))
 if not key.is_empty():return key
 var skills: Variant=card.get("skills",[])
 if skills is Array:
  for group: Dictionary in skills:
   if str(group.get("event","")).to_lower() in ["cast","active"] and not group.get("skills",[]).is_empty():
    return str(group.skills[0].get("id","")).trim_prefix("v_").to_lower()
 elif skills is Dictionary:
  return str(skills.get("Cast",skills.get("cast",""))).get_slice(" ",0).to_lower().trim_prefix("v_")
 return ""

static func keys_for(card: Dictionary) -> Array[String]:
 var keys:Array[String]=["__attack__"]
 var skills: Variant=card.get("skills",[])
 if skills is Array:
  for group: Dictionary in skills:
   for skill: Dictionary in group.get("skills",[]):
    var key:=str(skill.get("id","")).to_lower().trim_prefix("v_")
    if not key.is_empty() and key not in keys:keys.append(key)
 elif skills is Dictionary:
  for value: Variant in skills.values():
   var key:=str(value).get_slice(" ",0).to_lower().trim_prefix("v_")
   if not key.is_empty() and key not in keys:keys.append(key)
 return keys

static func resolve(card: Dictionary, event: Dictionary) -> Dictionary:
 var result:Dictionary={}
 for key: String in KEYS:result[key]=str(card.get(key,""))
 var scopes: Dictionary=card.get("ability_presentation",{})
 var scoped: Dictionary=scopes.get(key_for(event,card),{})
 for key: String in KEYS:
  if scoped.has(key) and not str(scoped[key]).is_empty():result[key]=str(scoped[key])
 result["beam_parameters"]=preload("res://shared/vfx/beam_parameters.gd").read(scoped.get("beam_parameters",card.get("beam_parameters",{})))
 return result

static func tracer(settings: Dictionary, automatic: StringName) -> StringName:
 var style:=str(settings.get("projectile_style",""))
 if style=="__none__":return &"__none__"
 if STYLE_PRESETS.has(style):return StringName(STYLE_PRESETS[style])
 var authored:=str(settings.get("tracer_particle_id",""))
 return StringName(authored) if not authored.is_empty() else automatic

static func canonical(value: String) -> String:
 var name:=value.to_lower().strip_edges().trim_prefix("v_")
 var aliases:Dictionary={"basilisk blood":"bblood", "chaos seed":"cseed", "drain life":"drainlife", "fire bolt":"firebolt", "gravity pull":"gpullspell", "ice bolt":"icebolt", "parallel universe":"parallel", "shockwave":"swave", "reverse time":"rewind"}
 return str(aliases.get(name,name.replace(" ","_")))
