## Shared at-grade freeway fork. Exact source identity gates the override.
## The graph still owns GPS routes; the physical envelope, lane marks, and
## collision no longer stop where the cartographic centerlines meet.
extends RefCounted

const KEY := "motorway_fork"
const PAINT := 1024
const SECOND_AUX := 2048
const SHOULDER := 1.8
const CROWN := .11
const FALL := .018
const TAPER_M := 45.0
const EDGE_EPS := .025
const PORT_EPS := .005
const MAIN := "main"
const RAMP := "ramp"

const Corridor = preload("res://ff27/scripts/roads/rochester_motorway_fork_corridor.gd")
const SiteData = preload("res://ff27/data/rochester/rochester_motorway_fork_sites.gd")
const SITES = SiteData.SITES


static func apply(roads: Dictionary) -> int:
	var count := 0
	for site: Dictionary in SITES:
		var chosen: Array = []
		var mouth_ok := [false,false]
		var ports := [0,0]
		var bad := false
		var start := float(site.stations[0][0])
		var stop := float(site.stations[-1][0])
		var axis := Vector2(site.get("axis",Vector2.RIGHT)).normalized()
		var first_tile := floori(start/256.0)
		var last_tile := floori(stop/256.0)
		var tiles:Rect2i = site.get("tiles",Rect2i(first_tile,4,last_tile-first_tile+1,1))
		for key: String in roads:
			# All X/Z ranges in this small site are confined to these tiles.
			var ij := key.split(",",false,1)
			if not tiles.has_point(Vector2i(int(ij[0]),int(ij[1]))):
				continue
			for row: Array in roads[key]:
				if row.size()<10 or (row.size()>10 and not row[10] is Dictionary):
					continue
				var role := MAIN if str(row[9]) in site.main_ids else (RAMP if str(row[9]) in site.ramp_ids else "")
				var a_pos:=_start(row)
				var b_pos:=_end(row)
				var a_here:=a_pos.distance_squared_to(site.join)<.0001 and absf(float(row[4]))<.001
				var b_here:=b_pos.distance_squared_to(site.join)<.0001 and absf(float(row[5]))<.001
				if role.is_empty() and (a_here or b_here):
					bad=true # An unmodeled same-grade leg requires a new recipe.
					break
				var a := a_pos.dot(axis)
				var b := b_pos.dot(axis)
				if role.is_empty() or minf(a,b)>=stop-PORT_EPS or maxf(a,b)<=start+PORT_EPS:
					continue
				if not get_spec(row).is_empty():
					bad=true # Adjacent recipes may share a port, never a whole row.
					break
				var group := 0 if role==MAIN else 1
				var course := Vector2(row[0],row[1]).direction_to(Vector2(row[2],row[3]))
				var travel := course * (1.0 if row[8]=="FT" else -1.0)
				if absf(float(row[4]))>.001 or absf(float(row[5]))>.001 or absf(travel.dot(axis))<.9 or row[8] not in ["FT","TF"]:
					bad=true # Never claim a grade-separated or misaligned span.
					break
				if role==MAIN and (row[7]!=site.get("main_route","I-490") or travel.dot(axis)*float(site.direction)<.9):
					bad=true
					break
				if a_here or b_here:
					ports[group]+=1
				var wanted: Array = site.main_control if role==MAIN else site.ramp_control
				if (_start(row).distance_squared_to(wanted[0])<.0001 and _end(row).distance_squared_to(wanted[1])<.0001) \
						or (_start(row).distance_squared_to(wanted[1])<.0001 and _end(row).distance_squared_to(wanted[0])<.0001):
					mouth_ok[group]=true
				chosen.append([row,role])
			if bad:
				break
		if bad or not mouth_ok[0] or not mouth_ok[1] or ports[0]!=2 or ports[1]!=1:
			continue
		for entry: Array in chosen:
			var row: Array = entry[0]
			if row.size()==10:
				var count_lanes := clampi(int(site.get("aux_lane_count",1)),1,2)
				var ramp: bool = entry[1]==RAMP
				row.append({"paint_mode":"lane_and_edge_lines","lanes_forward":count_lanes if row[8]=="FT" else 0,
					"lanes_reverse":count_lanes if row[8]=="TF" else 0} if ramp else
					{"paint_mode":"lane_and_edge_lines","lanes_forward":2 if row[8]=="FT" else 0,
					"lanes_reverse":2 if row[8]=="TF" else 0})
			row[10][KEY] = {"site":site, "role":entry[1],"axis":axis,"shared_side":float(site.get("shared_side",1.0))}
		count+=1
	return count+Corridor.apply(roads)


