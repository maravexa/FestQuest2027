## RIS median classifications bound to already emitted directional cross-sections.
## One locally batched mesh and collision body, under the tile's stream lifetime.
extends RefCounted

const Record = preload("res://ff27/data/rochester/rochester_highway_divider_records.gd")
const LaneRecord = preload("res://ff27/data/rochester/rochester_highway_lane_records.gd")
const Lanes = preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const Geometry = preload("res://ff27/scripts/roads/rochester_highway_divider_mesh.gd")
const TILE := 256.0
const CELL := 32.0
const MAX_PAIR := 48.0
const EPS := 0.000016
const JOIN_CLEARANCE := 7.5
const BASE_BELOW_DECK := Geometry.DECK_SEAT
const TYPES := {2:"unprotected",4:"positive_type_unspecified",6:"semi_rigid",7:"rigid"}

var _finish: ShaderMaterial


static func needs_sections(row: Array) -> bool:
	if Record.LANE_SOURCE_SHA256 != LaneRecord.SOURCE_SHA256 or not Lanes.has(row):
		return false
	for band: Array in row[10][Lanes.TABLE_FIELD]:
		var fact := _fact(row,band)
		if not fact.is_empty() and _owner(row,fact):
			return true
	return false


func mount_tile(root: Node3D, origin: Vector2, sections: Dictionary, roads: Dictionary,
		sample_sections: Callable, tick: Callable = Callable()) -> Dictionary:
	if sections.is_empty():
		return {}
	var start := Time.get_ticks_usec()
	var runs := await plan_tile(origin,sections,roads,sample_sections,tick)
	if not is_instance_valid(root) or runs.is_empty():
		return {}
	if _finish == null:
		_finish = Geometry.material()
	var stats := Geometry.mount(root,origin,runs,_finish)
	stats["compile_us"] = Time.get_ticks_usec()-start
	return stats


static func plan_tile(origin: Vector2, sections: Dictionary, roads: Dictionary,
		sample_sections: Callable, tick: Callable = Callable()) -> Array:
	var candidates := _index(origin,roads,sections)
	var sampled := sections.duplicate()
	var runs: Array = []
	for row: Array in sections:
		if tick.is_valid():
			await tick.call()
		var active: Array=sections[row]
		if active.size()<2:
			continue
		var a: Vector2=Vector2(row[0],row[1])
		var b: Vector2=Vector2(row[2],row[3])
		var distance:=a.distance_to(b)
		var direction:=a.direction_to(b)*(1.0 if row[8]=="FT" else -1.0)
		var knots:=_knots(row,active)
		var first:=float(knots[0])
		var last:=float(knots[-1])
		var previous: Dictionary={}
		var previous_kind:=0
		var accumulating: Dictionary={}
		# Fit endpoints AND midpoint so a ramp mouth or a thin crossing cannot
		# be spanned by interpolating across a disallowed space.
		for i in range(1,knots.size()):
			var t0:float=knots[i-1]
			var t1:float=knots[i]
			var tm:=(t0+t1)*0.5
			var band:=_band_at(row,tm)
			var fact:=_fact(row,band)
			var ready:=not fact.is_empty() and _owner(row,fact)
			if ready and ((active[0].opening_a and (t0-first)*distance<JOIN_CLEARANCE)
					or (active[-1].opening_b and (last-t1)*distance<JOIN_CLEARANCE)):
				ready=false
			var front:Dictionary={}
			var back:Dictionary={}
			if ready:
				front=previous if not previous.is_empty() and previous_kind==int(fact[2]) else _fit(row,t0,fact,direction,active,candidates,sampled,sample_sections)
				back=_fit(row,t1,fact,direction,active,candidates,sampled,sample_sections)
				ready=not front.is_empty() and not back.is_empty() and not _fit(row,tm,fact,direction,active,
					candidates,sampled,sample_sections).is_empty()
			if ready:
				# Preserve exact shared seams; the finish does not change on
				# a tile cut or where RIS changes segment IDs of the same type.
				if accumulating.is_empty() or int(accumulating.kind)!=int(fact[2]):
					accumulating={"row":row,"kind":int(fact[2]),"source":int(band[7]),"course":direction,
						"reported_m":fact[3],"frames":[front],"t0":t0}
					runs.append(accumulating)
				accumulating.frames.append(back)
				accumulating["t1"]=t1
				previous=back
				previous_kind=int(fact[2])
			else:
				previous={}
				accumulating={}
	for run:Dictionary in runs:
		run["start_terminal"]=_terminal(run.row,run.t0,-1,run.kind,candidates)
		run["end_terminal"]=_terminal(run.row,run.t1,1,run.kind,candidates)
	return runs


