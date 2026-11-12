extends RefCounted
## One profile-bound S25 run. Immutable chunks precede its small atomic session manifest.
const Chunks=preload("res://mods/iconic_elements/scripts/seasons/s25_chunks.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const ProfileJSON=preload("res://shared/util/profile_json.gd")
const FILE_NAME=Collection.SESSION_FILE_NAME
var error:=""
var document:Dictionary={}
var _profile:=""
var _scope:=""
var _disk_sha:=""
var _loaded_ok:=false
var _chunks:RefCounted
var _collection:RefCounted
var _catalog:RefCounted
func configure(catalog:RefCounted,collection:RefCounted)->bool:
 _catalog=catalog;_collection=collection;_profile=str(ProfileMgr.get_profile_id());_scope=ProfileMgr.get_profile_dir()
 return load_pending()
func current()->bool:return ProfileMgr.has_profile() and _profile==str(ProfileMgr.get_profile_id()) and _scope==ProfileMgr.get_profile_dir()
func _fail(message:String)->bool:error=message;return false
func _same_disk()->bool:
 if not _loaded_ok or not current():return _fail("Reload this S25 session before continuing. This session belongs to the profile that started it.")
 var sha:String=FileAccess.get_sha256(_scope.path_join(FILE_NAME)) if FileAccess.file_exists(_scope.path_join(FILE_NAME)) else ""
 return true if sha==_disk_sha else _fail("The saved S25 session changed. Reload before continuing.")
static func _checksum(value:Dictionary)->String:
 var copy:=value.duplicate(true);copy.erase("checksum")
 return JSON.stringify(JSON.parse_string(JSON.stringify(copy,"",true)),"",true).sha256_text()
func _valid(value:Variant)->bool:
 if not value is Dictionary or value.size()!=10 or not Match.Recovery.bounded(value):return false
 for key:Variant in value:
  if key not in ["version","season","profile_id","revision","match_id","status","tier","payload","reward","checksum"]:return false
 if not Policy.whole(value.get("version"),1,1) or not value.get("season") is String or value.season!="s25" or not value.get("profile_id") is String or value.profile_id!=_profile or not Policy.whole(value.get("revision"),1,2147483647) or not value.get("match_id") is String or value.match_id.length()!=32 or not value.match_id.is_valid_hex_number(false) or not value.get("status") is String or value.status not in ["active","settled","abandoned"] or not Policy.whole(value.get("tier"),0,5) or not value.get("payload") is Dictionary or not value.get("reward") is Dictionary or not value.get("checksum") is String:return false
 if value.checksum!=_checksum(value):return false
 if value.status=="settled":
  var reward:Dictionary=value.reward
  if not reward.get("won") is bool or not Policy.whole(reward.get("hp"),-32768,32767) or not Policy.whole(reward.get("max_hp"),1,32767) or reward!=Policy.reward(int(value.tier),int(reward.hp),int(reward.max_hp),bool(reward.won)):return false
 elif not value.reward.is_empty():return false
 var chunks:=Chunks.new(_profile,_scope,str(value.match_id))
 return chunks._manifest_valid(value.payload)
func load_pending()->bool:
 error="";document={};_chunks=null;_loaded_ok=false
 if not current():return _fail("Choose the profile that owns this S25 session.")
 if ProfileJSON.recover(_scope)!=OK:return _fail("A pending profile transaction needs recovery. Saved files were preserved.")
 var path:=_scope.path_join(FILE_NAME);var loaded:Dictionary=ProfileJSON.read(path)
 if loaded.error!=OK:return _fail("The S25 session is unreadable. Its file was preserved.")
 if FileAccess.file_exists(path):
  loaded.data=Match.SeasonCatalog.plain(loaded.data)
  if not _valid(loaded.data):return _fail("Unsupported S25 session data. Its file was preserved.")
  document=loaded.data.duplicate(true)
 _disk_sha=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
 if not _collection.load_profile():return _fail(_collection.error)
 if not document.is_empty():
  var owned:Dictionary=_collection.state()
  var admission:Variant=owned.admissions.get(document.match_id)
  if not admission is Dictionary or int(admission.tier)!=int(document.tier):return _fail("S25 session and admission receipts disagree. Saved files were preserved.")
  if document.status=="settled":
   var receipt:Dictionary=owned.receipts.get(document.match_id,{})
   receipt=receipt.duplicate(true);receipt.erase("match_id");receipt.erase("settled_at")
   if receipt!=document.reward:return _fail("S25 terminal session and reward receipt disagree. Saved files were preserved.")
  elif owned.receipts.has(document.match_id):return _fail("S25 session is active after settlement. Saved files were preserved.")
 _loaded_ok=true
 return true
func has_active()->bool:return document.get("status","")=="active"
func _prepared(engine:RefCounted,status:String="active",reward:Dictionary={})->Dictionary:
 if _chunks==null:_chunks=Chunks.new(_profile,_scope,str(engine.match_id))
 var previous:Dictionary=document.get("payload",{}) if document.get("match_id")==engine.match_id else {}
 var prepared:Dictionary=_chunks.prepare(engine,previous)
 if not prepared.get("ok",false):error=str(prepared.get("error","S25 checkpoint failed."));return {}
 var candidate:Dictionary={"version":1,"season":"s25","profile_id":_profile,"revision":int(document.get("revision",0))+1,"match_id":str(engine.match_id),"status":status,"tier":int(engine.level_id),"payload":prepared.payload,"reward":reward.duplicate(true)}
 candidate.checksum=_checksum(candidate)
 return candidate
func _adopt(candidate:Dictionary)->bool:
 var loaded:Dictionary=ProfileJSON.read(_scope.path_join(FILE_NAME))
 if loaded.error!=OK or not Match.Recovery.bounded(loaded.data):
  _loaded_ok=false;return _fail("The S25 session changed during commit. Reload before continuing; saved files were preserved.")
 var committed:Dictionary=Match.SeasonCatalog.plain(loaded.data)
 if not _valid(committed) or committed.checksum!=candidate.checksum:
  _loaded_ok=false;return _fail("The S25 session changed during commit. Reload before continuing; saved files were preserved.")
 _loaded_ok=true;document=candidate.duplicate(true);_disk_sha=FileAccess.get_sha256(_scope.path_join(FILE_NAME));error="";return true
func begin(engine:RefCounted,tier:int)->bool:
 if not _same_disk():return false
 if has_active():return _fail("Resume or discard the active S25 match before starting another.")
 if tier<0 or tier>5 or engine.level_id!=tier or engine._s25_journal.size()!=1:return _fail("S25 challenge setup is not ready for admission.")
 var level:Dictionary=_catalog.level_definitions()[tier]
 var expected:Dictionary={"cmd":"configure","side":1,"hp":level.hp,"mark_power":level.mark_power,"draw_power":level.draw_power,"deck_power":level.deck_power,"low_hand_draw":level.low_hand_draw}
 if engine._s25_journal[0].command!=expected:return _fail("S25 challenge parameters do not match this tier.")
 if not _collection.validate_owned_deck(engine._s25_setup.card_ids[0]).is_empty():return _fail("The S25 player loadout is no longer owned.")
 _chunks=null
 var candidate:=_prepared(engine)
 if candidate.is_empty():return false
 var status:int=_collection.admit_entry(str(engine.match_id),tier,{FILE_NAME:candidate})
 if status!=OK:return _fail(_collection.error if not _collection.error.is_empty() else "S25 entry could not be saved.")
 return _adopt(candidate)
func save(engine:RefCounted)->bool:
 if not _same_disk():return false
 if not has_active() or document.match_id!=engine.match_id:return _fail("This is not the active S25 match.")
 var candidate:=_prepared(engine)
 if candidate.is_empty():return false
 if ProfileJSON.commit(_scope,{FILE_NAME:candidate})!=OK:_loaded_ok=false;return _fail("S25 checkpoint could not be committed. The previous save was preserved.")
 return _adopt(candidate)
func restore()->Dictionary:
 if not _same_disk() or not has_active():return {"ok":false,"error":error if not error.is_empty() else "No active S25 match."}
 var chunks:=Chunks.new(_profile,_scope,str(document.match_id))
 var loaded:Dictionary=chunks.materialize(document.payload)
 if not loaded.get("ok",false):return loaded
 var payload:Dictionary=Match.portable_from_chunks(loaded.payload,str(document.payload.last_digest))
 if payload.is_empty():return {"ok":false,"error":"S25 chunked replay checksum is invalid."}
 var restored:Dictionary=Match.new().restore_recovery(payload)
 if not restored.get("ok",false):return restored
 if str(restored.match.match_id)!=str(document.match_id) or int(restored.match.level_id)!=int(document.tier):return {"ok":false,"error":"S25 session and replay identities disagree."}
 _chunks=chunks
 return restored
func settle(engine:RefCounted)->bool:
 if not _same_disk():return false
 if not _collection.load_profile():return _fail(_collection.error)
 if document.get("match_id")!=engine.match_id or document.get("status") not in ["active","settled"]:return _fail("This S25 match is not eligible for settlement.")
 var state:Dictionary=engine.native_state()
 if state.get("winner",-1) not in [0,1] or engine.level_id!=int(document.tier):return _fail("Only the authoritative terminal S25 result can settle.")
 var player:Dictionary=state.players[0]
 var reward:Dictionary=Policy.reward(int(document.tier),int(player.hp),int(player.max_hp),int(state.winner)==0)
 if document.status=="settled":return true if document.reward==reward else _fail("The settled S25 result changed.")
 var candidate:=_prepared(engine,"settled",reward)
 if candidate.is_empty():return false
 if _collection.settle(str(engine.match_id),reward,{FILE_NAME:candidate})!=OK:return _fail(_collection.error if not _collection.error.is_empty() else "S25 settlement could not be saved.")
 return _adopt(candidate)
func abandon()->bool:
 if not _same_disk() or not has_active():return false
 var candidate:=document.duplicate(true);candidate.status="abandoned";candidate.revision=int(candidate.revision)+1;candidate.checksum=_checksum(candidate)
 if ProfileJSON.commit(_scope,{FILE_NAME:candidate})!=OK:_loaded_ok=false;return _fail("S25 retirement could not be saved. The active match was preserved.")
 return _adopt(candidate)

func restore_async(guard:Callable=Callable())->Dictionary:
 if not _same_disk() or not has_active():return {"ok":false,"error":error if not error.is_empty() else "No active S25 match."}
 var binding:String=_disk_sha
 var current_guard:Callable=func()->bool:return current() and _loaded_ok and _disk_sha==binding and (not guard.is_valid() or bool(guard.call()))
 var chunks:=Chunks.new(_profile,_scope,str(document.match_id))
 var loaded:Dictionary=await chunks.materialize_async(document.payload,current_guard)
 if not loaded.get("ok",false):return loaded
 if not current_guard.call() or not _same_disk():return {"ok":false,"error":"S25 recovery canceled; saved match preserved."}
 var payload:Dictionary=Match.portable_from_chunks(loaded.payload,str(document.payload.last_digest))
 if payload.is_empty():return {"ok":false,"error":"S25 chunked replay checksum is invalid."}
 var restored:Dictionary=await Match.new().restore_recovery_async(payload,current_guard)
 if not restored.get("ok",false):return restored
 if not current_guard.call() or not _same_disk() or str(restored.match.match_id)!=str(document.match_id) or int(restored.match.level_id)!=int(document.tier):return {"ok":false,"error":"S25 recovery binding changed; saved match preserved."}
 _chunks=chunks
 return restored
## Read only the bounded manifest/base before choosing a native adapter. Full replay remains mandatory.
static func peek_frozen_identity()->Dictionary:
 if not ProfileMgr.has_profile():return {"ok":true,"found":false}
 var scope:String=ProfileMgr.get_profile_dir();var profile:String=str(ProfileMgr.get_profile_id())
 if ProfileJSON.recover(scope)!=OK:return {"ok":false,"found":true,"error":"A pending profile transaction needs recovery; saved files were preserved."}
 var path:String=scope.path_join(FILE_NAME)
 if not FileAccess.file_exists(path):return {"ok":true,"found":false}
 var file:=FileAccess.open(path,FileAccess.READ)
 if file==null or file.get_length()>128*1024:return {"ok":false,"found":true,"error":"The S25 session is unreadable or too large; its file was preserved."}
 var raw:Variant=JSON.parse_string(file.get_as_text())
 if not raw is Dictionary or raw.size()!=10 or not Match.Recovery.bounded(raw) or not raw.get("checksum") is String or raw.checksum!=_checksum(raw) or not raw.get("profile_id") is String or raw.profile_id!=profile or not raw.get("status") is String or raw.status not in ["active","settled","abandoned"] or not raw.get("season") is String or raw.season!="s25" or not Policy.whole(raw.get("version"),1,1) or not raw.get("match_id") is String or not raw.get("payload") is Dictionary:return {"ok":false,"found":true,"error":"Unsupported S25 session data; its file was preserved."}
 if raw.status!="active":return {"ok":true,"found":false}
 var chunks:=Chunks.new(profile,scope,str(raw.match_id))
 if not chunks._manifest_valid(raw.payload):return {"ok":false,"found":true,"error":"Unsupported S25 recovery manifest; saved files were preserved."}
 var base:Dictionary=chunks._read_blob(raw.payload.base,"base")
 if not base.get("ok",false):return {"ok":false,"found":true,"error":str(base.get("error","S25 recovery base is unavailable."))}
 if not chunks._base_valid(base.data):return {"ok":false,"found":true,"error":"The S25 recovery base belongs to a different run."}
 return {"ok":true,"found":true,"identity":base.data.identity.duplicate(true),"match_id":str(raw.match_id)}
