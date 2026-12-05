extends Node3D

const Session := preload("res://ff27/scripts/roads/road_authoring_session.gd")
const Store := preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const Cook := preload("res://ff27/scripts/roads/world_road_cook.gd")
const View := preload("res://ff27/scripts/roads/world_road_chunk_view.gd")
const Codec := preload("res://ff27/scripts/roads/road_graph_document.gd")
const Patch := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const GIS := "res://ff27/data/rochester/rochester.gis.gz"

var _fail := 0
var _pass := 0


class DisposableStore extends Store:
	func _core_path() -> String:
		return "user://world_road_cook/" + _map_id + SUFFIX


func _ready() -> void:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	DevTools.set_dev_tools_enabled(true)
	var base: String="fresh-world".sha256_text()
	var store:=DisposableStore.new("road_lab",base)
	var author:=Session.new(Session.blank("road_lab"),store)
	var bend: Array[Vector3]=[Vector3(-242,4,-72),Vector3(-210,4,-64),Vector3(-170,4,-64),Vector3(-98,4,-72)]
	_check(author.draw("avenue","painted_pavement","west",Vector3(-286,4,-72),"east",Vector3(45,4,-72),bend),
		"Draw curved two-way street across negative tile seam: "+author.message)
	if _fail>0:
		_finish()
		return
	_check(author.snap_t("avenue","avenue_east","elbow",Vector3(-141,4,-67),"branch","north",
		Vector3(-144,4,-125),"collector"),
		"Snap T junction in one transaction: "+author.message)
	_check(author.draw("upper","gravel","bridge_n",Vector3(-140,10,-130),"bridge_s",Vector3(-140,10,-35),[],1),
		"Overlapping upper road has a separate grade")
	_check(author.draw("untouched","gravel","far_n",Vector3(620,4,-220),"far_s",Vector3(630,4,-180),[]),
		"Independent road has a separate tile")
	if _fail>0:
		_finish()
		return
	# Park on the right side of the last straight approach. Build the exact
	# footprint from the actual baked rim (not a parallel hand-plotted overlay).
	var working: Dictionary=Codec.encode("road_lab",base,author.graph)
	var end: Dictionary=working.baked.segments.avenue_east
	var a: Vector3=end.right[-2].lerp(end.right[-1],.48)
	var b: Vector3=end.right[-2].lerp(end.right[-1],.54)
	var access:=a.lerp(b,.5)
	var out:=Vector3(0,0,7)
	_check(author.place_parking("lot","avenue_east",access,[a,b,b+out,a+out]),
		"Plot real parking pad at the curb: "+author.message)
	if _fail>0:
		_finish()
		return
	var snapshot: Dictionary=author.cooked
	var rev: String=snapshot.manifest.revision
	_check(Cook.verify_snapshot(snapshot),"Valid complete cooked manifest, chunks and graph hashes")
	_check(snapshot.chunks["-2,-1"].body.borders.east==snapshot.chunks["-1,-1"].body.borders.west,
		"Pavement and paint share one exact millimetre border")
	var turns: Dictionary=snapshot.recipe.junction_turns
	var every_turn_same_grade:=true
	var a_turn_found:=false
	for turn: Dictionary in turns.values():
		var first: Dictionary=snapshot.recipe.lanes[turn.from]
		var second: Dictionary=snapshot.recipe.lanes[turn.to]
		every_turn_same_grade=every_turn_same_grade and first.grade_to==second.grade_from and turn.grade==first.grade_to
		a_turn_found=a_turn_found or first.road.ends_with("/avenue") and second.road.ends_with("/branch")
	_check(every_turn_same_grade and a_turn_found,"Only the explicit T connects lanes, not the coincident upper deck")
	var lot: Dictionary=snapshot.recipe.parking_links.get("road_lab/parking/lot",{})
	_check(lot.lane=="road_lab/road/avenue_east/forward/0" and lot.entry_mm[1]==lot.exit_mm[1]
		and not snapshot.recipe.lanes.has("road_lab/parking/lot"),"Parking has stable lane/driveway access, not a shortcut through the lot")
	author.undo()
	_check(author.cooked.recipe.parking_links.is_empty(),"Undo removes parking geometry and movement together")
	author.redo()
	_check(author.cooked.manifest.revision==rev,"Redo restores same parked pad and exact chunk/graph digest")
	_check(author.save_core(),"Save cooked graph using actual editor-gated Store: "+author.message)
	var reopened:=Session.new(Session.blank("road_lab"),DisposableStore.new("road_lab",base))
	_check(reopened.load_saved() and reopened.cooked.manifest==snapshot.manifest,
		"Independent reload reproduces cooked graph/digests from saved Core source only")
	var candidate: Dictionary=author.graph.duplicate(true)
	candidate.profiles.collector.speed_limit_mph=20
	candidate.profiles.collector.speed_source="authored"
	candidate.profiles.collector.lane_width_m=3.45
	_check(author.apply_graph(candidate),"Reconfigure T approach without replacing identity: "+author.message)
	var next: Dictionary=author.cooked
	var full := Cook.compile(candidate,{"base_sha256":base})
	_check(next.manifest==full.manifest and next.chunks==full.chunks and next.recipe==full.recipe
		and "2,-1" in next.reused and not next.changed.is_empty(),
		"Cooked diff matches full rebuild; untouched tile bytes retained")
	_check(next.recipe.lanes.has("road_lab/road/branch/forward/0") and next.recipe.lanes["road_lab/road/branch/forward/0"].speed_mph==20,
		"Stable direction-specific lane ID and explicit speed survive profile edit")
	var bogus: Dictionary=candidate.duplicate(true)
	bogus.parking.lot.access[2]+=5
	_check(not author.apply_graph(bogus) and author.cooked.manifest==next.manifest,
		"Invalid disconnected parking is rejected without disturbing the last road")
	var damaged: Dictionary=next.duplicate(true)
	damaged.chunks["-2,-1"].body.pavement.clear()
	_check(not Cook.verify_snapshot(damaged),"Tampered tile cannot activate")
	var repaired:=Cook.compile(candidate,{"base_sha256":base,"previous":damaged})
	_check(repaired.manifest==next.manifest and "-2,-1" in repaired.changed,"Cached bytes are rechecked and repaired")
	var shuffled := _shuffle_graph(candidate)
	_check(Cook.compile(shuffled,{"base_sha256":base}).manifest==next.manifest,
		"Reordered source tables produce the exact same identities and output")
	for item: Dictionary in snapshot.chunks.values():
		add_child(View.create(item.body))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hits:=0
	for point: Vector3 in [Vector3(-256.4,4,-71.3),Vector3(-256.1,4,-72),Vector3(-256,4,-72.4),
			Vector3(-255.96,4,-72),Vector3(-255.6,4,-74),Vector3(-143,4,-77),Vector3(-145,4,-96),access+Vector3(0,0,3)]:
		var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.45,point-Vector3.UP*.45,1)
		var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
		hits+=int(not hit.is_empty() and hit.collider.is_in_group("authored_road_surface")
			and absf(hit.position.y-point.y)<.005)
	_check(hits==8,"Compiled render/collider includes %s/8 seam, T and parking contacts" % hits)
	_verify_rochester()
	_finish()


