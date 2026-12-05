## Fitted bridge understructure for the live road network. Never moves or replaces pavement.
extends RefCounted

const DeckRepairs = preload("res://ff27/scripts/rochester/rochester_deck_repairs.gd")
const Catalog = preload("res://ff27/data/rochester/rochester_bridge_frame_records.gd")
const Dewitt = preload("res://ff27/data/rochester/rochester_dewitt_frame.gd")
const Penfield = preload("res://ff27/data/rochester/rochester_penfield_frame.gd")
const Bay = preload("res://ff27/scripts/roads/rochester_bay_bridge.gd")
const Special = preload("res://ff27/scripts/roads/rochester_special_bridge_framing.gd")
const Rails = preload("res://ff27/scripts/roads/rochester_bridge_edge_rails.gd")
const SurfaceKit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const MeshKit = preload("res://ff27/scripts/roads/rochester_bridge_frame_mesh.gd")
const TILE := 256.0
const BUCKET := 32.0
const CLEARANCE := 4.80 # Conservative game envelope, not a measured vehicle clearance.
const MIN_GAP := 1.45
const MAX_SUPPORT := 28.0
const RESERVED := [
	["S-104",Vector2(-491.0,-4431.6),161.0],
	["I-490",Vector2(8477.0,4931.0),39.0],
	["Lake Avenue",Vector2(-857.15,-8257.58),17.0],
]

var _material:StandardMaterial3D


static func needs_sections(row:Array)->bool:
	if row.size()<10 or str(row[7]).is_empty() or str(row[7]) in ["Walkway","El Camino Trail","Parking Lot"]:
		return false
	return maxf(row[4],row[5])>=0.55 or Catalog.ROWS.has(str(row[9])) or Dewitt.ROWS.has(str(row[9])) or Penfield.ROWS.has(str(row[9])) or Special.source_needed(row) or Bay.source_needed(row)


static func replaces_shoulder_bank(row:Array,mid:Vector3,terrain:Callable)->bool:
	return Bay.replaces_shoulder_bank(row,mid,terrain)


func mount_tile(root:Node3D,origin:Vector2,sections:Dictionary,roads:Dictionary,sampler:Callable,
		ground:Callable,owned:Callable,wet:Callable,tick:Callable=Callable(),survey_bands:Callable=Callable(),
		junction_patches:Array=[])->Dictionary:
	if sections.is_empty() and junction_patches.is_empty():
		return {}
	var plan:=await plan_tile(origin,sections,roads,sampler,ground,owned,wet,tick,survey_bands,junction_patches)
	if not is_instance_valid(root) or (plan.beams.is_empty() and plan.supports.is_empty() and plan.edge_rails.is_empty() and plan.get("special_members",[]).is_empty()):
		return {}
	if _material==null:
		_material=MeshKit.material()
	return MeshKit.mount(root,origin,plan,_material)


