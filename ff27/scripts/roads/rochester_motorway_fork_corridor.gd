## Same-grade motorway tapers sharing a single measured carriageway. This
## authoring mode keeps the base graph and allows adjacent merges to share rows.
extends RefCounted

const Data = preload("res://ff27/data/rochester/rochester_i490_corridor_forks.gd")
const KEY := "motorway_fork"
const FADE := 33.0
const TRIM_EPS := .006
const RAMP_HALF := 3.50


static func apply(roads:Dictionary)->int:
	var count:=0
	for group:Dictionary in Data.CORRIDORS:
		var axis:Vector2=group.axis.normalized()
		var cross:=Vector2(-axis.y,axis.x)
		var tiles:Rect2i=group.tiles
		var main:Array=[]
		var regional:Array=[]
		var edges:Dictionary={}
		var by_branch:Dictionary={}
		var all_ports:Dictionary={}
		for y:int in range(tiles.position.y,tiles.end.y):
			for x:int in range(tiles.position.x,tiles.end.x):
				for row:Array in roads.get("%d,%d" % [x,y],[]):
					if row.size()<10 or (row.size()>10 and not row[10] is Dictionary):
						continue
					for j:int in [0,2]:
						if absf(float(row[4 if j==0 else 5]))<.001:
							all_ports.get_or_add(Vector2(row[j],row[j+1]),[]).append(row)
					if absf(float(row[4]))>.001 or absf(float(row[5]))>.001:
						continue
					if row[7]=="I-490" and str(row[9]) in group.main and _travel(row).dot(axis)*float(group.direction)>.30:
						main.append(row)
					else:
						for b:Array in group.branches:
							if str(row[9]) in b[1] and row[8] in ["FT","TF"]:
								by_branch.get_or_add(b[0],[]).append(row)
		if main.is_empty():
			continue
		var master := _curve(main,axis,cross)
		for b:Array in group.branches:
			var ramp:Array=by_branch.get(b[0],[])
			var join:Vector2=b[2]
			var legs:Array=all_ports.get(join,[])
			var station:float=b[3]
			if legs.size()!=3 or ramp.is_empty() or legs.filter(func(r:Array)->bool:return r in main).size()!=2 					or legs.filter(func(r:Array)->bool:return r in ramp).size()!=1:
				continue # If a map revision moved the proved port, keep default road.
			var branch_curve := _curve(ramp,axis,cross)
			var m := _value(master,station)
			var h := _value(branch_curve,station)
			var side:float=b[5]
			if not is_finite(m) or not is_finite(h) or (h-m)*side<RAMP_HALF+3.20 or absf(h-m)>27.0:
				continue
			var shared:float=b[4]
			var reach:float=b[6]
			var approach:float=b[7] if b.size()>7 else FADE
			if (join.dot(axis)-station)*shared<=0.0 or (join.dot(axis)-station)*shared>reach:
				continue
			var entry := {"id":b[0],"join":join,"at":station,"shared":shared,"side":side,"reach":reach,
				"approach":approach,"near":h-side*RAMP_HALF,"far":h+side*RAMP_HALF,"curve":branch_curve}
			edges[b[0]]=ramp
			regional.append(entry)
		if regional.is_empty():
			continue
		var lo:=INF
		var hi:=-INF
		var knots:=PackedFloat64Array()
		for c:Vector2 in master:
			knots.append(c.x)
		for arm:Dictionary in regional:
			var s:float=arm.at
			var end:float=s+float(arm.shared)*float(arm.reach)
			var first:float=s-float(arm.shared)*float(arm.approach)
			lo=minf(lo,minf(first,end))
			hi=maxf(hi,maxf(first,end))
			for at:float in [first,first+float(arm.shared)*15.0,s,s+float(arm.shared)*FADE,end]:
				knots.append(at)
			for c:Vector2 in arm.curve:
				knots.append(c.x)
		var inventory:Array=[]
		for fact:Array in group.inventory:
			var station:=Vector2(fact[0]).dot(axis)
			inventory.append([station,fact[1],fact[2],fact[3]])
		knots.sort()
		var common:Dictionary={"id":group.id,"axis":axis,"cross":cross,"master":master,"regional":regional,
			"knots":knots,"lo":lo,"hi":hi,"direction":float(group.direction),"inventory":inventory}
		var occupied:=false
		for row:Array in main:
			if _inside(row,axis,lo,hi) and row.size()>10 and row[10].has(KEY):
				occupied=true
				break
		if occupied:
			continue
		for row:Array in main:
			if _inside(row,axis,lo,hi):
				_assign(row,common.duplicate(),"main")
		for arm:Dictionary in regional:
			for row:Array in edges[arm.id]:
				if not _inside(row,axis,minf(float(arm.at),arm.join.dot(axis))-float(arm.approach),maxf(float(arm.at),arm.join.dot(axis))+float(arm.approach)):
					continue
				if row.size()>10 and row[10].has(KEY):
					continue
				var spec:=common.duplicate()
				spec["arm"]=arm
				_assign(row,spec,"ramp")
		count+=regional.size()
	return count


