extends Node
var failures:=0
var checks:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print("PASS " if ok else "FAIL ",label)
 if not ok:failures+=1
func frames(n:=20)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI43"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 TCGRulesetHost.launch_identity=&"core_tcg";ProfileMgr.create_profile("UI43 isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 DevTools.set_dev_tools_enabled(true)
 var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await frames(40)
 var cards:Array=view._deck_card_ids.duplicate()
 for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
  get_window().mode=Window.MODE_WINDOWED;get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent;await frames()
  view._open_unified_config(false);await frames()
  var popup=view._unified_config;var left=popup.controls
  check(left.get_child(0).get_child(0)==view._deck_header.portrait_button,"portrait leads identity row")
  check(left.get_child(0).get_child(1)==view._deck_name_edit,"editable name beside portrait")
  check(left.get_child(1)==view._xl_toggle_button,"format second")
  check(left.get_child(2).text=="DECK STATS","stats third")
  check(left.get_child(3)==view._save_button and left.get_child(4)==view._clear_button,"save then clear")
  check(left.get_child(5).text=="LOAD DECK","load last")
  for index in range(1,6):
   check(absf(left.get_child(index).size.x-left.size.x)<2,"full-width readable action")
   check(left.get_child(index).get_theme_font_size("font_size")>=24,"uniform readable action typography")
  check(popup._title is Label and popup._title.text=="DECK CONFIG","gold title is not a button")
  check(popup._close_button.get_global_rect().end.x<=get_viewport().get_visible_rect().end.x,"X stays in viewport")
  check(view._composition_labels.Icons.text==str(view._deck_header.class_counts().Icons),"expanded composition uses real counts")
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir().path_join("config-%d.png"%extent.x))
  view._deck_header.portrait_button.pressed.emit();await frames()
  check(view._deck_header.is_tray_open(),"profile selection opens")
  view._deck_header._content.get_child(0).close_button.pressed.emit();await frames()
  check(not view._deck_header.is_tray_open(),"profile X closes")
  left.get_child(5).pressed.emit();await frames();check(is_instance_valid(popup.picker),"load opens nested picker")
  popup._close_button.pressed.emit();await frames();check(not is_instance_valid(view._unified_config),"nested X closes config")
  check(view._deck_card_ids==cards,"closing retains draft composition")
  check(view._deck_header.portrait_button.get_parent()==view._deck_header,"portrait restored after close")
 view._open_unified_config(false);await frames()
 view._deck_name_edit.text="UI43 saved deck";view._deck_name_edit.text_changed.emit(view._deck_name_edit.text)
 view._save_button.pressed.emit();await frames()
 check(DeckMgr.get_deck(&"UI43 saved deck")!=null,"green Save persists named player deck")
 view._clear_button.pressed.emit();await frames()
 check(view._deck_card_ids.is_empty(),"red Clear clears working deck")
 check(view._composition_labels.Icons.text=="0","composition refreshes after Clear")
 view._unified_config._close_button.pressed.emit();await frames()
 var entry:Dictionary={}
 for candidate in view._unified_entries():
  if not candidate.is_core and candidate.deck.deck_name=="UI43 saved deck":entry=candidate;break
 view._choose_unified(entry,true);await frames()
 check(view._editor_saved_source.deck_name=="UI43 saved deck","gear targets saved identity")
 view._open_unified_config(true);await frames();check(view._unified_config.controls.get_child(5).text=="LOAD DECK","editor shares requested ordering")
 view._unified_config._close_button.pressed.emit();await frames()
 view._set_active_tab(view.Tab.DECK_BUILDER);view._open_unified_config(false);await frames()
 view._unified_config.controls.get_child(2).pressed.emit();await frames()
 check(view._active_tab==view.Tab.DECK_STATS and not is_instance_valid(view._unified_config),"stats opens without obscuring popup")
 view.queue_free();await frames()
 print("UI43: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)
