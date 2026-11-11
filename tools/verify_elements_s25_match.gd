extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 match"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 var catalog:=Catalog.new()
 check(catalog.error.is_empty() and catalog.cards.size()==197,"compiled catalogue available")
 if not catalog.error.is_empty() or catalog.cards.size()!=197:finish();return
 var engine:=Match.new()
 var decks:Array=[catalog.starter_deck(4),catalog.starter_deck(2)]
 check(engine.start(catalog.cards,decks,[0,0],73,0),"start legal S25 match")
 if engine.players.size()!=2:finish();return
 engine.configure_level(catalog.level_definitions()[1])
 check(engine.error.is_empty() and engine.level_id==1,"challenge configuration is recorded")
 var initial:Dictionary=engine.export_recovery()
 check(initial.get("ok",false),"opening replay export")
 var attempts:=0
 while engine.winner<0 and attempts<160:
  check(engine.ai_step(),"typed AI step %d"%attempts)
  attempts+=1
  if attempts in [10,40,100]:
   var exported:Dictionary=engine.export_recovery()
   check(exported.get("ok",false),"mid-match replay export")
   if exported.get("ok",false):
    var payload:Dictionary=JSON.parse_string(JSON.stringify(exported.payload))
    var restored:Dictionary=Match.new().restore_recovery(payload)
    check(restored.get("ok",false),"JSON replay exact: "+str(restored.get("error","")))
    if restored.get("ok",false):check(Match._digest(restored.match.native_state())==Match._digest(engine.native_state()) and restored.match.match_id==engine.match_id,"authoritative state and match identity survive replay")
 var state:Dictionary=engine.native_state()
 check(not engine.apply_action(engine.turn,{"type":"stance","source_uid":false,"stance":1}) and engine.native_state()==state,"malformed typed action rejects atomically")
 check(not engine.sandbox_edit({"operation":"quanta","side":0,"element":4,"value":75}) and engine.native_state()==state,"sealed sandbox rejects atomically")
 var exported:Dictionary=engine.export_recovery()
 check(exported.get("ok",false),"final replay export")
 if exported.get("ok",false):
  var bad:Dictionary=exported.payload.duplicate(true);bad.final_digest="0".repeat(64)
  check(not engine.restore_recovery(bad).get("ok",false) and engine.native_state()==state,"divergent replay preserves active adapter")
  bad=exported.payload.duplicate(true);bad.journal[0].command.side=false
  check(not engine.restore_recovery(bad).get("ok",false) and engine.native_state()==state,"malformed replay preserves active adapter")
  bad=exported.payload.duplicate(true);bad.identity.content_digest="0".repeat(64)
  check(not engine.restore_recovery(bad).get("ok",false),"missing frozen content rejects without alias")
 check(engine._s25_journal.all(func(row:Dictionary)->bool:return row.command.cmd!="ai"),"AI journals resolved public typed commands")
 check(engine.players[0].graveyard==engine.native_state().players[0].graveyard.map(func(raw:Dictionary)->Dictionary:return engine._normalize_unit(raw)),"graveyard remains authoritative after presentation logging")
 finish()
func finish()->void:
 print("ELEMENTS S25 MATCH: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
