extends Node

const Reference = preload("res://ff27/scripts/roads/road_horizontal_reference.gd")
var _failed:=0
var _count:=0

func _ready()->void:
	var direction:=Vector2(10,1).normalized()
	# First row is in native order; second comes from the same course but the
	# GIS stored its endpoints in reverse. Coincident upper decks aren't joins.
	var a:Array=[0.,0.,10.,0.,0.,0.,5.1,"I-490","FT","source-a"]
	var b:Array=[20.,0.,10.,0.,0.,0.,5.1,"I-490","TF","source-b"]
	var top:Array=[10.,0.,20.,0.,1.,1.,5.1,"I-490","FT","source-a"]
	var roads={"0,0":[a,b,top]}
	var one={"binding":Reference.binding_for(a),"reversed":false,"span_m":[0.,10.2],
		"samples":[[0.,0.,0.,0.,1.,0.],[5.1,.5,5.,-.20,1.,0.],[10.2,1.,10.,0.,direction.x,direction.y]]}
	var two={"binding":Reference.binding_for(b),"reversed":true,"span_m":[10.2,20.45],
		"samples":[[0.,1.,10.,0.,direction.x,direction.y],[4.91,.5,15.,.26,1.,0.],[10.25,0.,20.,0.,1.,0.]]}
	var doc={"schema":Reference.SCHEMA,"chains":[{"id":"one","total_m":20.45,"rows":[one,two]}]}
	var index:=Reference.new()
	_check(index.replace(doc,roads) and index.count==2,"both source spans accepted atomically")
	_check(index.tiles=={"0,0":true},"index keys are source tiles, not row arrays")
	var p:=Reference.at_native(index.row_spec(a),.5)
	var q:=Reference.at_native(index.row_spec(b),.5)
	var j:=Reference.at_native(index.row_spec(a),1.)
	var k:=Reference.at_native(index.row_spec(b),1.)
	_check(p.position.is_equal_approx(Vector2(5.,-.2)) and absf(p.station_m-5.1)<.00001,
		"exact frame and measured arc station")
	_check(q.position.is_equal_approx(Vector2(15.,.26)) and q.tangent.is_equal_approx(Vector2.LEFT),
		"reversed source retains canonical stations and native orientation")
	_check(j.position.is_equal_approx(k.position) and j.tangent.is_equal_approx(-k.tangent),
		"common exact port emits a matching tangent across source direction reversal")
	_check(index.row_spec(top).is_empty(),"stacked identical plan XY does not bind to the wrong grade")
	_check(absf(Reference.native_t_at_distance(index.row_spec(b),10.25-4.91)-.5)<.00001,
		"true arc distance inverts to the right native position in a reversed span")
	b[5]=1.
	two.binding=Reference.binding_for(b)
	_check(not index.replace(doc,roads),"identical tangent and exact position cannot bridge unrelated tiers")
	b[5]=0.
	two.binding=Reference.binding_for(b)
	_check(Reference.native_stations(index.row_spec(a),.16,.95)==PackedFloat64Array([.5]),
		"adaptive vertices stay inside trimmed span")
	two.samples[0][4]=1.
	two.samples[0][5]=0.
	_check(not index.replace(doc,roads) and index.count==2,"tangent discontinuity refuses the chain without erasing previous data")
	two.samples[0][4]=direction.x
	two.samples[0][5]=direction.y
	_check(not index.replace(doc,{"0,0":[a,top]}) and index.count==2,"missing exact direction/ID refuses stale pack")
	b[8]="FT"
	_check(not index.replace(doc,roads),"a flipped source travel direction refuses stale data")
	b[8]="TF"
	two.samples[1][3]=3.8
	_check(not index.replace(doc,roads),"displacement outside bound cannot create a new road")
	print("FQ_HORIZONTAL_REFERENCE checks=",_count," failed=",_failed)
	get_tree().quit(0 if _failed==0 else 1)


func _check(ok:bool,caption:String)->void:
	_count+=1
	if not ok:
		_failed+=1
		push_error(caption)
