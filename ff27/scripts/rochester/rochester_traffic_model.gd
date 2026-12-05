## Offline relative traffic-pressure bands for the Rochester map, not live data.
## Public NYSDOT/GTC evidence and game assumptions are separated in the project docs.
extends RefCounted

const StreetClasses = preload("res://ff27/data/rochester/rochester_street_paint_ids.gd")
const STEP_MINUTES := 15
const MINUTES_PER_DAY := 24 * 60
const BUCKETS_PER_DAY := 96
const MIN_SEGMENT_M := 0.06
const VEHICULAR_SUFFIX := ["st","street","rd","road","ave","avenue","blvd","boulevard",
	"way","dr","drive","ter","terrace","cir","circle","ct","court","pl","place","ln","lane",
	"pkwy","parkway","cres","crescent","run","sq","square","xing","crossing","ext","extension"]
const SLOW_PRESSURE := 0.63
const JAM_PRESSURE := 0.79
const PALETTE_PRESSURE := [0.18,0.41,SLOW_PRESSURE,0.69,0.74,JAM_PRESSURE,0.88,0.96]
const DOWNTOWN := Vector2(320.0,-205.0)
const CAN_OF_WORMS := Vector2(5330.0,1240.0)
const INNER_LOOP := Vector2(-885.0,-340.0)
enum Band {FREE, SLOW, JAM}
enum Road {NONE, COLLECTOR, ARTERIAL, HIGHWAY, RAMP, LOCAL}

var _groups: Array[Array] = []
var _profiles: Array[Vector4] = []
var _group_shades := PackedInt32Array()
var _group_rows: Array[Array] = []
var _revision := 0
var _cached_key := -1
var _cached := {}


## Build from the same rows as the map and drivable network, after authoring.
## No geometry merge: the map gets the same fragment endpoints and carriageways.
func build(tile_rows: Dictionary) -> int:
	_groups.clear()
	_profiles.clear()
	_group_shades.clear()
	_group_rows.clear()
	_cached_key = -1
	_cached = {}
	var seen := {}
	var profile_ids := {}
	var count := 0
	for entries: Variant in tile_rows.values():
		if not entries is Array:
			continue
		for raw: Variant in entries:
			if not raw is Array or raw.size()<10:
				continue
			var row: Array = raw
			var p := Vector2(float(row[0]),float(row[1]))
			var q := Vector2(float(row[2]),float(row[3]))
			if not p.is_finite() or not q.is_finite() or p.distance_squared_to(q)<MIN_SEGMENT_M*MIN_SEGMENT_M:
				continue
			var name := str(row[7])
			var kind := _kind(row,name)
			if kind==Road.NONE:
				continue
			var directions := _directions(row)
			if directions==0:
				continue
			var key := [p,q,float(row[4]),float(row[5]),str(row[9]),directions]
			if seen.has(key):
				continue
			seen[key]=true
			var coefficients := _compile(p,q,name,kind,directions)
			# Pressure bands don't imply hundredth-unit accuracy. Coarsen
			# equivalent roads into cheap shared classifications.
			var bins := Vector4i(coefficients*100.0+Vector4(0.5,0.5,0.5,0.5))
			var profile_id := int(profile_ids.get(bins,-1))
			if profile_id<0:
				profile_id=_profiles.size()
				profile_ids[bins]=profile_id
				_profiles.append(Vector4(bins)*0.01)
				_groups.append([])
				_group_shades.append(-1)
				_group_rows.append([])
			var geometry := _groups[profile_id]
			geometry.append([p,q,kind])
			count+=1
	return count


