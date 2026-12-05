## Engine-neutral roadway screening over an ordered set of real mesh/authoring
## samples. No GIS, project state, collision, or automatic geometry mutation.
extends RefCounted

const MIN_GRADE_SPAN_M := 1.75
const MIN_VERTICAL_ARM_M := 8.0
const MAX_VERTICAL_ARM_M := 30.0
const MIN_CURVE_ARM_M := 8.0
const MAX_CURVE_ANGLE_DEG := 100.0
const MIN_BEND_DEG := .65
const MPS_PER_MPH := .44704
const GRAVITY := 9.80665
const CELL_M := 128.0


## Inputs (all world metres): ordered frames with mid/left/right Vector3,
## plus a profile carrying max_grade_pct, min_crest_k_m_per_pct,
## min_sag_k_m_per_pct, design_speed_mph, max_bank_pct, side_friction and
## bank_review_mps2. Omitted parameters disable their corresponding check.
## Caller supplies the project rule profile / provenance. No posted speed inference.
static func inspect(frames: Array, road: String, source: String, profile: Dictionary,
		check_bends: bool = true) -> Array:
	var findings: Dictionary = {}
	for i in range(frames.size()):
		var frame: Dictionary = frames[i]
		if not frame.has("mid") or not Vector3(frame.mid).is_finite():
			continue
		if i>0:
			var prev: Dictionary = frames[i-1]
			if prev.has("mid") and Vector3(prev.mid).is_finite():
				_inspect_grade(prev.mid,frame.mid,road,source,profile,findings)
		if i==0 or i==frames.size()-1:
			continue
		var a := _arm(frames,i,-1)
		var c := _arm(frames,i,1)
		if a.is_empty() or c.is_empty():
			continue
		var p := Vector3(a.mid)
		var m := Vector3(frame.mid)
		var q := Vector3(c.mid)
		if not p.is_finite() or not q.is_finite():
			continue
		_inspect_vertical(p,m,q,road,source,profile,findings)
		if check_bends:
			_inspect_bend(p,m,q,frame,road,source,profile,findings)
	return findings.values()


static func _arm(frames: Array,i:int,direction:int) -> Dictionary:
	var origin := _xz(Vector3(frames[i].mid))
	var j := i+direction
	while j>=0 and j<frames.size():
		var frame: Dictionary = frames[j]
		if not frame.has("mid") or not Vector3(frame.mid).is_finite():
			return {}
		var distance := origin.distance_to(_xz(Vector3(frame.mid)))
		if distance>MAX_VERTICAL_ARM_M:
			return {}
		if distance>=MIN_VERTICAL_ARM_M:
			return frame
		j+=direction
	return {}


## Two segments across the same known through-port, not a road junction.
## World-heading and center-edge heights use the same frame handedness.
static func inspect_through(a: Vector3, middle: Dictionary, b: Vector3, road: String,
		source: String, profile: Dictionary) -> Array:
	if not middle.has("mid") or not a.is_finite() or not b.is_finite() or not Vector3(middle.mid).is_finite():
		return []
	var best: Dictionary = {}
	_inspect_vertical(a,middle.mid,b,road,source,profile,best)
	_inspect_bend(a,middle.mid,b,middle,road,source,profile,best)
	return best.values()


## Confirmed at-grade intersection approaches, not arbitrary XY overlaps
## or channelized/highway merge geometry. The caller owns that classification.
static func inspect_intersection(legs: Array,p: Vector2,source: String,profile: Dictionary) -> Array:
	var limit := float(profile.get("min_crossing_angle_deg",0.0))
	if limit<=0.0 or legs.size()<3 or not p.is_finite():
		return []
	var best: Dictionary = {}
	for i in range(legs.size()):
		var first: Dictionary = legs[i]
		for j in range(i+1,legs.size()):
			var second: Dictionary = legs[j]
			var a := str(first.route)
			var b := str(second.route)
			if a.is_empty() or b.is_empty() or a==b:
				continue
			var along := Vector2(first.direction)
			var across := Vector2(second.direction)
			if along.is_zero_approx() or across.is_zero_approx():
				continue
			var facing := along.normalized().dot(across.normalized())
			# Opposite approaches sometimes change name at the middle
			# (e.g. N/S Fitzhugh). They are not a crossing of those legs.
			if facing<-.9659258:
				continue
			var degrees := rad_to_deg(acos(clampf(absf(facing),0.0,1.0)))
			if degrees<limit-0.5:
				var title := "%s / %s" % [a,b] if a<b else "%s / %s" % [b,a]
				_keep(best,_issue("junction_skew","review",p,title,source,degrees,limit,"°",
					"Crossing angle %.0f°; below %.0f° review threshold. Check sight lines and operations." %
					[degrees,limit],limit/maxf(.1,degrees),profile))
	return best.values()


