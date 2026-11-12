extends "res://mods/iconic_elements/scripts/battle_view.gd"
## Shared battle presentation; exact S25 choices submit typed native actions.
const SeasonPopup=preload("res://mods/iconic_elements/scripts/seasons/s25_popup.gd")
const SeasonStyle=preload("res://mods/iconic_elements/scripts/menu_style.gd")
var _choice_popup:Control
var _s25_target_action:=""
var _s25_direction:=1
func _ready()->void:
 super._ready()
 _navigation=preload("res://mods/iconic_elements/scripts/seasons/s25_navigation.gd").new()
 _sandbox=preload("res://mods/iconic_elements/scripts/seasons/s25_sandbox.gd").new(self)
func _action_button(parent:Node,text:String,action:Dictionary,allowed:bool=true)->Button:
 var button:=SeasonStyle.action_button(parent,text,func()->void:
  if not _my_turn():return
  _close_choices();_submit(action),Color("e8c77c"),48)
 button.configure({"font_size":22,"max_label_width":640.0});button.tooltip_text=text
 button.disabled=not allowed
 return button
func _close_choices()->void:
 if is_instance_valid(_choice_popup):_choice_popup.queue_free();_choice_popup=null
func _card_label(uid:int)->String:
 for side in 2:
  var visible:Dictionary=engine.visible_player(side,local_side)
  for zone:String in ["creatures","pillars","graveyard","hand_cards"]:
   for card:Dictionary in visible.get(zone,[]):
    if int(card.get("uid",-1))==uid:return str(card.get("name","Hidden card"))
    for piece:Dictionary in card.get("s25",{}).get("equipment_cards",[]):
     if int(piece.get("uid",-1))==uid:return "%s on %s"%[str(piece.get("name","Gear")),str(card.get("name","card"))]
 return "Card %d"%uid
func _hand_selected(index:int)->void:
 super._hand_selected(index)
 if _pending_hand<0:return
 for side in 2:
  if engine.visible_player(side,local_side).get("graveyard",[]).any(func(card:Dictionary)->bool:return _can_target(side,int(card.uid))):
   _open_graveyard(side);return
func _board_selected(side:int,uid:int)->void:
 if _pending_hand>=0 or _pending_unit>=0:super._board_selected(side,uid);return
 var unit:Dictionary=engine.find_unit(side,uid)
 if side!=local_side or unit.is_empty():return
 if not unit.get("elements_adaptation",false) or unit.get("native_activation",false):super._board_selected(side,uid);return
 if not _my_turn():_notice(engine.action_unavailable_reason(local_side,uid),"error");return
 _open_unit_actions(unit)
func _open_unit_actions(unit:Dictionary)->void:
 _close_choices()
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",10)
 var runtime:Dictionary=unit.get("s25",{})
 if not unit.get("elements_adaptation",false):SeasonStyle.label(column,"%s · %s · %d actions left"%["DEF" if int(runtime.get("stance",1))==1 else "ATK",str(runtime.get("damage_element","")),int(runtime.get("actions_remaining",0))],22)
 for stance in 2:
  var key:String="s25_stance_defense" if stance==1 else "s25_stance_attack"
  if unit.get(key,false):_action_button(column,"DEFENSE STANCE" if stance==1 else "ATTACK STANCE",{"type":"stance","source_uid":int(unit.uid),"stance":stance})
 if unit.get("can_activate",false) and not unit.get("legal_targets",[]).is_empty() and (not unit.get("elements_adaptation",false) or str(runtime.get("damage_element",""))=="HEAL" or unit.get("native_activation",false)):
  _target_button(column,"CHOOSE ABILITY TARGET" if unit.get("native_activation",false) else "CHOOSE ATTACK TARGET",int(unit.uid),"activate" if unit.get("native_activation",false) else "attack")
  var profile:Dictionary=unit.get("body_profile",{})
  var active:Variant=profile.get("defense_ability" if int(runtime.get("stance",1))==1 else "attack_ability")
  if active is Dictionary and str(active.get("keyword",""))=="SWEEP":_target_button(column,"SWEEP LEFT",int(unit.uid),"attack",-1)
 var graves:Dictionary=engine.grave_actions()
 for kind:String in ["raise","recycle"]:
  for quote:Dictionary in graves.get(kind,[]):
   if int(quote.source_uid)!=int(unit.uid):continue
   var label:String="%s · %s"%[kind.to_upper(),_card_label(int(quote.target_uid))]
   if quote.has("cost"):label+=" · %d quanta"%int(quote.cost)
   _action_button(column,label,{"type":kind,"source_uid":int(unit.uid),"target_uid":int(quote.target_uid)})
 var choices:Dictionary=engine.choices()
 for option:Dictionary in choices.get("pickpocket",[]):
  if int(option.source_uid)==int(unit.uid):SeasonStyle.action_button(column,"PICKPOCKET TARGET",_open_pickpocket_hand.bind(int(unit.uid)),Color("67d47a"),48)
 for option:Dictionary in choices.get("launch",[]):
  if int(option.source_uid)==int(unit.uid):_action_button(column,"LAUNCH PAYLOAD · "+_card_label(int(option.payload_uid)),{"type":"choose_launch","source_uid":int(unit.uid),"payload_uid":int(option.payload_uid)})
 for selected:Dictionary in choices.get("selected_launch",[]):
  if int(selected.source_uid)==int(unit.uid):_target_button(column,"LAUNCH · "+_card_label(int(selected.payload_uid)),int(unit.uid),"launch")
 for option:Dictionary in choices.get("disable",[]):
  if int(option.source_uid)==int(unit.uid):_action_button(column,"DISABLE · "+_card_label(int(option.gear_uid)),{"type":"choose_disable","source_uid":int(unit.uid),"gear_uid":int(option.gear_uid)})
 for selected:Dictionary in choices.get("selected_disable",[]):
  if int(selected.source_uid)==int(unit.uid):_action_button(column,"CLEAR DISABLE CHOICE",{"type":"choose_disable","source_uid":int(unit.uid),"gear_uid":0})
 var inspect:=SeasonStyle.action_button(column,"INSPECT CARD",func()->void:
  _close_choices();_preview.show_presentation(Adapter.presentation(unit),get_viewport_rect().get_center()),Color("67d47a"),48)
 inspect.name="InspectS25Card"
 _choice_popup=SeasonPopup.open_content(self,str(unit.get("name","CARD")).to_upper(),column,Vector2(900,620))
