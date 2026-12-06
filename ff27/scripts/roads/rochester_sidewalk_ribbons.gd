## Optional city-core footways, assembled on the actual crowned mesh edge samples.
## One walk and curb draw per tile, not one object per slab, joint, or source row.
extends RefCounted
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Corners = preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const Space := preload("res://ff27/scripts/roads/rochester_footway_space.gd")
const BankClip := preload("res://ff27/scripts/roads/rochester_footway_bank_clip.gd")
const Axes := preload("res://ff27/scripts/roads/rochester_short_footway_axes.gd")
const Ramps := preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const WALK_WIDTH := 1.85
const CURB_RISE := 0.145
const END_SETBACK := 1.1
const CLOSED_WALK_TAPER_M := 1.3


static func bake(runs: Array, origin: Vector2, patches: Array = [], banks: SurfaceTool = null, sampler: RefCounted = null, tick: Callable = Callable(), curb_crossings: Dictionary = {}, roads:Dictionary = {}, audit: Variant = null) -> Dictionary:
	var walk := SurfaceTool.new()
	var curb := SurfaceTool.new()
	var tactile:=SurfaceTool.new()
	var tactile_count:=0
	var bank_only:=false
	var cap := 0
	var walk_paths: Array = []
	var frontage_paths: Array = []
	walk.begin(Mesh.PRIMITIVE_TRIANGLES)
	curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	tactile.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offset := Vector3(origin.x,0,origin.y)
	var halo:=Space.neighborhood(roads,origin)
	var corner_plans: Dictionary = {}
	var masks: Array[Dictionary] = []
	for patch: Dictionary in patches:
		if tick.is_valid():
			await tick.call()
		var plan := Corners.plan(patch,roads)
		corner_plans[patch]=plan
		if banks!=null and sampler!=null:
			for stations: Array[Dictionary] in plan:
				if stations[0].triangulated:
					masks.append(Corners.corner_mask(stations))
	for run: Dictionary in runs:
		if tick.is_valid():
			await tick.call()
		var sections: Array = run.sections
		if run.get("west_main",false) or sections.size() < 2 or not Kit.eligible_walk(run.row):
			continue
		# Use the plan's exact approach length (centreline arclength, not UV stations).
		var station := PackedFloat32Array([0.0])
		for i in range(1,sections.size()):
			var delta:Vector3=_mid(sections[i])-_mid(sections[i-1])
			station.append(station[-1]+Vector2(delta.x,delta.z).length())
		var length:=float(station[-1])
		var peers:=Space.peers(run.row,halo)
		var crossing:Dictionary=curb_crossings.get(run.row,{})
		var audited_ports: Dictionary
		if audit is Dictionary:
			audited_ports = audit.get_or_add(run.row,{"ends":{},"rejected_slices":0,"length":length})
		# Positive source UV is the left mesh edge in _section, no matter
		# which endpoint the crosswalk is measured from. Reuse each edge's
		# compiled station instead of averaging potentially skewed paint.
		var ramp_ranges:Dictionary={1:_ramp_ranges(crossing,length,1),-1:_ramp_ranges(crossing,length,-1)}
		var clearance := {1:Vector2(_setback(run,sections[0],true,1,crossing),_setback(run,sections[-1],false,1,crossing)),
			-1:Vector2(_setback(run,sections[0],true,-1,crossing),_setback(run,sections[-1],false,-1,crossing))}
		if audit is Dictionary:
			audited_ports["clearance"] = {1:[clearance[1].x,clearance[1].y],-1:[clearance[-1].x,clearance[-1].y]}
		var short_axes:Dictionary=run.get("short_axes",{})
		var paths := {1:PackedVector3Array(),-1:PackedVector3Array()}
		var bank_segments:Array=run.get("banks",[])
		for i in range(1, sections.size()):
			var a: Dictionary = sections[i-1]
			var b: Dictionary = sections[i]
			var da:float=station[i-1]
			var db:float=station[i]
			if db-da < 0.001:
				continue
			var banked:=banks!=null and sampler!=null and (bank_segments.is_empty() or bool(bank_segments[i-1]))
			for side: int in [1,-1]:
				var ranges:Array[Vector2]=ramp_ranges[side]
				var ends: Vector2 = clearance[side]
				var inset_a := ends.x
				var inset_b := ends.y
				var lo:=maxf(da,inset_a)
				var hi:=minf(db,length-inset_b)
				# Native GIS puts real sidewalks on source chords shorter than
				# 30 cm. Keep the minimum for a tapered junction remainder,
				# not for a through strip that has no opening setback.
				if hi-lo<0.001 or (inset_a+inset_b>0.0 and length-inset_a-inset_b<0.30):
					if banked:
						_bank(banks,sampler,a,b,0.0,1.0,side,offset,peers,masks)
						bank_only=true
					continue
				var cuts:Array[float]=[lo,hi]
				var reach:=taper_length(length,inset_a,inset_b)
				if inset_a>0.0:
					var taper_end:=inset_a+reach
					if taper_end>lo and taper_end<hi:
						cuts.append(taper_end)
				if inset_b>0.0:
					var taper_start:=length-inset_b-reach
					if taper_start>lo and taper_start<hi:
						cuts.append(taper_start)
				for ramp:Vector2 in ranges:
					for pos:float in Ramps.split(lo,hi,ramp):
						if not cuts.has(pos):
							cuts.append(pos)
				if not short_axes.is_empty() and not short_axes.get("short",false):
					var fade:=minf(Axes.FEATHER_M,length*.45)
					for next_cut:float in [fade,length-fade]:
						if next_cut>lo and next_cut<hi and not cuts.has(next_cut):
							cuts.append(next_cut)
				cuts.sort()
				if banked and lo>da+0.001:
					_bank(banks,sampler,a,b,0.0,(lo-da)/(db-da),side,offset,peers,masks)
				if banked and hi<db-0.001:
					_bank(banks,sampler,a,b,(hi-da)/(db-da),1.0,side,offset,peers,masks)
				for k in range(1,cuts.size()):
					var sa:=cuts[k-1]
					var sb:=cuts[k]
					if sb-sa<0.001:
						continue
					var lip_a:=CURB_RISE
					var lip_b:=CURB_RISE
					var pad_start:float=INF
					for ramp:Vector2 in ranges:
						lip_a=minf(lip_a,Ramps.lip_at(sa,ramp,CURB_RISE))
						lip_b=minf(lip_b,Ramps.lip_at(sb,ramp,CURB_RISE))
						if Ramps.on_plateau((sa+sb)*.5,ramp):
							pad_start=ramp.x
					# Junction corners own the exact full-height mouth cross-section.
					# Ramp blend must converge back to it, including across tile ownership.
					lip_a=lerpf(CURB_RISE,lip_a,smoothstep(0.0,.55,minf(sa,length-sa)))
					lip_b=lerpf(CURB_RISE,lip_b,smoothstep(0.0,.55,minf(sb,length-sb)))
					var ta:float=(sa-da)/(db-da)
					var tb:float=(sb-da)/(db-da)
					var taper_a:=_taper(sa,length,inset_a,inset_b,reach)
					var taper_b:=_taper(sb,length,inset_a,inset_b,reach)
					var axis_a:=_curb_axis(short_axes,a,b,ta,side,sa,length) if not short_axes.is_empty() else Vector2.ZERO
					var axis_b:=_curb_axis(short_axes,a,b,tb,side,sb,length) if not short_axes.is_empty() else Vector2.ZERO
					var q0:=_section(a,b,ta,side,offset,lip_a,taper_a,axis_a)
					var q1:=_section(a,b,tb,side,offset,lip_b,taper_b,axis_b)
					var out_a:=_out(a,b,ta,side) if axis_a.is_zero_approx() else axis_a*2.0*float(a.width)
					var out_b:=_out(a,b,tb,side) if axis_b.is_zero_approx() else axis_b*2.0*float(b.width)
					var room_a:=Space.budget(Vector2(q0[0].x+origin.x,q0[0].z+origin.y),out_a,peers)
					var room_b:=Space.budget(Vector2(q1[0].x+origin.x,q1[0].z+origin.y),out_b,peers)
					# Junction handoff shares an exact absolute mouth budget with its
					# owning curved corner, even when the patch lives on another tile.
					if sa<=0.001 and run.get("corner_a",{}).get(side,false):
						room_a=Corners.mouth_room(run.row,q0[0]+offset,out_a,roads)
					if length-sb<=0.001 and run.get("corner_b",{}).get(side,false):
						room_b=Corners.mouth_room(run.row,q1[0]+offset,out_b,roads)
					q0=Space.fit(q0,room_a)
					q1=Space.fit(q1,room_b)
					var path:PackedVector3Array=paths[side]
					# A tight source bend or short approach sometimes folds the offset
					# back through its preceding section. Neither collision nor an NPC
					# route may cross the rejected slice; the pavement remains untouched.
					var curb_diagonal:=_diagonal(q0[0],q0[1],q1[1],q1[0],side)
					var walk_diagonal:=_diagonal(q0[1],q0[2],q1[2],q1[1],side)
					if curb_diagonal<0 or walk_diagonal<0:
						if audit is Dictionary:
							audited_ports.rejected_slices += 1
						_end_path(walk_paths,path,frontage_paths)
						paths[side]=PackedVector3Array()
						continue
					var center_a:=q0[1].lerp(q0[2],0.48)+offset
					var center_b:=q1[1].lerp(q1[2],0.48)+offset
					if minf(_xz_length(q0[2]-q0[1]),_xz_length(q1[2]-q1[1]))>=1.0:
						if path.is_empty():path.append(center_a)
						path.append(center_b)
					elif not path.is_empty():
						_end_path(walk_paths,path,frontage_paths)
						path=PackedVector3Array()
					paths[side]=path
					var av:=lerpf(float(a.station),float(b.station),ta)
					var bv:=lerpf(float(a.station),float(b.station),tb)
					if audit is Dictionary:
						if sa<=.001:
							audited_ports.ends.get_or_add(true,{})[side]=[q0[1]+offset,q0[2]+offset]
						if length-sb<=.001:
							audited_ports.ends.get_or_add(false,{})[side]=[q1[1]+offset,q1[2]+offset]
					_quad(walk,q0[1],q0[2],q1[2],q1[1],av,bv,0.0,WALK_WIDTH,Vector3.UP,walk_diagonal)
					_quad(curb,q0[0],q0[1],q1[1],q1[0],av,bv,0.0,Corners.BEVEL_M,Vector3.UP,curb_diagonal)
					if is_finite(pad_start) and minf(taper_a,taper_b)>.99 and minf(_xz_length(q0[2]-q0[1]),_xz_length(q1[2]-q1[1]))>=Ramps.PAD_DEPTH_M+Ramps.CURB_JOIN_M:
						var p:=Ramps.pad(q0[1],q0[2],q1[1],q1[2])
						_quad(tactile,p[0],p[1],p[2],p[3],sa-pad_start,sb-pad_start,0.0,Ramps.PAD_DEPTH_M,Vector3.UP)
						tactile_count+=1
					if banked:
						BankClip.emit(banks,sampler,Space.apron(sampler,q0[2]+offset,out_a,room_a-_xz_length(q0[2]-q0[0])),
							Space.apron(sampler,q1[2]+offset,out_b,room_b-_xz_length(q1[2]-q1[0])),offset,masks)
					cap+=1
		for side: int in [1,-1]:
			var path: PackedVector3Array=paths[side]
			_end_path(walk_paths,path,frontage_paths)
	if tick.is_valid():
		for patch: Dictionary in patches:
			await tick.call()
			cap += Corners.emit(walk,curb,[patch],origin,banks,sampler,roads,corner_plans,masks)
		await tick.call()
	else:
		cap += Corners.emit(walk,curb,patches,origin,banks,sampler,roads,corner_plans,masks)
	if cap == 0:
		return {"bank_only":true} if bank_only else {}
	walk.index()
	if tick.is_valid():
		await tick.call()
	curb.index()
	var result:Dictionary={"walk":walk.commit(),"curb":curb.commit(),"strips":cap,"walk_paths":walk_paths,"frontage_paths":frontage_paths}
	if tactile_count>0:
		tactile.index()
		result["tactile"]=tactile.commit()
	return result



