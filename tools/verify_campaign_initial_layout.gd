extends Node
var rows:Array=[]
var failures:=0
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI52 campaign layout"):get_tree().quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("UI52 layout","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var variant:="final"
 for tutorial in [false,true]:
  for physical in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
   get_window().size=physical;get_window().content_scale_size=Vector2i(1920,1080)
   var menu=load("res://icons_tcg/scenes/campaign_main.tscn").instantiate()
   menu.start_on_tutorial_page=tutorial
   add_child(menu)
   var deadline:=Time.get_ticks_msec()+15000
   while not bool(menu.get_meta("menu_ready",false)) and Time.get_ticks_msec()<deadline:await get_tree().process_frame
   for i in 12:await get_tree().process_frame
   var row:Control=menu._active_poster_row();var scroll:ScrollContainer=row.get_parent();var first:Control=row.get_child(0)
   var top_delta:=first.global_position.y-scroll.global_position.y
   var ok:bool=bool(menu.get_meta("menu_ready",false)) and scroll.scroll_vertical==0 and top_delta>=-1 and first.size.y>=scroll.size.y-1 and row.get_child_count()==(TutorialLevels.LEVELS.size() if tutorial else menu.TIERS.size()) and menu._is_tutorial_page(menu._visible_seasons[menu._active_page])==tutorial
   if not ok:failures+=1
   rows.append({"tutorial":tutorial,"columns":row.columns,"physical":str(physical),"scroll_y":scroll.scroll_vertical,"poster_top_relative":top_delta,"poster_height":first.size.y,"viewport_height":scroll.size.y,"pass":ok})
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(_output_dir().path_join("campaign-"+variant+"-"+str(tutorial)+"-"+str(physical.x)+".png"))
   menu.queue_free();await get_tree().process_frame
 var canceled=load("res://icons_tcg/scenes/campaign_main.tscn").instantiate()
 add_child(canceled)
 var until:=Time.get_ticks_msec()+10000
 while canceled._live_boards.is_empty() and Time.get_ticks_msec()<until:await get_tree().process_frame
 var partial:bool=not bool(canceled.get_meta("menu_ready",false))
 canceled.queue_free();await get_tree().process_frame
 var cancel_ok:bool=partial and not is_instance_valid(canceled)
 if not cancel_ok:failures+=1
 rows.append({"partial_cancel_pass":cancel_ok})
 var artwork=preload("res://shared/ui/artwork_service.gd").shared()
 var drained:=false
 for i in 240:
  await get_tree().process_frame
  var status:Dictionary=artwork.statistics()
  if i>=2 and int(status.queued)==0 and int(status.inflight)==0 and int(status.subscriptions)==0:
   drained=true;break
 if not drained:failures+=1
 rows.append({"canceled_artwork_drained":drained})
 FileAccess.open(_output_dir().path_join("campaign-layout-"+variant+".json"),FileAccess.WRITE).store_string(JSON.stringify(rows))
 print("CAMPAIGN LAYOUT ",variant," ",JSON.stringify(rows))
 AudioMgr.request_quit(1 if failures else 0)

func _output_dir()->String:
 var path:=OS.get_environment("PARITY_PCM_DIR")
 return path.get_base_dir() if not path.is_empty() else "user://"