static func plan_tile(origin:Vector2,sections:Dictionary,roads:Dictionary,sampler:Callable,
		ground:Callable,owned:Callable,wet:Callable,tick:Callable=Callable(),survey_bands:Callable=Callable(),
		junction_patches:Array=[])->Dictionary:
	var ready:Dictionary = sections.duplicate()
	var index:=_blockers(origin,sections,roads)
	var beams:Array=[]
	var supports:Array=[]
	var edge_rails:Array=[]
	var inventory_ids:Dictionary={}
	var evidence_counts:Dictionary={}
	var denied:Dictionary={}
	var occupied:Dictionary={}
	var retaining_wings:Array=[]
	for row:Array in sections:
		if tick.is_valid():
			await tick.call()
		var frames:Array=sections[row]
		if frames.size()<2:
			continue
		var a:=Vector2(row[0],row[1])
		var b:=Vector2(row[2],row[3])
		var along:=a.direction_to(b)
		var profile:=_catalog(row)
		var measured:Array=survey_bands.call(row) if survey_bands.is_valid() else []
		var run:=_stations(row,frames,profile)
		for i in range(1,run.size()):
			var lo:Dictionary=run[i-1]
			var hi:Dictionary=run[i]
			var t:float=(lo.t+hi.t)*.5
			var live:=_frame_between(lo,hi,.5,t)
			var center:=_xz(live.mid)
			if Bay.owns(row,center) or Special.owns(row,center) or _reserved(row,center) or (owned.is_valid() and bool(owned.call(center,row))):
				_stat(denied,"bespoke")
				continue
			var span:=_source_at(profile,t)
			var bin_:=str(span[4]) if not span.is_empty() else ""
			var datum:Array=_structure(bin_)
			var explicit:=not datum.is_empty()
			var surveyed:=DeckRepairs.on_surveyed_deck(measured,t)
			if not surveyed and not explicit and float(live.level)<0.60:
				continue
			var pivot:Vector3=live.mid
			var grade_floor=maxf(float(ground.call(center)),minf(float(ground.call(_xz(live.left).lerp(center,.12))),
				float(ground.call(_xz(live.right).lerp(center,.12)))))
			var width:=_xz(live.left).distance_to(_xz(live.right))
			if not is_finite(grade_floor) or pivot.y-grade_floor<MIN_GAP:
				_stat(denied,"no_open_void")
				continue
			var envelope:=width*.5+1.2
			var lower:=_lower_road(center,lo,hi,row,index,sampler,ready,ground,envelope,pivot.y)
			if not surveyed and not explicit and (not lower.found or lower.angle>0.93 or lower.diff<3.15):
				_stat(denied,"only_relative_level")
				continue
			var edge_start:=float(run[0].t)
			var edge_end:=float(run[-1].t)
			# Keep intersections and merges clear at the ends of the strip.
			if not (bool(frames[0].get("opening_a",false)) and (float(lo.t)-edge_start)*a.distance_to(b)<2.75
					or bool(frames[-1].get("opening_b",false)) and (edge_end-float(hi.t))*a.distance_to(b)<2.75):
				_add_edge_rails(edge_rails,lo,hi,row,index,sampler,ready,bin_,span)
			var family:=int(datum[2]) if explicit else (1 if width>8.0 else 0)
			var soffit_depth:=MeshKit.depth(family)
			var worst:=minf(_foot(lo),_foot(hi))
			if lower.found:
				soffit_depth=minf(soffit_depth,worst-float(lower.y)-CLEARANCE)
			# A verified bridge still needs a closed roof when a full
			# stringer will not fit. At these tight stations the visible
			# exported roof and its collider share the same shallow slab.
			# Never deepen the ceiling below the guarded lower lane.
			var slab_only:=soffit_depth<.23 and (explicit or surveyed) and soffit_depth>=.08
			if slab_only:
				family=0
				soffit_depth=minf(soffit_depth,.15)
			elif soffit_depth<.23:
				_stat(denied,"low_road_clearance")
				continue
			var id:=bin_ if explicit else ""
			if explicit:
				inventory_ids[id]=true
			var credit:="inventory" if explicit else ("lidar_deck" if surveyed else "grade_crossing")
			_stat(evidence_counts,credit)
			beams.append({"a":lo,"b":hi,"depth":soffit_depth,"family":family,"metal":bool(datum[5]) if explicit else false,
				"id":id,"lower_y":lower.y,"worst":worst,"evidence":credit,"row":row})
			if slab_only:
				_stat(evidence_counts,"shallow_soffit")
				continue
			# Class 17 establishes a deck, not a safe bearing position over
			# rivers or railways. Keep inferred supports out of that unknown.
			if surveyed and not explicit and (not lower.found or lower.angle>0.93 or lower.diff<3.15):
				continue
			var targets:=_bearing_stations(span,datum,lo,hi)
			var forbid_mid:=explicit and _crossing_no_pier(str(datum[1]))
			for site:Array in targets:
				var u:float=site[0]
				var base:=_frame_between(lo,hi,u,lerpf(lo.t,hi.t,u))
				var point:=_xz(base.mid)
				# Exactly one tile owns the bearing even when its nominal
				# station is on the boundary of two source fragments.
				if _tile(point)!=_tile(origin+Vector2.ONE*.5):
					continue
				var mark:=Vector2i(roundi(point.x*2.0),roundi(point.y*2.0))
				if occupied.has(mark):
					continue
				var abut:bool=site[1]
				if not abut and forbid_mid:
					_stat(denied,"water_or_rail_midspan")
					continue
				var result:=_bearing(base,row,along,width,soffit_depth,abut,index,sampler,ready,ground,wet,lower)
				if result.is_empty():
					_stat(denied,"blocked_bearing")
					continue
				result["id"]=id
				result["evidence"]=credit
				occupied[mark]=true
				supports.append(result)
	if not junction_patches.is_empty():
		for row:Array in roads.get(_tile_key(origin+Vector2.ONE),[]):
			# A large junction fan can consume an entire source row. Don't
			# resurrect that strip or create a second road collider.
			if sections.has(row) or not needs_sections(row): continue
			var candidates:=_catalog(row)
			if candidates.is_empty() or not sampler.is_valid() or (sampler.call(row,{}) as Array).size()>=2: continue
			for band:Array in candidates:
				var datum:Array=_structure(str(band[4]))
				if datum.is_empty() or not _road_obstruction(str(datum[1])): continue
				# Only terminal bands. The crossing itself remains open.
				var extent:=minf(2.4,float(datum[4])*.11)
				if minf(band[2],band[3])>extent-float(datum[4])*.5 and maxf(band[2],band[3])<float(datum[4])*.5-extent: continue
				var additional:=_junction_wing(row,band,junction_patches,index,sampler,ready,ground,owned,wet)
				if additional.is_empty(): continue
				for support:Dictionary in additional:
					var q:Vector2=support.feet[0][0]
					var mark:=Vector2i(roundi(2*q.x),roundi(2*q.y))
					if occupied.has(mark):continue
					supports.append(support)
					occupied[mark]=true
					_stat(evidence_counts,"junction_wing")
		# The east Cumberland approach consumes the bridge terminal as a
		# junction fan. Keep the road/sidewalk deck authoritative; finish only
		# its observed outer bank, never the main span or the opposite bank.
		if inventory_ids.has("1050060"):
			retaining_wings=_north_bank_wing(junction_patches,index,sampler,ready,ground,wet)
			if not retaining_wings.is_empty():
				_stat(evidence_counts,"retained_approach")
	var special_members:Array=[];var special_ids:Dictionary={}
	var sample_frame:=func(r:Array,p:Vector2)->Dictionary:return _section_at(r,p,ready,sampler)
	var support_allowed:=func(p:Vector2,r:Array,top:float,upper:Dictionary,w:float,allow_wet:bool)->bool:
		return (allow_wet or not wet.call(p)) and not _support_strikes(p,r,index,sampler,ready,w,top,upper)
	Special.add(special_members,special_ids,origin,roads,sample_frame,ground,support_allowed)
	var bay_stats:=Bay.add(special_members,special_ids,edge_rails,origin,roads,sample_frame,ground,support_allowed)
	inventory_ids.merge(special_ids)
	return {"special_members":special_members,"special_ids":special_ids,"beams":beams,"supports":supports,"inventory_ids":inventory_ids,"evidence":evidence_counts,"denied":denied,"edge_rails":edge_rails,"retaining_wings":retaining_wings,"bay_bridge":bay_stats}


