extends RefCounted
## Deterministic public-state policy; it submits ordinary typed actions, never native AI mutations.
static func _target(engine:RefCounted,side:int,source:Dictionary)->int:
 var targets:Array=source.get("legal_targets",[])
 if targets.is_empty():return 0
 var active_names:Array=[]
 for ability:Dictionary in source.get("abilities",[]):
  if str(ability.get("event","")).to_lower()=="cast":active_names.append_array(ability.get("names",[]))
 var mend:bool="Mend" in active_names
 var healing:bool=mend or "Heal" in active_names if not active_names.is_empty() else str(source.get("s25",{}).get("damage_element",source.get("damage_element","")))=="HEAL"
 var best:int=0;var best_score:=-1000000
 for value:Variant in targets:
  var uid:int=int(value);var owner:int=uid-1 if uid in [1,2] else -1;var unit:Dictionary={}
  if owner<0:
   for candidate in 2:
    unit=engine.find_unit(candidate,uid)
    if not unit.is_empty():owner=candidate;break
  var score:int=0
  if healing:
   var body:Dictionary=engine.players[owner] if uid in [1,2] else unit
   var undead:bool=not mend and str(body.get("s25",{}).get("life",""))=="Undead"
   if mend and owner!=side or owner!=side and not undead or owner==side and undead:continue
   if int(source.get("cast_cost",0))>0 and owner==side and int(body.get("hp",0))>=int(body.get("max_hp",0)):continue
   score=(int(body.get("max_hp",0))-int(body.get("hp",0)))*4 if owner==side else 100
  elif owner!=side:
   score=50 if uid in [1,2] else 100-mini(100,int(unit.get("hp",0)))
  else:score=-1000
  if score>best_score:best=uid;best_score=score
 return best
static func step(engine:RefCounted,side:int)->bool:
 if side not in [0,1] or engine.turn!=side or engine.winner>=0:return false
 var player:Dictionary=engine.players[side]
 for index in player.hand_cards.size():
  var card:Dictionary=player.hand_cards[index]
  if not card.get("can_play",false):continue
  var target:int=_target(engine,side,card) if card.get("requires_target",false) else 0
  if bool(card.get("requires_target",false)) and target==0:continue
  if engine.play(side,index,target-1 if target in [1,2] else (int(engine.find_unit(0,target).get("owner",0)) if not engine.find_unit(0,target).is_empty() else 1),-1 if target in [1,2] else target):return true
 var graves:Dictionary=engine.grave_actions()
 for kind:String in ["raise","restless"]:
  for quote:Dictionary in graves.get(kind,[]):
   var action:Dictionary={"type":kind,"source_uid":int(quote.source_uid)}
   if quote.has("target_uid"):action.target_uid=int(quote.target_uid)
   if engine.apply_action(side,action):return true
 var choices:Dictionary=engine.choices()
 for option:Dictionary in choices.get("pickpocket",[]):
  if int(engine.find_unit(side,int(option.source_uid)).get("cast_cost",0))==0:continue
  if engine.apply_action(side,{"type":"choose_pickpocket","source_uid":int(option.source_uid),"target_uid":0}):return true
 for selected:Dictionary in choices.get("selected_launch",[]):
  var source:Dictionary=engine.find_unit(side,int(selected.source_uid))
  if source.is_empty() or not source.get("can_activate",false):continue
  var target:int=_target(engine,side,source)
  if target>0 and engine.apply_action(side,{"type":"launch","source_uid":int(source.uid),"target_uid":target}):return true
 for option:Dictionary in choices.get("launch",[]):
  if choices.get("selected_launch",[]).any(func(row:Dictionary)->bool:return row.source_uid==option.source_uid):continue
  if engine.apply_action(side,{"type":"choose_launch","source_uid":int(option.source_uid),"payload_uid":int(option.payload_uid)}):return true
 for unit:Dictionary in player.creatures:
  # Prefer authored ATK when it has an operative ability. Native availability owns all budgets.
  if unit.get("s25_stance_attack",false) and unit.get("body_profile",{}).get("attack_ability") is Dictionary:
   if engine.apply_action(side,{"type":"stance","source_uid":int(unit.uid),"stance":0}):return true
  if not unit.get("can_activate",false):continue
  var target:int=_target(engine,side,unit)
  if unit.get("native_activation",false) and not unit.get("requires_target",false):
   if engine.activate(side,int(unit.uid)):return true
   continue
  if target>0 and unit.get("native_activation",false):
   if engine.activate(side,int(unit.uid),target-1 if target in [1,2] else -1,-1 if target in [1,2] else target):return true
   continue
  if target>0 and engine.apply_action(side,{"type":"attack","source_uid":int(unit.uid),"target_uid":target}):return true
 for quote:Dictionary in graves.get("recycle",[]):
  if engine.apply_action(side,{"type":"recycle","source_uid":int(quote.source_uid),"target_uid":int(quote.target_uid)}):return true
 return engine.end_turn(side,0 if player.hand.size()>=8 else -1)