## Day zero is 2027-08-01, a Sunday. Day numbers are independent of real time.
## Snapshot is shared read-only during a 15-game-minute bucket.
## Rows are [Vector2 from, Vector2 to, integer Band, integer Road kind, shade 0..8].
func snapshot(local_day_index: int, local_minutes: float) -> Dictionary:
	var minute := local_minutes if is_finite(local_minutes) else 0.0
	var day := posmod(local_day_index+floori(minute/MINUTES_PER_DAY),7)
	var bucket := floori(fposmod(minute,MINUTES_PER_DAY)/STEP_MINUTES)
	var key := day*BUCKETS_PER_DAY+bucket
	if key==_cached_key:
		return _cached
	var hour := (bucket*STEP_MINUTES+STEP_MINUTES*0.5)/60.0
	var profile := _profile(day,hour)
	var factors := Vector4(profile.x,profile.y,profile.z,profile.x*profile.w)
	var result: Array[Array] = []
	for i in _profiles.size():
		var shade := _shade(_profiles[i].dot(factors))
		if _group_shades[i]!=shade:
			_group_shades[i]=shade
			_group_rows[i]=_render_group(_groups[i],shade)
		result.append_array(_group_rows[i])
	result.make_read_only()
	_revision+=1
	_cached_key=key
	_cached={"revision":_revision,"segments":result}
	_cached.make_read_only()
	return _cached


# Each group keeps only its last immutable color rows. Unchanged groups
# contribute already-built rows with no per-fragment pressure work. Retaining
# one result snapshot cannot mutate its rows on a later game clock update.
## Same authored demand as the map overlay, without compiling all overlay
## draw rows during the first drive just to sample a nearby traffic seed.
static func activity_for(row:Array,local_day:int,local_minutes:float)->float:
	var name:=str(row[7])
	var kind:=_kind(row,name)
	var directions:=_directions(row)
	if directions==0 or kind<0:
		return 0.0
	var minute:=fposmod(local_minutes,MINUTES_PER_DAY)
	var hour:=(floorf(minute/STEP_MINUTES)*STEP_MINUTES+STEP_MINUTES*0.5)/60.0
	var profile:=_profile(posmod(local_day+floori(local_minutes/MINUTES_PER_DAY),7),hour)
	return _compile(Vector2(row[0],row[1]),Vector2(row[2],row[3]),name,kind,directions).dot(
		Vector4(profile.x,profile.y,profile.z,profile.x*profile.w))


static func _render_group(geometry: Array, shade: int) -> Array:
	var lines := []
	lines.resize(geometry.size())
	var band := floori(float(shade)/3.0)
	for i in geometry.size():
		var geo: Array = geometry[i]
		# Unknown local counts never masquerade as observed congestion.
		var cap_local := band!=Band.FREE and int(geo[2])==Road.LOCAL
		var line := [geo[0],geo[1],Band.FREE if cap_local else band,geo[2],2 if cap_local else shade]
		line.make_read_only()
		lines[i]=line
	return lines


static func _shade(pressure: float) -> int:
	for i in PALETTE_PRESSURE.size():
		if pressure<float(PALETTE_PRESSURE[i]):
			return i
	return PALETTE_PRESSURE.size()


## x: daily demand, y/z: directional AM/PM shares, w: bottleneck influence.
static func _profile(day: int, hour: float) -> Vector4:
	var activity := smoothstep(5.0,8.0,hour)*(1.0-smoothstep(19.0,24.0,hour))
	if day==0 or day==6:
		var shopping := smoothstep(8.0,11.5,hour)*(1.0-smoothstep(15.5,20.0,hour))
		return Vector4(0.09+0.29*activity+(0.18 if day==6 else 0.13)*shopping,0.0,0.0,0.23)
	var morning := smoothstep(5.6,7.65,hour)*(1.0-smoothstep(8.35,10.0,hour))
	var evening := smoothstep(14.65,16.65,hour)*(1.0-smoothstep(17.35,19.75,hour))
	return Vector4(0.09+0.32*activity+0.41*morning+0.49*evening,
		morning,evening,0.22+0.78*maxf(morning,evening))