static func _north_bank_wing(patches:Array,index:Dictionary,sampler:Callable,cache:Dictionary,
		ground:Callable,wet:Callable)->Array:
	for patch:Dictionary in patches:
		if not patch.has("center") or _xz(patch.center).distance_to(Vector2(889.99,-1037.2))>.14:
			continue
		for border:Dictionary in patch.get("corners",[]):
			if str(border.start_row[9])!="437628765" or str(border.end_row[9])!="442396042":
				continue
			var edge:PackedVector3Array=border.edge
			var upper_ids:Dictionary={}
			for side:Dictionary in patch.corners:
				upper_ids[str(side.start_row[9])]=true
			var seats:Array=[]
			for i in range(1,edge.size()):
				var a:=edge[i-1];var b:=edge[i]
				var count:=maxi(1,ceili(a.distance_to(b)/.35))
				for j in range(count+(1 if i==edge.size()-1 else 0)):
					var top:=a.lerp(b,float(j)/count)
					var front:=_xz(top)
					var rear:=front+front.direction_to(_xz(patch.center))*.42
					var h:=top.y-.10
					var lower:=INF
					for q:Vector2 in [front,front.lerp(rear,.5),rear]:
						var grade:=float(ground.call(q))
						if not index.has(_cell(q)) or not is_finite(grade) or h-grade>6.4 \
								or (wet.is_valid() and bool(wet.call(q))) \
								or _support_strikes(q,[],index,sampler,cache,.35,h,upper_ids):
							return [] # Never leave an isolated hanging wall tooth.
						lower=minf(lower,grade)
					# Base is buried on both faces, not offset along the bank.
					var base:=minf(h-.09,lower-.25)
					seats.append([Vector3(front.x,h,front.y),Vector3(rear.x,h,rear.y),base])
			return seats
	return []