static func get_spec(row: Array) -> Dictionary:
	return row[10].get(KEY,{}) if row.size()>10 and row[10] is Dictionary else {}


static func owns_join(row:Array, center:Vector2, level:float)->bool:
	var spec := get_spec(row)
	if spec.has("corridor"):
		return absf(level)<.001 and Corridor.has_port(spec.corridor,center)
	return not spec.is_empty() and absf(level)<.001 and center.distance_squared_to(spec.site.join)<.0001


static func trim(row: Array, rule: Dictionary, first: float, last: float) -> Vector2:
	if rule.has("corridor"):
		return Corridor.trim(row,rule.corridor,first,last)
	if rule.role != RAMP:
		return Vector2(first,last)
	# The branch still exists in the drive/GPS graph. Once its independent
	# pavement meets the shared cross-section the mainline owns both lanes.
	var mouth := float(rule.site.mouth)
	var axis: Vector2=rule.axis
	var a := _start(row).dot(axis)
	var b := _end(row).dot(axis)
	var s0 := (a-mouth)*float(rule.shared_side)
	var s1 := (b-mouth)*float(rule.shared_side)
	if minf(s0,s1)>=0.0:
		return Vector2.ZERO
	if maxf(s0,s1)<=0.0:
		return Vector2(first,last)
	var t := (mouth-a)/(b-a)
	return Vector2(first,minf(last,t)) if s0<s1 else Vector2(maxf(first,t),last)


static func stations(row: Array, rule: Dictionary, first: float, last: float) -> PackedFloat64Array:
	if rule.has("corridor"):
		return Corridor.stations(row,rule.corridor,first,last)
	var result := PackedFloat64Array()
	var axis:Vector2=rule.axis
	var a := _start(row).dot(axis)
	var dx := _end(row).dot(axis)-a
	if absf(dx)<.06:
		return result
	for knot: Array in rule.site.stations:
		var t := (float(knot[0])-a)/dx
		if t>first and t<last:
			result.append(t)
	return result


