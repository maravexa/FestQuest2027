extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class Darts:
 extends "res://shared/ui/attack_arrows_overlay.gd"
 func _draw():
  _clock=0.37
  for row in 8:
   for column in 6:
    var at:=Vector2(150+column*300,65+row*125)
    var target:=at+Vector2([5.0,7.0,16.0,60.0,140.0,280.0][column],0).rotated(float(row)*TAU/8.0)
    _clock=[0.0,0.17,0.37,0.85][row%4]
    var alpha:float=[0.2,0.5,1.0][row%3]
    _draw_dart_run(at,target,[6.0,10.5,15.0,19.5][column%4],Color(0.2,0.7,0.9,alpha),Color(0.1,0.1,0.1,alpha*.8))
func _ready():
 if not Guard.require_isolated("Dart pixel comparison"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var overlay=Darts.new();add_child(overlay);overlay.set_process(false)
 await get_tree().process_frame;await RenderingServer.frame_post_draw
 var first:=get_viewport().get_texture().get_image()
 first.save_png(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/dart-original.png")
 overlay.batch_dart_geometry=true;overlay.queue_redraw()
 await get_tree().process_frame;await RenderingServer.frame_post_draw
 var second:=get_viewport().get_texture().get_image()
 second.save_png(OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/dart-batched.png")
 var a:=first.get_data();var b:=second.get_data();var different:=0;var largest:=0
 for i in mini(a.size(),b.size()):
  if a[i]!=b[i]:different+=1;largest=maxi(largest,absi(int(a[i])-int(b[i])))
 print("DART PIXELS|bytes=",a.size(),"|different=",different,"|max_delta=",largest)
 AudioMgr.request_quit(0 if a==b else 1)
