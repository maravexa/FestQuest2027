extends "res://mods/iconic_elements/scripts/match.gd"
## Reuse presentation and visibility, while every rule/choice remains sealed native authority.
const SeasonBackend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
const SeasonCatalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const SeasonPolicy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const REPLAY_VERSION=1
const ACTION_FIELDS={"choose_pickpocket":["source_uid","target_uid"],"cast":["source_uid","target_uid"],"attack":["source_uid","target_uid","direction"],"stance":["source_uid","stance"],"restless":["source_uid"],"recycle":["source_uid","target_uid"],"raise":["source_uid","target_uid"],"choose_launch":["source_uid","payload_uid"],"launch":["source_uid","target_uid"],"choose_disable":["source_uid","gear_uid"],"end_turn":["discard_uid"],"concede":[]}
var _frozen:Dictionary={}
var _raw_state:Dictionary={}
var _s25_setup:Dictionary={}
var _s25_initial:=""
var _s25_journal:Array[Dictionary]=[]
var _s25_error:=""
var _remote_grave_actions:Dictionary={}
var _remote_choices:Dictionary={}
static func valid_code(code:Variant)->bool:
 return SeasonPolicy.whole(code,1000,4999)
func _init(frozen:Dictionary={})->void:_frozen=frozen.duplicate(true)
func start(catalogue:Dictionary,decks:Array,marks:Array,seed_value:int=2027,starting_side:int=-1,starting_pets:Array=[],frozen_overrides:Array=[])->bool:
 if decks.size()!=2 or marks.size()!=2:error="Elements requires two decks.";return false
 var codes:Array=[]
 for side in 2:
  if not marks[side] is int or marks[side]<0 or marks[side]>12 or not decks[side] is Array:error="Invalid S25 loadout.";return false
  var invalid:String=SeasonCatalog.Rules.validate_cards(catalogue,decks[side])
  if not invalid.is_empty():error=invalid;return false
  var deck:Array=[]
  for id:Variant in decks[side]:
   if not id is String or not catalogue.has(id) or not valid_code(catalogue[id].get("code")):error="This loadout contains content outside S25.";return false
   deck.append(int(catalogue[id].code))
  codes.append(deck)
 var backend:=SeasonBackend.new(_frozen)
 if not backend.is_available():error=backend.error;return false
 var command:Dictionary={"cmd":"start","decks":codes,"marks":marks,"seed":seed_value & 0xffffffff}
 if starting_side in [0,1]:command.starting_side=starting_side
 if not starting_pets.is_empty():
  if catalogue.size()!=675 or starting_pets.size()!=2:error="This retained runtime does not admit Oracle pets.";return false
  var pets:Array=[]
  for id:Variant in starting_pets:
   if str(id).is_empty():pets.append(0)
   elif catalogue.has(str(id)):pets.append(int(catalogue[str(id)].code))
   else:error="The Oracle pet is unavailable.";return false
  command.pets=pets
 var numeric:Array=frozen_overrides if not frozen_overrides.is_empty() else Customization.native_overrides(catalogue)
 if not numeric.is_empty():command.overrides=numeric.duplicate(true)
 var response:Dictionary=backend.request(command)
 if not response.get("ok",false):error=str(response.get("error","S25 start failed."));return false
 _backend=backend;_frozen=backend.frozen_identity() if _frozen.is_empty() else _frozen.duplicate(true);cards=catalogue.duplicate(true)
 _s25_setup=command.duplicate(true);_s25_setup["card_ids"]=decks.duplicate(true)
 _s25_setup=SeasonCatalog.plain(_s25_setup)
 _s25_initial=_digest(response.state);_s25_journal.clear();_s25_error=""
 players.clear();log.clear();log_refs.clear();log_offset=0;events.clear();event_sequence=0
 _damage_forecast_revision=-1;_damage_forecasts.clear();_event_unit_states.clear();_event_revision=-1
 match_id=Crypto.new().generate_random_bytes(16).hex_encode();started_at_ticks_msec=Time.get_ticks_msec();timer_seconds=-1;timer_duration=0;level_id=0
 _adopt_state(response.state);opening_side=turn
 for side in 2:players[side].portrait_card_id=str(Presentation.deck_portrait_id(cards,decks[side]))
 log.append("Season 25 match started.");error=""
 if not _recovery_replaying:recovery_changed.emit()
 return players.size()==2
