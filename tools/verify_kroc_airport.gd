extends SceneTree

const Traffic := preload("res://ff27/airports/kroc/traffic.gd")
const Layout := preload("res://ff27/airports/kroc/layout.gd")
const Runtime := preload("res://ff27/airports/kroc/runtime.gd")
var failures := 0


func check(passed: bool, detail: String) -> void:
	if not passed:
		failures += 1
		push_error(detail)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var model := Traffic.new()
	var lengths := [8001.0,6402.0,4000.0]
	for i in range(Layout.RUNWAYS.size()):
		var r: Array = Layout.RUNWAYS[i]
		var actual := Layout.end_point(r[0]).distance_to(Layout.end_point(r[1]))
		check(absf(actual-lengths[i]*0.3048)<1.5,"Runway length %s" % r[0])
	for window in model.reservations:
		for other in model.reservations:
			if window != other:
				check(window.y <= other.x or other.y <= window.x,"Overlapping intersection bookings")
	for id in [0,1]:
		var prior: Dictionary = {}
		var phases := {}
		for tick in range(int(Traffic.PERIOD)*4):
			var seconds := float(tick)*0.25
			var state := model.sample(id,seconds)
			check(state==model.sample(id,seconds+Traffic.PERIOD*1000),"Clock replay")
			if not state.is_empty():
				phases[state.phase] = true
				check(state.position.is_finite() and state.direction.is_normalized(),"Finite transform")
				if not prior.is_empty():
					check(state.position.distance_to(prior.position)<22,"Jump at %s on aircraft %s" % [seconds,id])
			prior = state
		check(phases.has("Landing roll") and phases.has("Takeoff roll") and phases.has("Pushback"),"Incomplete cycle")
	for tick in range(int(Traffic.PERIOD)*4):
		var t := float(tick)*0.25
		var a := model.sample(0,t)
		var b := model.sample(1,t)
		if not a.is_empty() and not b.is_empty():
			check(a.position.distance_to(b.position)>40,"Aircraft clearance at %s" % t)
	var held := model.sample(1,4)
	check(held.phase=="Holding short 22" and held.position==model.sample(1,model.release_28-0.01).position,"22 waits for 28")
	check(model.sample(1,model.release_28).phase=="Line up 22","22 releases on clearance")
	var parked := model.sample(0,217)
	check(parked.position==model.sample(0,355).position,"Gate dwell")
	check(model.sample(1,-0.01).position.distance_to(model.sample(1,0).position)<0.2,"Cycle seam")
	var layer := Runtime.new()
	root.add_child(layer)
	layer.present(45,Vector3.ZERO)
	check(layer.aircraft[0].visible,"Near aircraft")
	layer.present(47.02,Vector3.RIGHT*4000)
	var bucket: Vector3 = layer.aircraft[0].position
	layer.present(47.95,Vector3.RIGHT*4000)
	check(layer.aircraft[0].position==bucket,"Distant presentation resampled within its second")
	layer.present(200,Vector3.RIGHT*9000)
	check(not layer.visible,"Culled airport")
	layer.present(481716.5,Vector3.ZERO)
	check(layer.visible and layer.states[0]==model.sample(0,481716.5),"Reload after a long jump")
	layer.present(45,Vector3.ZERO)
	check(layer.states[0]==model.sample(0,45),"Rewind")
	layer.free()
	if failures==0:
		print("PASS KROC: six ends, two complete cycles, 9600 quarter-second replay samples, protected intersection, dwell, distance tiers and rewind")
	quit(1 if failures else 0)