func _verify_rochester() -> void:
	var packed:=FileAccess.get_file_as_bytes(GIS)
	var source: Dictionary=JSON.parse_string(packed.decompress_dynamic(15*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var rows: Array=source.roads["-1,-2"]
	# Coordinate/elevation provenance from the shipped grid; West Main's
	# deeper full production readback already has its own menu fixture.
	var grade := func(p: Vector2, _tier: float, _name: String) -> float:
		var x:=clampi(roundi((p.x+9216.0)/16),0,1152)
		var z:=clampi(roundi((p.y+6144.0)/16),0,768)
		var grid:=Marshalls.base64_to_raw(source.heights)
		return float(grid.decode_u16((z*1153+x)*2))*0.05
	var patch:=Patch.prepare(rows,grade)
	if not _check(patch.get("cuts",{}).size()==4,"Read the four actual West Main source rows"):
		return
	var hash:=FileAccess.get_sha256(GIS)
	var store:=DisposableStore.new("fq_rochester",hash)
	var graph: Dictionary=patch.authoring_seed
	var sample := func(id: String,p: Vector2) -> float: return grade.call(p,0.0,Patch.ARMS[id])
	var author:=Session.new(graph,store,sample)
	var edit: Dictionary=graph.duplicate(true)
	edit.profiles.matching_legacy.lane_width_m=3.65
	edit.profiles.matching_legacy.markings="lane_and_edge_lines"
	_check(Patch.accepts_profile_edit(graph,Codec.encode("fq_rochester",hash,edit).graph) and author.apply_graph(edit) and author.save_core(),
		"West Main real binding previews and saves through the same cook/session: "+author.message)
	var loaded:=Session.new(graph,store,sample)
	var bound:=Patch.prepare(rows.duplicate(true),grade,store.load_core())
	_check(loaded.load_saved() and loaded.cooked.manifest==author.cooked.manifest and Cook.verify_snapshot(loaded.cooked)
		and bound.applied_revision==loaded.revision,
		"West Main Core reload agrees with the existing production adapter under the same surveyed sampler")


func _shuffle_graph(candidate: Dictionary) -> Dictionary:
	var out:=candidate.duplicate(true)
	for field: String in ["nodes","segments","profiles","parking"]:
		var ids: Array=out[field].keys()
		ids.reverse()
		var reordered: Dictionary={}
		for id: String in ids:
			reordered[id]=out[field][id]
		out[field]=reordered
	return out


func _check(value: bool, label: String) -> bool:
	if value:
		_pass+=1
		print("FQ_WORLD_ROAD PASS ",label)
	else:
		_fail+=1
		push_error("FQ_WORLD_ROAD FAIL "+label)
	return value


func _finish() -> void:
	print("FQ_WORLD_ROAD SUMMARY %s passed %s failed" % [_pass,_fail])
	get_tree().quit(int(_fail>0))
