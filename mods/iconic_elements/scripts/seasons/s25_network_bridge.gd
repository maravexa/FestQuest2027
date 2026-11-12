extends "res://mods/iconic_elements/scripts/network_bridge.gd"
## The local sealed catalogue owns rules; ENet carries only recipient views and exact actions.
const SeasonCatalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const SeasonMatch=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const SeasonPolicy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
static func identity(source_catalog:RefCounted)->Dictionary:
 var frozen:Dictionary=source_catalog.backend_identity()
 var result:Dictionary={"id":"iconic_elements_s25","name":"Iconic Elements · S25","version":"s25.presentation1"}
 for key:String in ["content_digest","source_digest","rules_revision","protocol_version"]:result[key]=frozen.get(key)
 return result
func ruleset_identity()->Dictionary:return identity(catalog)
func _new_engine()->RefCounted:return SeasonMatch.new(catalog.backend_identity())
func _build_allowed_ids()->void:_allowed_ids=catalog.original_definitions()
func valid_definitions(definitions:Dictionary)->bool:
 # No peer definitions are installed. This also validates the host's local complete catalogue.
 return definitions==catalog.cards and definitions.size() in [197,210,675]
func valid_deck(deck:Variant,mark:int)->bool:
 return deck is Array and mark>=0 and mark<=12 and catalog.validate_deck(deck).is_empty()
func configure(p_session:MultiplayerSession,p_catalog:RefCounted,config:Dictionary)->bool:
 if not super.configure(p_session,p_catalog,config):return false
 if session.role==MultiplayerSession.Role.HOST:
  # Opening and every later revision share the seated presentation barrier.
  _local_presenting=true;_peer_presenting=true
 else:engine.cards=catalog.cards.duplicate(true)
 return true
func _send_view(id:int)->void:
 var side:int=1 if id==_opponent_id and session.role_of(id)==MultiplayerSession.Role.PLAYER else -1
 _sent_catalog[id]=true
 _rpc_sync.rpc_id(id,{},recipient_view(side))
@rpc("authority","call_remote","reliable")
func _rpc_sync(definitions:Dictionary,snapshot:Dictionary)->void:
 if session.role==MultiplayerSession.Role.HOST:return
 if not definitions.is_empty() or not valid_snapshot_cards(snapshot,catalog.cards):
  _reject_sync("The S25 host sent an incompatible sealed view. No rules or saved data were installed.");return
 _remote_presenting=bool(snapshot.get("presentation_pending",false))
 engine.receive_view(_local_art(snapshot));_received_initial_view=true;state_changed.emit()
func valid_snapshot_cards(snapshot:Dictionary,definitions:Dictionary)->bool:
 if not _plain(snapshot,0) or var_to_bytes(snapshot).size()>2*1024*1024 or _has_cosmetics(snapshot):return false
 if snapshot.get("season")!="s25" or not snapshot.get("s25_identity") is Dictionary:return false
 var frozen:Dictionary=snapshot.s25_identity
 if frozen.size()!=6 or not SeasonCatalog.BackendScript._sha(frozen.get("origin_artifact_sha256")):return false
 var expected:Dictionary=catalog.backend_identity()
 for key:String in ["catalog_id","protocol_version","rules_revision","source_digest","content_digest"]:
  if frozen.get(key)!=expected.get(key):return false
 if not _bounded_event_integer(snapshot.get("revision"),0,2147483647) or not _bounded_event_integer(snapshot.get("turn"),0,1) or not _bounded_event_integer(snapshot.get("winner"),-1,1):return false
 if not snapshot.get("s25_grave_actions") is Dictionary or not snapshot.get("s25_choices") is Dictionary:return false
 if local_side==-1 or snapshot.turn!=local_side or snapshot.winner>=0:
  if not snapshot.s25_grave_actions.is_empty() or not snapshot.s25_choices.is_empty():return false
 if not snapshot.s25_grave_actions.is_empty() and not _valid_quotes(snapshot.s25_grave_actions,{"restless":["source_uid","cost","cost_element"],"recycle":["source_uid","target_uid"],"raise":["source_uid","target_uid","cost","cost_element"]},snapshot.turn,snapshot.revision):return false
 var groups:Dictionary={"launch":["source_uid","payload_uid"],"disable":["source_uid","gear_uid"],"selected_launch":["source_uid","payload_uid"],"selected_disable":["source_uid","gear_uid"]}
 if catalog.cards.values().any(func(card:Dictionary)->bool:return card.get("elements_adaptation",false)):
  groups.pickpocket=["source_uid"];groups.selected_pickpocket=["source_uid","target_uid"]
 if not snapshot.s25_choices.is_empty() and not _valid_quotes(snapshot.s25_choices,groups,snapshot.turn,snapshot.revision):return false
 if not super.valid_snapshot_cards(snapshot,definitions):return false
 for event:Dictionary in snapshot.get("events",[]):
  if event.get("type")=="summon" and (not _bounded_event_integer(event.get("target_uid"),3,32767) or not _bounded_event_integer(event.get("side"),0,1)):return false
  if event.get("unit_after") is Dictionary and event.unit_after.has("id") and not _valid_view_unit(event.unit_after,definitions):return false
 for player:Dictionary in snapshot.players:
  if player.hand.size()!=player.hand_cards.size():return false
  for index in player.hand.size():
   if str(player.hand[index])!=str(player.hand_cards[index].get("id","")):return false
  if not player.get("graveyard") is Array or player.graveyard.size()>4096:return false
  for card:Variant in player.graveyard:
   if not _valid_view_unit(card,definitions):return false
 return true
