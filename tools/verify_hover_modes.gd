extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Preview=preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const ButtonType=preload("res://shared/ui/hover_preview_button.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=12)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("Hover modes"):get_tree().quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Hover modes","res://icons_tcg/data/test/test_player_deck.tres")
 var cat:=Catalog.new();cat.rebuild(CardDatabase.get_all_cards())
 var model:Variant=Adapter.presentation(cat.cards.etg_v_2102)
 var preview:=Preview.new();preview.match_context=true;add_child(preview)
 var oracle:=Preview.new();add_child(oracle)
 var button:=ButtonType.new();button.position=Vector2(20,20);add_child(button);await frames()
 DirAccess.make_dir_recursive_absolute(MiniGameSettings.SETTINGS_DIR)
 for old:bool in [false,true]:
  var f:=FileAccess.open(MiniGameSettings._save_path(&"tcg"),FileAccess.WRITE);f.store_string(JSON.stringify({"video":{"hover_info":old}}));f.close()
  MiniGameSettings._load_overrides(&"tcg")
  check(MiniGameSettings.video_index(&"tcg",&"hover_info")== (2 if old else 0),"legacy bool maps to equivalent mode")
 MiniGameSettings.set_video(&"tcg",&"hover_info",1);MiniGameSettings._video[&"tcg"][&"hover_info"]=0;MiniGameSettings._load_overrides(&"tcg")
 check(MiniGameSettings.video_index(&"tcg",&"hover_info")==1,"middle mode survives preference reload")
 for mode in 3:
  MiniGameSettings.set_video(&"tcg",&"hover_info",mode);await frames()
  check(not preview.is_preview_visible(),"changing mode clears prior preview")
  check(button._label.text==("??" if mode==2 else "?") and button._strike.visible==(mode==0),"mode glyph and off strike")
  preview.queue_presentation(model,Vector2(800,400),true);await frames()
  check(preview.is_preview_visible()==(mode>0),"hover mode controls card visibility")
  check(preview._aura_panel_container.is_visible_in_tree()==(mode==2),"only third match mode includes status")
  preview.hide_preview();preview.show_elements_card(model.payload,Vector2(800,400));await frames()
  check(preview.is_preview_visible()==(mode>0),"deliberate match inspection respects off mode")
  oracle.show_presentation(model,Vector2(500,300));await frames()
  check(oracle.is_preview_visible() and not oracle._aura_panel_container.visible and not oracle._gear_panel_container.visible,"explicit browser View Card is card only in every mode")
  oracle.hide_preview()
  var press:=InputEventMouseButton.new();press.pressed=true;press.button_index=MOUSE_BUTTON_LEFT;button.gui_input.emit(press)
  check(MiniGameSettings.video_index(&"tcg",&"hover_info")==posmod(mode+1,3),"mouse advances one mode")
  MiniGameSettings.set_video(&"tcg",&"hover_info",mode)
  button.grab_focus();var action:=InputEventAction.new();action.action=&"ui_accept";action.pressed=true;button.gui_input.emit(action)
  check(MiniGameSettings.video_index(&"tcg",&"hover_info")==posmod(mode+1,3),"focused controller confirm advances one mode")
 for mode in 3:
  MiniGameSettings.set_video(&"tcg",&"hover_info",mode)
  var emulated:=InputEventMouseButton.new();emulated.device=InputEvent.DEVICE_ID_EMULATION;emulated.button_index=MOUSE_BUTTON_LEFT;emulated.pressed=true;button.gui_input.emit(emulated)
  var touch:=InputEventScreenTouch.new();touch.pressed=true;button.gui_input.emit(touch);touch.pressed=false;button.gui_input.emit(touch)
  check(MiniGameSettings.video_index(&"tcg",&"hover_info")==posmod(mode+1,3),"touch and emulated mouse together advance once")
 for element in 13:
  var bg:=Adapter.title_surface(element);check(Adapter.contrast_ratio(bg,Adapter.title_color(bg))>=4.5,"readable element title "+str(element))
  check(Adapter.contrast_ratio(bg,Adapter.title_color(bg,Adapter.element_color(element)))>=4.5,"readable accented title "+str(element))
 MiniGameSettings.set_video(&"tcg",&"hover_info",2)
 preview.queue_free();oracle.queue_free();button.queue_free();await frames()
 print("HOVER MODES: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(0 if failures==0 else 1)
