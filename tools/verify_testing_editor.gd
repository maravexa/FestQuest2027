extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Editor=preload("res://shared/ui/testing_editor/testing_editor.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=10)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("Testing Editor"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Testing Editor host","res://icons_tcg/data/test/test_player_deck.tres")
 var profile:=ProfileMgr.get_profile_id();var currency:=CurrencyMgr.get_doubloons_raw()
 var console=load("res://icons_tcg/scenes/dev_console.tscn").instantiate();add_child(console);await frames()
 var entry:Dictionary={}
 for candidate:Dictionary in DevEditorRegistry.entries(DevCheats.Game.ICONS_MINIONS):
  if candidate.id=="testing_editor":entry=candidate
 check(not entry.is_empty(),"source desktop registry advertises actual Testing Editor")
 check(DevEditorRegistry.open(entry,console,console,DevCheats.Game.ICONS_MINIONS),"production developer registry launches editor")
 await frames()
 var editor:Control=get_tree().get_first_node_in_group("testing_editor")
 check(editor!=null and editor._available,"editor accepts current runner catalogue")
 check(editor._entries.size()>=171 and editor._list.item_count==editor._entries.size(),"unfiltered list includes every shared/TCG, TD and retained UI selector")
 var original_hash:String=editor._catalog.runners.tcg.sha256
 editor._catalog.runners.tcg.sha256="stale"
 check(not editor._catalog_is_current(),"changed runner hash rejects stale catalogue")
 editor._catalog.runners.tcg.sha256=original_hash
 check(editor._catalog_is_current(),"matching source hashes restore current catalogue")
 editor._search.text="Battle Radio";editor._filter()
 check(editor._filtered.size()==1 and editor._filtered[0].id=="tcg:action_ui_context","search finds actual Radio/reward context fixture")
 editor._search.text="elements_s25_native";editor._filter()
 check(editor._filtered.size()==1 and editor._detail.text.contains("--s25-development") and editor._detail.text.contains("cannot be exported"),"S25 fixture shows its isolated native build prerequisite before playback")
 editor._search.text="";editor._filter()
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080)
  get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
  UITextStandard._min_physical_px_cache=24;await frames(25)
  var bounds:=get_viewport().get_visible_rect()
  for control:Control in [editor._list,editor._play,editor._play_group,editor._stop,editor._evidence,editor._status]:
   check(bounds.grow(1).encloses(control.get_global_rect()),"production Testing Editor contained "+str(extent))
  var close:Button=editor.find_child("TestingEditorClose",true,false)
  var chrome:=close.get_theme_stylebox("normal")
  var label_width:=close.get_theme_font("font").get_string_size(close.text,HORIZONTAL_ALIGNMENT_LEFT,-1,close.get_theme_font_size("font_size")).x
  check(label_width<=close.size.x-chrome.content_margin_left-chrome.content_margin_right+1,"enlarged Close label fits natural button width "+str(extent))
  check(editor._list.size.x>=380 and editor._log.size.y>=100 and not editor._list.get_global_rect().intersects(editor._log.get_global_rect()),"test list and live log remain usable "+str(extent))
  if DisplayServer.get_name()!="headless":
   for arg:String in OS.get_cmdline_user_args():
    if arg.begins_with("--capture-dir="):
     var directory:=arg.trim_prefix("--capture-dir=");DirAccess.make_dir_recursive_absolute(directory)
     await RenderingServer.frame_post_draw;get_viewport().get_texture().get_image().save_png(directory.path_join("testing-editor-%dx%d.png"%[extent.x,extent.y]))
 editor._search.text="menu_action_button";editor._filter();editor._play_group.pressed.emit()
 check(editor._worker_pid>0 and editor._play.disabled,"playlist starts owned child and prevents concurrent Play")
 var output:String=editor._output
 var deadline:=Time.get_ticks_msec()+45000
 while editor._worker_pid>0 and Time.get_ticks_msec()<deadline:await frames(1)
 check(editor._last_report.get("status")=="pass" and editor._last_report.entries.size()==1,"real isolated child check finishes with strict pass report")
 check(ProfileMgr.get_profile_id()==profile and CurrencyMgr.get_doubloons_raw()==currency,"child fixture cannot change or quit its host profile")
 var report:Dictionary=editor._last_report.entries[0].report if not editor._last_report.get("entries",[]).is_empty() else {}
 check(report.get("pass",false) and report.get("sources_changed_during_run",["missing"]).is_empty(),"child retains authoritative source-drift and strict result checks")
 check(FileAccess.file_exists(output.path_join("000-tcg-menu_action_button/menu_action_button/output.log")),"actual fixture log retained for review")
 editor.queue_free();await frames()
 # Immediate close must cancel even before the Python worker creates its run folder.
 editor=Editor.open_for(console);await frames()
 editor._search.text="action_ui_context";editor._filter();editor._play.pressed.emit();var cancel_output:String=editor._output
 editor.queue_free();await frames()
 deadline=Time.get_ticks_msec()+15000
 var cancelled:Dictionary={}
 while Time.get_ticks_msec()<deadline:
  var path:=cancel_output.path_join("playlist.json")
  if FileAccess.file_exists(path):
   var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
   if data is Dictionary:cancelled=data
  if cancelled.get("status")=="cancelled":break
  await frames(1)
 check(cancelled.get("status")=="cancelled" and FileAccess.file_exists(cancel_output+".stop"),"immediate close cancels owned playlist while retaining evidence")
 console.queue_free();await frames()
 print("TESTING EDITOR: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