## Walk-only seam exception for short digitized road chords. The source port
## must have exactly two arms on this road and level, then both physical
## road banks must line up in 3D after the native fit. Real curved corners,
## branches, crossed levels, and crossing setbacks retain their ownership.
static func resolve_fitted_seams(row: Array, sections: Array, topology: RefCounted, sample: Callable, peer_cache: Dictionary = {}) -> Vector2i:
	if topology.ordinary_edge_fit == null or sections.size() < 2:
		return Vector2i.ZERO
	var flags := Vector2i.ZERO
	for at_start: bool in [true, false]:
		var side := 0 if at_start else 1
		var frame: Dictionary = sections[0 if at_start else -1]
		if not frame.get("opening_a" if at_start else "opening_b", false) or frame.get("trimmed_a" if at_start else "trimmed_b", false):
			continue
		var port: Dictionary = topology.port(row, at_start)
		if port.kind != "ambiguous" or port.degree != 2 or port.legs.size() != 2:
			continue
		for leg: Dictionary in port.legs:
			var other: Array = leg.row
			if other == row or str(other[9]) != str(row[9]) or not Kit.eligible_walk(other):
				continue
			var partner_start: bool = leg.start
			var self_grade := float(row[4 if at_start else 5])
			if absf(self_grade - float(other[4 if partner_start else 5])) > .0001:
				continue
			if float(leg.get("length", INF)) > 3.5 and Vector2(row[0], row[1]).distance_to(Vector2(row[2], row[3])) > 3.5:
				continue
			if not peer_cache.has(other):
				peer_cache[other] = sample.call(other, {}, false)
			var peer: Array = peer_cache[other]
			if peer.size() < 2:
				continue
			var end: Dictionary = peer[0 if partner_start else -1]
			if end.get("trimmed_a" if partner_start else "trimmed_b", false):
				continue
			var toward: Vector2 = _horizontal(frame.mid).direction_to(_horizontal(sections[1 if at_start else -2].mid))
			var away: Vector2 = _horizontal(end.mid).direction_to(_horizontal(peer[1 if partner_start else -2].mid))
			if toward.dot(away) >= -.22:
				continue
			var rim: Array = [frame.left, frame.right]
			var mate: Array = [end.right, end.left] if at_start == partner_start else [end.left, end.right]
			if _fitted_weld(rim, mate):
				flags[side] = 1
	return flags