static func _plain(value:Variant,depth:int)->bool:
 if depth>24:return false
 if value is Dictionary:
  if value.size()>8192:return false
  for key:Variant in value:
   if not (key is String or key is StringName or key is int) or not _plain(value[key],depth+1):return false
  return true
 if value is Array:
  if value.size()>8192:return false
  for item:Variant in value:
   if not _plain(item,depth+1):return false
  return true
 return value==null or value is bool or value is int or value is float and is_finite(value) or value is String and value.length()<=32768
func _valid_view_unit(value:Variant,definitions:Dictionary)->bool:
 if not super._valid_view_unit(value,definitions):return false
 if not _bounded_event_integer(value.get("uid"),3,32767):return false
 var expected:Dictionary=definitions[str(value.id)]
 for key:String in ["source_id","source_class","source_faction","source_rarity","life","body_profile","gear_profile","special_profile","name","description"]:
  if SeasonCatalog.plain(value.get(key))!=SeasonCatalog.plain(expected.get(key)):return false
 if not value.get("legal_targets",[]) is Array:return false
 for target:Variant in value.get("legal_targets",[]):
  if not SeasonPolicy.whole(target,1,32767):return false
 if value.has("s25"):
  if not value.s25 is Dictionary or not value.s25.get("equipment_cards",[]) is Array or not value.s25.get("pips") is Dictionary:return false
  if value.s25.get("damage_element") not in preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd").ELEMENTS or value.s25.get("attack_type") not in ["MELEE","RANGED","SPELL"] or value.s25.get("life") not in ["Living","Undead","Mech"]:return false
  for key:String in ["sleeping","frost_freeze","spellweave_active"]:
   if not value.s25.get(key) is bool:return false
  for key:String in ["armor","speed","actions_remaining","actions_spent","overheal","overshield","kill_attack","dodge","resist"]:
   if not SeasonPolicy.whole(value.s25.get(key),-1000000,1000000):return false
  for element:Variant in value.s25.pips:
   if element not in ["Fire","Frost","Storm","Poison","Hex","Shred","Bleed"] or not SeasonPolicy.whole(value.s25.pips[element],0,1000000):return false
  for gear:Variant in value.s25.get("equipment_cards",[]):
   if not gear is Dictionary or not _valid_view_unit(gear,definitions):return false
   if gear.has("s25") and (not gear.s25 is Dictionary or not gear.s25.get("equipment_cards",[]) is Array or not gear.s25.get("equipment_cards",[]).is_empty()):return false
 return true
func _valid_log_references(snapshot:Dictionary,definitions:Dictionary)->bool:
 var references:Variant=snapshot.get("log_refs",{});var lines:Variant=snapshot.get("log",[])
 if not references is Dictionary or not lines is Array or references.size()>80 or lines.size()>80:return false
 if not _bounded_event_integer(snapshot.get("log_offset"),0,2147483647):return false
 var offset:int=int(snapshot.log_offset)
 for line:Variant in lines:
  if not line is String or line.length()>2048:return false
 for index:Variant in references:
  if not index is int or index<offset or index>=offset+lines.size() or not references[index] is Array or references[index].size()>2:return false
  for reference:Variant in references[index]:
   if not reference is Dictionary or reference.size()!=3 or not reference.get("key") is String or not definitions.has(reference.key) or not reference.get("start") is int or not reference.get("length") is int:return false
   var label:String=str(definitions[reference.key].name)
   if reference.start<0 or reference.length!=label.length() or str(lines[index-offset]).substr(reference.start,reference.length)!=label:return false
 return true

static func _valid_quotes(query:Dictionary,groups:Dictionary,side:int,revision:int)->bool:
 if query.size()!=groups.size()+4 or query.get("ok")!=true or query.get("version")!=1 or query.get("side")!=side or query.get("revision")!=revision:return false
 for group:String in groups:
  if not query.get(group) is Array or query[group].size()>8192:return false
  for row:Variant in query[group]:
   if not row is Dictionary or row.size()!=groups[group].size():return false
   for field:String in groups[group]:
    if not SeasonPolicy.whole(row.get(field),0 if field in ["cost","target_uid"] else 1 if field=="cost_element" else 3,75 if field=="cost" else 12 if field=="cost_element" else 32767):return false
 return true

const COSMETICS=["art","art_path","art_file","bundled_art_path","art_focus"]
func recipient_view(side:int)->Dictionary:
 var snapshot:Dictionary=_strip_cosmetics(engine.view_for_side(side))
 snapshot["presentation_pending"]=presentation_pending()
 return snapshot
static func _strip_cosmetics(value:Variant)->Variant:
 if value is Array:
  var result:Array=[]
  for item:Variant in value:result.append(_strip_cosmetics(item))
  return result
 if value is Dictionary:
  var result:Dictionary={}
  for key:Variant in value:
   if key not in COSMETICS:result[key]=_strip_cosmetics(value[key])
  return result
 return value
static func _has_cosmetics(value:Variant)->bool:
 if value is Array:
  for item:Variant in value:
   if _has_cosmetics(item):return true
 elif value is Dictionary:
  for key:Variant in value:
   if key in COSMETICS or _has_cosmetics(value[key]):return true
 return false
func _local_art(value:Variant)->Variant:
 if value is Array:
  var result:Array=[]
  for item:Variant in value:result.append(_local_art(item))
  return result
 if value is Dictionary:
  var result:Dictionary={}
  for key:Variant in value:result[key]=_local_art(value[key])
  if value.get("id") is String and catalog.cards.has(value.id):
   for key:String in COSMETICS:
    if catalog.cards[value.id].has(key):result[key]=catalog.cards[value.id][key]
  return result
 return value
