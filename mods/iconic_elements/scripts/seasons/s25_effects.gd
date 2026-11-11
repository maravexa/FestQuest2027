extends RefCounted
## Typed native effects use the shared source-game palette and cues, independently of quanta costs.
const Core=preload("res://autoloads/constants/core_enums.gd")
const Palette=preload("res://shared/vfx/element_palette.gd")
const ELEMENTS={"FIRE":Core.ElementType.FIRE,"STORM":Core.ElementType.STORM,"FROST":Core.ElementType.FROST,"POISON":Core.ElementType.POISON,"MAGIC":Core.ElementType.MAGIC,"PHYSICAL":Core.ElementType.PHYSICAL,"HEAL":Core.ElementType.HEAL,"SANGUINE":Core.ElementType.SANGUINE,"HEX":Core.ElementType.HEX,"SHRED":Core.ElementType.SHRED,"NONE":Core.ElementType.NONE}
static func color(element:String)->Color:
 return Palette.for_element(int(ELEMENTS.get(element,Core.ElementType.NONE))).core_color()
static func sound(element:String)->StringName:
 return StringName("attack_"+element.to_lower()) if element in ELEMENTS and element!="NONE" else &""
static func tracer(element:String)->StringName:
 return {"FIRE":&"iconic_elements_flame_beam","STORM":&"core_element_storm_beam","FROST":&"iconic_elements_frost_beam"}.get(element,&"core_element_generic_beam")
