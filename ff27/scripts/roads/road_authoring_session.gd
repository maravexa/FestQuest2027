## Shared, detached road editor transaction; no live map mutation. Build Mode
## can paint controls on top of it without granting mods filesystem access.
extends RefCounted

const Cook := preload("res://ff27/scripts/roads/world_road_cook.gd")
const Store := preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const Presets := preload("res://ff27/scripts/roads/road_graph_presets.gd")
const History := preload("res://ff27/scripts/build_undo_history.gd")
const Codec := preload("res://ff27/scripts/roads/road_graph_document.gd")
const SNAP_M := 3.0

var graph: Dictionary
var cooked: Dictionary
var store: RefCounted
var revision := ""
var message := ""
var _history: BuildUndoHistory
var _sample_height: Callable


static func blank(map_id: String) -> Dictionary:
	return {"format":1,"map_id":map_id,"nodes":{},"segments":{},"profiles":Presets.profiles(),"parking":{}}


func _init(source: Dictionary, source_store: RefCounted, sample_height: Callable = Callable()) -> void:
	store=source_store
	_sample_height=sample_height
	graph=source.duplicate(true)
	_history=History.new(_apply_history,func(_entry: Dictionary) -> void: pass)
	cooked=_cook(graph,{})
	message=str(cooked.get("error",""))


func load_saved() -> bool:
	var saved: Dictionary=store.load_core()
	if not saved.ok:
		return _fail(saved.message)
	if not saved.found:
		return _fail("No Core road document yet.")
	var next := _cook(saved.graph,{})
	if not next.ok:
		return _fail(next.error)
	graph=saved.graph
	cooked=next
	revision=saved.revision
	_history.clear()
	message=""
	return true


func save_core() -> bool:
	# Save only a fully cooked and verified draft. Official import compatibility
	# (e.g. West Main's four frozen ports) remains the map binding's separate gate.
	if not Cook.verify_snapshot(cooked):
		return _fail("Road draft has not compiled or has been altered.")
	var next := _cook(graph,cooked)
	if not next.ok or next.manifest.revision!=cooked.manifest.revision:
		return _fail("Road draft changed after preview; apply it before saving.")
	var saved: Dictionary=store.save_core(graph,revision)
	if not saved.ok:
		return _fail(saved.message)
	revision=saved.revision
	message=""
	return true


func apply_graph(candidate: Dictionary) -> bool:
	var next := _cook(candidate,cooked)
	if not next.ok:
		return _fail(next.error)
	if cooked.get("manifest",{}).get("revision")==next.manifest.revision:
		message=""
		return true
	var prior:=graph.duplicate(true)
	graph=candidate.duplicate(true)
	cooked=next
	_history.push({"before":prior,"after":graph.duplicate(true)})
	message=""
	return true


## Draw a new segment between explicitly picked nodes. The supplied node can
## be new, or resolve within three metres of the same-grade named endpoint.
## A bridge with coincident XY cannot accidentally become a T.
func draw(id: String, profile: String, a: String, a_pos: Vector3, b: String, b_pos: Vector3,
		controls: Array[Vector3], grade: int = 0) -> bool:
	var candidate:=graph.duplicate(true)
	if candidate.segments.has(id) or not candidate.profiles.has(profile) or a==b \
			or not _pick_node(candidate,a,a_pos,grade) or not _pick_node(candidate,b,b_pos,grade):
		return _fail("Choose distinct road endpoints, a free segment ID and a compatible road profile.")
	candidate.segments[id]={"from":a,"to":b,"profile":profile,"points":_plain_controls(controls)}
	return apply_graph(candidate)