func _adopt_state(state:Dictionary)->void:
 _raw_state=SeasonCatalog.plain(state)
 super._adopt_state(state)
 _sync_graves()
func _sync_graves()->void:
 for side in players.size():
  var grave:Array=[]
  for raw:Dictionary in _raw_state.get("players",[])[side].get("graveyard",[]):grave.append(_normalize_unit(raw))
  players[side].graveyard=grave;players[side].active_spells=[]
  players[side].burn=int(_raw_state.get("players",[])[side].get("burn",0))
func _normalize_unit(raw:Dictionary)->Dictionary:
 var result:Dictionary=super._normalize_unit(raw.duplicate(true))
 # Native thingText is a compact live stat line; retain the compiled printed rules beside it.
 var printed:Dictionary=cards.get(str(result.get("id","")),{})
 if not printed.is_empty():result["description"]=str(printed.get("description",""));result["skill_text"]=result.description
 if result.has("s25"):
  var pieces:Array=[]
  for gear:Dictionary in result.s25.get("equipment_cards",[]):pieces.append(super._normalize_unit(gear))
  result.s25.equipment_cards=pieces
 return result
func _record_move(response:Dictionary,command:Dictionary,previous:Array,previous_turn:int)->void:
 for player:Dictionary in previous:
  for card:Dictionary in player.get("hand_cards",[]):_event_unit_states[int(card.uid)]=card.duplicate(true)
 var kind:String=str(command.get("type",""))
 var side:int=int(command.get("side",previous_turn))
 if side in [0,1] and kind in ["attack","stance","restless","recycle","raise","choose_launch","launch","choose_disable"]:
  var source:Dictionary=_find_in_player(previous[side],int(command.get("source_uid",-1)))
  if source.is_empty():
   for card:Dictionary in previous[side].get("graveyard",[]):
    if int(card.uid)==int(command.get("source_uid",-1)):source=card;break
  if not bool(previous[side].get("cloaked",false)):
   _append_action_log("%s · %s · "%[str(players[side].name),kind.replace("_"," ").capitalize()],source,int(command.get("target_uid",command.get("payload_uid",command.get("gear_uid",-1)))),previous)
 super._record_move(response,command,previous,previous_turn)
 _sync_graves()
func activate(side:int,source_uid:int,target_side:int=-1,target_uid:int=-1)->bool:
 if find_unit(side,source_uid).get("native_activation",false) or not find_unit(side,source_uid).get("elements_adaptation",false):
  if target_side<0 and target_uid>0:
   if target_uid in [1,2]:target_side=target_uid-1;target_uid=-1
   else:
    for owner in 2:
     if not find_unit(owner,target_uid).is_empty():target_side=owner;break
  return super.activate(side,source_uid,target_side,target_uid)
 return apply_action(side,{"type":"attack","source_uid":source_uid,"target_uid":target_side+1 if target_uid==-1 and target_side>=0 else target_uid})
func apply_action(side:int,action:Dictionary)->bool:
 var kind:Variant=action.get("type","")
 if not kind is String:error="Invalid S25 action type.";return false
 if kind in ["play","activate","end_turn","concede"]:
  var allowed:Dictionary={"play":["index","target_side","target_uid"],"activate":["source_uid","target_side","target_uid"],"end_turn":["discard_index"],"concede":[]}
  for key:Variant in action:
   if key=="type":continue
   if key not in allowed[kind] or not action[key] is int or action[key]<-1 or action[key]>32767:error="Invalid S25 action fields.";return false
  return super.apply_action(side,action)
 if not ACTION_FIELDS.has(kind) or kind=="cast":error="Unknown S25 action.";return false
 var command:Dictionary={"cmd":"action","type":kind,"side":side}
 for key:Variant in action:
  if key=="type":continue
  if key not in ACTION_FIELDS[kind] or not action[key] is int:error="Invalid S25 action fields.";return false
  command[key]=action[key]
 if side not in [0,1] or side!=turn or winner>=0:error="This side cannot act now.";return false
 return _commit(command)