## Cover only the small exposed cheek below a *real* junction/shared approach,
## not the buried inventory bearing, the whole fan or the live lower road.
static func _junction_wing(row:Array,band:Array,patches:Array,index:Dictionary,
		sampler:Callable,cache:Dictionary,ground:Callable,owned:Callable,wet:Callable)->Array:
	var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3]);var run:=a.distance_to(b)
	if run<2.0 or run>17.0:return []
	var dir:=a.direction_to(b);var side:=Vector2(-dir.y,dir.x)
	var width:=float(row[6]);var radius:=clampf(width*.12,.5,.82)
	var faces:Array=[]
	for patch:Dictionary in patches:
		if not patch.has("center") or _xz(patch.center).distance_to(a.lerp(b,.5))>24.0:continue
		faces.append(patch.faces)
	if faces.is_empty():return []
	var out:Array=[]
	for sign_:float in [-1.0,1.0]:
		for i in range(6):
			var offset:=.8+i*.72
			var station:=offset/run
			if absf(float(band[2]))>absf(float(band[3])):station=1.0-station
			if station<=band[0]+.025 or station>=band[1]-.025:continue
			var p:=a.lerp(b,station)+side*(width*.62*sign_)
			if _reserved(row,p) or (owned.is_valid() and bool(owned.call(p,row))):continue
			var floor_lo:=INF;var floor_hi:=-INF;var ceiling:=INF;var held:=true
			var checks:Array[Vector2]=[]
			for x:float in [-1.0,0.0,1.0]:
				for y:float in [-1.0,0.0,1.0]:
					var q:=p+side*x*(radius*1.14)+dir*y*.66
					var cap:=_junction_height(q,faces)
					var footing:=float(ground.call(q))
					if not is_finite(cap) or not is_finite(footing) or (wet.is_valid() and bool(wet.call(q))):
						held=false
						break
					ceiling=minf(ceiling,cap-.05);floor_lo=minf(floor_lo,footing);floor_hi=maxf(floor_hi,footing)
					checks.append(q)
				if not held:break
			if not held or ceiling-floor_hi<.36 or ceiling-floor_lo>3.8:continue
			for q:Vector2 in checks:
				# Treat the producing junction deck as a ceiling; reject
				# all distinct lower-grade roads before producing geometry.
				if not index.has(_cell(q)) or _support_strikes(q,row,index,sampler,cache,radius,ceiling-.26):
					held=false
					break
			if not held:continue
			out.append({"p":p,"top":ceiling,"upstream":dir,"side":side,"width":radius*2.15,
				"seat_len":1.45,"feet":[[p,floor_lo-.28,radius]],"abut":true,
				"id":str(band[4]),"evidence":"junction_wing"})
			break
	return out


static func _junction_height(p:Vector2,faces:Array)->float:
	var result:=INF
	for mesh:PackedVector3Array in faces:
		for i in range(0,mesh.size(),3):
			var a:=mesh[i];var b:=mesh[i+1];var c:=mesh[i+2]
			if not Geometry2D.point_is_inside_triangle(p,_xz(a),_xz(b),_xz(c)):continue
			var plane:=Plane(a,b,c)
			if absf(plane.normal.y)<.5:continue
			result=minf(result,(plane.d-plane.normal.x*p.x-plane.normal.z*p.y)/plane.normal.y)
	return result


static func _road_obstruction(label:String)->bool:
	# The NYSDOT internal road identities begin with a route code.
	# Human/freeform, railway, river and ramp labels aren't authority.
	return label.length()>=9 and label.right(7).is_valid_int() and not _crossing_no_pier(label)


