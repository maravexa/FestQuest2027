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
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI44"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 TCGRulesetHost.launch_identity=&"core_tcg";ProfileMgr.create_profile("UI44 isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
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
  check(view._deck_header.portrait_button.size.x>=144,"larger square profile image")
  check(absf(view._deck_header.portrait_button.size.x-view._deck_header.portrait_button.size.y)<2,"profile stays square")
  for index in range(1,6):check(left.get_child(index).text==left.get_child(index).text.to_upper(),"uppercase left action")
  if extent.x>1000:check(absf(left.get_child(5).get_rect().end.y-left.size.y)<2,"last action fills tall panel to bottom")
  else:
   popup.scroll.ensure_control_visible(left.get_child(5));await frames()
   check(popup.scroll.get_global_rect().encloses(left.get_child(5).get_global_rect()),"LOAD reachable by scrolling")
   popup.scroll.scroll_vertical=0;await frames()
  print("LAYOUT ",extent," portrait ",view._deck_header.portrait_button.size," controls ",left.size," last ",left.get_child(5).get_rect())
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir().path_join("config-%d.png"%extent.x))
  view._deck_header.portrait_button.pressed.emit();await frames()
  check(view._deck_header.is_tray_open(),"profile selection opens")
  print("CHOOSER ",extent," panel ",view._deck_header._panel.get_global_rect()," header ",view._deck_header._content.get_child(0).get_global_rect())
  check(get_viewport().get_visible_rect().encloses(view._deck_header._panel.get_global_rect()),"chooser panel and X fit viewport")
  for tile in view._deck_header._grid.get_children():check(absf(tile.size.x-tile.size.y)<2,"chooser tile square")
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir().path_join("chooser-%d.png"%extent.x))
  view._deck_header._content.get_child(0).close_button.pressed.emit();await frames()
  check(not view._deck_header.is_tray_open(),"profile X closes")
  left.get_child(5).pressed.emit();await frames();check(is_instance_valid(popup.picker),"load opens nested picker")
  var picker=popup.picker
  picker._core_toggle.button_pressed=true
  check(bool(picker.get_meta("loading",false)),"core construction yields")
  var selected_count:=[0]
  picker.entry_picked.connect(func(_entry):selected_count[0]+=1)
  picker._search.text_submitted.emit("")
  check(selected_count[0]==0,"Enter cannot select incomplete list")
  if extent.x>1000:
   var deadline:int=Time.get_ticks_msec()+10000
   while bool(picker.get_meta("loading",false)) and Time.get_ticks_msec()<deadline:await get_tree().process_frame
   check(not bool(picker.get_meta("loading",false)),"core metadata completes within bounded test")
   check(picker._deck_tiles.size()==picker.filtered_entries().size(),"complete core list has exact entry count")
   var keys:Dictionary={}
   for tile in picker._deck_tiles:keys[str(tile.get_meta("entry").key)]=true
   check(keys.size()==picker._deck_tiles.size(),"core entry identities unique")
   await frames(90)
   var active:=0;var textures:=0
   for record in picker._art_records:
    if record.active:active+=1
    if record.picture.texture!=null:textures+=1
   check(active>0 and active<picker._art_records.size(),"only visible core portraits request art")
   check(textures>0,"visible portraits actually load")
   picker._scroll.scroll_vertical=int(picker._scroll.get_v_scroll_bar().max_value);await frames(90)
   var offscreen_textures:=0
   for record in picker._art_records:
    if not picker._scroll.get_global_rect().intersects(record.picture.get_global_rect()) and record.picture.texture!=null:offscreen_textures+=1
   check(offscreen_textures==0,"scrolling releases offscreen texture references")
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir().path_join("core-picker.png"))
  picker._core_toggle.button_pressed=false
  picker._core_toggle.button_pressed=true
  picker._search.text="no matching deck 123";picker._search.text_changed.emit(picker._search.text)
  await frames(30)
  check(picker._deck_tiles.is_empty(),"new search cancels earlier core build")
  picker._search.text="";picker._search.text_changed.emit("")
  picker._core_toggle.button_pressed=false
  await frames(30)
  check(picker._deck_tiles.size()==picker.filtered_entries().size(),"rapid toggles leave only final entries")
  picker._core_toggle.button_pressed=true
  popup._close_button.pressed.emit();await frames();check(not is_instance_valid(view._unified_config),"nested X closes config")
  check(view._deck_card_ids==cards,"closing retains draft composition")
  check(view._deck_header.portrait_button.get_parent()==view._deck_header,"portrait restored after close")
 view._open_unified_config(false);await frames()
 view._deck_name_edit.text="UI44 saved deck";view._deck_name_edit.text_changed.emit(view._deck_name_edit.text)
 view._save_button.pressed.emit();await frames()
 check(DeckMgr.get_deck(&"UI44 saved deck")!=null,"green Save persists named player deck")
 view._clear_button.pressed.emit();await frames()
 check(view._deck_card_ids.is_empty(),"red Clear clears working deck")
 check(view._composition_labels.Icons.text=="0","composition refreshes after Clear")
 view._unified_config._close_button.pressed.emit();await frames()
 var entry:Dictionary={}
 for candidate in view._unified_entries():
  if not candidate.is_core and candidate.deck.deck_name=="UI44 saved deck":entry=candidate;break
 view._choose_unified(entry,true);await frames()
 check(view._editor_saved_source.deck_name=="UI44 saved deck","gear targets saved identity")
 view._open_unified_config(true);await frames();check(view._unified_config.controls.get_child(5).text=="LOAD DECK","editor shares requested ordering")
 view._unified_config._close_button.pressed.emit();await frames()
 view._set_active_tab(view.Tab.DECK_BUILDER);view._open_unified_config(false);await frames()
 view._unified_config.controls.get_child(2).pressed.emit();await frames()
 check(view._active_tab==view.Tab.DECK_STATS and not is_instance_valid(view._unified_config),"stats opens without obscuring popup")
 view.queue_free();await frames()
 var quick=load("res://icons_tcg/scenes/guild_select.tscn").instantiate();add_child(quick);await frames(30)
 for side in quick._pickers:
  var picker=quick._pickers[side]
  var deadline:int=Time.get_ticks_msec()+10000
  while bool(picker.get_meta("loading",false)) and Time.get_ticks_msec()<deadline:await get_tree().process_frame
  var correct:=true
  for record in picker._art_records:
   var deck:DeckDefinition=record.picture.get_parent().get_meta("entry").deck
   var guild:int=record.picture.get_parent().get_meta("entry").guild
   var expected:Dictionary=quick._picker_portrait_reference(deck,guild)
   if str(expected.get("path",""))!=str(record.reference.get("path","")):correct=false
  check(correct,"Quickplay preserves requested portrait references for seat "+str(side))
 quick.queue_free();await frames()
 print("UI44: ",checks," checks, ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)
