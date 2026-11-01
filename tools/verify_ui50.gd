extends Node
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print("PASS " if ok else "FAIL ",label)
 if not ok:failures+=1
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI50"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("UI50 isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var catalog=preload("res://mods/iconic_elements/scripts/catalog.gd").new();catalog.rebuild(CardDatabase.get_all_cards())
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(catalog)
 var id:String=catalog.cards.keys()[0]
 var snapshot_models:Dictionary=service.menu_definition_snapshot()
 snapshot_models["sentinel"]=true
 check(service.menu_definition_snapshot().has("sentinel"),"unchanged authored catalogue reuses one menu snapshot")
 var original_name= catalog.cards[id].get("name","")
 catalog.cards[id]["name"]="Snapshot revision"
 check(not service.menu_definition_snapshot().has("sentinel"),"direct authored edit invalidates whole menu snapshot")
 catalog.cards[id]["name"]=original_name
 service.menu_definition_snapshot()
 var first=service.card_definition(id,false,true)
 check(first==service.card_definition(id,false,true),"read-only menu model reused within revision")
 var copy=service.card_definition(id,false)
 check(copy!=first,"editable definition never aliases menu model")
 var old_name:String=first.card_name
 copy.card_name="Draft only"
 check(first.card_name==old_name,"draft edit leaves menu template unchanged")
 var card:Dictionary=catalog.cards[id];var old:Dictionary=card.duplicate(true)
 card["name"]="UI50 changed title"
 var revised=service.card_definition(id,false,true)
 check(revised!=first,"same-profile authored card revision invalidates model")
 catalog.cards[id]=old
 check(service.card_definition(id,false,true)!=revised,"revert invalidates model too")
 ProfileMgr.create_profile("UI50 second","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 check(service.card_definition(id,false,true)!=first,"profile boundary drops shared menu templates")
 var path:String=ProfileMgr.get_profile_dir().path_join("ui50_fixture.tres")
 var deck:=DeckDefinition.new();deck.deck_name="AAA";ResourceSaver.save(deck,path)
 var snapshot=preload("res://shared/ui/authored_deck_snapshot.gd").new()
 var original=snapshot.get_deck(path)
 deck.deck_name="BBB";ResourceSaver.save(deck,path)
 check(snapshot.get_deck(path)==original and original.deck_name=="AAA","operation snapshot consistent during external edit")
 snapshot.clear()
 check(snapshot.get_deck(path).deck_name=="BBB","new operation detects same-size same-second authored edit")
 DirAccess.remove_absolute(path);snapshot.clear()
 check(snapshot.get_deck(path)==null,"deleted authored deck invalidates snapshot")
 var root:=Control.new();root.size=Vector2(640,480);add_child(root)
 var gate=preload("res://shared/ui/menu_readiness.gd").begin(root)
 gate.finish()
 var deadline:=Time.get_ticks_msec()+3000
 while not bool(root.get_meta("menu_ready",false)) and Time.get_ticks_msec()<deadline:await get_tree().process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  check(root.has_meta("menu_presented_us") and int(root.get_meta("menu_presented_us"))>=int(root.get_meta("menu_interactive_us")),"first content draw recorded after input readiness")
 check(int(root.get_meta("menu_interactive_us",0))>=int(root.get_meta("menu_visible_art_us",0)) and root.has_meta("menu_bindings_us"),"binding/art/input milestones are ordered")
 var browser=load("res://icons_tcg/ui/card_browser.tscn").instantiate();root.add_child(browser)
 check(browser.initialized and browser._sort_row!=null,"default browser preserves synchronous widget contract")
 await get_tree().process_frame
 browser.begin_update()
 check(not browser.menu_visible_art_ready(),"pending binding cannot report artwork ready")
 browser.end_update()
 var phased=load("res://icons_tcg/ui/card_browser.tscn").instantiate()
 phased.phased_initialization=true
 phased.begin_update()
 root.add_child(phased)
 check(not phased.menu_content_ready(),"unfinished phased widgets never report ready")
 check(await phased.wait_initialized(),"phased browser initialization completes")
 check(phased._sort_row!=null and phased._source_row!=null and phased._card_grid_scroll!=null,"phased host receives every immediate widget")
 phased.set_source_filter("all");phased.set_sort("name");phased.end_update()
 check(phased.get_filter_state().get("sort_field", "name")=="name","phased browser accepts host filter configuration")
 var canceled=load("res://icons_tcg/ui/card_browser.tscn").instantiate()
 var cancellation_results:Array=[]
 canceled.initialization_finished.connect(func(success:bool)->void:cancellation_results.append(success))
 canceled.phased_initialization=true;root.add_child(canceled);canceled.queue_free()
 await get_tree().process_frame
 check(not is_instance_valid(canceled),"phased browser safely cancels during construction")
 check(cancellation_results==[false],"cancellation resolves readiness as failure, never success")
 root.queue_free();await get_tree().process_frame
 var menu=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
 add_child(menu)
 var menu_deadline:=Time.get_ticks_msec()+18000
 while not bool(menu.get_meta("menu_ready",false)) and Time.get_ticks_msec()<menu_deadline:await get_tree().process_frame
 check(bool(menu.get_meta("menu_ready",false)),"production phased Deck reaches complete-content readiness")
 if bool(menu.get_meta("menu_ready",false)):
  check(menu._shop_section==null,"Deck does not construct hidden Shop panel")
  menu._set_active_tab(menu.Tab.SHOP)
  check(menu._shop_section!=null and menu._shop_preview!=null,"first Shop switch constructs its controls and detail")
  var shop_identity=menu._shop_section
  menu._set_active_tab(menu.Tab.DECK_BUILDER);menu._set_active_tab(menu.Tab.SHOP)
  check(menu._shop_section==shop_identity,"repeated Shop switch reuses only the current menu panel")
 menu.queue_free();await get_tree().process_frame
 print("UI50 focused: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)
