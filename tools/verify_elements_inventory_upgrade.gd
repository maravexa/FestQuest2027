extends Node
## A settled receipt must survive JSON decoding before the once-only shared import.
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Classic=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Common=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Season=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const Store=preload("res://shared/util/profile_json.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:int=20)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:run.call_deferred()
func restore(path:String,bytes:PackedByteArray)->void:
 var file:=FileAccess.open(path,FileAccess.WRITE);assert(file!=null);file.store_buffer(bytes);file.close()
func run()->void:
 if not Guard.require_isolated("settled inventory upgrade"):get_tree().quit(2);return
 var catalog:=Classic.new();catalog.rebuild(CardDatabase.get_all_cards())
 var source:=Collection.new();source.catalog=Season.for_rewards(catalog.cards)
 if not FileAccess.file_exists(ProfileMgr.get_profile_path(Collection.FILE_NAME)):
  ProfileMgr.create_profile("Settled inventory upgrade","res://icons_tcg/data/test/test_player_deck.tres")
  var initial:=Common.new();initial.configure(catalog);check(initial.choose_starter(6)==OK,"Classic starter before upgrade")
  var before:Dictionary=initial.state();before.progression.quest=7;check(initial._write(before)==OK,"existing unlocked campaign")
  var state:Dictionary=source._initial();var deck:Dictionary=source.catalog.starter_definition(4)
  state.starter_selected=true;state.owned=source.count_cards(deck.cards);state.decks=[{"id":before.active,"name":"Legion","mark":4,"cards":deck.cards}];state.active=before.active
  var id:="settled-inventory-fixture";var receipt:Dictionary=Policy.reward(1,100,100,true);receipt.match_id=id;receipt.settled_at=1234
  state.admissions[id]={"tier":1,"cost":Policy.entry_cost(1),"currency_receipt":Collection.ENTRY_PREFIX+id,"legacy_settled":false};state.receipts[id]=receipt;state.history=[receipt];state.wins={"1":1};state.score=receipt.score_delta
  check(Store.write(ProfileMgr.get_profile_path(Collection.FILE_NAME),state)==OK,"nonempty settled JSON receipt")
  check(CurrencyMgr.apply_currency_transaction(Common.CURRENCY_ID,"upgrade-fixture-funds",100,{},str(ProfileMgr.get_profile_id()))==OK,"fund isolated prior wallet")
  check(CurrencyMgr.apply_currency_transaction(Common.CURRENCY_ID,Collection.ENTRY_PREFIX+id,-Policy.entry_cost(1),{},str(ProfileMgr.get_profile_id()))==OK,"matching prior admission ledger")
  check(CurrencyMgr.apply_currency_transaction(Common.CURRENCY_ID,Collection.REWARD_PREFIX+id,int(receipt.electrum),{},str(ProfileMgr.get_profile_id()))==OK,"matching prior reward ledger")
 var cp:String=ProfileMgr.get_profile_path(Common.FILE_NAME);var sp:String=ProfileMgr.get_profile_path(Collection.FILE_NAME)
 var cb:PackedByteArray=FileAccess.get_file_as_bytes(cp);var sb:PackedByteArray=FileAccess.get_file_as_bytes(sp)
 var prior:Dictionary=Store.read(cp).data;var raw:Dictionary=Store.read(sp).data
 check(not raw.receipts.is_empty() and not raw.history.is_empty() and source._valid(Season.plain(raw)),"prior settled history validates through normal decoder")
 var wallet_path:String=ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE);var wallet:PackedByteArray=FileAccess.get_file_as_bytes(wallet_path)
 var common:=Common.new();common.configure(catalog)
 check(common.error.is_empty(),"settled inventory accepted: "+common.error)
 var expected:Dictionary=prior.owned.duplicate(true)
 for id:String in raw.owned:expected[id]=int(expected.get(id,0))+int(raw.owned[id])
 var imported:Dictionary=common.state()
 check(Season.plain(imported.owned)==Season.plain(expected) and imported.decks.size()==prior.decks.size()+raw.decks.size(),"ownership sums once and both deck lists survive")
 check(imported.active==prior.active and imported.progression==prior.progression,"Classic active deck and progression preserved")
 check(FileAccess.get_file_as_bytes(sp)==sb and FileAccess.get_file_as_bytes(wallet_path)==wallet,"source receipt history and currency bytes unchanged")
 var canonical:PackedByteArray=FileAccess.get_file_as_bytes(cp)
 check(common.load_profile() and FileAccess.get_file_as_bytes(cp)==canonical,"second entry neither duplicates cards nor rewrites the inventory")
 # Invalid data and failed atomic replacement must keep both prior stores intact.
 for kind:String in ["fractional receipt","unknown field","blocked write","schema one"]:
  restore(cp,cb);restore(sp,sb)
  var invalid:Dictionary=raw.duplicate(true)
  if kind=="fractional receipt":
   var id:String=str(invalid.receipts.keys()[0]);invalid.receipts[id].electrum+=0.5
   for row:Dictionary in invalid.history:
    if row.match_id==id:row.electrum=invalid.receipts[id].electrum
  elif kind=="unknown field":invalid.unrecognized=true
  elif kind=="schema one":
   invalid.version=1;invalid.erase("currency_id");invalid.erase("wallet_migration");invalid.electrum=312
   for entry:Dictionary in invalid.admissions.values():entry.erase("currency_receipt");entry.erase("legacy_settled")
  if kind!="blocked write":check(Store.write(sp,invalid)==OK,"prepare "+kind)
  var source_bytes:PackedByteArray=FileAccess.get_file_as_bytes(sp)
  if kind=="blocked write":DirAccess.make_dir_recursive_absolute(cp+".tmp")
  var ok:bool=common.load_profile()
  if kind=="schema one":check(ok and Season.plain(common.state().owned)==Season.plain(expected),"schema-one settled inventory imports without dropping receipt history")
  else:
   check(not ok and FileAccess.get_file_as_bytes(cp)==cb and FileAccess.get_file_as_bytes(sp)==source_bytes,"fail closed and byte preservation: "+kind)
   check(common.set_active_deck(str(prior.active))!=OK,"mutation blocked after failed import: "+kind)
  if kind=="blocked write":DirAccess.remove_absolute(cp+".tmp")
  check(FileAccess.get_file_as_bytes(sp)==source_bytes and FileAccess.get_file_as_bytes(wallet_path)==wallet,"financial/source preservation: "+kind)
 restore(cp,cb);restore(sp,sb)
 check(common.load_profile() and Season.plain(common.state().owned)==Season.plain(expected),"retry succeeds after recovery without duplicate import")
 ModLoader.set_mod_enabled("iconic_elements",true);ModLoader.set_mod_enabled("iconic_elements_s25",true)
 TCGRulesetHost.launch_identity=&"iconic_elements"
 var menu:Control=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(menu);await frames(30)
 check(menu.find_child("ResumeMatchButton",true,false)==null,"main menu has no injected recovery button")
 var captures:String=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
 if not captures.is_empty():
  for extent:Vector2i in [Vector2i(1024,600),Vector2i(1024,768),Vector2i(1280,720),Vector2i(1920,1080)]:
   get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
   for enlarged:bool in [false,true]:
    UITextStandard._min_physical_px_cache=24.0 if enlarged else 12.0
    menu._apply_theme();await frames(25)
    var buttons:Array=[menu._campaign_btn,menu._quickplay_btn,menu._multiplayer_btn,menu._mods_btn,menu._exit_btn]
    var bounds:Rect2=get_viewport().get_visible_rect()
    for button:Button in buttons:
     check(bounds.grow(1).encloses(button.get_global_rect()) and button.size.y>=56,"main-menu target contained and useful: "+button.text+" "+str(extent))
    for i in buttons.size()-1:check(not buttons[i].get_global_rect().intersects(buttons[i+1].get_global_rect()),"main-menu actions do not overlap")
    menu._campaign_btn.grab_focus();await frames(2);check(menu._campaign_btn.has_focus(),"controller focus reaches existing Campaign button")
    if DisplayServer.get_name()!="headless":
     DirAccess.make_dir_recursive_absolute(captures);await RenderingServer.frame_post_draw
     get_viewport().get_texture().get_image().save_png(captures.path_join("main-%dx%d-%s.png"%[extent.x,extent.y,"large" if enlarged else "normal"]))
  UITextStandard._min_physical_px_cache=12.0
 menu._campaign_btn.pressed.emit();await frames(40)
 var deadline:int=Time.get_ticks_msec()+15000
 while is_instance_valid(menu._elements_instance) and Time.get_ticks_msec()<deadline and not bool(menu._elements_instance.get_meta("menu_ready",false)):await get_tree().process_frame
 check(is_instance_valid(menu._elements_instance),"real Campaign button opens the Elements campaign after upgrade")
 if is_instance_valid(menu._elements_instance):
  var pages:Node=menu._elements_instance.find_child("CampaignSeasonPages",true,false)
  check(pages!=null and pages.page_ids().has(&"original") and pages.page_ids().has(&"s25"),"both unlocked campaign seasons remain accessible: "+str(pages.page_ids() if pages!=null else [])+" "+str(menu._elements_instance._s25_admission()))
  menu._close_elements_screen()
 menu.queue_free();await frames()
 print("ELEMENTS INVENTORY UPGRADE: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