static func _compile(p: Vector2, q: Vector2, name: String, kind: int, directions: int) -> Vector4:
	var mid := (p+q)*0.5
	var from_center := mid-DOWNTOWN
	var distance := from_center.length()
	var urban := 1.0-smoothstep(1800.0,7800.0,distance)
	var into_city := -(q-p).normalized().dot(from_center.normalized())
	var radial := smoothstep(280.0,1100.0,distance)
	# A shared two-way centerline shows the busier direction. Two separate
	# carriageways keep their opposite, simultaneous morning/evening states.
	var am := maxf(0.0,into_city if directions==1 else (-into_city if directions==2 else absf(into_city)))
	var pm := maxf(0.0,-into_city if directions==1 else (into_city if directions==2 else absf(into_city)))
	var base := 0.54
	var direction_bias := 0.05
	var hot := 0.0
	match kind:
		Road.HIGHWAY:
			base=0.64+urban*0.14
			direction_bias=0.175
			if name=="I-490":
				hot=0.085*_influence(mid,CAN_OF_WORMS,1500.0)+0.095*_influence(mid,INNER_LOOP,1150.0)
			elif name in ["I-590","S-590"]:
				hot=0.10*_influence(mid,CAN_OF_WORMS,1150.0)
		Road.RAMP:
			base=0.66+urban*0.16
			direction_bias=0.12
			hot=0.13*maxf(_influence(mid,CAN_OF_WORMS,550.0),_influence(mid,INNER_LOOP,420.0))
		Road.ARTERIAL:
			base=0.49+urban*0.25
			direction_bias=0.09
			if name=="South Avenue":
				# Bounded downtown approach, not the entire named street.
				hot=0.10*_influence(mid,DOWNTOWN,1000.0)
		Road.COLLECTOR:
			base=0.40+urban*0.05
		Road.LOCAL:
			base=0.40+urban*0.09
			direction_bias=0.025
	return Vector4(base,am*direction_bias*radial,pm*direction_bias*radial,hot)


static func _influence(point: Vector2, center: Vector2, radius: float) -> float:
	return 1.0-smoothstep(radius*0.28,radius,point.distance_to(center))


static func _kind(row: Array, name: String) -> int:
	if row.size()>10 and row[10] is Dictionary:
		var author: Dictionary = row[10]
		match str(author.get("kind","")):
			"parking","path":
				return Road.NONE
			"local":
				return Road.LOCAL if _named_local(name) else Road.NONE
			"collector":
				return Road.COLLECTOR
			"arterial":
				return Road.ARTERIAL
			"highway":
				return Road.HIGHWAY
			"ramp":
				return Road.RAMP
	if name.begins_with("I-") or name in ["S-390","S-590","SH-940T"]:
		return Road.HIGHWAY
	if name in ["Lake Avenue","Lake Ave","SH-940M"]:
		return Road.ARTERIAL
	var source := str(row[9])
	var street_class := int(StreetClasses.CLASS_BY_ID.get(source,-1))
	if street_class==3:
		return Road.RAMP
	if name=="Park Avenue":
		return Road.COLLECTOR
	if street_class==1:
		return Road.ARTERIAL
	if street_class==2 and _named_local(name):
		return Road.LOCAL
	# New tiles may legitimately postdate the bundled class catalog. Accept
	# only familiar road-like labels from numbered source IDs; never override
	# a classified non-public/unknown road or turn a connector into a local.
	if street_class==-1 and source.is_valid_int():
		if _signed_arterial(name):
			return Road.ARTERIAL
		if float(row[6])>=4.0 and _named_local(name):
			var label := name.to_lower().strip_edges()
			var tail := label.get_slice(" ",label.get_slice_count(" ")-1).trim_suffix(".")
			if tail in VEHICULAR_SUFFIX:
				return Road.LOCAL
	return Road.NONE


static func _signed_arterial(name: String) -> bool:
	for prefix: String in ["S-","US-","U-","NY-"]:
		if name.begins_with(prefix) and name.length()>prefix.length():
			return name.substr(prefix.length(),1).is_valid_int()
	return false


static func _named_local(name: String) -> bool:
	var label := name.to_lower().strip_edges()
	if label in ["","unnamed","unknown","no name","road","ramp","connecting road","local road","none"]:
		return false
	for word in label.replace("-"," ").replace("/"," ").split(" ",false):
		if word in ["parking","driveway","service","alley","walkway","pedestrian","trail","path","bike","bicycle"]:
			return false
	return true


## Bit 0 is original forward, bit 1 is reverse. Authored directions take precedence.
static func _directions(row: Array) -> int:
	var direction := str(row[8]).strip_edges().to_upper()
	var f := direction in ["","FT"]
	var r := direction in ["","TF"]
	if row.size()>10 and row[10] is Dictionary:
		var author: Dictionary = row[10]
		f=int(author.get("lanes_forward",int(f)))>0
		r=int(author.get("lanes_reverse",int(r)))>0
	return int(f)+int(r)*2