static func _tile_key(at:Vector2)->String:
	var t:=_tile(at)
	return "%d,%d"%[t.x,t.y]


static func _catalog(row:Array)->Array:
	for bound:Array in Catalog.ROWS.get(str(row[9]),Dewitt.ROWS.get(str(row[9]),Penfield.ROWS.get(str(row[9]),[]))):
		if row[7]!=bound[6] or row[8]!=bound[7]:
			continue
		var match_:=true
		for i in 6:
			if absf(float(row[i])-float(bound[i]))>0.0007:
				match_=false
				break
		if match_:
			return bound[8]
	return []


static func _structure(bin_:String)->Array:
	return Catalog.STRUCTURES.get(bin_,Dewitt.STRUCTURES.get(bin_,Penfield.STRUCTURES.get(bin_,[])))


static func _source_at(rows:Array,t:float)->Array:
	for band:Array in rows:
		if t>float(band[0])-.00001 and t<float(band[1])+.00001:
			return band
	return []


static func _reserved(row:Array,p:Vector2)->bool:
	for item:Array in RESERVED:
		if row[7]==item[0] and p.distance_squared_to(item[1])<pow(float(item[2]),2):
			return true
	return false


static func _stations(row:Array,sections:Array,profile:Array)->Array:
	var a:=Vector2(row[0],row[1])
	var d:=Vector2(row[2],row[3])-a
	var denom:=d.length_squared()
	if denom<0.0001:
		return []
	var seq:Array=[]
	for f:Dictionary in sections:
		var lane:Dictionary=f.get("lane_meta",{})
		var t:=float(lane.get("inventory_station",clampf((_xz(f.mid)-a).dot(d)/denom,0.0,1.0)))
		seq.append({"t":t,"mid":f.mid,"left":f.left,"right":f.right,"level":f.level,"station":f.station,"width":float(f.get("width",_xz(f.left).distance_to(_xz(f.right))*.5))})
	if profile.is_empty():
		return seq
	var needed:Array[float]=[]
	var eps:=0.000005
	for band:Array in profile:
		for t:float in [band[0],band[1]]:
			if t>float(seq[0].t)+eps and t<float(seq[-1].t)-eps:
				needed.append(t)
	if needed.is_empty():
		return seq
	for i in range(1,seq.size()):
		var la:Dictionary=seq[i-1]
		var lb:Dictionary=seq[i]
		var k:=float(la.t)
		var l:=float(lb.t)
		for t:float in needed:
			if t>k+eps and t<l-eps:
				seq.append(_frame_between(la,lb,(t-k)/(l-k),t))
	seq.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return float(a.t)<float(b.t))
	var out:Array=[]
	for frame:Dictionary in seq:
		if out.is_empty() or float(frame.t)-float(out[-1].t)>eps:
			out.append(frame)
	return out


static func _frame_between(a:Dictionary,b:Dictionary,t:float,dist:float)->Dictionary:
	return {"t":dist,"mid":Vector3(a.mid).lerp(b.mid,t),
		"left":Vector3(a.left).lerp(b.left,t),"right":Vector3(a.right).lerp(b.right,t),
		"level":lerpf(a.level,b.level,t),"station":lerpf(a.station,b.station,t),
		"width":lerpf(float(a.get("width",.1)),float(b.get("width",.1)),t)}

