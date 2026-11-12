extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const OriginalCatalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const OriginalCollection=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
const Session=preload("res://mods/iconic_elements/scripts/seasons/s25_session.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const ScoreTracker=preload("res://mods/iconic_elements/scripts/score_tracker.gd")
const Registry=preload("res://mods/iconic_elements/scripts/seasons/s25_registry.gd")
class CandidateMenu extends "res://mods/iconic_elements/scripts/menu.gd":
 var fixture_available:=true
 var fixture_rules_revision:=""
 func _s25_admission()->Dictionary:
  if not fixture_available:return {"ok":false,"error":"Fixture disables new admission."}
  var installed:Dictionary=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd").installed_record()
  var result:Dictionary={"ok":not installed.is_empty(),"declaration":preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd").declaration(installed),"runtime_identity":preload("res://mods/iconic_elements/scripts/seasons/s25_registry.gd").runtime_identity(installed)}
  if not fixture_rules_revision.is_empty():result.runtime_identity.rules_revision=fixture_rules_revision
  return result
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(count:int=10)->void:
 for index in count:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("S25 campaign flow"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Campaign Flow","res://icons_tcg/data/test/test_player_deck.tres")
 var original_catalog:=OriginalCatalog.new();original_catalog.rebuild(CardDatabase.get_all_cards())
 var original:=OriginalCollection.new();original.configure(original_catalog)
 check(original.choose_starter(6)==OK,"prepare faithful Original starter")
 var fixture:Dictionary=original._state.duplicate(true);fixture.progression.quest=7
 check(original._write(fixture)==OK,"prepare isolated False Gods-available profile")
 check(CurrencyMgr.apply_currency_transaction(OriginalCollection.CURRENCY_ID,"original-flow-balance",37,{},str(ProfileMgr.get_profile_id()))==OK,"distinct Original balance makes routing observable")
 var original_state:Dictionary=original._state.duplicate(true)
 var before_accounts:Dictionary=Catalog.plain(CurrencyMgr.serialize())
 check(Registry.admission({"quest":7}).get("ok",false),"complete production integration admits the available season")
 var menu:=CandidateMenu.new();menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(menu);await frames(40)
 var pages:Control=menu.find_child("CampaignSeasonPages",true,false)
 check(pages!=null and pages.page_ids()==[&"original",&"s25"],"candidate uses actual production host with a fixture-only admission provider")
 if pages==null:menu.queue_free();finish();return
 var title:Control=menu.find_child("CampaignTitle",true,false)
 var footer:Control=menu.find_child("OracleButton",true,false).get_parent()
 var title_rect:Rect2=title.get_global_rect();var footer_rect:Rect2=footer.get_global_rect();var rects:Array=[]
 for child:Control in footer.get_children():rects.append(child.get_global_rect())
 var host:Node=menu._get_s25_host()
 check(host._posters.is_empty() and host.collection==null,"hidden S25 page does not construct its engine or posters")
 menu._cycle_season(1)
 check(menu._season_id==&"s25" and not menu._oracle_button.disabled,"Oracle remains the shared action during a season transition")
 await get_tree().create_timer(.25).timeout;await frames()
 check(host._posters.size()==6 and host.collection.needs_starter(),"all six S25 tiers appear before starter selection")
 check(not FileAccess.file_exists(ProfileMgr.get_profile_path(host.collection.FILE_NAME)),"browsing S25 creates no collection save")
 check(title.get_global_rect()==title_rect and footer.get_global_rect()==footer_rect,"level-only rotation leaves header/footer rectangles fixed")
 var after_rects:Array=[]
 for child:Control in footer.get_children():after_rects.append(child.get_global_rect())
 check(rects==after_rects,"each footer control keeps its position across the season switch")
 check(is_instance_valid(host._starter_popup),"first S25 admission asks for its own starter")
 if is_instance_valid(host._starter_popup):
  check(host._starter_popup is ProfileCreatorOverlay,"S25 reuses the Classic starter carousel")
  host._starter_popup._show_page(3)
  host._starter_popup._on_confirm()
 await frames()
 check(not host.collection.needs_starter() and host.collection.active_deck().cards.size()==48,"starter grants only the chosen S25 deck")
 check(menu._profile_bar._doubloon_count_label.text=="37" and CurrencyMgr.get_currency(OriginalCollection.CURRENCY_ID)==37,"both pages show the same Elements Electrum")
 menu._profile_bar.activate_deck_button();await frames(25)
 check(menu._overlay!=null and host._kind=="library" and menu._overlay.mode=="deck","fixed Deck action opens the season-owned shared builder")
 if menu._overlay!=null:menu._overlay._request_close()
 await frames(25)
 check(menu._overlay==null and menu._season_id==&"s25","closing editor restores the selected season")
 var owned_before:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(host.collection.FILE_NAME));var accounts_before:Dictionary=Catalog.plain(CurrencyMgr.serialize())
 menu.fixture_rules_revision="different-rules-same-content"
 host.start_level(0);await frames()
 check(host.engine==null and not host.session.has_active() and host.error.contains("Restart"),"same-content older rules cannot admit a new campaign match")
 host.open_multiplayer();await frames()
 check(menu._overlay==null and host.error.contains("Restart"),"same-content older rules cannot open a new LAN session")
 check(FileAccess.get_sha256(ProfileMgr.get_profile_path(host.collection.FILE_NAME))==owned_before and Catalog.plain(CurrencyMgr.serialize())==accounts_before,"rules mismatch preserves ownership/accounts and never spends entry")
 menu.fixture_rules_revision=""
 host.start_level(0);await frames(5)
 check(host.engine!=null and host.session.has_active() and host._kind=="battle","S25 challenge starts only after atomic entry/session admission")
 if host.engine==null:menu.queue_free();finish();return
 var id:String=host.engine.match_id;var digest:String=host.engine._digest(host.engine.native_state())
 host.close_overlay();await frames(20)
 menu.fixture_available=false;menu._refresh_menu();await frames()
 check(menu._season_id==&"original" and menu.find_child("S25RecoveryControls",true,false)!=null,"saved S25 run remains reachable with new admission disabled")
 await host.resume();await frames(3)
 check(host._kind=="battle" and host.engine.match_id==id and host.engine._digest(host.engine.native_state())==digest,"frozen saved run restores independently of the menu gate")
 host.forfeit()
 var deadline:int=Time.get_ticks_msec()+18000
 while Time.get_ticks_msec()<deadline and host._kind!="results":
  await get_tree().process_frame
 check(host._kind=="results" and host.session.document.status=="settled","native forfeit reaches shared result presentation and once-only settlement: %s / %s"%[str(host._kind),str(host.error)])
 check(host.collection.state().receipts.has(id) and host.collection.balance()==37,"defeat records its receipt without currency payout")
 if host._kind=="results":host.close_overlay()
 await frames(20)
 menu.fixture_available=true;menu._refresh_menu();await frames(20);menu._cycle_season(1);await get_tree().create_timer(.25).timeout;await frames()
 host.open_score();await frames(20)
 check(menu._overlay!=null and menu._overlay is ScoreTracker,"season score uses the shared recorded-history screen")
 if menu._overlay!=null:menu._close_overlay()
 await frames(20)
 original.load_profile()
 var preserved:=true
 for key:String in original_state.owned:
  preserved=preserved and int(original._state.owned.get(key,0))>=int(original_state.owned[key])
 for deck:Dictionary in original_state.decks:
  preserved=preserved and original._state.decks.any(func(actual:Dictionary)->bool:return Catalog.plain(actual)==Catalog.plain(deck))
 check(preserved and original.progression_state().score==-1,"S25 defeat updates common score while preserving Original cards/decks and shared S25 additions")
 var after_accounts:Dictionary=Catalog.plain(CurrencyMgr.serialize());after_accounts.custom_currencies.erase(host.collection.CURRENCY_ID)
 before_accounts.custom_currencies.erase(host.collection.CURRENCY_ID)
 check(after_accounts==before_accounts and host.collection.balance()==37,"season receipts preserve all funds and unrelated accounts")
 menu.queue_free();await frames()
 finish()
func finish()->void:
 print("ELEMENTS S25 FLOW: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