func _target_button(parent:Node,text:String,uid:int,kind:String,direction:int=1)->void:
 SeasonStyle.action_button(parent,text,func()->void:
  if not _my_turn():return
  _close_choices();_s25_target_action=kind;_s25_direction=direction;_pending_hand=-1;_pending_unit=uid;refresh();_notice("Choose a highlighted target."),Color("67d47a"),48)
func _target(side:int,uid:int)->void:
 if _pending_unit<0 or _s25_target_action.is_empty():super._target(side,uid);return
 if not _my_turn() or not _can_target(side,uid):_notice("Choose a current highlighted target.","error");_clear_selection();return
 var action:Dictionary={"type":_s25_target_action,"source_uid":_pending_unit,"target_uid":side+1 if uid==-1 else uid}
 if _s25_target_action=="attack":action["direction"]=_s25_direction
 _submit(action)
func _submit(action:Dictionary)->void:
 _s25_target_action="";_s25_direction=1
 super._submit(action)
func _clear_selection()->void:
 _s25_target_action="";_s25_direction=1
 super._clear_selection()
func _open_graveyard(side:int)->void:
 _close_choices()
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",10)
 var targeting:bool=_pending_hand>=0 or _pending_unit>=0
 var quotes:Dictionary=engine.grave_actions() if _my_turn() and not targeting else {}
 var cards:Array=engine.visible_player(side,local_side).get("graveyard",[])
 if cards.is_empty():SeasonStyle.label(column,"This graveyard is empty.",22)
 for card:Dictionary in cards:
  var inspect:=SeasonStyle.action_button(column,str(card.get("name","Card")),func()->void:
   _close_choices();_preview.show_presentation(Adapter.presentation(card),get_viewport_rect().get_center()),Color("e8c77c"),48)
  inspect.tooltip_text=str(card.get("description",""))
  if targeting and _can_target(side,int(card.uid)):
   SeasonStyle.action_button(column,"CHOOSE · "+str(card.get("name","Card")),func()->void:
    _close_choices();_target(side,int(card.uid)),Color("67d47a"),48)
  for quote:Dictionary in quotes.get("restless",[]):
   if int(quote.source_uid)==int(card.uid):_action_button(column,"RESTLESS BONES · %d quanta"%int(quote.cost),{"type":"restless","source_uid":int(card.uid)})
 _choice_popup=SeasonPopup.open_content(self,("YOUR" if side==local_side else "OPPONENT")+" GRAVEYARD",column)
func _close_graveyard()->void:
 _close_choices();super._close_graveyard()