static func has_port(spec:Dictionary,center:Vector2)->bool:
	if spec.role=="ramp":
		return center.distance_squared_to(spec.arm.join)<.0001
	for arm:Dictionary in spec.regional:
		if center.distance_squared_to(arm.join)<.0001:
			return true
	return false


static func trim(row:Array,spec:Dictionary,first:float,last:float)->Vector2:
	if spec.role!="ramp":
		return Vector2(first,last)
	var axis:Vector2=spec.axis
	var arm:Dictionary=spec.arm
	var a:=Vector2(row[0],row[1]).dot(axis)
	var b:=Vector2(row[2],row[3]).dot(axis)
	var s0:float=(a-arm.at)*arm.shared
	var s1:float=(b-arm.at)*arm.shared
	if minf(s0,s1)>=0.0:
		return Vector2.ZERO
	if maxf(s0,s1)<=0.0:
		return Vector2(first,last)
	var t:float=(arm.at-a)/(b-a)
	return Vector2(first,minf(last,t)) if s0<s1 else Vector2(maxf(first,t),last)


static func stations(row:Array,spec:Dictionary,first:float,last:float)->PackedFloat64Array:
	var result:=PackedFloat64Array()
	var axis:Vector2=spec.axis
	var a:=Vector2(row[0],row[1]).dot(axis)
	var delta:=(Vector2(row[2],row[3])-Vector2(row[0],row[1])).dot(axis)
	if absf(delta)<.02:
		return result
	for at:float in spec.knots:
		var t:float=(at-a)/delta
		if first<t and t<last:
			result.append(t)
	return result


