## Approach audit of the native DEM + road-profile evaluator AND the finished
## road cross-sections consumed by game collision. Do not confuse designed
## bridges above another road with a same-tier connection to the road below.
extends Node
const Loader=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
var nonfinite:=0
var peak:Dictionary={}
var hits:Dictionary={}
var specific:Dictionary={}
var offenders:Dictionary={}
var ports:Dictionary={}

func measure(kind:String,amount:float,row:Array,xy:Vector2,limit:float)->void:
	if not is_finite(amount):nonfinite+=1;push_error("nonfinite "+kind);return
	if not peak.has(kind) or amount>float(peak[kind][0]):peak[kind]=[amount,row[7],row[9],xy.x,xy.y]
	if amount>limit:
		hits[kind]=int(hits.get(kind,0))+1
		var id:=str(row[9])+" "+kind
		if not offenders.has(id) or amount>float(offenders[id][0]):offenders[id]=[amount,row[7],xy.x,xy.y]
	if str(row[9]) in ["437632713","437632695","437631222","515877683","442395988","442398263","437617514"]:
		var obj:Dictionary=specific.get_or_add(str(row[9]),{})
		obj[kind]=maxf(obj.get(kind,0.),amount)

func _ready()->void:
	var d=Loader.new().prepare(true,null,2,[])
	var alignment=d.vertical_alignment.inventory_decks
	var count:=0;var sections:=0
	for tile:Array in d.roads.values():
		for row:Array in tile:
			if row.size()<10:continue
			var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3])
			if not alignment.matches_segment(a,b,row[7],row[4],row[5]):continue
			count+=1
			var n:=maxi(1,ceili(a.distance_to(b)))
			var prev:float=d._deck_height(a,row[4],row[7]);var step:=a.distance_to(b)/n
			for i:int in range(1,n+1):
				var t:=float(i)/n;var p:=a.lerp(b,t);var h:float=d._deck_height(p,lerpf(row[4],row[5],t),row[7])
				measure("native_profile_pc",100*absf(h-prev)/maxf(step,.002),row,p,12.);prev=h
			var frames:Array=d._sample_sections(row,{},false)
			if frames.size()<2:continue
			sections+=1
			for i:int in range(1,frames.size()):
				var u:Dictionary=frames[i-1];var v:Dictionary=frames[i];var p:Vector3=u.mid;var q:Vector3=v.mid
				var ds:=Vector2(q.x-p.x,q.z-p.z).length()
				if ds<.025:continue # repeated strip paint station, not a driveable road
				measure("collision_mid_pc",100*absf(q.y-p.y)/ds,row,Vector2(q.x,q.z),12.)
				if absf(q.y-p.y)>.12*ds and not OS.get_environment("FQ_APPROACH_EVIDENCE").is_empty():
					print("APPROACH_TAPE ",str(row[9])," ",[snappedf(ds,.001),p,q,u.left,u.right,v.left,v.right,frames.size(),d.junctions.endpoints.get(row,{}).keys()])
				for key:String in ["left","right"]:
					# Actual drivable track between crown and shoulder, including crossfall.
					var w0:=p.lerp(u[key],.6);var w1:=q.lerp(v[key],.6)
					var wheel_ds:=Vector2(w0.x-w1.x,w0.z-w1.z).length()
					if wheel_ds>=.025:measure("lane_track_pc",100*absf(w0.y-w1.y)/wheel_ds,row,Vector2(q.x,q.z),12.)
			for at_start:bool in [true,false]:
				var port_:Dictionary=d.topology.port(row,at_start)
				if port_.kind!="through":continue
				var f:Dictionary=frames[0] if at_start else frames[-1];var pos:Vector3=f.mid
				var end:=a if at_start else b
				if Vector2(pos.x,pos.z).distance_to(end)>.02:continue
				var ix:=[end,port_.grade]
				if ports.has(ix):
					measure("port_step_m",absf(pos.y-float(ports[ix])),row,end,.12)
				else:ports[ix]=pos.y
	print("BRIDGE_APPROACH_SCAN ",JSON.stringify({"bound_rows":count,"visible_rows":sections,"maxima":peak,"flags":hits,"fixtures":specific}))
	var debug_path:=OS.get_environment("FQ_APPROACH_EVIDENCE")
	if debug_path.is_absolute_path():
		var out:=FileAccess.open(debug_path,FileAccess.WRITE)
		if out:out.store_string(JSON.stringify(offenders));out.close()
	var target:float=specific.get("437632713",{}).get("native_profile_pc",INF)
	# Native centreline, built collision surface and both wheel tracks
	# must pass, not just the Woodbury regression. Tiny alternate-tier
	# overlaps have no connection and cannot fulfill a through-port.
	get_tree().quit(0 if count>3750 and sections>3650 and nonfinite==0 and hits.is_empty()
			and specific.size()==7 and target<12.0 else 1)