## A road edge shares the same cross-sections on both streaming tiles. Keep
## both sides if they are outside all distinct same-height travel surfaces.
static func _add_edge_rails(out:Array,lo:Dictionary,hi:Dictionary,row:Array,index:Dictionary,
		sampler:Callable,cache:Dictionary,bin_:String,span:Array)->void:
	var walk:=SurfaceKit.eligible_walk(row)
	var steel:=Rails.steel_style(bin_,walk)
	var sta0:=float(lo.station)
	var sta1:=float(hi.station)
	if steel:
		# Use the continuous BIN axis the bearing planner already fitted.
		# It survives row resets and tile seams and is not random per tile.
		var range_:=maxf(.000001,float(span[1])-float(span[0]))
		sta0=lerpf(float(span[2]),float(span[3]),clampf((float(lo.t)-float(span[0]))/range_,0.0,1.0))
		sta1=lerpf(float(span[2]),float(span[3]),clampf((float(hi.t)-float(span[0]))/range_,0.0,1.0))
	for side:int in [-1,1]:
		var a:=Rails.anchor(lo,side,row)
		var b:=Rails.anchor(hi,side,row)
		var accepted:=true
		for q:Vector3 in [a,a.lerp(b,.5),b]:
			if _rail_strikes(q,row,index,sampler,cache):
				accepted=false
				break
		if not accepted or a.distance_squared_to(b)<.003:continue
		var out_a:=Vector3(lo.left)-Vector3(lo.right);out_a.y=0
		var out_b:=Vector3(hi.left)-Vector3(hi.right);out_b.y=0
		out.append({"a":a,"b":b,"out_a":out_a.normalized()*side,"out_b":out_b.normalized()*side,
			"wrapped_walk":walk,"steel":steel,"sta0":sta0,"sta1":sta1,"id":bin_,"row":row})


static func _rail_strikes(q:Vector3,row:Array,index:Dictionary,sampler:Callable,cache:Dictionary)->bool:
	var p:=_xz(q)
	for item:Array in index.get(_cell(p),[]):
		var other:Array=item[0]
		if row==other or str(row[9])==str(other[9]):continue
		var c:=Geometry2D.get_closest_point_to_segment(p,item[1],item[2])
		if p.distance_to(c)>float(other[6])+.4:continue
		var deck:=_section_at(other,c,cache,sampler)
		if deck.is_empty():continue # validated live junction clearance separately
		if absf(q.y-float(deck.mid.y))>.7:continue
		var v:=_xz(deck.mid)-c
		# Another source fragment of the same continuous carriageway shares
		# this terminal. It does not overlap an independent travel surface.
		var cosine:=absf(Vector2(item[3]).normalized().dot(Vector2(row[2]-row[0],row[3]-row[1]).normalized()))
		if str(other[7])==str(row[7]) and cosine>.9 and v.length()<.8:continue
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p,_xz(deck.left),_xz(deck.right)))<.20:return true
	return false


static func _bearing_stations(span:Array,datum:Array,a:Dictionary,b:Dictionary)->Array:
	var out:Array=[]
	if not datum.is_empty():
		var t0:float=span[0];var t1:float=span[1]
		var s0:=lerpf(span[2],span[3],clampf((float(a.t)-t0)/maxf(.000001,t1-t0),0,1))
		var s1:=lerpf(span[2],span[3],clampf((float(b.t)-t0)/maxf(.000001,t1-t0),0,1))
		var length:=float(datum[4])
		var n:=int(datum[3])
		for i in range(n+1):
			var fraction:=float(i)/n
			if i==0: fraction=minf(.11,2.4/length)
			if i==n: fraction=1.0-minf(.11,2.4/length)
			var station:float=(fraction-.5)*length
			if station>=minf(s0,s1) and station<maxf(s0,s1):
				out.append([clampf((station-s0)/(s1-s0),0.0,1.0),i==0 or i==n])
	else:
		var s0:=float(a.station)
		var s1:=float(b.station)
		if absf(s1-s0)<.001:
			return out
		# Phase is keyed from the same continuous road station as existing
		# paint. The fallback never invents supports at tile boundaries.
		var station:=roundf((s0+s1)*.5/33.0)*33.0
		if station>=minf(s0,s1) and station<maxf(s0,s1):
			out.append([(station-s0)/(s1-s0),false])
	return out


