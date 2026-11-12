extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Classic=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle=preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Season=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:run.call_deferred()
func ready_menu(menu:Control)->void:
 var deadline:int=Time.get_ticks_msec()+30000
 while Time.get_ticks_msec()<deadline and not bool(menu.get_meta("menu_ready",false)):await get_tree().process_frame
func run()->void:
 if not Guard.require_isolated("Elements navigation performance"):get_tree().quit(2);return
 ProfileMgr.create_profile("Navigation performance","res://icons_tcg/data/test/test_player_deck.tres")
 ModLoader.set_mod_enabled("iconic_elements",true);ModLoader.set_mod_enabled("iconic_elements_s25",true)
 var catalog:=Classic.new();catalog.rebuild(CardDatabase.get_all_cards())
 var common:=Collection.new();common.configure(catalog);check(common.choose_starter(6)==OK,"navigation fixture starter")
 var state:Dictionary=common.state();state.progression.quest=7;check(common._write(state)==OK,"navigation fixture unlocked seasons")
 for i in 4:await get_tree().process_frame
 RuntimeWorkMetrics.enabled=true;RuntimeWorkMetrics.reset()
 var began:int=Time.get_ticks_usec()
 for i in 10:check(common.load_profile(),"unchanged inventory read")
 print("NAV PERF ",JSON.stringify({"phase":"inventory_10","us":Time.get_ticks_usec()-began,"metrics":RuntimeWorkMetrics.snapshot()}))
 RuntimeWorkMetrics.reset();began=Time.get_ticks_usec()
 for i in 3:
  var oracle:=Oracle.new();oracle.configure(catalog);check(oracle.error.is_empty() and not oracle.eligible_cards(6,false).is_empty(),"Oracle pool remains readable")
 print("NAV PERF ",JSON.stringify({"phase":"oracle_configure_3","us":Time.get_ticks_usec()-began,"metrics":RuntimeWorkMetrics.snapshot()}))
 for i in 2:
  RuntimeWorkMetrics.reset();began=Time.get_ticks_usec()
  var menu:Control=load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate();add_child(menu);await ready_menu(menu)
  check(bool(menu.get_meta("menu_ready",false)),"campaign ready")
  print("NAV PERF ",JSON.stringify({"phase":"campaign_"+str(i),"us":Time.get_ticks_usec()-began,"metrics":RuntimeWorkMetrics.snapshot()}))
  check((menu._s25_host==null or menu._s25_host.catalog==null),"hidden season does not load the native engine")
  var board_id:int=menu._menu.get_instance_id()
  RuntimeWorkMetrics.reset();began=Time.get_ticks_usec();menu._open_oracle()
  var view:Control=menu._overlay;await ready_menu(view)
  check(bool(view.get_meta("menu_ready",false)),"actual Oracle is ready behind its loading veil")
  check(int(RuntimeWorkMetrics.snapshot(&"profile.write").get("count",0))==0,"Oracle inspection makes no save")
  print("NAV PERF ",JSON.stringify({"phase":"oracle_view_"+str(i),"us":Time.get_ticks_usec()-began,"metrics":RuntimeWorkMetrics.snapshot()}))
  began=Time.get_ticks_usec();view._close();await get_tree().process_frame
  check(menu._overlay==null and menu._menu.get_instance_id()==board_id and not menu._menu_rebuilding,"Oracle inspection returns to the same pictured board")
  print("NAV PERF ",JSON.stringify({"phase":"oracle_back_"+str(i),"us":Time.get_ticks_usec()-began,"metrics":RuntimeWorkMetrics.snapshot()}))
  if i==1:
   menu._cycle_season(1)
   var deadline:int=Time.get_ticks_msec()+20000
   while Time.get_ticks_msec()<deadline and menu.find_child("S25LevelButtons",true,false)==null:await get_tree().process_frame
   check(menu._s25_host!=null and menu._s25_host._posters.size()==6,"selecting the optional season builds the existing six posters")
   check(ClassDB.class_exists(&"IconicElementsS25Native"),"only the selected season loads its native engine")
  menu.queue_free();for j in 3:await get_tree().process_frame
 # Cached metadata is detached and follows changes to the caller's visible originals.
 var first:RefCounted=Season.for_rewards(catalog.cards);var original_name:String=str(first.cards.etg_v_1400.name)
 first.cards.etg_v_1400.name="Caller mutation"
 var second:RefCounted=Season.for_rewards(catalog.cards)
 check(second.cards.etg_v_1400.name==original_name,"cached catalogue copies never share mutable card rows")
 var changed:Dictionary=catalog.cards.duplicate(true);changed.etg_v_1400.name="Changed visible pillar"
 check(Season.for_rewards(changed).cards.etg_v_1400.name=="Changed visible pillar","visible customization changes invalidate metadata cache")
 # Exercise the APK-only cache boundary with an isolated input and a real mod revision.
 var input:String="user://immutable-pack-hash-fixture.bin"
 var file:=FileAccess.open(input,FileAccess.WRITE);file.store_string("first");file.close()
 RuntimeWorkMetrics.reset();var digest:String=Backend._hash_input(input,true)
 for i in 4:check(Backend._hash_input(input,true)==digest,"immutable packed input reuses its verified digest")
 check(int(RuntimeWorkMetrics.snapshot(&"s25.hash_read").get("count",0))==1,"unchanged APK input is hashed once")
 file=FileAccess.open(input,FileAccess.WRITE);file.store_string("second");file.close()
 check(Backend._hash_input(input,false)!=digest,"desktop/source integrity checks stay live")
 ModLoader.set_mod_enabled("iconic_elements_s25",false)
 check(Backend._hash_input(input,true)!=digest,"a content revision invalidates APK hash cache")
 ModLoader.set_mod_enabled("iconic_elements_s25",true)
 print("ELEMENTS NAVIGATION PERFORMANCE: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
