## Read-only Godot export: current effective XY+grade ports and cross-sections.
extends Node

const Data := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Fork := preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")

func _key(row:Array)->Array:
	return [str(row[9]),float(row[0]),float(row[1]),float(row[4]),
		float(row[2]),float(row[3]),float(row[5])]

func _v2(v:Vector2)->Array:
	return [v.x,v.y]

func _v3(v:Vector3)->Array:
	return [v.x,v.y,v.z]

func _ready()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=2 or not FileAccess.file_exists(args[0]) or FileAccess.file_exists(args[1]):
		get_tree().quit(2)
		return
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not raw is Array or raw.is_empty():
		get_tree().quit(2)
		return
	var wanted:Dictionary={}
	for row:Array in raw:
		wanted[_key(row)]=true
	var data:=Data.new()
	data.prepare(false,null,2,[])
	if not data.error.is_empty():
		push_error(data.error)
		get_tree().quit(2)
		return
	var output:Array=[]
	var select_ports:Dictionary={}
	var port_tiers:Dictionary={}
	for base:Array in raw:
		select_ports[Vector2(base[0],base[1])]=true
		select_ports[Vector2(base[2],base[3])]=true
	for tile:String in data.roads:
		for row:Array in data.roads[tile]:
			for j:int in [0,2]:
				var xy:=Vector2(row[j],row[j+1])
				if select_ports.has(xy):
					port_tiers.get_or_add(xy,{})[float(row[4 if j==0 else 5])]=true
	for tile:String in data.roads:
		for row:Array in data.roads[tile]:
			var binding:=_key(row)
			if not wanted.has(binding):
				continue
			var f:=Fork.get_spec(row)
			var corridor:Dictionary=f.get("corridor",{})
			var site:Dictionary=f.get("site",{})
			var fork_id:=str(corridor.get("id",site.get("id","")))
			var ports:Array=[]
			var junc:Dictionary=data.junctions.endpoints.get(row,{})
			for start:bool in [true,false]:
				var p:Dictionary=data.topology.port(row,start)
				var lateral:Vector2=p.lateral
				ports.append({"point":_v2(p.point),"tier":p.grade,"degree":p.degree,
					"kind":p.kind,"tiers":port_tiers.get(p.point,{p.grade:true}).keys(),
					"cut":not junc.get(start,{}).is_empty(),
					"native_tangent":_v2(Vector2(lateral.y,-lateral.x).normalized()),
					"legacy_miter":lateral.length(),
					"incident":p.legs.map(func(leg:Dictionary)->Array:return _key(leg.row))})
			var sections:Array=[]
			for s:Dictionary in data._sample_sections(row,{},false):
				var mid:Vector3=s.mid
				var left:Vector3=s.left
				var right:Vector3=s.right
				sections.append({"mid":_v3(mid),"left":_v3(left),"right":_v3(right),
					"left_m":mid.distance_to(left),"right_m":mid.distance_to(right)})
			output.append({"binding":binding,"tile":tile,"width":float(row[6]),"fork":fork_id,
				"ports":ports,"sections":sections})
	if output.size()!=raw.size():
		push_error("Effective graph did not provide each native row exactly once.")
		get_tree().quit(2)
		return
	var f:=FileAccess.open(args[1],FileAccess.WRITE)
	if f==null:
		get_tree().quit(2)
		return
	f.store_string(JSON.stringify({"schema":"rochester-i490-effective-audit-v1","rows":output}))
	print("I-490 coverage audit rows: ",output.size())
	get_tree().quit()