func action_unavailable_reason(side:int,uid:int)->String:
 if side not in [0,1] or players.size()!=2 or winner>=0 or side!=turn:return super.action_unavailable_reason(side,uid)
 var card:=find_unit(side,uid)
 if card.is_empty():return "This card is no longer available."
 if bool(card.get("can_activate",false)):return ""
 if uid in players[side].hand_uids:return super.action_unavailable_reason(side,uid)
 if card.get("elements_adaptation",false):return "No ability is available. Check quanta, sleep, frozen and delay counters."
 return "This stance has no available action or legal target. Check sleep, action budget and elemental conditions."
func grave_actions()->Dictionary:return SeasonCatalog.plain(_backend.request({"cmd":"s25_grave_actions"})) if _backend!=null else _remote_grave_actions.duplicate(true)
func choices()->Dictionary:return SeasonCatalog.plain(_backend.request({"cmd":"s25_choices"})) if _backend!=null else _remote_choices.duplicate(true)
func native_state()->Dictionary:return _raw_state.duplicate(true)
static func _digest(state:Dictionary)->String:
 var canonical:Dictionary=SeasonCatalog.plain(state);canonical.erase("hash")
 return JSON.stringify(canonical,"",true).sha256_text()
func _record_recovery(command:Dictionary,response:Dictionary)->void:
 if not _s25_error.is_empty():return
 if _s25_journal.size()>=20000:_s25_error="S25 replay command limit reached; preserve the previous save.";return
 if not _valid_command(command):_s25_error="Unsupported S25 replay command.";return
 _s25_journal.append({"command":SeasonCatalog.plain(command),"digest":_digest(response.state)})
func recovery_capability()->Dictionary:
 return {"ok":true} if _backend!=null and not _frozen.is_empty() and _s25_error.is_empty() else {"ok":false,"error":_s25_error if not _s25_error.is_empty() else "S25 replay is unavailable."}
func export_recovery()->Dictionary:
 if not recovery_capability().get("ok",false):return recovery_capability()
 var names:Array=[]
 for player:Dictionary in players:names.append({"name":str(player.name),"portrait_card_id":str(player.get("portrait_card_id","")),"deck_name":str(player.get("deck_name",""))})
 var payload:Dictionary={"version":REPLAY_VERSION,"season":"s25","identity":_frozen.duplicate(true),"match_id":match_id,"setup":_s25_setup.duplicate(true),"initial_digest":_s25_initial,"journal":_s25_journal.duplicate(true),"level_id":level_id,"players":names,"timer_seconds":timer_seconds,"timer_duration":timer_duration,"final_digest":_digest(_raw_state)}
 if JSON.stringify(payload).to_utf8_buffer().size()>8*1024*1024:return {"ok":false,"error":"S25 replay size limit reached; preserve the previous save."}
 return {"ok":true,"payload":payload}
static func _valid_command(command:Dictionary)->bool:
 if not command.get("cmd") is String:return false
 if command.cmd=="configure":
  if command.size()!=7:return false
  for key:String in ["side","hp","mark_power","draw_power","deck_power"]:
   if not SeasonPolicy.whole(command.get(key),0,2000):return false
  return command.get("low_hand_draw") is bool
 if command.cmd=="ai":return command.size()==2 and SeasonPolicy.whole(command.get("side"),0,1)
 if command.cmd=="disconnect":return command.size()==2 and SeasonPolicy.whole(command.get("side"),0,1)
 if command.cmd!="action" or not command.get("type") is String or not ACTION_FIELDS.has(command.type) or not SeasonPolicy.whole(command.get("side"),0,1):return false
 for key:Variant in command:
  if key in ["cmd","type","side"]:continue
  if key not in ACTION_FIELDS[command.type] or not SeasonPolicy.whole(command[key],-1,32767):return false
 return true