static func _owner(row: Array, fact: Array) -> bool:
	# The primary census direction owns one physical barrier, never two
	# identical modeled lines. A common-axis northern state route uses its
	# north-running section only, with a conservative heading gate.
	if int(fact[2])==2:
		return false
	if int(fact[1])==1:
		return true
	if int(fact[1])!=0:
		return false
	var heading:=Vector2(row[0],row[1]).direction_to(Vector2(row[2],row[3]))
	return heading.y*(1.0 if row[8]=="FT" else -1.0)<-0.55


static func _fact(row:Array,band:Array) -> Array:
	if band.is_empty():
		return []
	var found: Array=Record.FACTS.get(int(band[7]),[])
	return found if not found.is_empty() and row[7]==found[0] else []


static func _band_at(row: Array,t:float) -> Array:
	return Lanes._band(row[10][Lanes.TABLE_FIELD],clampf(t,0.0,1.0)) if Lanes.has(row) else []


static func _index(origin: Vector2,roads: Dictionary,sections:Dictionary) -> Dictionary:
	var result := {}
	# Owner sections occupy a narrow corridor. Build only buckets a fitted
	# edge can actually query; dense downtown blocks don't all enter cache.
	for row:Array in sections:
		for port:Vector2 in [Vector2(row[0],row[1]),Vector2(row[2],row[3])]:
			if not result.has(_cell(port)):
				result[_cell(port)]=[]
		for frame:Dictionary in sections[row]:
			# Index both center and exact endpoint to cover a sampled curve
			# crossing a cell between the original tessellation points.
			var foot:=_xy(frame.right if row[8]=="FT" else frame.left)
			var lo:=_cell(foot-Vector2.ONE*3.5)
			var hi:=_cell(foot+Vector2.ONE*3.5)
			for ix in range(lo.x,hi.x+1):
				for iz in range(lo.y,hi.y+1):
					var c:=Vector2i(ix,iz)
					if not result.has(c):
						result[c]=[]
	var home:=Vector2i(origin/TILE)
	for x in range(-1,2):
		for z in range(-1,2):
			var key:="%d,%d"%[home.x+x,home.y+z]
			for row:Array in roads.get(key,[]):
				if row.size()<10:
					continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				var step:=b-a
				if step.length_squared()<0.005:
					continue
				var h:=step.normalized()
				var heading:=h*(-1.0 if row[8]=="TF" else 1.0)
				var packed:= [row,a,b,step,1.0/step.length_squared(),heading]
				var padding:=Vector2.ONE*(maxf(MAX_PAIR,float(row[6])+2.0) if Lanes.has(row) else float(row[6])+3.0)
				var lo:=_cell(a.min(b)-padding)
				var hi:=_cell(a.max(b)+padding)
				for ix in range(lo.x,hi.x+1):
					for iz in range(lo.y,hi.y+1):
						var c:=Vector2i(ix,iz)
						if result.has(c):
							result[c].append(packed)
	return result


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))


static func _knots(row:Array,active:Array) -> PackedFloat64Array:
	var knots:=PackedFloat64Array()
	var low:=float(active[0].lane_meta.inventory_station)
	var high:=float(active[-1].lane_meta.inventory_station)
	for sec:Dictionary in active:
		knots.append(float(sec.lane_meta.inventory_station))
	for band:Array in row[10][Lanes.TABLE_FIELD]:
		for t:float in [band[0],band[1]]:
			if t>low+EPS and t<high-EPS:
				knots.append(t)
	knots.sort()
	var result:=PackedFloat64Array()
	for knot:float in knots:
		if result.is_empty() or knot-result[-1]>EPS:
			result.append(knot)
	return result


