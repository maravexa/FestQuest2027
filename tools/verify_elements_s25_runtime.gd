extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
const Original=preload("res://mods/iconic_elements/scripts/backend.gd")
const Contract=preload("res://mods/iconic_elements/scripts/seasons/season_content_contract.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 sealed runtime"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 var original:=Original.new()
 check(original.is_available(),"Original native prerequisite is present")
 if not original.is_available():finish();return
 var before:Dictionary=original.request({"cmd":"catalog"})
 var backend:=Backend.new()
 check(backend.is_available(),"separate sealed S25 prerequisite: build_s25_native.py; "+backend.error)
 if not backend.is_available():finish();return
 check(original.request({"cmd":"catalog"})==before and before.get("count")==478,"S25 loader leaves Original catalogue unchanged")
 var catalog:Dictionary=backend.request({"cmd":"catalog"})
 check(catalog.get("count")==675 and catalog.get("base_only")==true,"sealed catalogue admits exactly the 197 base cards plus the pinned 478 Classic cards")
 var classes:Dictionary={}
 for card:Dictionary in catalog.cards:
  var kind:String=str(card.get("source_class","CLASSIC"));classes[kind]=int(classes.get(kind,0))+1
 check(classes=={"ICON":67,"MINION":37,"GEAR":45,"SPECIAL":48,"RESOURCE":13,"CLASSIC":465},"sealed source classes match full authored season")
 var frozen:Dictionary=backend.frozen_identity()
 check(not frozen.is_empty() and not Backend.installed_record(frozen).is_empty(),"frozen runtime resolves exact installed local bytes")
 var metadata:Dictionary=backend.request({"cmd":"metadata"})
 var declaration:Dictionary=Backend.declaration(backend.artifact)
 check(Contract.installed_support(declaration,metadata),"declaration binds actual native content and production support")
 check(Contract.resolve([declaration],metadata,["iconic_elements_s25"],{"quest":6},true).seasons.size()==1,"Original quest six does not unlock S25")
 check(Contract.resolve([declaration],metadata,["iconic_elements_s25"],{"quest":7},true).seasons.size()==2,"False Gods availability at quest seven unlocks S25")
 check(Contract.resolve([declaration],metadata,[],{"quest":7},true).seasons.size()==1,"disabled child blocks new admission")
 check(Contract.can_restore(declaration,metadata),"frozen content restore is independent of new admission toggles/gate")
 for field:String in ["version","source_count","protocol_version","base_only","s25_runtime","s25_development","source_digest","content_digest","sha256","descriptor_sha256","class_name","library","descriptor","platform","arch"]:
  var invalid:Dictionary=backend.artifact.duplicate(true)
  invalid[field]=false if field not in ["base_only","s25_runtime","s25_development"] else 1
  check(not Backend.valid_record(invalid),"malformed runtime record rejects "+field)
 var foreign:Dictionary=frozen.duplicate(true);foreign.origin_artifact_sha256="a".repeat(64)
 check(not Backend.installed_record(foreign).is_empty(),"portable frozen content may choose checksummed local compatible bytes (simulated)")
 foreign.content_digest="0".repeat(64)
 check(Backend.installed_record(foreign).is_empty(),"different frozen content never aliases current runtime")
 check(not backend.request({"cmd":"catalog","catalog_id":"original"}).get("ok",false),"public sealed backend rejects cross-season calls")
 var cards:Array=[]
 for card:Dictionary in catalog.cards:
  if card.get("source_id","")=="il_legion_recruit":
   for index in 40:cards.append(int(card.code))
 var started:Dictionary=backend.request({"cmd":"start","decks":[cards,cards],"marks":[4,4],"seed":73,"starting_side":0})
 check(started.get("ok",false) and started.state.hash_hex is String and started.state.hash_hex.length()==16,"sealed match exposes exact native hash for portable JSON recovery")
 var state:Dictionary=backend.request({"cmd":"state"})
 check(not backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":4,"value":75}).get("ok",false) and backend.request({"cmd":"state"})==state,"sealed mutation backdoor rejects atomically")
 check(original.request({"cmd":"catalog"})==before,"Original remains independent after S25 match/mutation rejection")
 finish()
func finish()->void:
 print("ELEMENTS S25 RUNTIME: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
