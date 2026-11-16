extends Node
const Host = preload("res://shared/ui/overlay_host.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
var failures := 0
func check(value: bool, label: String) -> void:
 print(("PASS " if value else "FAIL ") + label)
 if not value: failures+=1
func frames(n := 5) -> void:
 for i in n: await get_tree().process_frame
func shot(tag: String) -> void:
 if DisplayServer.get_name()=="headless":return
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR").path_join(tag+".png"))
func resize(size: Vector2i, enlarged: bool) -> void:
 UITextStandard._min_physical_px_cache=24 if enlarged else 12
 get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
 get_window().content_scale_size=Vector2i(roundi(float(size.x)/size.y*1080),1080)
 get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
 get_window().size=size
 await frames(12)
func _ready() -> void:
 run.call_deferred()
func run() -> void:
 ProfileMgr.create_profile("Overlay presentation", "res://icons_tcg/data/test/test_player_deck.tres")
 var catalog := Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var engine := Match.new()
 var d0:Array=[];d0.resize(30);d0.fill("etg_v_1600")
 var d1:Array=[];d1.resize(30);d1.fill("etg_v_1700")
 check(engine.start(catalog.cards,[d0,d1],[6,7],123,0),"native presentation fixture starts")
 if engine.players.size()!=2: get_tree().quit(1);return
 var snapshot:Dictionary=engine.view_for_side(0)
 snapshot.players[1].cloaked=true
 var card:Dictionary=catalog.cards.etg_v_1700.duplicate(true)
 card.merge({"uid":2100,"slot":0,"charges":2,"can_activate":false,"legal_targets":[],"frozen":2,"poison":2,"flags":["cloak"]},true)
 snapshot.players[1].pillars=[card]
 var view:=Match.new();view.cards=catalog.cards;view.receive_view(snapshot)
 var elements:=Battle.new();elements.configure(catalog,view,0,true);add_child(elements);await frames(12)
 for enlarged:bool in [false,true]:
  for extent:Vector2i in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768)]:
   await resize(extent,enlarged)
   var tag:="%dx%d-%s"%[extent.x,extent.y,"large" if enlarged else "normal"]
   elements._open_graveyard(0);await frames()
   check(elements._graveyard_menu.get_parent().layer>elements._graveyard_catcher.get_parent().layer,tag+" viewer above backdrop")
   check(elements._graveyard_catcher.get_canvas()!=elements._unit_controls[2100].get_canvas(),tag+" raised frozen card isolated below modal canvas")
   check(Host.blocked(elements),tag+" choice viewer blocks local gameplay")
   await shot(tag+"-elements-graveyard")
   elements._close_graveyard();await frames()
   elements._show_pause_overlay();await frames()
   var pause:PauseOverlay=elements._pause_overlay
   pause._on_settings();await frames()
   check(Host.for_viewport(get_viewport()).top_modal()==pause._settings_popup,tag+" nested settings owns input")
   check(get_viewport().get_visible_rect().encloses(pause._settings_popup._panel.get_global_rect()),tag+" settings contained")
   await shot(tag+"-elements-settings")
   pause._settings_popup._close();await frames();pause._on_resume();await frames()
 elements.queue_free();await frames()
 var tcg:Control=load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
 tcg.opening_presentation_overrides={"spin_duration":0.0,"result_duration":0.0,"flip_count":0}
 add_child(tcg)
 tcg.setup_match(load("res://shared/data/decks/exotic/imperial_legion_legion_bulwark.tres"),load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres"),AIPersonality.new(),[Constants.Season.S25])
 await frames(15)
 for extent:Vector2i in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768)]:
  await resize(extent,false)
  tcg._show_pause_overlay();await frames()
  check(tcg._pause_overlay.get_canvas()!=tcg._hand_panel.get_canvas(),"TCG pause isolated from hand at "+str(extent))
  await shot("%dx%d-tcg-pause"%[extent.x,extent.y])
  tcg._close_pause_overlay();await frames()
 tcg.queue_free();await frames()
 var s25_catalog:=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").new()
 check(s25_catalog.error.is_empty(),"retained S25 engine admitted")
 if s25_catalog.error.is_empty():
  s25_catalog.attach_checked_artwork()
  var s25:=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd").new()
  check(s25.start(s25_catalog.cards,[s25_catalog.starter_deck(4),s25_catalog.starter_deck(2)],[0,0],73,0),"S25 overlay match starts")
  for step in 80:
   if s25.turn==0 and not s25.players[0].creatures.is_empty():break
   if s25.winner>=0:break
   s25.ai_step()
  var s25_view:=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new()
  s25_view.configure(s25_catalog,s25,0,true);add_child(s25_view)
  await get_tree().create_timer(3.4).timeout
  check(s25.turn==0 and not s25.players[0].creatures.is_empty(),"S25 action inspection has a real local creature")
  for extent:Vector2i in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768)]:
   await resize(extent,false)
   if not s25.players[0].creatures.is_empty():
    s25_view._open_unit_actions(s25.players[0].creatures[0]);await frames()
    check(is_instance_valid(s25_view._choice_popup) and Host.for_viewport(get_viewport()).top_modal()==s25_view._choice_popup,"S25 native action modal owns input at "+str(extent))
    await shot("%dx%d-s25-actions"%[extent.x,extent.y])
    s25_view._close_choices();await frames()
   s25_view._show_pause_overlay();await frames()
   check(Host.for_viewport(get_viewport()).top_modal()==s25_view._pause_overlay,"S25 pause owns input at "+str(extent))
   await shot("%dx%d-s25-pause"%[extent.x,extent.y])
   s25_view._pause_overlay._on_resume();await frames()
  s25_view.queue_free();await frames()
 print("OWNED UI BATTLES: %s (%d failures)"%["PASS" if failures==0 else "FAIL",failures])
 AudioMgr.request_quit(0 if failures==0 else 1)
