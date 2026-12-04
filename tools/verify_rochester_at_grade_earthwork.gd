## Verify the same height callback that builds streamed pavement/terrain, not
## just the offline profile arrays. This does not reroute or reclassify roads.
extends Node

const LoadData = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const EAST_ROUTE := "515877624"
const WEST_ROUTE := "442396303"
var failed := 0


func _ready() -> void:
	var data := LoadData.new().prepare(true,null,0,[])
	_check(data.error.is_empty(),"real Rochester road and terrain sources loaded")
	var measured := {"east_peak_grade":0.0,"east_raw_peak_grade":0.0,"west_max_fill":0.0,
		"west_max_cut":0.0,"west_max_unfilled_gap":0.0,"west_raise_stations":0}
	var verified_east := 0
	var verified_west := 0
	for tile: Array in data.roads.values():
		for row: Array in tile:
			var source := str(row[9])
			if (source!=EAST_ROUTE and source!=WEST_ROUTE) or row[4]!=0.0 or row[5]!=0.0:
				continue
			if source==EAST_ROUTE and (float(row[1])<3415.0 or float(row[1])>3700.0):
				continue
			var frames: Array = data._sample_sections(row,{},false)
			var a := Vector2(row[0],row[1])
			var b := Vector2(row[2],row[3])
			var curve: PackedInt32Array = data.vertical_alignment.network_fit.row_curve(a,b,"I-490",0.0,0.0)
			if frames.size()<2 or curve.is_empty():
				continue
			if source==EAST_ROUTE:
				verified_east+=1
				for i: int in range(1,frames.size()):
					var before: Vector3 = frames[i-1].mid
					var after: Vector3 = frames[i].mid
					var u := Vector2(before.x,before.z)
					var v := Vector2(after.x,after.z)
					var len_m := u.distance_to(v)
					if len_m<1.75:
						continue
					var old := absf(data._imported_height(v,0.0,"I-490")-data._imported_height(u,0.0,"I-490"))
					measured.east_peak_grade=maxf(measured.east_peak_grade,100.0*absf(after.y-before.y)/len_m)
					measured.east_raw_peak_grade=maxf(measured.east_raw_peak_grade,100.0*old/len_m)
			else:
				verified_west+=1
				for i: int in range(1,curve.size()-1):
					var t := float(i)/float(curve.size()-1)
					var pos := a.lerp(b,t)
					var raw: float = data._elevation(pos.x,pos.y)
					var ground: float = data.grade.sample(pos)
					var designed: float = data._deck_height(pos,0.0,"I-490")
					if curve[i]>330:
						measured.west_raise_stations+=1
						measured.west_max_fill=maxf(measured.west_max_fill,ground-raw)
						if designed-ground>measured.west_max_unfilled_gap:
							measured.west_max_gap_xz=[pos.x,pos.y]
							measured.west_max_gap_elev=[raw,ground,designed]
							measured.west_max_unfilled_gap=designed-ground
					if curve[i]<-175:
						measured.west_max_cut=maxf(measured.west_max_cut,raw-ground)
	print("FQ_AT_GRADE_PROOF ",JSON.stringify(measured))
	_check(verified_east>=5 and measured.east_peak_grade<measured.east_raw_peak_grade-.4,
		"road sampled in-game east of Bushnell's Basin is smoother than its imported bare-earth profile")
	_check(verified_west>=4 and measured.west_raise_stations>4 and measured.west_max_fill>.22
		and measured.west_max_cut>.2 and measured.west_max_unfilled_gap<.50,
		"the same west-I-490 pavement callback seats both cut and filled roadbed")
	var protected: PackedInt32Array = data.vertical_alignment.network_fit.row_curve(
		Vector2(-5642.95,-795.75),Vector2(-5611.64,-794.56),"I-490",1.0,1.0)
	_check(protected.is_empty(),"no ordinary earthwork applied to an elevated road level")
	get_tree().quit(1 if failed else 0)


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failed+=1
