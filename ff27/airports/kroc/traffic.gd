extends RefCounted

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const PERIOD := 1200.0
const SEPARATION := 12.0

## A bounded timetable with a shared protected runway resource. Plans are baked
## once. Sampling after a day, a pause or unloading costs one small plan scan.
var plans: Array = [[], []]
var reservations: Array[Vector2] = []
var release_28 := 0.0


func _init() -> void:
	var direction := Layout.end_point("28").direction_to(Layout.end_point("10"))
	var touch := Layout.on_runway("28","10",320)
	var exit28 := Layout.chart(451,494)
	var gate := Layout.chart(617,390)
	var push := Layout.taxi(Layout.EAST_PUSH)
	_move(0,"Final 28",0,44,[touch-direction*2750+Vector3.UP*143,touch])
	_move(0,"Landing roll",44,84,[touch,exit28],-1)
	var inbound := Layout.taxi(Layout.D_TO_EAST_STAND)
	_move(0,"Vacating 28",84,99,inbound.slice(0,2))
	release_28 = 99 + SEPARATION
	reservations.append(Vector2(0,release_28))
	_move(0,"Taxi to east stand",99,216,inbound.slice(1))
	_still(0,"At east stand",216,356,gate,inbound[-1]-inbound[-2])
	_move(0,"Pushback",356,374,push,0,true)
	var outbound := Layout.taxi(Layout.EAST_TO_HOLD)
	_move(0,"Taxi to 28",374,535,outbound)
	_still(0,"Holding short 28",535,548,outbound[-1],outbound[-1]-outbound[-2])
	var lineup := Layout.taxi(Layout.ENTER_28)
	_move(0,"Line up 28",548,561,lineup)
	var lift := Layout.on_runway("28","10",1050)
	_move(0,"Takeoff roll",561,593,[lineup[-1],lift],1)
	_move(0,"Climb 28",593,639,[lift,lift+direction*3500+Vector3.UP*270])
	reservations.append(Vector2(548,615))

	var wait := Layout.taxi(Layout.WEST_HOLD)
	_still(1,"Holding short 22",0,release_28,wait[-1],wait[-1]-wait[-2])
	var enter := Layout.taxi(Layout.ENTER_22)
	_move(1,"Line up 22",release_28,release_28+12,enter)
	direction = Layout.end_point("22").direction_to(Layout.end_point("04"))
	lift = Layout.on_runway("22","04",1080)
	_move(1,"Takeoff roll",release_28+12,release_28+45,[enter[-1],lift],1)
	_move(1,"Climb 22",release_28+45,release_28+90,[lift,lift+direction*3400+Vector3.UP*262])
	reservations.append(Vector2(release_28,release_28+65))
	touch = Layout.on_runway("22","04",245)
	_move(1,"Final 22",648,693,[touch-direction*2850+Vector3.UP*149,touch])
	var west_in := Layout.taxi(Layout.EXIT_22_TO_WEST)
	_move(1,"Landing roll",693,747,[touch,west_in[0]],-1)
	# A crosses 10/28 on the taxi back to the terminal. Keep both clear.
	_move(1,"Taxi via A to west stand",747,900,west_in)
	reservations.append(Vector2(648,900))
	_still(1,"At west stand",900,1133,west_in[-1],west_in[-1]-west_in[-2])
	_move(1,"Pushback",1133,1155,Layout.taxi(Layout.WEST_PUSH),0,true)
	_move(1,"Taxi to 22",1155,PERIOD,Layout.taxi(Layout.WEST_TO_HOLD))


func _move(id: int, phase: String, start: float, finish: float, points: PackedVector3Array,
		acceleration: int = 0, reverse: bool = false) -> void:
	var curve := Layout.rounded(points)
	plans[id].append({"phase":phase,"start":start,"finish":finish,"path":curve,
		"length":curve.get_baked_length(),"acceleration":acceleration,"reverse":reverse})


func _still(id: int, phase: String, start: float, finish: float, point: Vector3, facing: Vector3) -> void:
	plans[id].append({"phase":phase,"start":start,"finish":finish,"point":point,"facing":facing.normalized()})


func sample(id: int, seconds: float) -> Dictionary:
	var t := fposmod(seconds,PERIOD)
	for leg: Dictionary in plans[id]:
		if t < leg.start or t >= leg.finish:
			continue
		if leg.has("point"):
			return {"phase":leg.phase,"position":leg.point,"direction":leg.facing}
		var u: float = (t-leg.start)/(leg.finish-leg.start)
		if leg.acceleration > 0:
			u = 0.12*u + 0.88*u*u
		elif leg.acceleration < 0:
			u = 1.0 - (0.12*(1.0-u) + 0.88*(1.0-u)*(1.0-u))
		var dist: float = u * leg.length
		var path: Curve3D = leg.path
		var point := path.sample_baked(dist)
		var direction := path.sample_baked(maxf(0,dist-1)).direction_to(path.sample_baked(minf(leg.length,dist+1)))
		if leg.reverse:
			direction = -direction
		return {"phase":leg.phase,"position":point,"direction":direction}
	return {}
