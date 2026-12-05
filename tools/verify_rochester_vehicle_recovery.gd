extends Node

const Recovery := preload("res://ff27/scripts/rochester/rochester_vehicle_recovery.gd")
const Vehicle := preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
var _checks:=0
var _failed:=0
var _clear:=true
var _surface:=0

class MotionTiles extends Node3D:
	var cell_ready:=true

	func ready_for_motion(_at:Vector3)->bool:
		return cell_ready


func _ready() -> void:
	var history:=Recovery.new()
	var safe:=Transform3D(Basis(Vector3.UP,0.38),Vector3(4,20,5))
	var current:=Transform3D(Basis.IDENTITY,Vector3(9,20,5))
	var upper:=Transform3D(Basis.IDENTITY,Vector3(8,25,5))
	var probe := func(_at:Transform3D)->int: return _surface
	var allowed := func(_at:Transform3D)->bool: return _clear
	var script: Script=Vehicle
	_check(script.can_instantiate(),"production vehicle script compiles")
	history.tick(0.11,upper,true,true,false,3.0,probe,allowed)
	history.tick(0.11,safe,true,true,false,3.0,probe,allowed)
	_surface=1
	_check(history.tick(0.11,current,true,false,true,0.0,probe,allowed)==null,"no reset during a brief contact")
	_clear=false
	_check(history.tick(0.60,current,true,true,true,0.0,probe,allowed)==null,"do not restore to occupied or unloaded floor")
	_clear=true
	var restored: Variant=history.tick(0.13,current,true,true,true,0.0,probe,allowed)
	_check(restored==safe,"restore the clear lower-deck pose and original heading, not the upper bridge")
	_surface=0
	history.tick(0.11,safe,true,true,false,3.0,probe,allowed)
	_surface=1
	_check(history.tick(0.8,current,true,true,false,0.0,probe,allowed)==null,"no unintended motion without drive input")
	_check(history.tick(0.8,current,false,true,true,0.0,probe,allowed)==null,"water, intentional flight, and impact are ineligible")
	_surface=-1
	_check(history.tick(0.8,current,true,true,true,0.0,probe,allowed)==null,"normal wall stall isn't a buried road")
	_surface=1
	_check(history.tick(5.0,current,true,true,true,0.0,probe,allowed)==null,"stale pose expires rather than teleporting")
	await _verify_native_probe()
	print("FQ_ROAD_RECOVERY checks=",_checks," failures=",_failed)
	get_tree().quit(0 if _failed==0 else 1)


func _check(ok:bool,label:String)->void:
	_checks+=1
	if not ok:
		_failed+=1
		push_error(label)


func _verify_native_probe()->void:
	var tiles:=MotionTiles.new()
	add_child(tiles)
	_slab(Vector3(1,-0.15,0),Vector3(24,0.3,12),&"rochester_road_surface")
	_slab(Vector3(0,4.0,0),Vector3(5,0.4,5),&"rochester_road_surface")
	_slab(Vector3(7,0.6,0),Vector3(3,0.3,5),&"rochester_road_surface")
	var car:=Vehicle.new()
	car.world_map=tiles
	car.position=Vector3(7,0.18,0)
	add_child(car)
	for i in 4:
		await get_tree().physics_frame
	var low := Transform3D(Basis.IDENTITY,Vector3(0,0.18,0))
	var high := Transform3D(Basis.IDENTITY,Vector3(0,4.38,0))
	_check(car._road_recovery_probe(low)==0 and car._road_recovery_probe(high)==0,
		"both legitimately clear decks are driveable, including under a bridge")
	_check(car._road_recovery_probe(car.global_transform)==1,
		"render-independent native road probe detects the overlapping top in the hull")
	_check(car._road_recovery_clear(low),"native occupancy allows the clear lower deck")
	var obstruction:=_slab(Vector3(0,0.55,0),Vector3(0.65,0.8,0.6),&"fixture_debris")
	for i in 3:
		await get_tree().physics_frame
	_check(not car._road_recovery_clear(low),"native occupancy rejects a blocking body")
	obstruction.queue_free()
	tiles.cell_ready=false
	_check(not car._road_recovery_clear(high),"an unloaded cell is never an escape location")


func _slab(at:Vector3,size:Vector3,group:StringName)->StaticBody3D:
	var body:=StaticBody3D.new()
	var collision:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=size
	collision.shape=shape
	body.add_child(collision)
	body.add_to_group(group)
	body.position=at
	add_child(body)
	return body
