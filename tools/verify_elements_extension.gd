extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Common=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const SeasonCatalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Season=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Oracle=preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Store=preload("res://shared/util/profile_json.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Flow=preload("res://tools/verify_elements_s25_flow.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:int=15)->void:
 for i in n:await get_tree().process_frame
func capture(label:String)->void:
 var directory:String=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
 if DisplayServer.get_name()=="headless" or directory.is_empty():return
 DirAccess.make_dir_recursive_absolute(directory);await RenderingServer.frame_post_draw
 check(get_viewport().get_texture().get_image().save_png(directory.path_join(label+".png"))==OK,"whole-screen capture "+label)
func _ready()->void:
 if not Guard.require_isolated("Elements extension integration"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Elements extension","res://icons_tcg/data/test/test_player_deck.tres")
 var classic:=Catalog.new();classic.rebuild(CardDatabase.get_all_cards())
 var common:=Common.new();common.configure(classic);check(common.choose_starter(6)==OK,"common starter")
 var state:Dictionary=common._state.duplicate(true);state.progression.quest=7;check(common._write(state)==OK,"common quest unlock")
 check(CurrencyMgr.apply_currency_transaction(Common.CURRENCY_ID,"fixture-balance",77,{},str(ProfileMgr.get_profile_id()))==OK,"common balance")
 var source:=SeasonCatalog.new();source.attach_checked_artwork()
 var rewards:RefCounted=SeasonCatalog.for_rewards(classic.cards)
 var rewards_match:=rewards!=null
 if rewards!=null:
  for id:String in source.cards:
   for field:String in ["source_class","source_rarity","name","element","cost","cost_element","attack","hp","life","body_profile","gear_profile","special_profile","cast_cost","cast_element"]:
    if source.cards[id].get(field)!=rewards.cards.get(id,{}).get(field):print("REWARD METADATA DIFFERENCE ",id," ",field);rewards_match=false
 check(rewards_match,"all static Oracle card fields match the native catalogue")
 var legacy:Dictionary=source.plain(JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/tests/fixtures/s25_collection_wallet_v1.json")))
 check(Store.write(ProfileMgr.get_profile_path(Season.FILE_NAME),legacy)==OK,"captured old wallet fixture")
 var season:=Season.new();season.configure(source)
 check(season.error.is_empty() and season.balance()==78,"legacy balance joins existing Electrum exactly: "+season.error)
 common.load_profile()
 check(int(common.progression_state().score)==int(legacy.score) and season.score()==int(legacy.score),"one score and history across seasons")
 var sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(Season.FILE_NAME))
 check(season.load_profile() and season.balance()==78 and sha==FileAccess.get_sha256(ProfileMgr.get_profile_path(Season.FILE_NAME)),"joined progress cannot migrate twice")
 check(Season.CURRENCY_ID==Common.CURRENCY_ID and Season.LEGACY_CURRENCY_ID not in CurrencyMgr.account_ids(),"one live Electrum account")
 var oracle:=Oracle.new();oracle.configure(classic)
 var candidates:Array=oracle.eligible_cards(6,false)
 check(candidates.any(func(id:String)->bool:return oracle.reward_card(id).get("season","")=="s25"),"enabled S25 cards extend the existing Oracle pool")
 var chosen_seed:=-1;var chosen_id:=""
 for seed_value in 500:
  var rng:=RandomNumberGenerator.new();rng.seed=seed_value
  var element:int=rng.randi_range(1,12);var pool:Array=oracle.eligible_cards(element,rng.randi_range(0,99)<3)
  if pool.is_empty():continue
  var id:String=pool[rng.randi_range(0,pool.size()-1)]
  if oracle.reward_card(id).get("season","")=="s25":chosen_seed=seed_value;chosen_id=id;break
 check(chosen_seed>=0,"deterministic S25 Oracle reward seed")
 if chosen_seed>=0:
  var before:int=season.owned_count(chosen_id)
  var claimed:Dictionary=oracle.claim(80000,chosen_seed)
  check(claimed.get("ok",false) and claimed.fresh and claimed.fortune.card_id==chosen_id,"same Oracle claims an S25 card atomically")
  check(season.load_profile() and season.owned_count(chosen_id)==before+1,"Oracle adds the card to its owned pool")
  check(oracle.claim(80000,chosen_seed).get("fresh",true)==false,"no second daily spin for changing season")
 var menu:=Flow.CandidateMenu.new();add_child(menu);await frames(50)
 var host:Node=menu._get_s25_host();check(host.ensure_loaded(),"shared season host")
 menu._cycle_season(1);await get_tree().create_timer(.25).timeout;await frames()
 check(menu.find_child("SeasonNavigation",true,false)==null and menu._season_arrows.get_child_count()==2,"edge arrows replace the height-consuming footer")
 check(not menu._oracle_button.disabled,"Oracle stays available on the S25 page")
 var previous:=InputEventAction.new();previous.action=&"cybergirl_tab_left";previous.pressed=true;menu._season_pages._unhandled_input(previous);await get_tree().create_timer(.25).timeout
 check(menu._season_id==&"original","shared keyboard/controller navigation reaches Original")
 var next:=InputEventAction.new();next.action=&"cybergirl_tab_right";next.pressed=true;menu._season_pages._unhandled_input(next);await get_tree().create_timer(.25).timeout
 check(menu._season_id==&"s25","shared keyboard/controller navigation reaches S25")
 var touch:=InputEventScreenTouch.new();touch.index=0;touch.position=Vector2(600,500);touch.pressed=true
 menu._season_pages._input(touch);menu._season_pages._unhandled_input(touch)
 check(not menu._season_arrows.get_child(0).get_node("InputHint").visible,"touch hides keyboard hints")
 var drag:=InputEventScreenDrag.new();drag.index=0;drag.position=Vector2(720,500);menu._season_pages._unhandled_input(drag);await get_tree().create_timer(.25).timeout
 check(menu._season_id==&"original","shared touch swipe changes season")
 touch.pressed=false;menu._season_pages._unhandled_input(touch)
 var pad:=InputEventJoypadButton.new();pad.button_index=JOY_BUTTON_A;pad.pressed=true;menu._season_pages._input(pad)
 check(menu._season_arrows.get_child(0).get_node("InputHint").text=="L" and menu._season_arrows.get_child(0).get_node("InputHint").visible,"controller mode shows the core hints")
 menu._season_pages._unhandled_input(next);await get_tree().create_timer(.25).timeout
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);await frames(12)
  await capture("s25-posters-%dx%d"%[extent.x,extent.y])
 UITextStandard._min_physical_px_cache=24.0;await frames(15);await capture("s25-posters-enlarged-1024x768")
 for poster:Button in host._posters:
  var title:Label=poster.find_child("LevelTitle",true,false)
  check(title.get_visible_line_count()>=title.get_line_count(),"enlarged poster title shows every wrapped line")
 UITextStandard._min_physical_px_cache=12.0
 for poster:Button in host._posters:
  check(poster.find_child("RewardPanel",true,false)!=null and poster.find_child("LevelTitle",true,false)!=null,"season uses Classic poster and reward table")
 var mage:Dictionary=source.cards[source.id_for_source("mg_fire_mage_mik")].duplicate(true)
 mage.abilities=[{"event":"Cast","names":["Fire Bolt"]}];mage.skills={"Cast":"firebolt"};mage.cast_cost=3;mage.cast_element=6
 check("Fire Bolt" in Adapter.ability_caption(mage) and "img" in Adapter.ability_caption(mage),"native active ability caption includes its quanta cost")
 var caster=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd").new()
 var mage_deck:Array=[]
 for copy in 6:mage_deck.append(source.id_for_source("mg_fire_mage_mik"))
 for copy in 24:mage_deck.append("etg_v_1600")
 check(caster.start(source.cards,[mage_deck,source.starter_deck(2)],[6,4],21,0),"mage activation production fixture")
 var cast_unit:Dictionary={}
 for step in 100:
  if caster.turn==0:
   for unit:Dictionary in caster.players[0].creatures:
    if unit.get("native_activation",false) and unit.get("can_activate",false):cast_unit=unit;break
  if not cast_unit.is_empty() or caster.winner>=0:break
  if not caster.ai_step():break
 check(not cast_unit.is_empty(),"ordinary play offers a native mage activation")
 if not cast_unit.is_empty():
  var caster_view=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new();caster_view.configure(source,caster,0);add_child(caster_view);await frames(10)
  var ready_deadline:int=Time.get_ticks_msec()+8500
  while caster_view.is_presenting_actions() and Time.get_ticks_msec()<ready_deadline:await get_tree().process_frame
  var tile:Control=caster_view._unit_controls[int(cast_unit.uid)]
  check("Fire Bolt" in tile._ability.text and "img" in tile._ability.text,"actual creature square shows its native Fire Bolt quanta cost")
  await capture("native-mage-cost")
  caster_view._board_selected(0,int(cast_unit.uid))
  check(caster_view._pending_unit==int(cast_unit.uid) and not is_instance_valid(caster_view._choice_popup),"mage selection uses the ordinary Elements target control")
  caster_view.queue_free();await frames(5)
 # Temporal quanta and creature placement use actual native turns and the shared view.
 var engine=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd").new()
 var deck:Dictionary=season.active_deck()
 check(engine.start(source.cards,[deck.cards,source.starter_deck(2)],[4,4],73,0),"native extension match")
 var view=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new();view.configure(source,engine,0);add_child(view);menu.hide();await frames(10)
 for step in 35:
  if engine.winner>=0:break
  if not engine.ai_step():break
  view.refresh();await frames(2)
  var directory:String=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
  if DisplayServer.get_name()!="headless" and not directory.is_empty() and step in [0,10,34]:
   DirAccess.make_dir_recursive_absolute(directory);await get_tree().create_timer(1.0).timeout;await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(directory.path_join("quanta-action-%d.png"%step))
  var q:Control=view._content.get_node_or_null("Quanta0")
  check(q!=null and q.visible and q.size==Vector2(282,294) and q.position==Vector2(8,494),"player quanta panel survives native action %d"%step)
 view.queue_free();menu.queue_free();await frames(10)
 # Standard and XL pages use the same viewport-bound board; lazy creation must not grow it.
 var campaign:=CampaignMainController.new();campaign.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(campaign);await frames(50)
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768),Vector2i(1920,1080)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);await frames(15)
  var standard:int=campaign._visible_seasons.find(1);var xl:int=campaign._visible_seasons.find(2)
  if standard<0 or xl<0:continue
  campaign._change_season(standard);await get_tree().create_timer(.25).timeout;await frames(10)
  var standard_size:Vector2=campaign._live_boards[1].get_child(0).size
  campaign._change_season(xl);await get_tree().create_timer(.25).timeout;await frames(15)
  await capture("core-xl-%dx%d"%[extent.x,extent.y])
  var row:Control=campaign._live_boards[2]
  for poster:Control in row.get_children():
   if not campaign._season_area.get_global_rect().grow(2).encloses(poster.get_global_rect()) or not poster.size.is_equal_approx(standard_size):print("POSTER GEOMETRY ",extent," standard ",standard_size," XL ",poster.get_global_rect()," bounds ",campaign._season_area.get_global_rect())
   check(campaign._season_area.get_global_rect().grow(2).encloses(poster.get_global_rect()) and poster.size.distance_to(standard_size)<2.0,"XL retains the same visible poster dimensions "+str(extent))
 campaign.queue_free();await frames(10)
 print("ELEMENTS EXTENSION: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
