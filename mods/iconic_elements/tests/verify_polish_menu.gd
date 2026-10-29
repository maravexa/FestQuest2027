extends Node
var failures:=0
var checks:=0
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _ready():
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Polish menu"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 ProfileMgr.create_profile("Polish menu","res://icons_tcg/data/test/test_player_deck.tres")
 ModLoader.set_mod_enabled("iconic_elements",true)
 var menu:Control=load("res://icons_mini/scenes/mini_main.tscn").instantiate();add_child(menu)
 for dimensions in [Vector2i(1920,1080),Vector2i(1024,600),Vector2i(600,900)]:
  get_window().size=dimensions;get_window().content_scale_size=dimensions
  for i in 8:await get_tree().process_frame
  var play:Rect2=menu._play_button.get_global_rect();var mods:Rect2=menu._mods_button.get_global_rect()
  check(menu._play_button.get_parent()==menu._mods_button.get_parent(),"Play and Mods share row")
  check(absf(play.position.y-mods.position.y)<1.0,"aligned action row")
  check(not play.intersects(mods),"action buttons never overlap")
  check(play.size.y>=48 and mods.size.y>=48,"touch height")
  check(get_viewport().get_visible_rect().encloses(play) and get_viewport().get_visible_rect().encloses(mods),"buttons fit viewport")
  check(menu._games.any(func(x):return x.game_id==&"iconic_elements"),"explicit Elements entry retained")
  if DisplayServer.get_name()!="headless":
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/menu-%dx%d.png"%[dimensions.x,dimensions.y])
 menu.queue_free();await get_tree().process_frame
 get_window().size=Vector2i(1024,600);get_window().content_scale_size=Vector2i(1024,600)
 var c=preload("res://mods/iconic_elements/scripts/catalog.gd").new();c.rebuild(CardDatabase.get_all_cards())
 for index in 4:
  var tile=preload("res://mods/iconic_elements/scripts/card_view.gd").new()
  var card:Dictionary=c.cards.etg_v_1503.duplicate(true)
  if index==0:card.frozen=3
  if index==1:card.dive=4
  tile.configure(card);tile.ability_ready=index==2;tile.targetable=index==3;tile.target_color=Color.RED
  tile.position=Vector2(40+index*240,150);tile.size=Vector2(220,220);add_child(tile)
 await get_tree().process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/card-polish-1024x600.png")
 print("POLISH MENU ",checks," checks ",failures," failures");AudioMgr.request_quit(0 if failures==0 else 1)
