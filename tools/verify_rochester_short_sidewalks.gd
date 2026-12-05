extends Node

const Ribbons := preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const Topology := preload("res://ff27/scripts/roads/rochester_road_topology.gd")

func _covered(mesh: Mesh, q: Vector2) -> bool:
	if mesh == null:
		return false
	var verts := mesh.get_faces()
	for i in range(0, verts.size(), 3):
		var a := Vector2(verts[i].x, verts[i].z)
		var b := Vector2(verts[i+1].x, verts[i+1].z)
		var c := Vector2(verts[i+2].x, verts[i+2].z)
		if Geometry2D.is_point_in_polygon(q, PackedVector2Array([a,b,c])):
			return true
	return false


func _ready() -> void:
	var row := [0.0,0.0,0.20,0.0,0.0,0.0,4.0,"Fixture","","short sidewalk"]
	var peer := [0.0,0.0,0.0,-0.20,0.0,0.0,4.0,"Fixture","","short sidewalk"]
	var sections := [{"left":Vector3(0,0,4),"mid":Vector3.ZERO,"right":Vector3(0,0,-4),"station":0.0,"width":4.0,"opening_a":true},
		{"left":Vector3(.2,0,4),"mid":Vector3(.2,0,0),"right":Vector3(.2,0,-4),"station":.2,"width":4.0}]
	var mate := [{"left":Vector3(0,0,-4),"mid":Vector3.ZERO,"right":Vector3(0,0,4)},
		{"left":Vector3(-.2,0,-4),"mid":Vector3(-.2,0,0),"right":Vector3(-.2,0,4)}]
	var run := {"row":row,"sections":sections,"opening_a":false,"opening_b":false}
	var topo := Topology.new()
	topo.ordinary_edge_fit = RefCounted.new() # binding readiness, not a fake vertex transformation
	topo.build({"0,0":[row,peer]})
	var seen: Array = []
	var fetch := func(_r: Array, _cut: Dictionary, _shade: bool) -> Array:
		seen.append(_r)
		return mate
	var cache: Dictionary = {}
	var fitted := Ribbons.resolve_fitted_seams(row,sections,topo,fetch,cache)
	var reused := Ribbons.resolve_fitted_seams(row,sections,topo,fetch,cache)
	var fail := PackedStringArray()
	if fitted != Vector2i(1,0) or reused != fitted or seen.size() != 1:
		fail.append("exact shared paired bank or tile-local cache rejected")
	var neighbor := [0.0,0.0,-0.20,0.0,0.0,0.0,4.0,"Branch","","other"]
	topo.build({"0,0":[row,peer,neighbor]})
	if Ribbons.resolve_fitted_seams(row,sections,topo,fetch) != Vector2i.ZERO:
		fail.append("genuine three-arm opening was covered")
	var higher: Array = peer.duplicate()
	higher[4] = 1.0
	higher[5] = 1.0
	topo.build({"0,0":[row,higher]})
	if Ribbons.resolve_fitted_seams(row,sections,topo,fetch) != Vector2i.ZERO:
		fail.append("unrelated grade was bridged")
	topo.build({"0,0":[row,peer]})
	mate[0].left += Vector3(0.02,0,0)
	if Ribbons.resolve_fitted_seams(row,sections,topo,fetch) != Vector2i.ZERO:
		fail.append("mismatched physical banks were bridged")
	var short: Dictionary = await Ribbons.bake([run],Vector2.ZERO)
	var l := Vector2(.10,4.8)
	var r := Vector2(.10,-4.8)
	if not _covered(short.get("walk"),l) or not _covered(short.get("walk"),r):
		fail.append("untrimmed native 20cm sidewalk was suppressed")
	run.opening_a = true
	if not (await Ribbons.bake([run],Vector2.ZERO)).is_empty():
		fail.append("true opening was filled")
	run.ordinary_curb_through_a = true
	var cross := {row:{true:Vector2.ZERO}}
	if not (await Ribbons.bake([run],Vector2.ZERO,[],null,null,Callable(),cross)).is_empty():
		fail.append("protected active crossing was filled")
	print("ROCHESTER_SHORT_SIDEWALK_FIXTURES failures=",fail)
	get_tree().quit(0 if fail.is_empty() else 1)
