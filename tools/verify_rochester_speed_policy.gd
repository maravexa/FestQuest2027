extends SceneTree
const Policy = preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const GIS := "res://ff27/data/rochester/rochester.gis.gz"
var _fails:=0

func _initialize()->void:
	call_deferred("_run")

func _run()->void:
	var rules:=Policy.new()
	var local:=_row("West Main Street",4.2)
	var freeway:=_row("I-490",5.1)
	var arterial:=_row("S-31",4.2)
	var ramp:=_row("South Avenue to Interstate 490 Eastbound",3.5)
	var alley:=_row("Access Alley",4.2)
	var collector:=_row("S. Fitzhugh Street",4.2)
	collector.append({"kind":"collector"})
	_check("class-based defaults cover local, arterial, ramp, freeway, alley and explicitly tagged collectors",
		rules.for_row(local).mph==25 and rules.for_row(arterial).mph==35
		and rules.for_row(ramp).mph==30 and rules.for_row(freeway).mph==55
		and rules.for_row(alley).mph==15 and rules.for_row(collector).mph==30)
	_check("verified posted value beats game default",rules.for_row(freeway,40)==
		{"mph":40,"source":"posted","class":"freeway"})
	var digest:=FileAccess.get_sha256(GIS)
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Policy.PATH))
	_check("the full export's override manifest binds to the current source pack",
		file.format==1 and file.road_pack_sha256==digest)
	var authored: Dictionary=file.duplicate(true)
	authored.mph_by_source_id={"1":20,"2":3,"3":"25"}
	rules.read_overrides(authored,digest)
	_check("custom source-segment entry wins over posted and default",
		rules.for_row(local,35)=={"mph":20,"source":"override","class":"local"})
	local.append({"speed_limit_mph":35})
	_check("per-profile dev editor override beats both file and posted",rules.for_row(local,40).mph==35)
	local.pop_back()
	var second:=_row("Local",4.2,"2")
	var third:=_row("Local",4.2,"3")
	_check("invalid and string entries do not become overrides",rules.for_row(second).mph==25 and rules.for_row(third).source=="default")
	rules.read_overrides(authored,"0".repeat(64))
	_check("an override never migrates silently to a differently hashed map",rules.for_row(local).mph==25)
	rules.load_for_pack(digest)
	var raw:=FileAccess.get_file_as_bytes(GIS)
	var data:Dictionary=JSON.parse_string(raw.decompress_dynamic(15*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var count:=0
	var covered:=true
	for tile: Array in data.roads.values():
		for row: Array in tile:
			var resolved:=rules.for_row(row)
			count+=1
			covered=covered and int(resolved.mph)>0
	_check("all %d imported road fragments get one defined game speed"%count,covered and count>15_000)
	quit(0 if _fails==0 else 1)

func _row(name:String,width:float,id:String="1")->Array:
	return [0,0,10,0,0,0,width,name,"",id]

func _check(label:String,passed:bool)->void:
	if not passed:
		_fails+=1
	print("FQ_SPEED ", "PASS " if passed else "FAIL ",label)
