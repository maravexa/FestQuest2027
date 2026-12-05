extends SceneTree

const Corners = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const Ribbon = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const BankClip = preload("res://ff27/scripts/roads/rochester_footway_bank_clip.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _test() -> void:
	var patch := {
		"edge": PackedVector3Array([Vector3(12,6,4),Vector3(8,6.02,4.9),
			Vector3(5.4,6.03,7.0),Vector3(4,6.06,12)]),
		"start_out": Vector2(0,1), "end_out": Vector2(1,0),
		"start_row": [0,0,12,0,0,0,4.2,"Park Avenue","","p"],
		"end_row": [0,0,0,12,0,0,4.2,"Oxford Street","","o"]
	}
	var qr := Corners.sections(patch)
	_check("returns batch their rolled geometry without a folded footway",qr.size() == 4)
	if not qr.is_empty():
		# Walk the actual production approach section on both sides; the
		# bevel now ends inside the sidewalk rather than at road level.
		var first := {"left":Vector3(12,6,4),"right":Vector3(12,6,-4.4),"width":4.2}
		var last := {"left":Vector3(4,6.06,12),"right":Vector3(-4.4,6.06,12),"width":4.2}
		var a := Ribbon._section(first,first,0.0,1,Vector3.ZERO)
		var b := Ribbon._section(last,last,0.0,1,Vector3.ZERO)
		_check("first and last edges meet the asphalt lip, bevel and approach walk exactly",
			qr[0].low.distance_to(a[0]) < 0.0001 and qr[0].inner.distance_to(a[1]) < 0.0001
			and qr[0].outer.distance_to(a[2]) < 0.0001
			and qr[-1].low.distance_to(b[0]) < 0.0001 and qr[-1].inner.distance_to(b[1]) < 0.0001
			and qr[-1].outer.distance_to(b[2]) < 0.0001)
		_check("curved corner stations increase monotonically rather than projecting across the bend",
			qr[0].station == 0.0 and qr[1].station < qr[2].station and qr[2].station < qr[3].station)
	var reversed := patch.duplicate(true)
	reversed.start_out = Vector2(0,-1)
	_check("folded offsets fail closed",Corners.sections(reversed).is_empty())
	var walk := SurfaceTool.new()
	var curb := SurfaceTool.new()
	walk.begin(Mesh.PRIMITIVE_TRIANGLES)
	curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	_check("one accepted arc contributes only three sidewalk and curb quads",
		Corners.emit(walk,curb,[{"corners":[patch]}],Vector2.ZERO) == 3)
	var bad := patch.duplicate(true)
	bad.end_row[4] = 1.0
	bad.end_row[5] = 1.0
	_check("arc never creates a sidewalk joining a different road grade",
		Corners.emit(walk,curb,[{"corners":[bad]}],Vector2.ZERO) == 0)
	var tight := {"edge": PackedVector3Array([Vector3(2138.237,153.5224,397.8394),
		Vector3(2138.927,153.5497,395.9704),Vector3(2139.313,153.5769,394.5977),
		Vector3(2139.397,153.6042,393.7212),Vector3(2139.178,153.6314,393.3409)]),
		"start_out": Vector2(-0.929314,-0.36929), "end_out":Vector2(-0.335699,0.941969),
		"start_row":[2150.62,392.96,2142.16,399.34,0,0,4.2,"Oxford Street","FT","437633682"],
		"end_row":[2104.63,376.57,2150.62,392.96,0,0,4.2,"Park Avenue","","437633142"]}
	var repaired := Corners.sections(tight)
	_check("real tight Oxford return uses guarded cap triangulation",repaired.size()==5 and repaired[0].triangulated)
	if repaired.size()==5:
		_check("tight Oxford return retains both physical mouth points exactly",
			repaired[0].low==tight.edge[0] and repaired[-1].low==tight.edge[-1])
		_check("guarded recovery remains rejectable when its walking polygon crosses traffic",
			Corners.sections(tight,{},_mouth_asphalt(tight.edge,repaired[0].outer,repaired[-1].outer)).is_empty())
	# Removing the wholly enclosed small triangle creates a hole in the
	# apron. The solver emits disjoint planar pieces rather than filling it.
	var apron := PackedVector3Array([Vector3(0,0,0),Vector3(6,6,0),Vector3(0,6,6)])
	var reserve := PackedVector2Array([Vector2(1,1),Vector2(2,1),Vector2(1,2)])
	var remaining := BankClip._subtract(apron,reserve)
	var area := 0.0
	var same_plane := true
	for polygon: PackedVector3Array in remaining:
		for v:Vector3 in polygon:
			same_plane = same_plane and is_equal_approx(v.y,v.x+v.z)
		for i:int in range(1,polygon.size()-1):
			var cross := (polygon[i]-polygon[0]).cross(polygon[i+1]-polygon[0])
			area+=absf(cross.y)*0.5
	_check("apron difference preserves its height plane and leaves the sidewalk uncovered",
		is_equal_approx(area,17.5) and same_plane and remaining.size()==3)
	quit(0 if failures == 0 else 1)


func _mouth_asphalt(path:PackedVector3Array,a:Vector3,b:Vector3)->PackedVector3Array:
	var min_x := minf(a.x,b.x)-1.0
	var max_x := maxf(path[0].x,path[-1].x)+1.0
	var min_z := minf(path[0].z,path[-1].z)-1.0
	var max_z := maxf(a.z,b.z)+1.0
	var low := Vector3(min_x,0,min_z)
	var right := Vector3(max_x,0,min_z)
	var high := Vector3(max_x,0,max_z)
	var left := Vector3(min_x,0,max_z)
	var c := (low+high)*0.5
	return PackedVector3Array([c,low,right,c,right,high,c,high,left,c,left,low])


func _check(name: String, ok: bool) -> void:
	print("FQ_WALK_CORNERS ","PASS " if ok else "FAIL ",name)
	failures += int(not ok)