func _begin_replay(payload:Dictionary)->Dictionary:
 var invalid:=_validate_payload(payload)
 if not invalid.is_empty():return {"ok":false,"error":invalid}
 var candidate:RefCounted=get_script().new(payload.identity)
 var catalog:=SeasonCatalog.new(payload.identity)
 if not catalog.error.is_empty():return {"ok":false,"error":catalog.error}
 var setup:Dictionary=SeasonCatalog.plain(payload.setup)
 if not candidate.start(catalog.cards,setup.card_ids,setup.marks,int(setup.seed),int(setup.get("starting_side",-1)),setup.get("pets",[]).map(func(code:Variant)->String:return "" if code==0 else "etg_v_%d"%int(code)),setup.get("overrides",[])):return {"ok":false,"error":candidate.error}
 if candidate._s25_setup!=setup or candidate._s25_initial!=payload.initial_digest:return {"ok":false,"error":"S25 opening replay does not match the saved input."}
 candidate._recovery_replaying=true
 for side in 2:
  for key:String in ["name","portrait_card_id","deck_name"]:candidate.players[side][key]=str(payload.players[side][key])
 return {"ok":true,"match":candidate}
static func _replay_row(candidate:RefCounted,raw:Dictionary)->bool:
 var row:Dictionary=SeasonCatalog.plain(raw)
 if row.command.cmd=="configure":
  var response:Dictionary=candidate._backend.request(row.command)
  if not response.get("ok",false):return false
  candidate._adopt_state(response.state);candidate._record_recovery(row.command,response)
 elif not candidate._commit(row.command):return false
 return candidate._s25_error.is_empty() and not candidate._s25_journal.is_empty() and candidate._s25_journal[-1].digest==row.digest
static func _finish_replay(candidate:RefCounted,payload:Dictionary)->Dictionary:
 if _digest(candidate._raw_state)!=payload.final_digest:return {"ok":false,"error":"S25 final state differs; the saved match was preserved."}
 candidate.match_id=str(payload.match_id);candidate.level_id=int(payload.level_id);candidate.timer_seconds=float(payload.timer_seconds);candidate.timer_duration=float(payload.timer_duration)
 candidate._recovery_replaying=false
 return {"ok":true,"match":candidate}
func restore_recovery(payload:Dictionary)->Dictionary:
 # Candidate isolation prevents rejected input from changing a running match.
 var prepared:=_begin_replay(payload)
 if not prepared.get("ok",false):return prepared
 var candidate:RefCounted=prepared.match
 for row:Dictionary in payload.journal:
  if not _replay_row(candidate,row):return {"ok":false,"error":"S25 replay diverged at command %d; the saved match was preserved."%candidate._s25_journal.size()}
 return _finish_replay(candidate,payload)
func restore_recovery_async(payload:Dictionary,guard:Callable=Callable())->Dictionary:
 var tree:=Engine.get_main_loop() as SceneTree
 if tree==null:return {"ok":false,"error":"S25 recovery requires a scene tree."}
 if guard.is_valid() and not bool(guard.call()):return {"ok":false,"error":"S25 recovery canceled; saved match preserved."}
 await tree.process_frame
 if guard.is_valid() and not bool(guard.call()):return {"ok":false,"error":"S25 recovery canceled; saved match preserved."}
 var prepared:=_begin_replay(payload)
 if not prepared.get("ok",false):return prepared
 var candidate:RefCounted=prepared.match
 var count:=0
 var batch_started:=Time.get_ticks_usec()
 for row:Dictionary in payload.journal:
  if not _replay_row(candidate,row):return {"ok":false,"error":"S25 replay diverged; saved match preserved."}
  count+=1
  if count%8==0 or Time.get_ticks_usec()-batch_started>=4000:
   await tree.process_frame
   if guard.is_valid() and not bool(guard.call()):return {"ok":false,"error":"S25 recovery canceled; saved match preserved."}
   batch_started=Time.get_ticks_usec()
 if guard.is_valid() and not bool(guard.call()):return {"ok":false,"error":"S25 recovery canceled; saved match preserved."}
 return _finish_replay(candidate,payload)
