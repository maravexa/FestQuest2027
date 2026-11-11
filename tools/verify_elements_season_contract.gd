extends Node
const Contract=preload("res://mods/iconic_elements/scripts/seasons/season_content_contract.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 var declaration:Dictionary={"version":1,"id":"s25","owner_mod":Contract.S25_OWNER,"native_catalog":Contract.S25_CATALOG,"source_digest":"a".repeat(64),"content_digest":"b".repeat(64),"source_count":197,"unlock":"original_false_gods"}
 var metadata:Dictionary={"native_catalogs":{Contract.S25_CATALOG:{"version":1,"family":"original","source_digest":declaration.source_digest,"content_digest":declaration.content_digest,"source_count":197,"ready_for_play":true}}}
 check(Contract.valid_declaration(declaration),"sealed S25 child declaration validates")
 var current:=Contract.resolve([],{},[],{},true)
 check(current.seasons.size()==1 and current.seasons[0].id=="original","current empty contract preserves Original alone")
 for quest in [0,6]:
  current=Contract.resolve([declaration],metadata,[Contract.S25_OWNER],{"quest":quest,"wins":{"6":9}},true)
  check(current.seasons.size()==1,"False God victories do not substitute for the authored unlock gate")
 current=Contract.resolve([declaration],metadata,[Contract.S25_OWNER],{"quest":7},true)
 check(current.seasons.size()==2 and current.seasons[1].level_names==["Legend","Demi God","Younger God","Neo God","Elder God","Void Mother"],"quest completion admits verified enabled content with all six requested labels")
 current.seasons[1].catalogue.content_digest="changed"
 check(declaration.content_digest=="b".repeat(64),"resolved season metadata does not alias declaration")
 check(Contract.resolve([declaration],metadata,[],{"quest":7},true).seasons.size()==1,"disabled child cannot create a new admission")
 check(Contract.can_restore(declaration,metadata),"frozen content remains restorable independent of later enablement")
 check(Contract.resolve([declaration],metadata,[Contract.S25_OWNER],{"quest":7},false).seasons.is_empty(),"missing parent blocks child admission")
 check(Contract.resolve([declaration],{},[Contract.S25_OWNER],{"quest":7},true).seasons.size()==1,"planned declaration cannot manufacture missing native content")
 var changed:Dictionary=metadata.duplicate(true);changed.native_catalogs[Contract.S25_CATALOG].content_digest="c".repeat(64)
 check(not Contract.can_restore(declaration,changed) and Contract.resolve([declaration],changed,[Contract.S25_OWNER],{"quest":7},true).seasons.size()==1,"content change fails closed for admission and frozen recovery")
 changed=metadata.duplicate(true);changed.native_catalogs[Contract.S25_CATALOG].source_count=196
 check(not Contract.installed_support(declaration,changed),"partial card coverage is not a complete season")
 changed=metadata.duplicate(true);changed.native_catalogs[Contract.S25_CATALOG].ready_for_play=false
 check(not Contract.can_restore(declaration,changed) and Contract.resolve([declaration],changed,[Contract.S25_OWNER],{"quest":7},true).seasons.size()==1,"development mappings cannot advertise complete playability")
 changed=metadata.duplicate(true);changed.native_catalogs[Contract.S25_CATALOG].version=true
 check(not Contract.installed_support(declaration,changed),"boolean native metadata version cannot impersonate schema one")
 check(Contract.resolve([declaration,declaration],metadata,[Contract.S25_OWNER],{"quest":7},true).seasons.size()==1,"duplicate claims reject rather than choosing an order")
 for mutation:Dictionary in [{"version":2},{"version":true},{"source_count":true},{"id":"s26"},{"owner_mod":"foreign"},{"unlock":"win_once"},{"source_count":-1},{"source_count":8},{"source_count":1.5},{"content_digest":"not-a-digest"},{"extra":true}]:
  var bad:=declaration.duplicate(true);bad.merge(mutation,true)
  check(not Contract.valid_declaration(bad),"unsupported declaration is rejected "+str(mutation.keys()))
 # Profile changes are inputs; a completed old profile cannot unlock the next profile.
 check(Contract.resolve([declaration],metadata,[Contract.S25_OWNER],{"quest":0},true).seasons.size()==1,"profile switch does not inherit a global unlock cache")
 print("ELEMENTS SEASON CONTRACT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
