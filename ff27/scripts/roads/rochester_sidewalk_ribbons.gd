## Optional city-core footways, assembled on the actual crowned mesh edge samples.
## One walk and curb draw per tile, not one object per slab, joint, or source row.
extends RefCounted
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Corners = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const WALK_WIDTH := 1.85
const CURB_RISE := 0.145
const END_SETBACK := 1.1


static func bake(runs: Array, origin: Vector2, patches: Array = [], banks: SurfaceTool = null, sampler: RefCounted = null, tick: Callable = Callable()) -> Dictionary:
	var walk := SurfaceTool.new()
	var curb := SurfaceTool.new()
	var cap := 0
	var walk_paths: Array = []
	walk.begin(Mesh.PRIMITIVE_TRIANGLES)
	curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offset := Vector3(origin.x,0,origin.y)
	for run: Dictionary in runs:
		if tick.is_valid():
			await tick.call()
		var sections: Array = run.sections
		if run.get("west_main",false) or sections.size() < 2 or not Kit.eligible_walk(run.row):
			continue
		var start: float = sections[0].station
		var finish: float = sections[-1].station
		var length := absf(finish-start)
		# Compute each clearance only once per road end/side, not per tessellated segment.
		var clearance := {1:Vector2(_setback(run,sections[0],true,1),_setback(run,sections[-1],false,1)),
			-1:Vector2(_setback(run,sections[0],true,-1),_setback(run,sections[-1],false,-1))}
		var paths := {1:PackedVector3Array(),-1:PackedVector3Array()}
		for i in range(1, sections.size()):
			var a: Dictionary = sections[i-1]
			var b: Dictionary = sections[i]
			var da := absf(float(a.station)-start)
			var db := absf(float(b.station)-start)
			if db-da < 0.001:
				continue
			for side: int in [1,-1]:
				var ends: Vector2 = clearance[side]
				var inset_a := ends.x
				var inset_b := ends.y
				if length-inset_a-inset_b < 0.30:
					continue
				var lo := clampf((inset_a-da)/(db-da),0.0,1.0)
				var hi := clampf((length-inset_b-da)/(db-da),0.0,1.0)
				if hi-lo < 0.001:
					continue
				var q0 := _section(a,b,lo,side,offset)
				var q1 := _section(a,b,hi,side,offset)
				var path: PackedVector3Array=paths[side]
				var center_a:=q0[1].lerp(q0[2],0.48)+offset
				var center_b:=q1[1].lerp(q1[2],0.48)+offset
				if path.is_empty():
					path.append(center_a)
				path.append(center_b)
				paths[side]=path
				var av := lerpf(float(a.station),float(b.station),lo)
				var bv := lerpf(float(a.station),float(b.station),hi)
				_quad(walk,q0[1],q0[2],q1[2],q1[1],av,bv,0.0,1.85,Vector3.UP)
				_quad(curb,q0[0],q0[1],q1[1],q1[0],av,bv,0.0,Corners.BEVEL_M,Vector3.UP)
				if banks!=null and sampler!=null:
					var a_out:=Vector2(q0[2].x-q0[1].x,q0[2].z-q0[1].z)
					var b_out:=Vector2(q1[2].x-q1[1].x,q1[2].z-q1[1].z)
					sampler.emit(banks,sampler.apron(q0[2]+offset,a_out),sampler.apron(q1[2]+offset,b_out),offset)
				cap += 1
		for side: int in [1,-1]:
			var path: PackedVector3Array=paths[side]
			if path.size()>=2 and path[0].distance_to(path[-1])>=10.0:
				walk_paths.append(path)
	if tick.is_valid():
		for patch: Dictionary in patches:
			await tick.call()
			cap += Corners.emit(walk,curb,[patch],origin,banks,sampler)
		await tick.call()
	else:
		cap += Corners.emit(walk,curb,patches,origin,banks,sampler)
	if cap == 0:
		return {}
	walk.index()
	if tick.is_valid():
		await tick.call()
	curb.index()
	return {"walk":walk.commit(),"curb":curb.commit(),"strips":cap,"walk_paths":walk_paths}


static func _setback(run: Dictionary, section: Dictionary, start: bool, side: int) -> float:
	if run.get("corner_a" if start else "corner_b", {}).get(side,false) or not run.get("opening_a" if start else "opening_b", false):
		return 0.0
	var row: Array = run.row
	var ix := 0 if start else 2
	var endpoint := Vector2(row[ix],row[ix+1])
	var port: Vector3 = (section.left + section.right) * 0.5
	var already_trimmed := Vector2(port.x,port.z).distance_to(endpoint)
	# Cut arm: leave the apron clear. Untrimmed (e.g. ambiguous acute fork):
	# stop before the neighboring pavement instead of projecting a curb into traffic.
	return maxf(END_SETBACK, float(section.width)+WALK_WIDTH+1.3-already_trimmed)


static func _section(a: Dictionary,b: Dictionary,t: float,side: int,shift: Vector3) -> Array[Vector3]:
	var plus: Vector3 = a.left.lerp(b.left,t)
	var minus: Vector3 = a.right.lerp(b.right,t)
	var edge := plus if side==1 else minus
	var other := minus if side==1 else plus
	var outward := edge-other
	outward.y = 0.0
	# Retain the miter length in a joined edge pair instead of normalizing it:
	# a bend's outside shoulder then meets its neighboring strip along one exact segment.
	var half := maxf(0.1,lerpf(float(a.width),float(b.width),t))
	outward *= 0.5/half
	var inner := edge-shift+Vector3.UP*CURB_RISE
	return [edge-shift,inner+outward*Corners.BEVEL_M,inner+outward*WALK_WIDTH+Vector3.UP*0.012]


static func _quad(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,
		s0: float,s1: float,w0: float,w1: float,normal: Vector3) -> void:
	var points := [a,b,c,d]
	var uv := [Vector2(w0,s0),Vector2(w1,s0),Vector2(w1,s1),Vector2(w0,s1)]
	var n := (b-a).cross(d-a).normalized()
	if n.dot(normal) < 0.0:
		n = -n
	var winding := [0,2,1,0,3,2] if (b-a).cross(d-a).dot(normal)>0.0 else [0,1,2,0,2,3]
	for i: int in winding:
		tool.set_normal(n)
		tool.set_uv(uv[i])
		tool.add_vertex(points[i])


## Choose one frame per TRIANGLE (including corner fans), not independently per vertex:
## interpolating unrelated frames diagonally across a corner stretches a single slab.
static func approach_for(arms: Array, here: Vector3) -> Dictionary:
	var point := Vector2(here.x,here.z)
	var best := INF
	var selected := {}
	for arm: Dictionary in arms:
		var delta: Vector2 = point-arm.point
		var longitudinal: float = arm.dir.dot(delta)
		var lateral: float = absf(arm.right.dot(delta))
		var error := absf(lateral-float(arm.get("half_width",4.2))-0.95) + 2.0*(maxf(-longitudinal,0.0)+maxf(longitudinal-float(arm.length),0.0))
		if error < best:
			best = error
			selected = arm
	return selected


static func local_uv(arm: Dictionary,p: Vector3) -> Vector2:
	var d := Vector2(p.x,p.z) - (arm.point as Vector2)
	return Vector2(d.dot(arm.right),d.dot(arm.dir))
