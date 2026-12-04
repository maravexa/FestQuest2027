extends SceneTree

const Corners = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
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
		_check("first and last edges meet road-relative approach geometry exactly",
			qr[0].inner.distance_to(Vector3(12,6.145,4)) < 0.0001
			and qr[0].outer.distance_to(Vector3(12,6.157,5.85)) < 0.0001
			and qr[-1].inner.distance_to(Vector3(4,6.205,12)) < 0.0001
			and qr[-1].outer.distance_to(Vector3(5.85,6.217,12)) < 0.0001)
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
	quit(0 if failures == 0 else 1)


func _check(name: String, ok: bool) -> void:
	print("FQ_WALK_CORNERS ","PASS " if ok else "FAIL ",name)
	failures += int(not ok)
