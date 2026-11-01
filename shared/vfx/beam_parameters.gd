extends RefCounted
## Cosmetic-only, bounded values shared by editor, preview and runtime.
const DEFAULTS := {"beam_flow":0,"beam_flow_velocity":60.0,"beam_core_visible":true,"beam_orbit_pattern":0,"beam_density":1.0}
static func read(source: Variant) -> Dictionary:
 var out := DEFAULTS.duplicate()
 if source is Dictionary:
  for key in out:out[key]=source.get(key,out[key])
 elif source is Object and is_instance_valid(source):
  for property in source.get_property_list():
   var key: String=property.name
   if out.has(key):out[key]=source.get(key)
 out.beam_flow=clampi(int(out.beam_flow),0,2)
 out.beam_orbit_pattern=clampi(int(out.beam_orbit_pattern),0,1)
 out.beam_flow_velocity=clampf(float(out.beam_flow_velocity),0,600) if is_finite(float(out.beam_flow_velocity)) else 60.0
 out.beam_density=clampf(float(out.beam_density),0.25,3) if is_finite(float(out.beam_density)) else 1.0
 out.beam_core_visible=bool(out.beam_core_visible)
 return out
static func apply(target: Object, source: Variant) -> void:
 var values:=read(source)
 for key in values:target.set(key,values[key])
static func damage_scale(damage: int) -> float:
 # Same four bands as the classic tracer; damage1 preserves every authored size.
 return 1.0 if damage<=2 else 1.75 if damage<=4 else 2.5 if damage<=6 else 3.25