static func _frame(sections:Array,row:Array,t:float) -> Dictionary:
	if sections.size()<2:
		return {}
	var inventory:=Lanes.has(row)
	var a:=Vector2(row[0],row[1])
	var b:=Vector2(row[2],row[3])
	if not inventory:
		var f:=_frame_non_inventory(sections,a,b,t)
		if not f.is_empty():
			f["inside"]=f.right if row[8]=="FT" else f.left
		return f
	var lo:=0
	var hi:=sections.size()-1
	while hi-lo>1:
		var mid:=int((lo+hi)/2.0)
		if float(sections[mid].lane_meta.inventory_station)>t:
			hi=mid
		else:
			lo=mid
	var l:Dictionary=sections[lo]
	var r:Dictionary=sections[hi]
	var left:=float(l.lane_meta.inventory_station)
	var right:=float(r.lane_meta.inventory_station)
	if t<left-0.002 or t>right+0.002:
		return {} # actual road cuts never silently extend through a clip
	var f:=clampf((t-left)/maxf(0.000001,right-left),0.0,1.0)
	var edge: String="right" if row[8]=="FT" else "left"
	var inside:=Vector3(l[edge]).lerp(r[edge],f)
	var middle:=Vector3(l.mid).lerp(r.mid,f)
	var shoulder:=_shoulder(l,row)*(1.0-f)+_shoulder(r,row)*f
	return {"inside":inside,"mid":middle,"shoulder":shoulder,"station":lerpf(l.station,r.station,f),
		"left":Vector3(l.left).lerp(r.left,f),"right":Vector3(l.right).lerp(r.right,f)}


static func _shoulder(sec:Dictionary,row:Array) -> float:
	var m:Dictionary=sec.lane_meta
	var signed:=1.0 if row[8]=="FT" else -1.0
	return float(m.neg_m if signed>0 else m.pos_m)-float(m.paint_span)+float(m.paint_shift)*signed


static func _frame_non_inventory(sections:Array,a:Vector2,b:Vector2,t:float)->Dictionary:
	var d:=b-a
	var p:=a+d*t
	var closest:Dictionary={}
	var best:=INF
	for i in range(1,sections.size()):
		var l:Dictionary=sections[i-1]
		var r:Dictionary=sections[i]
		var m:=_xy(l.mid)
		var n:=_xy(r.mid)
		if m.distance_squared_to(n)<0.000001:
			continue
		var q:=Geometry2D.get_closest_point_to_segment(p,m,n)
		var error:=p.distance_squared_to(q)
		if error<best:
			best=error
			var f:=clampf((q-m).dot(n-m)/m.distance_squared_to(n),0.0,1.0)
			closest={"mid":Vector3(l.mid).lerp(r.mid,f),"left":Vector3(l.left).lerp(r.left,f),"right":Vector3(l.right).lerp(r.right,f)}
	return closest if best<9.0 else {}