func _show_help()->void:
 if catalog.cards.values().any(func(card:Dictionary)->bool:return card.get("elements_adaptation",false)):
  SeasonPopup.information(self,"HOW TO PLAY","Play matching pillars and Quantum Pillars to generate quanta when you press DONE. Your mark supplies extra income. Gold borders identify cards and abilities you can use.\n\nCreatures attack automatically at the end of your turn. Select a creature to use its available ability or inspect it. Elemental mages use Fire Bolt, Ice Bolt or Lightning; healers can heal allies or your identity. Gear attaches to a creature.\n\nMomentum bypasses shields. Poison persists; Burn deals its current total and then loses one stack. Frozen and delay counters stop attacks and wear off normally. Bonehunter Squatch and Empress Rachel recruit allies at the start of your turn. Recyclers salvage destroyed enemy permanents.\n\nImperial Trebuchet spends 2 Earth to catapult an ally using its HP, poison and frozen state. Launchable Lucy Furr survives. Pickpocket steals a random enemy hand card on a successful hit. You may select a specific visible card; clicking a hidden card chooses random theft from the whole hand. Visibility is checked again when the theft happens.\n\nController: directions move focus, Select opens or confirms an action, Inspect shows the card, Cancel closes the popup or target, and Start ends the turn. Touch uses the same visible controls. A full hand requires a discard before ending the turn.")
  return
 SeasonPopup.information(self,"HOW TO PLAY","Play gold-highlighted hand cards with native quanta. Your mark generates quanta when you end the turn; Chroma spreads income across all twelve affinities.\n\nSelect one of your creatures to choose a stance, attack, exact grave target, launch payload or worn Gear. All offered actions come from the current native state. New creatures normally sleep until their next owner start. DONE resolves remaining automatic actions and advances the turn; a full hand requires a discard.\n\nThe graveyard lists actual cards and offers paid Restless Bones when available. Raise and Recycle choices appear on their acting creature. A launch payload and a Disable choice remain selected until used, cleared or invalidated; stale choices are rejected.\n\nController: directions move the focus frame; Select opens a creature's actions or confirms a highlighted target. Inspect shows complete rules, Cancel closes a popup or armed target, Start ends the turn and Back pauses. Touch uses the same visible action buttons and Cancel Target control.\n\nCard cost affinity is separate from attack element. Inspect stance, life, armor, speed, action budget, equipment and elemental pips. S25 rules are sealed; live numeric editing is unavailable.")

func _ability_is_ready(uid:int)->bool:
 if not _my_turn() or _unit_side(uid)!=local_side:return false
 var live:Dictionary=engine.find_unit(local_side,uid)
 return not live.is_empty() and (bool(live.get("can_activate",false)) or bool(live.get("s25_stance_attack",false)) or bool(live.get("s25_stance_defense",false)))
func is_match_paused()->bool:
 return super.is_match_paused() or is_instance_valid(_choice_popup) and not _choice_popup.is_queued_for_deletion()

func _tracer_color(event:Dictionary,element:int)->Color:
 if event.get("s25_damage_element") is String:return preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd").color(event.s25_damage_element)
 return super._tracer_color(event,element)
func _play_event_sound(event:Dictionary,fallback:StringName)->void:
 if event.get("s25_damage_element") is String:
  var sound:StringName=preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd").sound(event.s25_damage_element)
  if sound!=&"":AudioMgr.play_sfx(sound,0.05)
  return
 super._play_event_sound(event,fallback)

func _input(event:InputEvent)->void:
 if is_instance_valid(_choice_popup) and not _choice_popup.is_queued_for_deletion():
  if event is InputEventKey and (not event.pressed or event.echo):return
  if event.is_action_pressed(&"ie_cancel"):
   _close_choices();get_viewport().set_input_as_handled();return
  if event.is_action_pressed(&"ie_select"):
   var focused:Control=get_viewport().gui_get_focus_owner()
   if focused is BaseButton and _choice_popup.is_ancestor_of(focused) and not focused.disabled:
    focused.pressed.emit();get_viewport().set_input_as_handled();return
 super._input(event)

func _draw_player(side:int,rect:Rect2,friendly:bool)->void:
 super._draw_player(side,rect,friendly)
 var identity:Control=_identities.get(side)
 if identity==null:return
 var layer:Control=identity.get_meta("status_layer")
 var burn:Control=layer.get_node_or_null("Burn")
 if burn==null:
  burn=StatusPip.new();burn.name="Burn";_place(layer,burn,Rect2(50,99,38,38))
 burn.configure("s25_fire",int(_display_player(side).get("burn",0)))

func _open_pickpocket_hand(source_uid:int)->void:
 _close_choices()
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",10)
 SeasonStyle.label(column,"Choose a visible card for the next Pickpocket hit. Choosing a hidden card steals randomly.",22)
 _action_button(column,"RANDOM CARD",{"type":"choose_pickpocket","source_uid":source_uid,"target_uid":0})
 for card:Dictionary in engine.visible_player(1-local_side,local_side).get("hand_cards",[]):
  var hidden:bool=bool(card.get("hidden",false))
  _action_button(column,"HIDDEN CARD · RANDOM THEFT" if hidden else str(card.get("name","Card")),{"type":"choose_pickpocket","source_uid":source_uid,"target_uid":int(card.uid)})
 _choice_popup=SeasonPopup.open_content(self,"PICKPOCKET",column)
