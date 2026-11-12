extends Node
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:int=12)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Campaign arrow gutters"):get_tree().quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Campaign arrows","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var directory:String=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
 var menu=load("res://icons_tcg/scenes/campaign_main.tscn").instantiate();add_child(menu)
 var deadline:int=Time.get_ticks_msec()+15000
 while not bool(menu.get_meta("menu_ready",false)) and Time.get_ticks_msec()<deadline:await get_tree().process_frame
 check(menu.get_meta("menu_ready",false),"Core campaign reaches its production ready state")
 for extent:Vector2i in [Vector2i(1024,600),Vector2i(1024,768),Vector2i(1280,720),Vector2i(1920,1080)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
  for index in menu._visible_seasons.size():
   menu._change_season(index);await get_tree().create_timer(.25).timeout;await frames(20)
   var row:Control=menu._active_poster_row()
   check(row!=null and row.get_child_count()>0,"Core seasonal campaign posters mounted "+str(extent)+" page "+str(index))
   for arrow:Button in [menu._arrow_left,menu._arrow_right]:
    check(arrow.size.x>=64,"Core arrow width meets shared 64-unit target")
    for poster:Control in row.get_children():check(not arrow.get_global_rect().intersects(poster.get_global_rect()),"Core arrow target is separate from every campaign poster")
   if not directory.is_empty() and DisplayServer.get_name()!="headless":
    DirAccess.make_dir_recursive_absolute(directory);await RenderingServer.frame_post_draw
    get_viewport().get_texture().get_image().save_png(directory.path_join("core-menu-%dx%d-page%d.png"%[extent.x,extent.y,index]))
 menu.queue_free();await frames()
 print("CAMPAIGN ARROW GUTTERS: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
