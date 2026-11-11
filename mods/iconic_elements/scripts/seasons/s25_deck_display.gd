extends DeckDefinition
## Detached native identities never ask the core database to infer their season, life or portrait.
var definitions:Dictionary={}
func get_season_set(_card_db:Node)->Array:return [Constants.Season.S25]
func get_type_vector(_card_db:Node)->Vector3i:
 var result:=Vector3i.ZERO
 for id:StringName in card_ids:
  match str(definitions.get(str(id),{}).get("life","")):
   "LIVING":result.x+=1
   "UNDEAD":result.y+=1
   "MECH":result.z+=1
 return result
func get_profile_card_id(_card_db:Node)->StringName:
 if profile_card_id in card_ids:return profile_card_id
 return StringName(preload("res://mods/iconic_elements/scripts/card_adapter.gd").deck_portrait_id(definitions,card_ids))