static func _horizontal(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _fitted_weld(a: Array, b: Array) -> bool:
	for i in 2:
		if _horizontal(a[i]).distance_to(_horizontal(b[i])) > .004 or absf(float(a[i].y) - float(b[i].y)) > .03:
			return false
	return true


static func _xz_length(v:Vector3)->float:
	return Vector2(v.x,v.z).length()


static func _end_path(out:Array,p:PackedVector3Array,frontage:Array)->void:
	if p.size()<2:
		return
	var span:=p[0].distance_to(p[-1])
	if span>=0.75:
		frontage.append(p)
	if span>=10.0:
		out.append(p)


static func _ramp_ranges(crossing:Dictionary,length:float,side:int)->Array[Vector2]:
	var ranges:Array[Vector2]=[]
	if crossing.has(true):
		var centers:Vector2=crossing[true]
		ranges.append(Ramps.range_at(centers.y if side==1 else centers.x))
	if crossing.has(false):
		var centers:Vector2=crossing[false]
		ranges.append(Ramps.range_at(length-(centers.y if side==1 else centers.x)))
	return ranges


static func _setback(run: Dictionary, section: Dictionary, start: bool, side: int, crossing: Dictionary = {}) -> float:
	if run.get("corner_a" if start else "corner_b", {}).get(side,false) or not run.get("opening_a" if start else "opening_b", false):
		return 0.0
	var at := "a" if start else "b"
	if run.get("ordinary_curb_through_" + at, false) and not crossing.has(start):
		return 0.0
	var row: Array = run.row
	var ix := 0 if start else 2
	var endpoint := Vector2(row[ix],row[ix+1])
	var port: Vector3 = (section.left + section.right) * 0.5
	var already_trimmed := Vector2(port.x,port.z).distance_to(endpoint)
	# Cut arm: leave the apron clear. Untrimmed (e.g. ambiguous acute fork):
	# stop before the neighboring pavement instead of projecting a curb into traffic.
	return maxf(END_SETBACK, float(section.width)+WALK_WIDTH+1.3-already_trimmed)


static func taper_length(length:float,inset_a:float,inset_b:float)->float:
	# If only one end owns a keepout, use at most the usable approach
	# length. The other end must meet the adjoining section at full
	# width even on a short GIS chord. Do not move either setback.
	return minf(CLOSED_WALK_TAPER_M,maxf(.001,length-inset_a-inset_b)) \
		if inset_a<=0.0 or inset_b<=0.0 else CLOSED_WALK_TAPER_M


static func _taper(station:float,length:float,inset_a:float,inset_b:float,limit:float=-1.0)->float:
	var reach:=taper_length(length,inset_a,inset_b) if limit<0.0 else limit
	var a:=smoothstep(0.0,reach,station-inset_a) if inset_a>0.0 else 1.0
	var b:=smoothstep(0.0,reach,length-inset_b-station) if inset_b>0.0 else 1.0
	return minf(a,b)


static func _out(a:Dictionary,b:Dictionary,t:float,side:int)->Vector2:
	var across:Vector3=(((a.left as Vector3).lerp(b.left,t)-(a.right as Vector3).lerp(b.right,t)))*side
	return Vector2(across.x,across.z)


static func _mid(frame:Dictionary)->Vector3:
	return (frame.left+frame.right)*.5


static func _bank(banks:SurfaceTool,sampler:RefCounted,a:Dictionary,b:Dictionary,lo:float,hi:float,side:int,shift:Vector3,peers:Array,masks:Array[Dictionary])->void:
	var near:Vector3=(a.left as Vector3).lerp(b.left,lo) if side==1 else (a.right as Vector3).lerp(b.right,lo)
	var far:Vector3=(a.left as Vector3).lerp(b.left,hi) if side==1 else (a.right as Vector3).lerp(b.right,hi)
	var da:=_out(a,b,lo,side);var db:=_out(a,b,hi,side)
	var ra:=Space.budget(Vector2(near.x,near.z),da,peers);var rb:=Space.budget(Vector2(far.x,far.z),db,peers)
	BankClip.emit(banks,sampler,Space.apron(sampler,near,da,ra),Space.apron(sampler,far,db,rb),shift,masks)


static func _curb_axis(axes:Dictionary,a:Dictionary,b:Dictionary,t:float,side:int,s:float,length:float)->Vector2:
	if axes.get("short",false):
		return axes.start[side]
	var fade:=minf(Axes.FEATHER_M,length*.45)
	var first:float=1.0-smoothstep(0.0,fade,s) if axes.has("start") else 0.0
	var last:float=1.0-smoothstep(0.0,fade,length-s) if axes.has("end") else 0.0
	if first+last<=.00001:
		return Vector2.ZERO
	var natural:=_out(a,b,t,side)*.5/maxf(.1,lerpf(float(a.width),float(b.width),t))
	return natural.lerp(axes.start[side],first) if first>0.0 else natural.lerp(axes.end[side],last)


static func _section(a: Dictionary,b: Dictionary,t: float,side: int,shift: Vector3,lip:float=CURB_RISE,taper:float=1.0,axis:Vector2=Vector2.ZERO) -> Array[Vector3]:
	var plus: Vector3 = a.left.lerp(b.left,t)
	var minus: Vector3 = a.right.lerp(b.right,t)
	var edge := plus if side==1 else minus
	var other := minus if side==1 else plus
	var outward := edge-other
	outward.y = 0.0
	# Retain the miter length in a joined edge pair instead of normalizing it:
	# a bend's outside shoulder then meets its neighboring strip along one exact segment.
	var half := maxf(0.1,lerpf(float(a.width),float(b.width),t))
	outward = outward*0.5/half*taper if axis.is_zero_approx() else Vector3(axis.x,0.0,axis.y)*taper
	var inner := edge-shift+Vector3.UP*(lip*taper)
	return [edge-shift,inner+outward*Corners.BEVEL_M,inner+outward*WALK_WIDTH+Vector3.UP*(0.012*taper)]


## The two emitted faces must retain the side and clockwise order of the
## underlying road. Zero area is permitted at a taper; _quad drops that face.
static func accepts_section(a:Array[Vector3],b:Array[Vector3],side:int)->bool:
	return _diagonal(a[0],a[1],b[1],b[0],side)>=0 and _diagonal(a[1],a[2],b[2],b[1],side)>=0


static func _ordered(a:Vector3,b:Vector3,c:Vector3,d:Vector3,side:int)->bool:
	var ab:=Vector2(b.x-a.x,b.z-a.z)
	var ac:=Vector2(c.x-a.x,c.z-a.z)
	var ad:=Vector2(d.x-a.x,d.z-a.z)
	return maxf(ab.cross(ac)*side,ac.cross(ad)*side)<=.00001


## A native fit can leave a simple concave strip next to a short chord.
## Try the other diagonal before declaring an offset fold. Bow-ties fail
## both tests. Changing the diagonal cannot move the curb or sidewalk edge.
static func _diagonal(a:Vector3,b:Vector3,c:Vector3,d:Vector3,side:int)->int:
	if _ordered(a,b,c,d,side):
		return 0
	if _ordered(b,c,d,a,side):
		return 1
	return -1


static func _quad(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,
		s0: float,s1: float,w0: float,w1: float,normal: Vector3,diagonal:int=0) -> void:
	var points := [a,b,c,d]
	var uv := [Vector2(w0,s0),Vector2(w1,s0),Vector2(w1,s1),Vector2(w0,s1)]
	# A curb/walk may close to a point at a merge. Never emit the zero-area
	# half as a collider face. Retain the ordinary shared winding.
	for ids:Array in ([[0,1,2],[0,2,3]] if diagonal==0 else [[1,2,3],[1,3,0]]):
		var n:Vector3=(points[ids[1]]-points[ids[0]]).cross(points[ids[2]]-points[ids[0]])
		if absf(n.dot(normal))<0.0000001:continue
		n=n.normalized()
		if n.dot(normal)>0.0:ids.reverse()
		else:n=-n
		for i:int in ids:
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
