## Production road loader and (mesh + collider source) cross sections, not a
## duplicate DEM sampler. Emit an optional local reference fixture for the baker.
extends Node
const Load := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const TARGETS := {"2211310":Vector2(-1109.96,-3172.97),"2211300":Vector2(-572.36,-1448.46),
	"4443380":Vector2(-5125.13,-1482.47),"1095710":Vector2(6929.98,2839.85)}
const RADII := {"2211310":360.0,"2211300":400.0,"4443380":300.0,"1095710":160.0}
func _ready()->void:
	call_deferred("_run")
func _run()->void:
	var world=Load.new().prepare(false,null,0,[])
	if OS.get_environment("FQ_SPECIAL_BASELINE")=="1":
		world.vertical_alignment.inventory_decks.prepare(world.roads,false)
		world.vertical_alignment.ordinary.prepare(world.roads,world._imported_height,world.vertical_alignment.intersects_segment)
	var prof:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes("res://ff27/data/rochester/rochester-special-crossings.json.gz").decompress_dynamic(256*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var profrows:Dictionary={}
	for group:Array in prof.profiles:
		for edge:Array in group[2]:profrows[edge[0]]=group[0]
	var doc:Dictionary={};var peaks:Dictionary={};var n_checked:=0;var splits:Dictionary={};var seam:=0.

	for block:Array in world.roads.values():
		for r:Array in block:
			if r.size()<10:continue
			var a:=Vector2(r[0],r[1]);var b:=Vector2(r[2],r[3])
			if a.distance_squared_to(b)<.0001:continue
			for id:String in TARGETS:
				if TARGETS[id].distance_to(Geometry2D.get_closest_point_to_segment(TARGETS[id],a,b))>RADII[id]:continue
				var n:=maxi(1,ceili(a.distance_to(b)/2.0));var ys:Array=[]
				for i in range(n+1):
					var t:=float(i)/n;var p:=a.lerp(b,t)
					ys.append(roundi(1000.0*world._deck_height(p,lerpf(r[4],r[5],t),r[7])))
				doc.get_or_add(id,[]).append([r.slice(0,10),ys])
				var key:Array=r.slice(0,6)+[r[7],r[9]]
				if profrows.get(key,"")!=id:continue
				n_checked+=1
				for t in [0,1]:
					var port:=[a if t==0 else b,r[4+t]]
					var y:int=ys[0 if t==0 else -1]
					if splits.has(port):seam=maxf(seam,absf(y-float(splits[port]))*.001)
					splits[port]=y
				var stations:Array=world._sample_sections(r,{},false)
				for i in range(1,stations.size()):
					var ca:Vector3=stations[i-1].mid;var cb:Vector3=stations[i].mid
					var run:=Vector2(ca.x,ca.z).distance_to(Vector2(cb.x,cb.z))
					if run>.35:peaks[id]=maxf(peaks.get(id,0.),100.*absf(cb.y-ca.y)/run)
	# Compare to *all* same-level approaches at a selected endpoint, including
	# unmodified side streets; don't confuse a real underpass with a bad seam.
	for id:String in doc:
		for entry:Array in doc[id]:
			var r:Array=entry[0];var ys:Array=entry[1]
			for j in [0,1]:
				var p:=[Vector2(r[j*2],r[j*2+1]),r[4+j]]
				if splits.has(p):seam=maxf(seam,absf(float(splits[p])-float(ys[0 if j==0 else -1]))*.001)
	# Independent checks of survey elevation and non-filled gorge ground.
	var measured=[["Driving Park Avenue",1.0,138.69,"2211310"],["Smith Street",1.0,148.35,"2211300"],
		["S-31",1.0,163.26,"4443380"],["S-441",1.0,118.88,"1095710"]]
	var residual:=0.
	for sample:Array in measured:
		residual=maxf(residual,absf(world._deck_height(TARGETS[sample[3]],sample[1],sample[0])-sample[2]))
	var gorge_separation:float=world._deck_height(TARGETS["2211310"],1.0,"Driving Park Avenue")-world.grade.sample(TARGETS["2211310"])
	var path:=OS.get_environment("FQ_SPECIAL_PROFILE_OUTPUT")
	if path.begins_with("/var/tmp/") or path.begins_with("/tmp/"):
		var f:=FileAccess.open(path,FileAccess.WRITE);f.store_string(JSON.stringify(doc));f.close()
	print("FQ_SPECIAL_PROFILE bound=",n_checked," collision_section_max_grades_pct=",peaks," common_port_step_m=",seam," survey_delta_m=",residual," gorge_clearance_m=",gorge_separation)
	var high:=0.
	for value:float in peaks.values():high=maxf(high,value)
	var ok:=n_checked==35 and peaks.size()==4 and high<6. and seam<=.003 and residual<.25 and gorge_separation>30.
	get_tree().quit(0 if ok or OS.get_environment("FQ_SPECIAL_BASELINE")=="1" else 1)