## Override only physical/paint frames. The deck named by the master sets the
## shared section's height at the mouth, including crossfall across both bands.
static func section(row: Array, rule: Dictionary, t: float, sec: Dictionary, deck: Callable, narrow: bool = false) -> void:
	if rule.has("corridor"):
		Corridor.section(row,rule.corridor,t,sec,deck)
		return
	var site: Dictionary = rule.site
	var p := _start(row).lerp(_end(row),t)
	var axis:Vector2=rule.axis
	var cross := Vector2(-axis.y,axis.x)
	var x := p.dot(axis)
	var mouth := float(site.mouth)
	var to_right := float(site.direction)
	var sign_uv := 1.0 if row[8]=="FT" else -1.0
	var extent := _value(site.stations,x,3)
	var main: bool = rule.role==MAIN
	var shared := float(rule.shared_side)
	var dist := (x-mouth)*shared
	var far_idx := -1 if shared>0.0 else 0
	var before_far_idx := -2 if shared>0.0 else 1
	var branch_mix := smoothstep(-TAPER_M,0.0,dist)
	var far_stop := absf(x-float(site.stations[far_idx][0]))<EDGE_EPS
	if (main and extent<.00001 and not far_stop) or (not main and branch_mix<.00001):
		return
	# A regular sample may fall millimetres from a mandatory mouth knot.
	# Do not give *both* width profiles to a second station; doing so pinches
	# an entire lane back out of the road and recreates it on the next strip.
	# Sorted samples drop the *later* sample when t differs by <5e-6.
	# Reproduce the knot's exact source projection (not lerp-rounded world XY).
	var first_x:=_start(row).dot(axis)
	var delta_x:=_end(row).dot(axis)-first_x
	var mouth_t:float=(mouth-first_x)/delta_x if absf(delta_x)>.06 else INF
	var at_mouth:bool=t<=mouth_t+1e-10 and t>mouth_t-0.000005
	if main and not narrow and at_mouth:
		var alternate := sec.duplicate()
		section(row,rule,t,alternate,deck,true)
		sec["fork_before_mouth"]=alternate
		sec["fork_axis"]=axis*shared
	var main_route:=str(site.get("main_route","I-490"))
	var exact_y := float(deck.call(p,0.0,main_route))
	var width := float(site.lane_m)
	var span := width*float(site.through)*.5
	var shift := _value(site.paint_shift,x,1)
	var mark_mix: Array = site.get("aux_marking_mix",[])
	var aux_marking_mix := extent if mark_mix.is_empty() else _value(mark_mix,x,1)
	var mouth_z := _line_z(site.main_control,mouth,axis,cross)
	var ramp_z := _line_z(site.ramp_control,mouth,axis,cross)
	var offset := (ramp_z-mouth_z)*to_right
	var ramp_half := float(site.get("ramp_half_m",3.5))
	var shoulder := float(site.get("aux_shoulder_m",SHOULDER))
	var aux_lanes := clampi(int(site.get("aux_lane_count",1)),1,2)
	var aux_width := float(site.get("aux_lane_m",width))*aux_lanes
	var normal_shoulder := float(site.get("normal_shoulder_m",3.048))
	var inside_shoulder := float(site.get("inner_shoulder_m",.6096))
	var far_outline := offset+ramp_half
	var gore_at_mouth := maxf(0.0,far_outline-(span+_value(site.paint_shift,mouth,1)+aux_width+shoulder))
	var gore := _gore(site.stations,x,gore_at_mouth)
	var divider := span+shift
	var outer_paint := divider+gore+aux_width*_value(site.stations,x,2)
	var outlined := outer_paint+shoulder
	# A joined strip cannot use a different crown at each row boundary.
	# Master and branch evaluate exactly the same crossfall at the mouth.
	var left: Vector3 = sec.left
	var right: Vector3 = sec.right
	var center: Vector3 = sec.mid
	if main:
		# A small horizontal miter already occurs outside our window; align
		# the complete fork on fixed transverse planes so neither road can
		# own the same pavement where their boundaries are touching.
		var outer := outlined
		if (dist<0.0 and not at_mouth) or narrow:
			# At the bifurcation the auxiliary strip begins at this very
			# cross-section. Both roads own complementary portions until
			# their exterior shoulders peel away.
			outer=lerpf(divider+normal_shoulder,offset-ramp_half,branch_mix)
		var inner := span-shift+inside_shoulder
		# Where the inventory already models four lanes, the fourth can
		# be assigned to regular long dashes without translating its lane.
		var base:Dictionary=sec.lane_meta
		var base_lanes:=int(base.get("inventory_lanes",2))
		var old_span:=float(base.get("paint_span",float(sec.width)-.68))
		var old_shift:=float(base.get("paint_shift",0.0))*sign_uv
		var old_neg:=float(base.get("neg_m",sec.width))
		var old_pos:=float(base.get("pos_m",sec.width))
		var old_variable_span := old_span
		var old_variable_shift := old_shift
		if int(site.far_lanes)>int(site.through) and (x-float(site.stations[before_far_idx][0]))*shared>0.0:
			# Legacy four-lane area has 3 through + the outer exit lane.
			# Internally keep the through paint frame and final AUX stripe.
			old_variable_span = old_span*float(site.through)/maxf(float(site.far_lanes),base_lanes)
			old_variable_shift = old_shift-(old_span-old_variable_span)
		var sample_in := _master_point(p,exact_y,-inner,cross*to_right)
		var sample_out := _master_point(p,exact_y,outer,cross*to_right)
		var mid := _master_point(p,exact_y,0.0,cross*to_right)
		sec.left=left.lerp(sample_out if sign_uv>0.0 else sample_in,extent)
		sec.right=right.lerp(sample_in if sign_uv>0.0 else sample_out,extent)
		sec.mid=center.lerp(mid,extent)
		var width_pos := lerpf(old_pos,outer if sign_uv>0.0 else inner,extent)
		var width_neg := lerpf(old_neg,inner if sign_uv>0.0 else outer,extent)
		var merged := (dist>=0.0 or at_mouth) and not narrow
		var paint_half := lerpf(old_variable_span,span,extent)
		var paint_shift := lerpf(old_variable_shift,shift,extent)
		var lanes := int(site.through) if extent>=.48 or base_lanes==3 or merged else base_lanes
		var ink := PAINT+(SECOND_AUX if aux_lanes==2 else 0) if merged else 0
		var strip_code := int(sign_uv)*(lanes*8+5+ink)
		sec.lane_meta = {
			"pos_m":width_pos,"neg_m":width_neg,"paint_span":paint_half,"paint_shift":paint_shift*sign_uv,
			"inventory_lanes":lanes,"inventory_station":t,"inventory_record":int(site.inventory),
			"source_quality":5,"allow_credit":true,"strip_code":strip_code,"paint_code":strip_code,
			"merge_gore":gore if merged else 0.0,
			"merge_outer_paint":outer_paint-divider if merged else 0.0,
			"merge_paint_mix":aux_marking_mix if merged else 0.0,
			"merge_site":site.id,"merge_aux":merged,"merge_aux_count":aux_lanes if merged else 0,
		}
		sec.width=(width_pos+width_neg)*.5
		if merged:
			# Marks are phased in the actual travel frame, not the arbitrary
			# station origin chosen by a walk of the cartographic graph.
			sec.station=x*to_right
		return
	# Branch joins the transverse mouth with exact complementary edge and
	# copies its longitudinal grade. Fade the original branch crown back in
	# away from this junction; no unrelated highway deck is lifted.
	var ramp_side := 1.0 if (_end(row)-_start(row)).dot(axis)>0.0 else -1.0
	var ref_p := axis*x+cross*_line_z(site.main_control,x,axis,cross)
	var ref_y := float(deck.call(ref_p,0.0,main_route))
	var center_offset := (p-ref_p).dot(cross)*to_right
	var ramp_plus := _master_point(ref_p,ref_y,center_offset+ramp_side*to_right*ramp_half,cross*to_right)
	var ramp_minus := _master_point(ref_p,ref_y,center_offset-ramp_side*to_right*ramp_half,cross*to_right)
	var ramp_mid := _master_point(ref_p,ref_y,center_offset,cross*to_right)
	sec.left=left.lerp(ramp_plus,branch_mix)
	sec.right=right.lerp(ramp_minus,branch_mix)
	sec.mid=center.lerp(ramp_mid,branch_mix)
	# Use actual route travel direction. This is a single auxiliary lane.
	var lane_shift: float = (ramp_half-shoulder-aux_width*.5)*ramp_side*to_right
	var nominal := float(row[6])
	var paint_span := lerpf(nominal-minf(nominal*.16,.68 if aux_lanes>=2 else .32),aux_width*.5,branch_mix)
	var actual_width := lerpf(nominal,ramp_half,branch_mix)
	var branch_code := int(sign_uv)*(8*aux_lanes+5)
	sec.lane_meta = {
		"pos_m":actual_width,"neg_m":actual_width,"paint_span":paint_span,
		"paint_shift":lane_shift*branch_mix,"strip_code":branch_code,"paint_code":branch_code,
		"merge_site":site.id,"merge_aux":false,
	}


