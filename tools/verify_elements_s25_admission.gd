extends Node
## Actual production registry/menu; the only fixture data is disposable progression and ownership.
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Registry=preload("res://mods/iconic_elements/scripts/seasons/s25_registry.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/collection_service.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:int=20)->void:
 for step in n:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("S25 production admission"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Production Admission","res://icons_tcg/data/test/test_player_deck.tres")
 ModLoader.set_mod_enabled("iconic_elements",true);ModLoader.set_mod_enabled("iconic_elements_s25",true)
 check(Registry.PLAYER_INTEGRATION_READY,"production integration gate is enabled only for the completed source batch")
 var catalog:=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var original:=Collection.new();original.configure(catalog);check(original.choose_starter(6)==OK,"isolated Original starter")
 var candidate:Dictionary=original._state.duplicate(true);candidate.progression.quest=6;check(original._write(candidate)==OK,"isolated pre-False-Gods progression")
 check(not Registry.admission({"quest":6}).get("ok",false) and not Registry.admission({"quest":7.5}).get("ok",false),"locked/fractional progression never admits S25")
 check(not ClassDB.class_exists(&"IconicElementsS25Native"),"locked admission does not load a native season")
 var menu:Control=load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate();add_child(menu);await frames(30)
 check(menu.find_child("CampaignSeasonPages",true,false).page_ids()==[&"original"],"actual production menu stays faithful Original before availability")
 menu.queue_free();await frames()
 candidate=original._state.duplicate(true);candidate.progression.quest=7;check(original._write(candidate)==OK,"isolated False-Gods-available progression")
 check(Registry.admission({"quest":7}).get("ok",false),"availability unlocks without a False Gods victory")
 menu=load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate();add_child(menu);await frames(35)
 check(menu.find_child("CampaignSeasonPages",true,false).page_ids()==[&"original",&"s25"],"actual production registry adds the complete S25 region")
 var host:Node=menu._get_s25_host();check(host.ensure_loaded(),"explicit fixture loads the optional host");check(host.collection.choose_starter(4)==OK,"S25 owned starter")
 menu._cycle_season(1);await get_tree().create_timer(.25).timeout;await frames()
 host.start_level(0);await frames(3)
 check(host.engine!=null and host.session.has_active(),"production level starts through owned atomic admission")
 if host.engine==null:menu.queue_free();finish();return
 var id:String=host.engine.match_id;var digest:String=host.engine._digest(host.engine.native_state())
 host.close_overlay();await frames()
 ModLoader.set_mod_enabled("iconic_elements_s25",false);await frames(30)
 check(not Registry.admission({"quest":7}).get("ok",false) and menu._season_id==&"original","disabled child blocks new admission and removes its page")
 check(menu.find_child("S25RecoveryControls",true,false)!=null,"actual menu retains the frozen recovery affordance")
 host.start_level(0)
 check(host.session.document.match_id==id and host.session.has_active(),"disabled new admission cannot replace the existing run")
 await host.resume();await frames(3)
 check(host.engine!=null and host.engine.match_id==id and host.engine._digest(host.engine.native_state())==digest,"production resume ignores a later child toggle without changing identity/state")
 host.forfeit();var deadline:int=Time.get_ticks_msec()+18000
 while Time.get_ticks_msec()<deadline and host._kind!="results":await get_tree().process_frame
 check(host._kind=="results" and host.session.document.status=="settled" and host.collection.state().receipts.has(id),"disabled-child restored run settles exactly through its native result")
 if host._kind=="results":host.close_overlay()
 await frames();menu.queue_free();await frames()
 finish()
func finish()->void:
 print("ELEMENTS S25 ADMISSION: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