static func section(row:Array,spec:Dictionary,t:float,sec:Dictionary,deck:Callable,
		before_id:String="")->void:
	var axis:Vector2=spec.axis
	var cross:Vector2=spec.cross
	var point:=Vector2(row[0],row[1]).lerp(Vector2(row[2],row[3]),t)
	var station:=point.dot(axis)
	var lateral:=_value(spec.master,station)
	if not is_finite(lateral):
		return
	var profile:Dictionary={}
	var extent:=0.0
	if spec.role=="ramp":
		var arm:Dictionary=spec.arm
		var distance:float=(station-arm.at)*arm.shared
		var blend:=smoothstep(-float(arm.approach),-float(arm.approach)+15.0,distance)
		if blend<=0.00001:
			return
		var centre:=point.dot(cross)
		if absf(distance)<TRIM_EPS:
			centre=(float(arm.near)+float(arm.far))*.5
		_swap_to_frame(sec,axis,cross,station,centre,centre-RAMP_HALF,centre+RAMP_HALF,
			lateral,float(deck.call(axis*station+cross*lateral,0.0,"I-490")),blend)
		var stripe:=8+5
		if row[8]=="TF":
			stripe=-stripe
		sec.lane_meta={"pos_m":float(row[6]),"neg_m":float(row[6]),"paint_span":minf(2.1,float(row[6])-.4),
			"paint_shift":0.0,"strip_code":stripe,"paint_code":stripe,"merge_site":arm.id}
		return
	var old:Dictionary=sec.lane_meta
	var true_left:bool=(Vector2(sec.left.x,sec.left.z)-Vector2(sec.right.x,sec.right.z)).dot(cross)>0.0
	var left:Vector3=sec.left if true_left else sec.right
	var right:Vector3=sec.right if true_left else sec.left
	var edges:=Vector2(Vector2(right.x,right.z).dot(cross),Vector2(left.x,left.z).dot(cross))
	var mouth:Dictionary={}
	for arm:Dictionary in spec.regional:
		var d:float=(station-arm.at)*arm.shared
		if d< -float(arm.approach) or d>float(arm.reach):
			continue
		var sign_side:float=arm.side
		var before:bool=(d< -TRIM_EPS or arm.id==before_id)
		if absf(d)<TRIM_EPS and before_id.is_empty():
			mouth=arm
		var blend:=smoothstep(-float(arm.approach),-float(arm.approach)+15.0,d) if before else 1.0-smoothstep(0.0,float(arm.reach),d)
		if blend<=0.00001:
			continue
		var previous:=edges.x if sign_side<0.0 else edges.y
		var desired:float=arm.near if before else arm.far
		if before and absf(d)>=TRIM_EPS:
			# No ramp footprint exists before its first (or beyond its last)
			# survey sample. Extrapolating the throat width here used to grow
			# a 33 m asphalt tooth between stations only 8 mm apart at SH-940T.
			desired=previous
			var at_ramp:=_value(arm.curve,station)
			if is_finite(at_ramp):
				var near:=at_ramp-sign_side*RAMP_HALF
				var separation:=minf(0.18,-d*.012)
				var guard:=near-sign_side*separation
				var toward_mouth:=smoothstep(-17.0,0.0,d)
				var keep := lerpf(previous,guard,toward_mouth)
				# Keep the original through pavement where separated; only
				# inset its outer shoulder where the independent ramp needs it.
				desired=minf(keep,guard) if sign_side>0.0 else maxf(keep,guard)
		elif not before and absf(d)>=TRIM_EPS:
			# Do not pinch the throat between an entrance and its adjacent
			# exit: inside the common strip both use a single edge authority.
			desired=maxf(previous,float(arm.far)) if sign_side>0.0 else minf(previous,float(arm.far))
		if sign_side<0.0:
			edges.x=lerpf(previous,desired,blend)
		else:
			edges.y=lerpf(previous,desired,blend)
		extent=maxf(extent,blend)
		profile=arm
	if extent<=0.00001:
		return
	if not mouth.is_empty() and before_id.is_empty():
		var alternate:=sec.duplicate()
		section(row,spec,t,alternate,deck,str(mouth.id))
		sec["fork_before_mouth"]=alternate
		sec["fork_axis"]=axis*float(mouth.shared)
	_swap_to_frame(sec,axis,cross,station,lateral,edges.x,edges.y,lateral,
		float(deck.call(axis*station+cross*lateral,0.0,"I-490")),extent)
	var data:=old.duplicate()
	var centre:=Vector2(sec.mid.x,sec.mid.z)
	data["pos_m"]=absf((Vector2(sec.left.x,sec.left.z)-centre).dot(cross))
	data["neg_m"]=absf((Vector2(sec.right.x,sec.right.z)-centre).dot(cross))
	# Keep source lane count and paint centring. An unregistered main row
	# still needs a complete frame; strip_code then comes from the road.
	var shift:=float(old.get("paint_shift",0.0))
	var span:=float(old.get("paint_span",maxf(.22,float(row[6])-.65)))
	var inside:=maxf(.22,float(data.neg_m)-.20)
	var outside:=maxf(.22,float(data.pos_m)-.20)
	shift=clampf(shift,-inside+.22,outside-.22)
	data["paint_shift"]=shift
	data["paint_span"]=clampf(span,.22,minf(inside+shift,outside-shift))
	_credit_directional_inventory(data,spec.inventory,station,row[8]=="FT",inside,outside)
	data["merge_site"]=profile.id
	sec.lane_meta=data


