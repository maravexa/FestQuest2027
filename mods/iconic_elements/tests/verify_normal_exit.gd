extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
func _ready():
 if not Guard.require_isolated("Normal app exit"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var main=load("res://icons_mini/scenes/mini_main.tscn").instantiate()
 add_child(main)
 await get_tree().create_timer(2.0).timeout
 print("NORMAL_APP_MOUNTED|",main.get_script().resource_path)
 main._leave()
 await get_tree().process_frame
 for child in main.get_children():
  if child is StyledConfirmDialog:
   print("NORMAL_APP_EXIT|confirmation accepted through normal Quit handler")
   child.confirmed.emit()
   return
 push_error("Normal app exit dialog missing")
 AudioMgr.request_quit(2)