static func _fit(row:Array,t:float,fact:Array,direction:Vector2,active:Array,candidates:Dictionary,
		samples:Dictionary,sample_sections:Callable)->Dictionary:
	var f:=_frame(active,row,t)
	if f.is_empty():
		return {}
	var inside:Vector3=f.inside
	var middle:Vector3=f.mid
	var outward:=(_xy(inside)-_xy(middle)).normalized()
	var p:=_xy(inside)
	var side_offset:=0.025 if int(fact[2])==6 else 0.0
	var axis:=p+outward*side_offset
	# The inner shoulder also protects the yellow edge stripe from the
	# wider base; do not use another lane's reported width to "make room".
	var kind:=int(fact[2])
	var half:=Geometry.half_width(kind)
	var profile_scale:=1.0
	if kind==4:
		var fit_half:=clampf(float(f.shoulder)-0.12,Geometry.GENERIC_NARROW_HALF_M,half)
		profile_scale=fit_half/half
		half=fit_half
	if float(f.shoulder)<half+0.12-0.00001:
		return {}
	var grade:=lerpf(row[4],row[5],t)
	var potential: Array=candidates.get(_cell(p),[])
	var partner: Array=[]
	var nearest:=minf(MAX_PAIR,maxf(float(fact[3])+21.0,17.0))
	for indexed:Array in potential:
		var other: Array=indexed[0]
		if other==row or other[7]!=row[7] or other[8] not in ["FT","TF"] or direction.dot(indexed[5])>-0.88:
			continue
		var u:float=(p-Vector2(indexed[1])).dot(Vector2(indexed[3]))*float(indexed[4])
		if u< -0.30 or u>1.30:
			continue
		var clamped:=clampf(u,0,1)
		var delta:=Vector2(indexed[1])+Vector2(indexed[3])*clamped-p
		var lateral:=delta.dot(outward)
		if lateral<2.3 or lateral>=nearest or absf(delta.dot(direction))>2.5:
			continue
		if absf(lerpf(other[4],other[5],clamped)-grade)>.18:
			continue
		var opposite:=_fact(other,_band_at(other,clamped))
		if opposite.is_empty():
			# This exact verified common-axis record describes the OWNED
			# physical median shared by both tracks. The opposing gameplay
			# asphalt can be surveyed separately or retain its original
			# width; the latter is geometry evidence, never RIS lane credit.
			if int(fact[1])!=0:
				continue
		elif int(opposite[2])==2 or int(opposite[2])!=int(fact[2]):
			continue
		var neighbor:=_frame(_samples(other,samples,sample_sections),other,clamped)
		if neighbor.is_empty() or absf(Vector3(neighbor.inside).y-inside.y)>1.45:
			continue
		var actual_width:=(_xy(neighbor.inside)-p).dot(outward)
		# RIS widths can reflect a different cross section than our game DEM
		# or field data (99ft is not an exact barrier position). Fit to both
		# pavement edges and never eat the other track's shoulder.
		if actual_width<half+side_offset+0.09 or actual_width>float(fact[3])+12.0:
			continue
		nearest=lateral
		partner=other
	if partner.is_empty():
		return {}
	for indexed: Array in potential:
		var other:Array=indexed[0]
		if other==row or other==partner:
			continue
		# Same-heading fragments of the same pair at a row/tile join don't
		# open a gore. Non-aligned forks, opposite overlaps and ramps do.
		if other[7]==row[7] and absf(direction.dot(indexed[5]))>0.91:
			continue
		var a:Vector2=indexed[1]
		var b:Vector2=indexed[2]
		var q:=Geometry2D.get_closest_point_to_segment(axis,a,b)
		# Only sample a competing corridor whose real footprint could touch.
		if axis.distance_to(q)>float(other[6])+2.5:
			continue
		var u:float=(q-a).dot(Vector2(indexed[3]))*float(indexed[4])
		var abutting:=_frame(_samples(other,samples,sample_sections),other,u)
		# The trimmed mouth is owned by its intersection polygon, not clear
		# space. At-grade roof crossings are checked by actual sampled height.
		if abutting.is_empty():
			if absf(lerpf(other[4],other[5],u)-grade)<.23:
				return {}
			continue
		var h:float=Vector3(abutting.mid).y
		if absf(h-inside.y)>2.35:
			continue
		var road_left:=_xy(abutting.left)
		var road_right:=_xy(abutting.right)
		var footprint:=Geometry2D.get_closest_point_to_segment(axis,road_left,road_right)
		if axis.distance_to(footprint)<half+0.8:
			return {}
	return {"p":Vector3(axis.x,inside.y-BASE_BELOW_DECK,axis.y),"n":Vector3(outward.x,0,outward.y),
		"station":float(f.station),"t":t,"profile_scale":profile_scale}


static func _samples(row:Array,cache:Dictionary,callback:Callable)->Array:
	if not cache.has(row):
		cache[row]=callback.call(row,{})
	return cache[row]


static func _terminal(row:Array,t:float,side:int,kind:int,index:Dictionary)->bool:
	# A tile seam, an unloaded cut, unsupported geometry and a ramp gap
	# are not real barrier termini. Admit only a published transition to
	# an explicitly unprotected section, within the road or at exact port.
	if t>EPS and t<1.0-EPS:
		var after:=_fact(row,_band_at(row,t+float(side)*EPS*3.0))
		return not after.is_empty() and int(after[2])==2
	if (t<=EPS and side>0) or (t>=1.0-EPS and side<0):
		return false
	var a:=Vector2(row[0],row[1])
	var b:=Vector2(row[2],row[3])
	var p:=a if t<=EPS else b
	var grade:float=row[4 if t<=EPS else 5]
	var next_direction:=(b.direction_to(a) if t<=EPS else a.direction_to(b))
	var known:=0
	for slot:Array in index.get(_cell(p),[]):
		var other:Array=slot[0]
		if other==row:
			continue
		var oa:Vector2=slot[1]
		var ob:Vector2=slot[2]
		var same_a:=p.distance_squared_to(oa)<0.000125
		var same_b:=p.distance_squared_to(ob)<0.000125
		if not same_a and not same_b:
			continue
		if absf(float(other[4 if same_a else 5])-grade)>0.01:
			continue
		if other[7]!=row[7] or not Lanes.has(other) or next_direction.dot(p.direction_to(ob if same_a else oa))<0.92:
			return false
		var next:=_fact(other,_band_at(other,0.0001 if same_a else 0.9999))
		if next.is_empty() or int(next[2])!=2 or int(next[2])==kind:
			return false
		known+=1
	return known==1


static func _xy(v:Vector3)->Vector2:
	return Vector2(v.x,v.z)