static func _bearing(frame:Dictionary,row:Array,along:Vector2,width:float,drop:float,abut:bool,
		index:Dictionary,sampler:Callable,cache:Dictionary,ground:Callable,wet:Callable,lower:Dictionary)->Dictionary:
	var mid:Vector3=frame.mid
	var lateral:=_xz(frame.left).direction_to(_xz(frame.right))
	var footing_top:=_foot(frame)-drop
	var width_cap:=clampf(width*.86,2.2,29.0)
	var seat_len:=1.45 if abut else 1.22
	var foot_radius:=clampf(width*.055,.48,.85)
	var support_pts:Array=[]
	var options:Array=[0.0] if width<7.0 else [-.275,.275,0.0]
	if abut:
		options=[-.31,.31]
	for f:float in options:
		var p:=_xz(mid)+lateral*(width*f)
		var stopped:=false
		var bottom:=float(ground.call(p))
		var x:=lateral*foot_radius
		var z:=along*seat_len*.66
		for offset:Vector2 in [Vector2.ZERO,x,-x,z,-z,x+z,x-z,-x+z,-x-z]:
			var at:=p+offset
			if wet.is_valid() and bool(wet.call(at)):
				stopped=true
				break
			if _support_strikes(at,row,index,sampler,cache,foot_radius,footing_top):
				stopped=true
				break
			bottom=minf(bottom,float(ground.call(at)))
		var rise:=footing_top-bottom
		if stopped or not is_finite(bottom) or rise<.48 or rise>MAX_SUPPORT:
			continue
		var chamber:=Vector2.ZERO
		if not abut:
			# A solid pier can only thicken if the *whole* chamber has ground
			# and is outside every lower path. Retain a compact pier where a
			# wider safely aligned footprint cannot physically fit.
			var full:=Vector2(clampf(width*.094,.76,1.30),clampf(width*.077,.70,1.10))
			var boxed:=_pier_footprint(p,along,lateral,full,row,index,sampler,cache,ground,wet,footing_top)
			if is_finite(boxed):
				chamber=full;bottom=boxed
		support_pts.append([p,bottom-.28,foot_radius,chamber])
		if not abut and (width<7.0 or support_pts.size()>=2):
			break
	# Preserve whole spans as traversable, and never create a wide
	# unsupported crossbeam on one wing of a blocked/missing footing.
	if support_pts.is_empty():
		return {}
	# A transverse crosshead can reach across an open lane even when the
	# actual feet do not. Don't extend it into the protected vertical envelope.
	if not abut and bool(lower.found) and footing_top-0.42-float(lower.y)<CLEARANCE:
		var ordered:Array[float]=[]
		for foot:Array in support_pts: ordered.append((Vector2(foot[0])-_xz(mid)).dot(lateral))
		var lo:float=float(ordered.min())-.7
		var hi:float=float(ordered.max())+.7
		var n:=maxi(2,ceili((hi-lo)/.8))
		for i in range(n+1):
			var q:=_xz(mid)+lateral*lerpf(lo,hi,float(i)/n)
			if _support_strikes(q,row,index,sampler,cache,seat_len*.48,footing_top+.085):
				return {}
	return {"p":_xz(mid),"top":footing_top,"upstream":along,"side":lateral,"width":width_cap,"seat_len":seat_len,
		"feet":support_pts,"abut":abut}


static func _pier_footprint(p:Vector2,along:Vector2,lateral:Vector2,half:Vector2,row:Array,
		index:Dictionary,sampler:Callable,cache:Dictionary,ground:Callable,wet:Callable,top:float)->float:
	var bottom:=INF
	for x:float in [-1.0,0.0,1.0]:
		for y:float in [-1.0,0.0,1.0]:
			var c:=p+lateral*x*(half.x+.09)+along*y*(half.y+.09)
			if not index.has(_cell(c)) or (wet.is_valid() and bool(wet.call(c))) \
					or _support_strikes(c,row,index,sampler,cache,.21,top):
				return INF
			bottom=minf(bottom,float(ground.call(c)))
	return bottom if top-bottom>=.48 and top-bottom<=MAX_SUPPORT else INF


static func _blockers(origin:Vector2,sections:Dictionary,roads:Dictionary)->Dictionary:
	var found:Dictionary={}
	for frames:Array in sections.values():
		for f:Dictionary in frames:
			var p:=_xz(f.mid)
			# Keep support sites and crossing apertures during local streams.
			var reach:=maxf(14.0,_xz(f.left).distance_to(_xz(f.right))*.5+3.3)
			_allocate(found,p,reach)
	var home:=_tile(origin+Vector2.ONE*.5)
	for x in range(-1,2):
		for y in range(-1,2):
			for row:Array in roads.get("%d,%d"%[home.x+x,home.y+y],[]):
				if row.size()<10:
					continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				var d:=b-a
				if d.length_squared()<.0025:
					continue
				var margin:=Vector2.ONE*(float(row[6])+3.0)
				var start:=_cell(a.min(b)-margin)
				var end:=_cell(a.max(b)+margin)
				var packed:=[row,a,b,d,1.0/d.length_squared()]
				for ix in range(start.x,end.x+1):
					for iy in range(start.y,end.y+1):
						var key:=Vector2i(ix,iy)
						if found.has(key):
							found[key].append(packed)
	return found


