extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
class SettledBattle extends Battle:
 func _show_opening_coin_flip() -> void:
  # These fixtures bind an already-started board; the unrelated opener is covered separately.
  _coin_flip_presenting=false

var catalog: RefCounted
var checks:=0
var failures:=0
func check(ok: bool, text: String) -> void:
 checks+=1; print(("PASS " if ok else "FAIL ")+text)
 if not ok: failures+=1
func frames(n:=10) -> void:
 for i in n: await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Elements polish"): AudioMgr.request_quit(2); return
 run.call_deferred()
func capture(name: String) -> void:
 if DisplayServer.get_name()=="headless":return
 for arg: String in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="):
   var dir:=arg.trim_prefix("--capture-dir=");DirAccess.make_dir_recursive_absolute(dir)
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(dir.path_join(name+".png"))
func fresh() -> RefCounted:
 var engine:=Match.new(); var deck: Array=[];deck.resize(30);deck.fill("etg_v_1100")
 check(engine.start(catalog.cards,[deck,deck],[12,12],949,0),"native fixture starts")
 return engine
func spawn(engine: RefCounted, side: int, zone: String, code: int, slot:=0) -> void:
 check(engine.sandbox_edit({"operation":"spawn","side":side,"zone":zone,"code":code,"slot":slot}),"native fixture spawns %s %d"%[zone,code])
func spell(engine: RefCounted, side: int, code: int, target_side: int=-1, target_uid: int=-1) -> void:
 spawn(engine,side,"hand",code)
 check(engine.sandbox_edit({"operation":"quanta","side":side,"element":int(catalog.cards["etg_v_%d"%code].element),"value":75}),"spell fixture has quanta")
 var index: int=engine.players[side].hand.find("etg_v_%d"%code)
 check(engine.play(side,index,target_side,target_uid),"native spell resolves %d"%code)
func mount(engine: RefCounted, viewer:=0) -> Control:
 var board:=SettledBattle.new();board.configure(catalog,engine,viewer);add_child(board);return board
func resize_to(size: Vector2i) -> void:
 get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED; get_window().content_scale_size=Vector2i.ZERO;get_window().size=size;await frames(16)
