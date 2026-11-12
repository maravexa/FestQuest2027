extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Flow=preload("res://tools/verify_elements_s25_flow.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const SharedView=preload("res://mods/iconic_elements/scripts/collection_view.gd")
const Store=preload("res://shared/util/profile_json.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(count:int=15)->void:
 for i in count:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("S25 refinement"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 refinement","res://icons_tcg/data/test/test_player_deck.tres")
 var oc=load("res://mods/iconic_elements/scripts/catalog.gd").new();oc.rebuild(CardDatabase.get_all_cards())
 var osvc=load("res://mods/iconic_elements/scripts/collection_service.gd").new();osvc.configure(oc);osvc.choose_starter(6)
 var fixture:Dictionary=osvc._state.duplicate(true);fixture.progression.quest=7;osvc._write(fixture)
 var original_owned:Dictionary=osvc.state().owned.duplicate(true)
 var menu:=Flow.CandidateMenu.new();add_child(menu);await frames(50)
 var host=menu._get_s25_host()
 check(host.ensure_loaded(),"load the production S25 host: "+host.error)
 if host.catalog==null:finish();return
 for faction in range(1,7):
  var deck:Dictionary=host.catalog.starter_definition(faction)
  var resources:Array=deck.cards.filter(func(id:String)->bool:return int(host.catalog.cards[id].code) in host.catalog.RESOURCE_CODES)
  check(deck.cards.size()==48 and resources.size()==18 and host.catalog.validate_deck(deck.cards).is_empty(),"starter %d has eighteen legal resources"%faction)
  var generated:Array=resources.map(func(id:String)->int:return int(host.catalog.cards[id].element))
  check(deck.cards.all(func(id:String)->bool:return int(host.catalog.cards[id].cost)==0 or int(host.catalog.cards[id].element) in generated),"starter %d covers every printed affinity"%faction)
 var starter:Dictionary=host.catalog.starter_definition(4)
 var legacy_cards:Array=starter.cards.filter(func(id:String)->bool:return int(host.catalog.cards[id].code) not in host.catalog.RESOURCE_CODES)
 var legacy:Dictionary=host.collection._initial()
 legacy.starter_selected=true;legacy.owned=host.collection.count_cards(legacy_cards);legacy.active=starter.id
 legacy.decks=[{"id":starter.id,"name":starter.name,"mark":0,"cards":legacy_cards}]
 check(Store.write(ProfileMgr.get_profile_path(host.collection.FILE_NAME),legacy)==OK and host.collection.load_profile(),"load and atomically repair an actual legacy resource-free starter")
 check(host.collection.select_deck("s25_starter_4")==OK and host.collection.active_deck().cards.size()==48 and host.collection.balance()==0,"repair adds resources without spending or granting currency")
 var repaired_sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(host.collection.FILE_NAME))
 check(host.collection.load_profile() and repaired_sha==FileAccess.get_sha256(ProfileMgr.get_profile_path(host.collection.FILE_NAME)),"reloading cannot grant the repair twice")
 for pair:Array in [["tf_recycler_angie",5],["il_legion_recruit",4],["mg_conjurer_michael",2],["mg_alchemist_cadence",1],["sl_bonehunter_squatch",2],["il_empress_rachel",4],["il_imperial_trebuchet",4],["bc_skydancer",9],["mg_fire_mage_mik",6],["mg_ice_mage_ram",7],["tf_earth_witch_kat",4],["gg_chef_liz",3]]:
  var card:Dictionary=host.catalog.cards[host.catalog.id_for_source(pair[0])]
  check(int(card.element)==int(pair[1]),"requested affinity "+str(pair[0]))
 check(host.catalog.LABELS[5]=="Gourmet Guild","Gourmet Guild label")
 menu._cycle_season(1);await get_tree().create_timer(.4).timeout
 host.open_collection("deck");await frames(50)
 var editor:Control=menu._overlay
 check(editor!=null and editor is SharedView,"S25 mounts the actual Classic collection component")
 if editor!=null:
  check(editor._deck_browser!=null and editor._inventory_browser!=null,"shared deck and inventory browsers are ready")
  editor.set_mode("shop");await frames(10)
  check(editor.shop_mode and not editor._upgrade_tab.visible and editor.currency_id==host.collection.CURRENCY_ID,"Shop retains season deck policy and shared currency")
  editor._request_close();await frames(20)
 for faction in range(1,7):
  var deck:Dictionary=host.collection.active_deck()
  host.engine=Match.new(host.catalog.backend_identity())
  check(host.engine.start(host.catalog.cards,[deck.cards,host.catalog.starter_deck(faction)],[int(deck.mark),int(host.catalog.FACTION_MARKS[faction])],73+faction,1),"force opponent-first starter %d"%faction)
  host.engine.configure_level(host.catalog.level_definitions()[0])
  check(host.session.begin(host.engine,0),"save opening before mounting faction %d"%faction)
  host._mount_battle()
  var deadline:int=Time.get_ticks_msec()+8500
  while Time.get_ticks_msec()<deadline and (host.engine.turn==1 or host._busy) and not host._blocked:await get_tree().process_frame
  if host._busy:print("AI DEADLINE faction ",faction," turn ",host.engine.turn," paused ",host._overlay.is_match_paused()," presenting ",host._overlay.is_presenting_actions()," revision ",host.engine.revision)
  check(host.engine.turn==0 and host.engine.revision>0 and not host._busy and not host._blocked,"opponent-first faction %d finishes without waiting forever"%faction)
  check(host.engine.players[1].pillars.size()>0 or host.engine.players[1].quanta.values().any(func(n:Variant)->bool:return int(n)>0),"opponent %d develops resources"%faction)
  host.close_overlay();await frames(5)
  check(host.session.abandon(),"clear only this isolated test match")
 check(osvc.load_profile() and original_owned.keys().all(func(id:String)->bool:return osvc.owned_count(id)>=int(original_owned[id])) and Catalog_plain(osvc.state().owned)==Catalog_plain(host.collection.state().owned),"Classic ownership is preserved in the same shared inventory")
 menu.queue_free();await frames(10);finish()
func finish()->void:
 print("ELEMENTS S25 REFINEMENT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)

func Catalog_plain(value:Variant)->Variant:return preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").plain(value)
