extends Node
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1
 print("PASS " if ok else "FAIL ",label)
 if not ok:failures+=1
func _ready()->void:run.call_deferred()
func run()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI57"):get_tree().quit(2);return
 check(not ThreadedLoads.request(""),"empty request rejected")
 var path:="res://icons_tcg/scenes/deck_builder.tscn"
 check(ThreadedLoads.request(path,"PackedScene"),"scene requested")
 check(ThreadedLoads.request(path,"PackedScene"),"duplicate consumer shares request")
 check(ThreadedLoads.pending_count()==1,"one native pending request")
 ThreadedLoads.begin_shutdown()
 check(not ThreadedLoads.request("res://icons_tcg/ui/hand_card.tscn"),"new request rejected during quit")
 var drained:bool=await ThreadedLoads.drain_pending(get_tree(),0)
 check(not drained,"zero-deadline returns rather than hanging")
 check(ThreadedLoads.pending_count()==1,"timeout retains pending ownership")
 AudioMgr._quit_requested=true
 await AudioMgr._finish_quit(0)
 check(not AudioMgr.is_quitting() and not ThreadedLoads.is_quitting(),"timeout aborts quit and restores interaction")
 check(is_instance_valid(AudioMgr._quit_notice) and AudioMgr._quit_notice.visible,"timeout displays recoverable notice")
 AudioMgr._quit_notice.hide();AudioMgr._quit_notice.queue_free()
 var a:Resource=await ThreadedLoads.await_result(get_tree(),path)
 var b:Resource=await ThreadedLoads.await_result(get_tree(),path)
 check(a!=null and a==b,"both consumers receive same completed resource")
 check(ThreadedLoads.pending_count()==0,"completion collected")
 check(ThreadedLoads._jobs.is_empty(),"completed consumers released")
 check(ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_INVALID_RESOURCE,"native task collected exactly once")
 a=null;b=null
 # Missing resource completion is an expected engine-error path, not a parse regression.
 print("EXPECTED_LOAD_FAILURE_BEGIN")
 var missing:="user://ui57-no-such-scene.tscn"
 var requested:=ThreadedLoads.request(missing,"PackedScene")
 if requested:
  var value:Resource=await ThreadedLoads.await_result(get_tree(),missing)
  check(value==null,"failed load returns null")
 else:check(true,"failed request rejected")
 print("EXPECTED_LOAD_FAILURE_END")
 check(ThreadedLoads.pending_count()==0,"failed request does not block quit")
 ThreadedLoads.begin_shutdown()
 check(await ThreadedLoads.drain_pending(get_tree(),1000),"empty drain succeeds")
 ThreadedLoads.abort_shutdown()
 print("UI57_LOADER ",checks," checks ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)
