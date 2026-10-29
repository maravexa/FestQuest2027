extends Node
var failures:=0
var records:Array=[]
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func _ready():
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Mini launch"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 # Remain a diagnostic root while production root scenes change beneath us.
 get_tree().current_scene=null
 ProfileMgr.create_profile("Mini launch", "res://icons_tcg/data/test/test_player_deck.tres")
 ModLoader.set_mod_enabled("iconic_elements",true)
 var provider=TCGRulesetHost._optional_provider()
 var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new()
 service.configure(provider.catalog());service.choose_starter(6)
 var listener=func(id,_stream,_voice):records.append({"sound":str(id),"us":Time.get_ticks_usec()})
 AudioMgr.sfx_started.connect(listener)
 for game in [&"icons_and_minions",&"iconic_elements",&"icons_and_minions",&"iconic_elements"]:
  var main:Control=load("res://icons_mini/scenes/mini_main.tscn").instantiate()
  get_tree().root.add_child(main);get_tree().current_scene=main
  await get_tree().process_frame
  check(TCGRulesetHost.launch_identity==&"","launcher clears identity")
  check(main._games.any(func(x):return x.game_id==&"iconic_elements"),"explicit mod entry")
  var start=Time.get_ticks_usec()
  main._launch_game(game)
  main._launch_game(game) # Must be ignored.
  check(main._launch_pending,"launch marked pending before yielding")
  var frames=0
  while is_instance_valid(main) and Time.get_ticks_usec()-start<30000000:
   frames+=1;await get_tree().process_frame
  check(not is_instance_valid(main),"bounded transition")
  await get_tree().process_frame
  var current=get_tree().current_scene
  check(current!=null,"production destination mounted")
  var expected=&"core_tcg" if game==&"icons_and_minions" else &"iconic_elements"
  check(TCGRulesetHost.active_provider().ruleset_id()==expected,"destination ruleset")
  check(ModLoader.is_mod_enabled("iconic_elements"),"saved preference retained")
  records.append({"game":str(game),"ms":(Time.get_ticks_usec()-start)/1000.0,"responsive_frames":frames})
  if DisplayServer.get_name()!="headless":
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/launch-%d.png"%records.size())
  # Production title exit must immediately return to launcher without a confirmation.
  current._confirm_exit_game()
  await get_tree().process_frame;await get_tree().process_frame
  check(get_tree().current_scene is MiniMainController,"immediate return")
  get_tree().current_scene.queue_free();get_tree().current_scene=null
  await get_tree().process_frame
 FileAccess.open(OS.get_user_data_dir()+"/mini-launch.json",FileAccess.WRITE).store_string(JSON.stringify({"records":records,"failures":failures}))
 print("MINI_LAUNCH ",failures," failures ",records)
 AudioMgr.request_quit(0 if failures==0 else 1)