static func _inspect_grade(a: Vector3,b: Vector3,road: String,source: String,profile: Dictionary,out: Dictionary) -> void:
	var limit := float(profile.get("max_grade_pct",0.0))
	var length := _xz(a).distance_to(_xz(b))
	if limit<=0.0 or length<MIN_GRADE_SPAN_M:
		return
	var grade := 100.0*absf(b.y-a.y)/length
	if grade>limit+.10:
		_keep(out,_issue("grade","warning",_xz((a+b)*.5),road,source,grade,limit,"%",
			"Grade %.1f%% over %.1f m; screen %.1f%%." % [grade,length,limit],grade/limit,profile))


static func _inspect_vertical(a: Vector3,b: Vector3,c: Vector3,road: String,source: String,profile: Dictionary,out: Dictionary) -> void:
	var x := _xz(a).distance_to(_xz(b))
	var y := _xz(b).distance_to(_xz(c))
	if minf(x,y)<MIN_VERTICAL_ARM_M or maxf(x,y)>MAX_VERTICAL_ARM_M:
		return
	var change := 100.0*((c.y-b.y)/y - (b.y-a.y)/x)
	if absf(change)<1.0:
		return
	var crest := change<0.0
	var code := "crest" if crest else "sag"
	var limit := float(profile.get("min_"+code+"_k_m_per_pct",0.0))
	# Difference of two chord grades measures curvature over the spacing of
	# their midpoints. It is an observed equivalent K, not engineering design K.
	var k := (x+y)*.5/absf(change)
	if limit>0.0 and k<limit:
		_keep(out,_issue(code,"review",_xz(b),road,source,k,limit,"m/%",
			"%s too abrupt: equivalent K %.1f m/%%; screen %.1f. Sight distance not tested." %
			[code.capitalize(),k,limit],limit/maxf(.01,k),profile))


static func _inspect_bend(a: Vector3,b: Vector3,c: Vector3,frame: Dictionary,road: String,source: String,
		profile: Dictionary,out: Dictionary) -> void:
	var u := _xz(b-a)
	var v := _xz(c-b)
	var mph := float(profile.get("design_speed_mph",0.0))
	if minf(u.length(),v.length())<MIN_CURVE_ARM_M or mph<=0.0:
		return
	var turn := u.angle_to(v)
	if absf(turn)<deg_to_rad(MIN_BEND_DEG) or absf(turn)>deg_to_rad(MAX_CURVE_ANGLE_DEG):
		return
	var radius := (u+v).length()/(2.0*absf(sin(turn)))
	var max_bank := float(profile.get("max_bank_pct",0.0))
	var friction := float(profile.get("side_friction",0.0))
	var speed := mph*MPS_PER_MPH
	var min_radius := float(profile.get("min_radius_m",0.0))
	if min_radius<=0.0 and max_bank>0.0 and friction>0.0:
		min_radius=speed*speed/(GRAVITY*(max_bank*.01+friction))
	if radius<min_radius*.98:
		_keep(out,_issue("curve_radius","warning",_xz(b),road,source,radius,min_radius,"m",
			"Bend %.0f°; radius estimate %.0f m, screen %.0f m at %.0f mph." %
			[rad_to_deg(absf(turn)),radius,min_radius,mph],min_radius/maxf(.1,radius),profile))
	var review_accel := float(profile.get("bank_review_mps2",0.0))
	if review_accel<=0.0 or speed*speed/radius<review_accel:
		return
	if not frame.has("left") or not frame.has("right"):
		_keep(out,_issue("bank_unknown","review",_xz(b),road,source,0.0,0.0,"",
			"Curve cross-section missing; banking cannot be assessed.",1.0,profile))
		return
	var outer := Vector3(frame.right)-Vector3(frame.left) if turn>0.0 else Vector3(frame.left)-Vector3(frame.right)
	var width := _xz(outer).length()
	if not outer.is_finite() or width<2.0:
		return
	# Left is the positive lateral (orthogonal to world XZ forward).
	# Positive value = outside edge higher. Symmetric crown reads 0% net bank.
	var bank := 100.0*outer.y/width
	if bank<.25 or (max_bank>0.0 and bank>max_bank+.25):
		_keep(out,_issue("bank","review",_xz(b),road,source,bank,max_bank,"%",
			"Net bank %.1f%% into a %.0f m bend. Check crossfall, context and transitions." % [bank,radius],
			maxf(1.0,speed*speed/radius/review_accel),profile))


## Deterministic map index; group neighboring findings while
## retaining the strongest measurement. Read-only after publish.
static func index(issues: Array) -> Dictionary:
	var unique: Dictionary = {}
	for issue: Dictionary in issues:
		var p: Vector2 = issue.position
		var pitch := 32.0 if issue.severity=="warning" else 64.0
		var patch := Vector2i((p/pitch).floor())
		_keep_as(unique,[issue.road,issue.code,patch],issue)
	var bins: Dictionary = {}
	for issue: Dictionary in unique.values():
		bins.get_or_add(_cell(issue.position),[]).append(issue)
	return {"bins":bins,"count":unique.size()}


