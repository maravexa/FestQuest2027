## Detached Node and content swap regression. No GPU or full world needed.
extends Node

const Atlas:=preload("res://ff27/scripts/roads/rochester_pavement_light_atlas.gd")

class TerrainStub extends Node3D:
	var _grade:Node3D=self
	var slow:=false

	func sample(_point:Vector2)->float:
		if slow:
			OS.delay_usec(850)
		return 102.0

	func _deck_height(_point:Vector2,_level:float,_name:String)->float:
		return 109.0


class BlockedRaster extends RefCounted:
	var started:=Semaphore.new()
	var release:=Semaphore.new()
	var finished:=false

	func bake(_rows:Array[Dictionary],cancel:Callable)->Dictionary:
		started.post()
		release.wait()
		finished=bool(cancel.call())
		return {}


var _failures:=0


func _ready()->void:
	_exercise.call_deferred()


func _exercise()->void:
	var tree:=get_tree()
	var terrain:=TerrainStub.new()
	add_child(terrain)
	var outgoing:=Atlas.new()
	terrain.add_child(outgoing)
	outgoing.prepare([],terrain)
	var work:=BlockedRaster.new()
	var old_job:=Atlas.BakeJob.new()
	outgoing._job=old_job
	old_job.start(outgoing,tree,outgoing._generation,[],work.bake)
	var deadline:=Time.get_ticks_msec()+1800
	var entered:=work.started.try_wait()
	while not entered and Time.get_ticks_msec()<deadline:
		await tree.process_frame
		entered=work.started.try_wait()
	_check("test pinned a not-yet-complete pavement raster",entered and not WorkerThreadPool.is_task_completed(old_job._id))
	if not entered:
		work.release.post()
		tree.quit(1)
		return
	var replacement:=Atlas.new()
	terrain.add_child(replacement)
	replacement.prepare(_fixtures(),terrain)
	# A timed fail-safe releases the blocked worker if the old implementation
	# synchronously waits on removal; the test reports the stall, not a hang.
	var release_timer:=Thread.new()
	release_timer.start(func()->void:
		OS.delay_msec(320)
		work.release.post())
	var start:=Time.get_ticks_usec()
	var old_node:WeakRef=weakref(outgoing)
	terrain.remove_child(outgoing)
	outgoing.queue_free()
	var elapsed:=float(Time.get_ticks_usec()-start)/1000.0
	print("FQ_PAVEMENT_LIFETIME remove_blocked_worker_ms=",elapsed)
	_check("removing a world with a blocked worker does not wait for the CPU raster",
		elapsed<80.0 and old_job._id>=0 and Atlas._owner==replacement.get_instance_id())
	deadline=Time.get_ticks_msec()+1800
	while (old_job._id>=0 or not replacement._ready_to_render) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	release_timer.wait_to_finish()
	_check("detached worker cooperatively cancels and is reaped after old Node destruction",
		old_job._id<0 and work.finished and old_node.get_ref()==null)
	_check("the new world's independent textures are still published and own the binding",
		replacement._ready_to_render and replacement.metrics.get("fixtures")==1
		and Atlas._owner==replacement.get_instance_id())
	replacement.update_state(0.72,420.0,[],[])
	# Force a new receiver to suspend specifically in the scene-facing grade
	# sampling stage. Its old coroutine must safely resume just once after detach.
	var sample_stage:=Atlas.new()
	terrain.add_child(sample_stage)
	terrain.slow=true
	var crowded:Array[Dictionary]=[]
	for i in 12:
		crowded.append(_fixtures()[0])
	sample_stage.prepare(crowded,terrain)
	_check("test reached the main-thread sampling yield before starting a CPU job",sample_stage._job==null)
	terrain.slow=false
	var latest:=Atlas.new()
	terrain.add_child(latest)
	latest.prepare(_fixtures(),terrain)
	terrain.remove_child(sample_stage)
	deadline=Time.get_ticks_msec()+1800
	while not latest._ready_to_render and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	_check("detaching during grade sampling cannot launch or publish obsolete work",
		sample_stage._job==null and sample_stage.metrics.is_empty() and latest._ready_to_render)
	sample_stage.free()
	latest.update_state(0.83,420.0,[],[])
	terrain.remove_child(replacement)
	replacement.queue_free()
	var state:Variant=RenderingServer.global_shader_parameter_get(&"roc_pavement_state")
	_check("an older world leaving after the replacement published does not clear new globals",
		Atlas._owner==latest.get_instance_id() and is_equal_approx(latest._strength,0.83)
		and (state==null or (state is Vector2 and is_equal_approx(state.x,0.83))))
	terrain.remove_child(latest)
	latest.queue_free()
	_check("finally removing the active world resets just its binding",Atlas._owner==0)
	tree.quit(int(_failures>0))


func _fixtures()->Array[Dictionary]:
	return [{"head":Vector3(12,108,6),"base":Vector3(12,102,8),"outward":Vector3.RIGHT,
		"elevated":false,"street":"Rochester life-cycle test"}]


func _check(text:String,ok:bool)->void:
	if not ok:
		_failures+=1
	print("FQ_PAVEMENT_LIFETIME ","PASS " if ok else "FAIL ",text)