func run() -> void:
 ProfileMgr.create_profile("Elements polish","res://icons_tcg/data/test/test_player_deck.tres")
 catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var engine:=fresh();spawn(engine,0,"creature",1302,0);spawn(engine,0,"creature",2112,1)
 var first:=int(engine.players[0].creatures[0].uid);var doll:=int(engine.players[0].creatures[1].uid)
 spell(engine,0,1309,0,first)
 var board:=mount(engine);await frames()
 check(board._unit_controls[first]._status_pips.has("gravity_pull") and board._unit_controls[first]._status_pips.gravity_pull.visible,"native Gravity Pull target has badge")
 check(board._unit_controls[first]._status_pips.gravity_pull._count_label.text=="G","Gravity Pull remains distinct from Momentum orb")
 check(not board._unit_controls[doll]._status_pips.has("voodoo") and board._unit_controls[doll]._ability.text.contains("Voodoo"),"Voodoo is a named passive without a duplicate badge")
 check(Adapter.formatted_rules(catalog.cards.etg_v_2112).contains("[b]Voodoo · Passive[/b]") and Adapter.formatted_rules(catalog.cards.etg_v_2112).contains("Lobotomize does not remove"),"Voodoo detail explains passive immunity")
 spell(engine,0,1309,0,doll);board.refresh();await board.wait_for_presentations();await frames()
 check(not board._unit_controls[first]._status_pips.gravity_pull.visible and board._unit_controls[doll]._status_pips.gravity_pull.visible,"Gravity Pull badge follows native retarget")
 await resize_to(Vector2i(1024,600));await capture("gravity-voodoo")
 board.queue_free();await frames()
 engine=fresh();spell(engine,0,2212)
 check(int(engine.players[1].status.get("casts",0))==0,"native Silence prevents target hand plays")
 board=mount(engine);await frames()
 check(board.find_child("SilencedHand1",true,false).visible and not board.find_child("SilencedHand0",true,false).visible,"Aether Silence badge belongs only to affected hand")
 await capture("silence")
 check(engine.end_turn(0),"silenced opponent turn starts");board.refresh();await board.wait_for_presentations();await frames()
 check(board.find_child("SilencedHand1",true,false).visible==(int(engine.players[1].status.get("casts",0))==0),"Silence indicator follows native duration")
 check(engine.end_turn(1,0 if engine.players[1].hand.size()==8 else -1),"silenced opponent turn ends");board.refresh();await board.wait_for_presentations();await frames()
 check(int(engine.players[1].status.get("casts",0))!=0 and not board.find_child("SilencedHand1",true,false).visible,"Silence overlay retires on native expiry")
 board.queue_free();await frames()
 var bridge:=Bridge.new();bridge.catalog=catalog;bridge._build_allowed_ids()
 for case: String in ["incoming_face","incoming_shield","outgoing","both_cloaked"]:
  engine=fresh();spawn(engine,0,"creature",1602,0)
  var hidden_side:=0 if case in ["outgoing","both_cloaked"] else 1
  spawn(engine,hidden_side,"permanent",2114)
  if case in ["incoming_shield","both_cloaked"]:spawn(engine,1,"shield",1036)
  if case=="both_cloaked":spawn(engine,1,"permanent",2114)
  var watermark:=int(engine.event_sequence)
  check(engine.end_turn(0),"native cloaked volley resolves "+case)
  var viewer: int=-1 if case=="both_cloaked" else 1 if case=="outgoing" else 0
  var attacks: Array=engine.visible_events(viewer).filter(func(e):return e.get("type")=="attack_target" and int(e.get("id",0))>watermark and not e.get("hidden",false))
  check(not attacks.is_empty(),"Cloak keeps public attack tracers "+case)
  if not attacks.is_empty():
   var attack: Dictionary=attacks[0]
   if case in ["outgoing","both_cloaked"]:
    check(attack.source_uid==-1 and attack.source_hidden and not attack.has("source_card_id") and not attack.has("source_frozen_after") and attack.element==0,"hidden attacker identity, slot and native state redacted")
   if case in ["incoming_shield","both_cloaked"]:
    check(attack.target_kind=="shield" and attack.target_uid==-1 and not attack.has("state_after") and not attack.has("target_charges_after"),"shield trace discloses footprint without hidden card or charges")
   var owner_events: Array=engine.visible_events(0).filter(func(e):return e.get("type")=="attack_target" and int(e.get("id",0))>watermark and not e.get("hidden",false))
   check(not owner_events.is_empty() and int(owner_events[0].source_uid)==int(engine.players[0].creatures[0].uid),"owner retains attacker identity "+case)
   check(bridge.valid_snapshot_cards(engine.view_for_side(viewer),engine.wire_catalog()),"LAN accepts sanitized trace "+case)
   var bad: Dictionary=engine.view_for_side(viewer)
   for e: Dictionary in bad.events:
    if e.get("type")=="attack_target" and (e.get("source_hidden",false) or e.get("target_hidden",false)):
     e["source_uid" if e.get("source_hidden",false) else "target_uid"]=-99
   if case!="incoming_face":check(not bridge.valid_snapshot_cards(bad,engine.wire_catalog()),"LAN rejects malformed masked UID "+case)
   board=mount(engine,viewer);await frames()
   var positioned: Dictionary=board._combat_event_with_positions(attack)
   check(positioned.get("source_position") is Vector2 and positioned.get("target_position") is Vector2,"concealed/public endpoint geometry resolves "+case)
   var fog: Control=board.find_child("CloakFog%dCreatures"%hidden_side,true,false)
   check(fog!=null and fog.z_index>board._ability_tracers.z_index,"Cloak fog renders above tracer layer "+case)
   if case in ["outgoing","both_cloaked"]:check(board._tracer_source_occlusion(positioned)==fog.get_global_rect(),"cloaked launch remains hidden until fog edge")
   var arrival: Array=[false]
   board._show_ability_tracer(positioned,func():arrival[0]=true);await frames(6);await capture("cloak-"+case)
   var deadline:=Time.get_ticks_msec()+4000
   while not arrival[0] and Time.get_ticks_msec()<deadline:await get_tree().process_frame
   check(arrival[0],"public tracer reaches its causal arrival "+case)
   board.queue_free();await frames()
 bridge.free()
 var service:=Collection.new();service.configure(catalog);check(service.choose_starter(6)==OK,"upgrade fixture starter")
 var state: Dictionary=service._state.duplicate(true);state.progression.quest=7;state.owned.etg_v_1603=1
 check(service._write(state)==OK,"upgrade fixture unlocked without touching personal data")
 check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID,"polish-funds",5000,{},str(ProfileMgr.get_profile_id()))==OK,"upgrade fixture funds")
 var view:=preload("res://mods/iconic_elements/scripts/collection_view.gd").new();view.configure(catalog,true);add_child(view);await frames(100)
 view._set_upgrade_scope();view._select_card("etg_v_1603");await frames(25)
 check(view._upgrade_tab.visible and view._upgrade.visible and not view._buy.visible and not view._sell.visible,"dedicated Upgrade tab has only upgrade action")
 check(view._detail.get_presentation().payload.id=="etg_v_3603" and view.selected_id=="etg_v_1603","base selection previews upgraded card while retaining correct purchase ID")
 await capture("upgrade-preview")
 var balance:=CurrencyMgr.get_currency(Collection.CURRENCY_ID);var prior:=service.owned_count("etg_v_3603")
 view._upgrade_selected();service.load_profile();await frames(25)
 check(service.owned_count("etg_v_1603")==0 and service.owned_count("etg_v_3603")==prior+1 and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==balance-1500,"upgrade converts one copy and charges exactly once")
 view._select_card("etg_v_3603");await frames()
 check(view._upgrade_label.text=="ALREADY UPGRADED" and not view._upgrade.get_meta("enabled") and view._detail.get_presentation().payload.id=="etg_v_3603","upgraded selection stays upgraded and action disabled")
 for extent: Vector2i in [Vector2i(1024,600),Vector2i(600,900)]:
  await resize_to(extent);
  if view._shell._compact_nav.visible:view._shell._compact_nav.get_child(2).pressed.emit()
  await frames(20)
  check(view._upgrade_tab.get_global_rect().end.x<=extent.x+1,"upgrade tabs contained "+str(extent))
  await capture("upgrade-%d"%extent.x)
 view.queue_free();await frames()
 var slots:=preload("res://icons_tcg/ui/slot_machine_controller.gd").new()
 slots.reward_card_texture=func(card: CardDefinition):return Adapter.card_art(card.get_meta("iconic_elements",{}))
 add_child(slots);slots.configure([service.card_definition("etg_v_3603")],0);await frames()
 slots._set_reel_card(0,service.card_definition("etg_v_3603"),false,true)
 check(slots._reels[0].upgrade_star.visible,"upgraded reel displays star")
 slots._set_reel_card(1,service.card_definition("etg_v_1603"),false,true)
 check(not slots._reels[1].upgrade_star.visible,"base reel has no upgrade star")
 slots._set_reel_face(2,{"name":"symbol"},false)
 check(not slots._reels[2].upgrade_star.visible,"alternate reel face clears upgrade star")
 await frames()
 check(slots._reels[0].panel.get_global_rect().encloses(slots._reels[0].upgrade_star.get_global_rect()),"upgrade star fits bottom-right reel bounds")
 check(not slots._reels[0].name.get_global_rect().intersects(slots._reels[0].upgrade_star.get_global_rect()),"card caption leaves the upgrade star clear")
 check(slots._reels[0].tex.texture!=null,"star overlays actual Elements card art")
 await capture("slot-stars")
 slots.queue_free();await frames()
 print("ELEMENTS POLISH: %d checks; %d failures"%[checks,failures])
 AudioMgr.request_quit(0 if failures==0 else 1)