static func _validate_payload(payload:Dictionary)->String:
 if not Recovery.bounded(payload):return "S25 replay exceeds the plain-data limits."
 var keys:Array=["version","season","identity","match_id","setup","initial_digest","journal","level_id","players","timer_seconds","timer_duration","final_digest"]
 if payload.size()!=keys.size():return "Unsupported S25 replay schema."
 for key:Variant in payload:
  if key not in keys:return "Unknown S25 replay field."
 if not SeasonPolicy.whole(payload.get("version"),1,1) or not payload.get("season") is String or payload.season!="s25" or not payload.get("identity") is Dictionary or not payload.get("match_id") is String or payload.match_id.is_empty() or payload.match_id.length()>128 or not payload.get("setup") is Dictionary or not payload.get("journal") is Array or payload.journal.size()>20000 or not SeasonPolicy.whole(payload.get("level_id"),0,6):return "Invalid S25 replay header."
 for key:String in ["initial_digest","final_digest"]:
  if not payload.get(key) is String or not payload[key].is_valid_hex_number(false) or payload[key].length()!=64:return "Invalid S25 replay digest."
 if payload.identity.size()!=6:return "Invalid S25 runtime identity."
 var setup:Dictionary=payload.setup
 var setup_keys:Array=["cmd","decks","marks","seed","card_ids","starting_side","pets","overrides"]
 if setup.size()<5 or setup.size()>8 or not setup.get("cmd") is String or setup.cmd!="start":return "Invalid S25 opening command."
 for key:Variant in setup:
  if key not in setup_keys:return "Unknown S25 opening field."
 if setup.has("overrides") and not setup.overrides is Array:return "Invalid frozen card overrides."
 if setup.has("pets") and not setup.pets is Array:return "Invalid frozen Oracle pets."
 if setup.has("starting_side") and not SeasonPolicy.whole(setup.starting_side,0,1):return "Invalid S25 opening side."
 if not setup.get("decks") is Array or setup.decks.size()!=2:return "Invalid S25 opening codes."
 for codes:Variant in setup.decks:
  if not codes is Array or codes.size()<30 or codes.size()>60:return "Invalid S25 opening codes."
  for code:Variant in codes:
   if not valid_code(code):return "Invalid S25 opening code."
 if not setup.get("card_ids") is Array or setup.card_ids.size()!=2 or not setup.get("marks") is Array or setup.marks.size()!=2 or not SeasonPolicy.whole(setup.get("seed"),0,4294967295):return "Invalid S25 opening input."
 for row:Variant in payload.journal:
  if not row is Dictionary or row.size()!=2 or not row.get("command") is Dictionary or not _valid_command(row.command) or not row.get("digest") is String or row.digest.length()!=64 or not row.digest.is_valid_hex_number(false):return "Invalid S25 replay command."
 if not payload.get("players") is Array or payload.players.size()!=2:return "Invalid S25 player presentation."
 for player:Variant in payload.players:
  if not player is Dictionary or player.size()!=3:return "Invalid S25 player presentation."
  for key:String in ["name","portrait_card_id","deck_name"]:
   if not player.get(key) is String or player[key].length()>256:return "Invalid S25 player presentation."
 for key:String in ["timer_seconds","timer_duration"]:
  if not (payload.get(key) is int or payload.get(key) is float) or not is_finite(float(payload[key])) or abs(float(payload[key]))>86400:return "Invalid S25 timer."
 if JSON.stringify(payload).to_utf8_buffer().size()>8*1024*1024:return "S25 replay is too large."
 return ""
func ai_step(side:int=-1)->bool:
 if side<0:side=turn
 if _raw_state.players[side].deck_codes.all(func(code:Variant)->bool:return int(code) not in range(2500,2697)) and players[side].hand_cards.all(func(card:Dictionary)->bool:return int(card.code) not in range(2500,2697)):
  return super.ai_step(side)
 return preload("res://mods/iconic_elements/scripts/seasons/s25_ai.gd").step(self,side)
func export_recovery_header(include_base:bool=true)->Dictionary:
 if not recovery_capability().get("ok",false):return recovery_capability()
 var names:Array=[]
 for player:Dictionary in players:names.append({"name":str(player.name),"portrait_card_id":str(player.get("portrait_card_id","")),"deck_name":str(player.get("deck_name",""))})
 var header:Dictionary={"ok":true,"match_id":match_id,"command_count":_s25_journal.size(),"state":{"level_id":level_id,"timer_seconds":timer_seconds,"timer_duration":timer_duration,"players":names,"sandbox_used":false}}
 if include_base:header.base={"version":REPLAY_VERSION,"identity":_frozen.duplicate(true),"setup":_s25_setup.duplicate(true),"initial_digest":_s25_initial,"match_id":match_id}
 return SeasonCatalog.plain(header)
