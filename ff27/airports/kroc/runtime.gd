extends Node3D

const Traffic := preload("res://ff27/airports/kroc/traffic.gd")
const Jet := preload("res://ff27/airports/kroc/aircraft.gd")
const FAR_RANGE := 3000.0
const CULL_RANGE := 8500.0
var grade: RefCounted
var traffic := Traffic.new()
var aircraft: Array[Node3D] = []
var states: Array = [{},{}]
var _last_time := -INF
var _last_far := false


func _ready() -> void:
	for color: Color in [Color("#087e8b"),Color("#ba583b")]:
		var jet := Jet.new()
		jet.build(color)
		add_child(jet)
		aircraft.append(jet)


## The caller supplies absolute simulation seconds and observer world position.
## The runtime has no autonomous processing, physics bodies or wall-clock reads.
func present(seconds: float, observer: Vector3) -> void:
	var distance_m := observer.distance_to(global_position)
	var far := distance_m > FAR_RANGE
	if distance_m > CULL_RANGE:
		visible = false
		_last_time = -INF
		return
	visible = true
	# Sample distant actors in 1-second buckets. Time jumps skip every missed tick.
	var sample_time := floorf(seconds) if far else seconds
	if sample_time == _last_time and far == _last_far:
		return
	_last_time = sample_time
	_last_far = far
	for id in range(aircraft.size()):
		var state := traffic.sample(id,sample_time)
		states[id] = state
		var jet := aircraft[id]
		jet.visible = not state.is_empty()
		if jet.visible:
			var position_on_track: Vector3 = state.position
			var above_ground := position_on_track.y
			if grade != null:
				position_on_track.y = grade.aircraft_height(position_on_track,id)
			jet.position = position_on_track + Vector3.UP*0.52
			var direction: Vector3 = state.direction
			if grade != null and above_ground < 0.01:
				var ahead := position_on_track+direction*4
				direction.y = (grade.height(ahead)-position_on_track.y)/4.0
			jet.basis = Basis.looking_at(direction.normalized())
			jet.gear.visible = above_ground < 35