## Connect a T in one undo step. Preserve the original segment ID from its
## first endpoint. The new span is caller-named, never an array-index ID.
func snap_t(source: String, split_id: String, node_id: String, at: Vector3, branch_id: String,
		far_node: String, far_pos: Vector3, branch_profile: String, grade: int = 0) -> bool:
	var candidate:=graph.duplicate(true)
	if not candidate.segments.has(source) or candidate.segments.has(split_id) \
			or candidate.segments.has(branch_id) or split_id==branch_id or candidate.nodes.has(node_id) \
			or node_id==far_node or not candidate.profiles.has(branch_profile):
		return _fail("That T junction collides with an existing road or node identity.")
	var segment: Dictionary=candidate.segments[source]
	var first: Dictionary=candidate.nodes[segment.from]
	var last: Dictionary=candidate.nodes[segment.to]
	if int(first.grade)!=grade or int(last.grade)!=grade:
		return _fail("The selected road is on another grade.")
	var points: Array=[first.position]
	points.append_array(segment.get("points",[]))
	points.append(last.position)
	var best := INF
	var axis := 0
	var snap := Vector3.ZERO
	for i: int in range(1,points.size()):
		var a:=_vec(points[i-1])
		var b:=_vec(points[i])
		var pos:=Geometry3D.get_closest_point_to_segment(at,a,b)
		var dist:=pos.distance_squared_to(at)
		if dist<best:
			best=dist
			snap=pos
			axis=i
	if best>SNAP_M*SNAP_M or axis==0 or snap.distance_to(_vec(points[axis-1]))<0.30 \
			or snap.distance_to(_vec(points[axis]))<0.30 or not _pick_node(candidate,far_node,far_pos,grade):
		return _fail("Place the T within 3 m of a road and away from its control points.")
	# Refuse a detached parking link rather than relocating its identity or
	# changing the legal lane silently. Move/remove its anchor before a split.
	for lot: Dictionary in candidate.get("parking",{}).values():
		if lot.segment==source:
			return _fail("Move this road's parking access before splitting it.")
	candidate.nodes[node_id]={"position":_plain(snap),"grade":grade}
	candidate.segments[split_id]={"from":node_id,"to":segment.to,"profile":segment.profile,
		"points":points.slice(axis,points.size()-1)}
	segment.to=node_id
	segment.points=points.slice(1,axis)
	candidate.segments[branch_id]={"from":node_id,"to":far_node,"profile":branch_profile}
	return apply_graph(candidate)


func place_parking(id: String, road: String, access: Vector3, corners: Array[Vector3]) -> bool:
	var candidate:=graph.duplicate(true)
	var parking: Dictionary=candidate.get_or_add("parking",{})
	parking[id]={"segment":road,"access":_plain(access),"polygon":_plain_controls(corners)}
	return apply_graph(candidate)


func undo() -> void:
	_history.undo()


func redo() -> void:
	_history.redo()


func _apply_history(entry: Dictionary, reversing: bool) -> bool:
	var candidate: Dictionary=entry.before if reversing else entry.after
	var next:=_cook(candidate,cooked)
	if not next.ok:
		return _fail(next.error)
	graph=candidate.duplicate(true)
	cooked=next
	message=""
	return true


func _cook(candidate: Dictionary, previous: Dictionary) -> Dictionary:
	return Cook.compile(candidate, {"base_sha256":store.base_sha256(),"previous":previous,"sample_port_height":_sample_height})


static func _pick_node(candidate: Dictionary, id: String, p: Vector3, grade: int) -> bool:
	if not p.is_finite():
		return false
	var old: Dictionary=candidate.nodes.get(id,{})
	if not old.is_empty():
		return int(old.grade)==grade and _vec(old.position).distance_to(p)<=SNAP_M
	candidate.nodes[id]={"position":_plain(p),"grade":grade}
	return true


static func _plain_controls(values: Array[Vector3]) -> Array:
	return values.map(func(p: Vector3)->Array: return _plain(p))


static func _plain(p: Vector3) -> Array:
	return [p.x,p.y,p.z]


static func _vec(p: Array) -> Vector3:
	return Vector3(p[0],p[1],p[2])


func _fail(why: String) -> bool:
	message=why
	return false