static func _allocate(cells:Dictionary,p:Vector2,radius:float)->void:
	var start:=_cell(p-Vector2.ONE*radius)
	var end:=_cell(p+Vector2.ONE*radius)
	for i in range(start.x,end.x+1):
		for j in range(start.y,end.y+1):
			var key:=Vector2i(i,j)
			if not cells.has(key):cells[key]=[]


static func _section_at(row:Array,center:Vector2,cache:Dictionary,sampler:Callable)->Dictionary:
	if not cache.has(row):
		cache[row]=sampler.call(row,{})
	var frames:Array=cache[row]
	var best:=7.0*7.0
	var out:Dictionary={}
	for i in range(1,frames.size()):
		var a:Dictionary=frames[i-1]
		var b:Dictionary=frames[i]
		var v:=_xz(b.mid)-_xz(a.mid)
		if v.length_squared()<.00001:continue
		var t:=clampf((center-_xz(a.mid)).dot(v)/v.length_squared(),0.0,1.0)
		var p:=_xz(a.mid)+v*t
		var d:=center.distance_squared_to(p)
		if d<best:
			best=d
			out=_frame_between(a,b,t,0.0)
	return out


static func _lower_road(center:Vector2,a:Dictionary,b:Dictionary,row:Array,index:Dictionary,
		sampler:Callable,cache:Dictionary,ground:Callable,radius:float,height:float)->Dictionary:
	var result:Dictionary={"found":false,"y":-INF,"diff":0.0,"angle":0.0}
	var direction:=_xz(a.mid).direction_to(_xz(b.mid))
	for item:Array in index.get(_cell(center),[]):
		var other:Array=item[0]
		if row==other or str(row[9])==str(other[9]):
			continue
		var q:=Geometry2D.get_closest_point_to_segment(center,item[1],item[2])
		if q.distance_to(center)>float(other[6])+radius:
			continue
		var cross:=_section_at(other,q,cache,sampler)
		var y:=float(ground.call(q))+.3 if cross.is_empty() else float(cross.mid.y)
		var diff:=height-y
		if diff<.8:
			continue
		if y>float(result.y):
			result={"found":true,"y":y,"diff":diff,"angle":absf(direction.dot(Vector2(item[3]).normalized()))}
	return result


static func _support_strikes(at:Vector2,row:Array,index:Dictionary,sampler:Callable,
		cache:Dictionary,margin:float,top:float,known_upper:Dictionary={})->bool:
	for item:Array in index.get(_cell(at),[]):
		var other:Array=item[0]
		if other==row or (not row.is_empty() and str(row[9])==str(other[9])) or known_upper.has(str(other[9])):
			continue
		var q:=Geometry2D.get_closest_point_to_segment(at,item[1],item[2])
		var gap:=float(other[6])+margin+1.5
		if at.distance_to(q)>gap:
			continue
		var road:=_section_at(other,q,cache,sampler)
		if road.is_empty():
			return true # A trim/open crossroads occupies its whole uncertain mouth.
		if float(road.mid.y)<top+.15:
			var left:=_xz(road.left);var right:=_xz(road.right)
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at,left,right))<margin+1.5:
				return true
	return false


static func _crossing_no_pier(label:String)->bool:
	var u:=label.to_upper()
	for word:String in ["WATER","RIVER","CREEK","CANAL","BROOK","POND"," CSX","CSX","RAIL"," R.R.","RR TRACK"]:
		if u.contains(word):return true
	return false


static func _foot(f:Dictionary)->float:
	return minf(f.left.y,f.right.y)-.24


static func _stat(d:Dictionary,k:String)->void:
	d[k]=int(d.get(k,0))+1


static func _cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/BUCKET),floori(p.y/BUCKET))


static func _tile(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/TILE),floori(p.y/TILE))


static func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)