## The source inventory baker previously rejected bands under overlapping
## ramps. Reclaim an official paint count only inside a full-width merged
## cross section; do not squeeze extra lanes onto a narrow shoulder.
static func _credit_directional_inventory(data:Dictionary,inventory:Array,station:float,
		with_sign:bool,inside:float,outside:float)->void:
	var fact:Array=[]
	for entry:Array in inventory:
		if station>=float(entry[0])-.005:
			fact=entry
		else:
			break
	if fact.is_empty():
		return
	var n:=int(fact[1])
	var span:=float(fact[2])*n*.5
	if inside+outside<span*2.0:
		return
	var code:=(1 if with_sign else -1)*(8*n+5)
	data["inventory_lanes"]=n
	data["inventory_record"]=int(fact[3])
	data["allow_credit"]=true
	data["paint_span"]=span
	data["paint_shift"]=clampf(float(data.paint_shift),span-inside,outside-span)
	data["strip_code"]=code
	data["paint_code"]=code
	data["corridor_inventory"]=true


static func _swap_to_frame(sec:Dictionary,axis:Vector2,cross:Vector2,station:float,
		centre:float,lo:float,hi:float,master:float,y:float,blend:float)->void:
	var a:Vector3=sec.left
	var b:Vector3=sec.right
	var same:bool=(Vector2(a.x-b.x,a.z-b.z)).dot(cross)>0.0
	sec.left=a.lerp(_point(axis,cross,station,hi if same else lo,master,y),blend)
	sec.right=b.lerp(_point(axis,cross,station,lo if same else hi,master,y),blend)
	sec.mid=Vector3(sec.mid).lerp(_point(axis,cross,station,centre,master,y),blend)
	sec.width=sec.left.distance_to(sec.right)*.5


static func _point(axis:Vector2,cross:Vector2,station:float,lateral:float,master:float,y:float)->Vector3:
	var p:=axis*station+cross*lateral
	return Vector3(p.x,y+.11-absf(lateral-master)*.018,p.y)


static func _travel(row:Array)->Vector2:
	if row[8] not in ["FT","TF"]:
		return Vector2.ZERO
	var a:=Vector2(row[0],row[1])
	var b:=Vector2(row[2],row[3])
	return a.direction_to(b)*(1.0 if row[8]=="FT" else -1.0)


static func _inside(row:Array,axis:Vector2,low:float,high:float)->bool:
	var a:=Vector2(row[0],row[1]).dot(axis)
	var b:=Vector2(row[2],row[3]).dot(axis)
	return maxf(a,b)>low and minf(a,b)<high


static func _curve(rows:Array,axis:Vector2,cross:Vector2)->PackedVector2Array:
	var pts:=[]
	var seen:={}
	for row:Array in rows:
		for i:int in [0,2]:
			var at:=Vector2(row[i],row[i+1])
			if seen.has(at):
				continue
			seen[at]=true
			pts.append(Vector2(at.dot(axis),at.dot(cross)))
	pts.sort_custom(func(a:Vector2,b:Vector2)->bool:return a.x<b.x)
	return PackedVector2Array(pts)


static func _value(pts:PackedVector2Array,x:float)->float:
	if pts.size()<2 or x<pts[0].x-.005 or x>pts[-1].x+.005:
		return INF
	for i:int in range(1,pts.size()):
		var a:=pts[i-1]
		var b:=pts[i]
		if b.x>=x:
			return lerpf(a.y,b.y,clampf((x-a.x)/maxf(.0001,b.x-a.x),0.0,1.0))
	return pts[-1].y


static func _assign(row:Array,spec:Dictionary,role:String)->void:
	if row.size()==10:
		row.append({})
	row[10][KEY]={"site":{"id":spec.id},"role":role,"corridor":spec}
	spec["role"]=role
