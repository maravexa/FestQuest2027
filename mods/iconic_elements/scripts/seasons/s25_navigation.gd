extends "res://mods/iconic_elements/scripts/action_navigation.gd"
## Include free stance changes and available grave actions in ordinary controller navigation.
var _season_signature:=""
func rebuild(view:Control)->void:
 var signature:String=str([view._refresh_generation,view._pending_hand,view._pending_unit,view._discard_mode,freeform,view.engine.revision,view._blocking_sequence_active,view._coin_flip_presenting])
 if signature==_season_signature:return
 _season_signature=signature;super.rebuild(view)
 if view._discard_mode or not view._my_turn():return
 var targeting:bool=view._pending_hand>=0 or view._pending_unit>=0
 var quotes:Dictionary=view.engine.grave_actions() if not targeting else {}
 for side in 2:
  var available:bool=view.engine.visible_player(side,view.local_side).get("graveyard",[]).any(func(card:Dictionary)->bool:return view._can_target(side,int(card.uid))) if targeting else side==view.local_side and not quotes.get("restless",[]).is_empty()
  if not available:continue
  if entries.any(func(entry:Dictionary)->bool:return entry.kind=="graveyard" and entry.side==side):continue
  var grave:Control=view._widgets.get("graveyard:%d"%side)
  if grave!=null:_add("graveyard",side,-1,-1,grave,{})
 if selected().is_empty() and not entries.is_empty():key=str(entries[0].key)