func export_recovery_commands(first:int,count:int)->Dictionary:
 if first<0 or count<0 or count>32 or first>_s25_journal.size():return {"ok":false,"error":"Invalid S25 replay range."}
 if not _s25_error.is_empty():return {"ok":false,"error":_s25_error}
 return {"ok":true,"commands":_s25_journal.slice(first,mini(first+count,_s25_journal.size())).duplicate(true)}
static func portable_from_chunks(materialized:Dictionary,last_digest:String)->Dictionary:
 if not materialized.get("checksum") is String:return {}
 var payload:=materialized.duplicate(true);var expected:String=payload.checksum;payload.erase("checksum")
 if Recovery.digest(payload)!=expected or payload.get("sandbox_used")!=false:return {}
 payload.erase("sandbox_used");payload["season"]="s25";payload["final_digest"]=last_digest
 return payload

func _commit(command:Dictionary)->bool:
 if not _s25_error.is_empty() or _s25_journal.size()>=20000:
  error="S25 recovery capacity is exhausted. Preserve or retire this saved run before continuing."
  return false
 return super._commit(command)

func view_for_side(side:int)->Dictionary:
 var snapshot:Dictionary=super.view_for_side(side)
 snapshot["season"]="s25"
 snapshot["s25_identity"]=_frozen.duplicate(true)
 snapshot["s25_grave_actions"]={}
 snapshot["s25_choices"]={}
 if side in [0,1] and side==turn and winner<0:
  var graves:Dictionary=grave_actions();graves.erase("hash")
  var chosen:Dictionary=choices();chosen.erase("hash")
  snapshot["s25_grave_actions"]=graves;snapshot["s25_choices"]=chosen
 return snapshot
func receive_view(snapshot:Dictionary)->void:
 _backend=null;_raw_state={};_s25_setup={};_s25_journal.clear();_frozen={}
 _remote_grave_actions=snapshot.get("s25_grave_actions",{}).duplicate(true)
 _remote_choices=snapshot.get("s25_choices",{}).duplicate(true)
 super.receive_view(snapshot)

func _emit_event(event:Dictionary)->void:
 # S25 emits a native source-zero creation record for newly played/recruited bodies.
 # A replacement requires an old instance; present these creations through the shared summon path.
 if event.get("type")=="replace" and int(event.get("source_uid",-1))==0:event["type"]="summon"
 if event.get("source_card_id")=="etg_v_0":
  var known:Dictionary=_event_unit_states.get(int(event.get("source_uid",-1)),{})
  event["source_card_id"]=str(known.get("id",""))
 if str(event.get("type","")) in ["attack_target","ability_target","ability_resolved"]:
  var source:Dictionary=_event_unit_states.get(int(event.get("source_uid",-1)),{})
  if source.is_empty():source=cards.get(str(event.get("source_card_id","")),{})
  var profile:Dictionary=source.get("s25",source.get("special_profile",source.get("gear_profile",{})))
  var element:String=str(profile.get("damage_element",profile.get("element","")))
  if element in preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd").ELEMENTS:
   event["s25_damage_element"]=element
   var kind:String=str(profile.get("attack_type",""))
   if kind in ["MELEE","RANGED","SPELL"]:event["attack_type"]={"MELEE":Constants.AttackType.MELEE,"RANGED":Constants.AttackType.RANGED,"SPELL":Constants.AttackType.SPELL}[kind]
 super._emit_event(event)

func visible_player(side:int,viewer:int)->Dictionary:
 var result:Dictionary=super.visible_player(side,viewer)
 if side not in [0,1] or viewer not in [0,1] or viewer==side or bool(players[side].get("cloaked",false)):return result
 # Match the native card-local visibility rule. Spectators retain the normal backs.
 for index in players[side].hand_cards.size():
  var card:Dictionary=players[side].hand_cards[index]
  if "precognition" in card.get("flags",[]):
   result.hand_cards[index]=card.duplicate(true);result.hand[index]=str(card.id)
 return result
