extends Node
## Whole-screen source rendering. Device inputs are simulated; physical acceptance is separate.
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Flow=preload("res://tools/verify_elements_s25_flow.gd")
const Battle=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
var checks:=0
var failures:=0
var directory:=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:int=15)->void:
 for index in n:await get_tree().process_frame
func capture(label:String)->void:
 if directory.is_empty():return
 await RenderingServer.frame_post_draw
 var extent:Vector2i=get_window().size
 check(get_viewport().get_texture().get_image().save_png(directory.path_join("%s-%dx%d.png"%[label,extent.x,extent.y]))==OK,"capture "+label)
func _ready()->void:
 if not Guard.require_isolated("S25 rendered production contexts"):AudioMgr.request_quit(2);return
 if DisplayServer.get_name()=="headless":print("FAIL S25 rendered checks need --visible");AudioMgr.request_quit(2);return
 for arg:String in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="):directory=arg.trim_prefix("--capture-dir=")
 if not directory.is_empty():DirAccess.make_dir_recursive_absolute(directory)
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("S25 Rendered","res://icons_tcg/data/test/test_player_deck.tres")
 var original_catalog:=Catalog.new();original_catalog.rebuild(CardDatabase.get_all_cards())
 var original:=Collection.new();original.configure(original_catalog);check(original.choose_starter(6)==OK,"Original starter")
 var menu:=Flow.CandidateMenu.new();menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(menu);await frames(35)
 var host:Node=menu._get_s25_host()
 menu._cycle_season(1);await get_tree().create_timer(.3).timeout;await frames()
 check(is_instance_valid(host._starter_popup) and host._starter_popup is ProfileCreatorOverlay,"production S25 uses the Classic starter carousel")
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT;await frames(25)
  host._starter_popup._show_page(4);await frames(15)
  var deck_button:Button=host._starter_popup._deck_buttons.values()[0]
  check(deck_button.get_child(0) is TextureRect and deck_button.get_child(0).texture!=null,"starter portrait resolves through the shared artwork provider "+str(extent))
  check(host._starter_popup._confirm.size.y>=48 and not host._starter_popup._confirm.disabled,"starter confirmation retains a usable control "+str(extent))
  await capture("s25-starter")
 host._starter_popup._show_page(3);host._starter_popup._on_confirm();await frames(20)
 check(not host.collection.needs_starter(),"shared starter confirmation grants its playable deck")
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT;await frames(25)
  var bounds:Rect2=get_viewport().get_visible_rect()
  var page:Control=menu.find_child("S25LevelButtons",true,false)
  check(bounds.grow(1).encloses(page.get_global_rect()),"six-tier region contained "+str(extent))
  for button:Button in host._posters:check(button.size.x>=180 and button.size.y>=320,"poster retains established dimensions "+str(extent))
  await capture("s25-menu")
  host.open_collection("deck");await frames(30)
  var editor:Control=menu._overlay
  check(editor._inventory_browser.size.x>=500 and editor._deck_browser.size.x>=350,"shared browser panes keep useful occupied area "+str(extent))
  check(editor!=null and bounds.grow(1).encloses(editor.get_global_rect()),"shared S25 deck screen contained "+str(extent))
  await capture("s25-deck")
  if extent==Vector2i(1280,720):
   var presses:=[0];editor._bar.shop_button_action=func()->void:presses[0]+=1;editor.set_mode("shop")
   var logical:Vector2=editor._bar._shop_button.get_global_rect().get_center()
   var pixel:Vector2=logical*Vector2(get_window().size)/get_viewport().get_visible_rect().size
   for down:bool in [true,false]:
    var touch:=InputEventScreenTouch.new();touch.index=0;touch.position=pixel;touch.pressed=down;Input.parse_input_event(touch);await frames(2)
   check(presses[0]==1 and editor.mode=="shop","simulated screen touch activates one S25 Shop action")
  editor.set_mode("shop");editor._select_card(str(host.collection.active_deck().cards[0]));await frames(20);await capture("s25-shop")
  editor._bar._open_currency_tracker();await frames(20)
  check(is_instance_valid(editor._bar._currency_overlay),"shared S25 account tracker mounted "+str(extent));await capture("s25-account")
  if is_instance_valid(editor._bar._currency_overlay):editor._bar._currency_overlay.closed.emit()
  editor._request_close();await frames(20)
  menu._cycle_season(-1);await get_tree().create_timer(.25).timeout;await frames(10);await capture("original-menu")
  menu._cycle_season(1);await get_tree().create_timer(.25).timeout;await frames(10)
 UITextStandard._min_physical_px_cache=24.0
 get_window().size=Vector2i(1024,600);get_window().content_scale_size=Vector2i(1843,1080);await frames(25)
 host.open_collection("deck");await frames(40);await capture("s25-deck-handheld-text")
 menu._overlay._request_close();await frames(20)
 UITextStandard._min_physical_px_cache=12.0
 # Real native actions produce a unit, then the normal battle mounts its exact-choice popup.
 MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",0)
 var engine:=Match.new();var deck:Dictionary=host.collection.active_deck()
 check(engine.start(host.catalog.cards,[deck.cards,host.catalog.starter_deck(2)],[0,0],73,0),"battle native fixture")
 engine.configure_level(host.catalog.level_definitions()[0])
 for step in 100:
  if engine.turn==0 and engine.players[0].creatures.any(func(unit:Dictionary)->bool:return true):break
  if engine.winner>=0:break
  engine.ai_step()
 var battle:=Battle.new();battle.configure(host.catalog,engine,0);add_child(battle);menu.hide()
 battle.action_requested.connect(func(action:Dictionary)->void:check(engine.apply_action(0,action),"simulated device action commits once");battle.refresh())
 await get_tree().create_timer(3.4).timeout
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);await frames(25)
  await capture("s25-battle")
  if not engine.players[0].creatures.is_empty():
   var unit:Dictionary=engine.players[0].creatures[0];battle._board_selected(0,int(unit.uid));await frames(15)
   check(is_instance_valid(battle._choice_popup),"exact native action popup visible "+str(extent));await capture("s25-actions")
   var options:Array=battle._choice_popup.find_children("*","Button",true,false).filter(func(button:Button)->bool:return button.text in ["ATTACK STANCE","DEFENSE STANCE"])
   if not options.is_empty():
    options[0].grab_focus();var revision:int=engine.revision
    var event:=InputEventAction.new();event.action=&"ie_select";event.pressed=true;battle._input(event);await frames()
    check(engine.revision==revision+1,"configured Select activates exactly one focused choice "+str(extent))
   battle._close_choices()
 battle.queue_free();menu.queue_free();await frames(20)
 print("ELEMENTS S25 RENDERED: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