static func _master_point(p:Vector2, h:float, off:float, right:Vector2)->Vector3:
	var v:=p+right*off
	return Vector3(v.x,h+CROWN-absf(off)*FALL,v.y)


static func _gore(knots:Array,x:float,at_mouth:float)->float:
	# Negative sentinels denote the exact geometric mouth, not a manual Y
	# or an independently painted fallback lane cage.
	var prev: Array = knots[0]
	for i in range(1,knots.size()):
		var next: Array=knots[i]
		if x<=float(next[0]):
			var a := at_mouth if float(prev[1])<0.0 else float(prev[1])
			var b := at_mouth if float(next[1])<0.0 else float(next[1])
			return lerpf(a,b,clampf((x-float(prev[0]))/(float(next[0])-float(prev[0])),0.0,1.0))
		prev=next
	return maxf(0.0,float(prev[1]))


static func _value(knots:Array,x:float,col:int)->float:
	var prev: Array = knots[0]
	for i in range(1,knots.size()):
		var next: Array=knots[i]
		if x<=float(next[0]):
			return lerpf(float(prev[col]),float(next[col]),
				smoothstep(float(prev[0]),float(next[0]),x))
		prev=next
	return float(prev[col])


static func _line_z(control:Array,x:float,axis:Vector2,cross:Vector2)->float:
	var a: Vector2=control[0]
	var b: Vector2=control[1]
	return lerpf(a.dot(cross),b.dot(cross),(x-a.dot(axis))/(b-a).dot(axis))


static func _start(row:Array)->Vector2:
	return Vector2(row[0],row[1])


static func _end(row:Array)->Vector2:
	return Vector2(row[2],row[3])
