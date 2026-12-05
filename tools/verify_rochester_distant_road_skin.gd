extends Node

const RoadDrape := preload("res://ff27/scripts/rochester/rochester_distant_road_skin.gd")
var _errors:=0

func _ready() -> void:
	var low:Array=[-55.0,0.0,60.0,0.0,0.0,0.0,4.2,"Local Road","","100"]
	var high:Array=[-55.0,30.0,60.0,30.0,1.0,1.0,5.0,"Upper Deck","FT","101"]
	var local:Dictionary={"0,0":[low,high]}
	var a:=RoadDrape.bake(local,24)
	var b:=RoadDrape.bake(local,24)
	_check("exact same source yields repeatable streamed terrain art",a.pixels==b.pixels)
	_check("8 MiB cap for base map R8 art",a.width==2880 and a.height==1920 and a.pixels.size()<=8*1024*1024)
	_check("ordinary source paints its centerline",_pixel(a,Vector2.ZERO)>=125 and _pixel(a,Vector2(38,0))>=125)
	_check("far road art does not invent an elevated road below a deck",_pixel(a,Vector2(20,30))==0 and a.ribbons==1)
	_check("off-network terrain keeps original albedo",_pixel(a,Vector2(20,-40))==0)
	_check("invalid world dimensions rejected",RoadDrape.bake(local,500).is_empty())
	get_tree().quit(0 if _errors==0 else 1)

func _pixel(r:Dictionary,p:Vector2)->int:
	var q:=(p+Vector2(9216,6144))/RoadDrape.PIXEL_M
	return r.pixels[floori(q.y)*int(r.width)+floori(q.x)]

func _check(label:String,success:bool)->void:
	print("FQ_DISTANT ", "PASS " if success else "FAIL ",label)
	if not success:
		_errors+=1