static func nearby(data: Dictionary,point: Vector2,radius: float,cap: int) -> Array:
	if not point.is_finite() or not is_finite(radius) or radius<=0.0 or cap<1:
		return []
	var bins: Dictionary = data.get("bins",{})
	var found: Array = []
	var amount := minf(radius,32000.0)
	var lo := _cell(point-Vector2.ONE*amount)
	var hi := _cell(point+Vector2.ONE*amount)
	var radius2 := amount*amount
	# Use sparse scan once the query covers more cells than the entire index.
	if (hi.x-lo.x+1)*(hi.y-lo.y+1)>bins.size()*2:
		for cell: Vector2i in bins:
			if cell.x>=lo.x and cell.x<=hi.x and cell.y>=lo.y and cell.y<=hi.y:
				_filter(found,bins[cell],point,radius2)
	else:
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				_filter(found,bins.get(Vector2i(x,z),[]),point,radius2)
	found.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		if a.severity!=b.severity:
			return a.severity=="warning"
		var da := point.distance_squared_to(a.position)
		var db := point.distance_squared_to(b.position)
		return str(a.id)<str(b.id) if is_equal_approx(da,db) else da<db)
	# A city-scale lens keeps useful local entries, then distributes the
	# remaining budget across the view instead of drawing a ball of markers
	# exclusively around center. Local lenses remain strictly nearest-first.
	if amount>=1500.0 and cap>=128 and found.size()>cap:
		var picked: Array = found.slice(0,24)
		var included := {}
		var occupied := {}
		var pitch := amount/11.0
		for issue: Dictionary in picked:
			included[issue.id]=true
			occupied[Vector2i((Vector2(issue.position)/pitch).floor())]=true
		for issue: Dictionary in found:
			var key := Vector2i((Vector2(issue.position)/pitch).floor())
			if not occupied.has(key):
				occupied[key]=true
				included[issue.id]=true
				picked.append(issue)
				if picked.size()==cap:
					return picked
		for issue: Dictionary in found:
			if not included.has(issue.id):
				picked.append(issue)
				if picked.size()==cap:
					break
		return picked
	return found.slice(0,mini(cap,found.size()))


static func _filter(out: Array,items: Array,point: Vector2,r2: float) -> void:
	for item: Dictionary in items:
		if point.distance_squared_to(item.position)<=r2:
			out.append(item)


static func _keep(out: Dictionary,issue: Dictionary) -> void:
	_keep_as(out,issue.code,issue)


static func _keep_as(out: Dictionary,key: Variant,issue: Dictionary) -> void:
	var prior: Dictionary = out.get(key,{})
	if prior.is_empty() or float(issue.rank)>float(prior.rank) \
			or (is_equal_approx(float(issue.rank),float(prior.rank)) and str(issue.id)<str(prior.id)):
		out[key]=issue


static func _issue(code: String,severity: String,p: Vector2,road: String,source: String,value: float,
		limit: float,unit: String,detail: String,rank: float,profile: Dictionary) -> Dictionary:
	return {"code":code,"severity":severity,"position":p,"road":road,"source_id":source,
		"id":"%s:%s:%d:%d"%[source,code,roundi(p.x*10.0),roundi(p.y*10.0)],
		"value":value,"limit":limit,"unit":unit,"detail":detail,"rank":rank,
		"profile":str(profile.get("id","custom")),"basis":str(profile.get("basis","Screening, not certification."))}


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i((p/CELL_M).floor())


## Sample the true terrain triangles against both road edges, lane interiors and
## crown (the raw source DEM and centerline-only checks miss edge occlusion).
## This is a simulator geometry defect, not a traffic engineering judgement.
static func inspect_terrain(frames:Array,road:String,source:String,ground:Callable)->Array:
	var best:=0.0
	var where:=Vector2.ZERO
	for f:Dictionary in frames:
		if not f.has("left") or not f.has("mid") or not f.has("right"):continue
		var l:Vector3=f.left
		var m:Vector3=f.mid
		var r:Vector3=f.right
		for xyz:Vector3 in [l,l.lerp(m,.5),m,r.lerp(m,.5),r]:
			var pos:=_xz(xyz)
			var penetration:=float(ground.call(pos))-xyz.y
			if penetration>best:best=penetration;where=pos
	if best<=.005:return []
	return [_issue("terrain_intrusion","warning",where,road,source,best,0.0,"m",
		"Terrain rises %.2f m through the rendered pavement. Check the full driving surface."%best,
		1.0+best,{"id":"pavement-surface-clearance","basis":"Game geometry: actual terrain triangles versus pavement sections. Not a DOT certification."})]
