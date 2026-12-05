## Rochester adapter for the reusable road geometry screen. All real roads are
## evaluated; Z level is only a topology key, never an input to grade.
extends RefCounted

const Audit = preload("res://ff27/scripts/roads/road_geometry_auditor.gd")
const SpeedPolicy = preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const EXCLUDED := ["Walkway","El Camino Trail","Parking Lot"]
# The imported pack does not establish design speed / terrain class. Show
# this explicitly in every result and do not reuse posted speed as evidence.
const FREEWAY := {"id":"nysdot-hdm-2-2-60-rolling-screen","max_grade_pct":4.0,
	"design_speed_mph":60.0,"min_radius_m":365.76,"max_bank_pct":8.0,
	"min_crest_k_m_per_pct":20.0,"min_sag_k_m_per_pct":20.0,"bank_review_mps2":1.35,
	"basis":"Assumed 60 mph rolling freeway, 8% bank envelope. NYSDOT HDM Ch. 2 benchmark; design speed and context unverified. K and net-bank checks are game QA."}
const JUNCTION_PROFILE := {"id":"nysdot-hdm-5-9-3-3-screen","min_crossing_angle_deg":60.0,
	"basis":"NYSDOT HDM 5.9.3.3 review guidance for at-grade intersections; sight lines and operations not evaluated."}
const OTHER := {"ramp":9.0,"arterial":8.0,"collector":10.0,"local":12.0,"service":12.0,"unpaved":12.0}


static func scan(roads: Dictionary, sections: Callable, topology: RefCounted, ground_at: Callable=Callable(), new_tile: Callable=Callable(),
		additional_issues:Array=[]) -> Dictionary:
	var started := Time.get_ticks_msec()
	var findings: Array = additional_issues.duplicate()
	var ports: Dictionary = {}
	var seen_junctions := {}
	var counts: Dictionary = {}
	var rows_checked := 0
	var rows_excluded := 0
	var rows_unmeasurable := 0
	var profiles := {}
	for key: String in roads:
		if new_tile.is_valid():new_tile.call()
		for row: Array in roads[key]:
			var route := str(row[7]) if row.size()>9 else ""
			if row.size()<10 or route in EXCLUDED:
				rows_excluded+=1
				continue
			var frames: Array = sections.call(row)
			if frames.size()<2:
				rows_unmeasurable+=1
				continue
			rows_checked+=1
			var heading := Vector2(row[2]-row[0],row[3]-row[1])
			var cls := SpeedPolicy.road_class(row)
			var label := route if not route.is_empty() else "Unnamed road"
			var profile: Dictionary = profiles.get(cls,{})
			if profile.is_empty():
				profile = _profile(cls)
				profiles[cls]=profile
			if ground_at.is_valid():
				findings.append_array(Audit.inspect_terrain(frames,label,str(row[9]),ground_at))
			findings.append_array(Audit.inspect(frames,label,str(row[9]),profile,cls=="freeway"))
			# Sample both sides of exact same-deck, same-route through-ports.
			# Never interpret a normal junction turn or overlapping deck as
			# a through curve. Use the rendered sections, not raw DEM knots.
			if topology==null or heading.length()<8.0 or route.is_empty():
				continue
			for start: bool in [true,false]:
				var edge: Dictionary = frames[0] if start else frames[-1]
				var junction: Dictionary = topology.port(row,start)
				var p := Vector2(junction.point)
				if junction.kind=="junction" and absf(float(junction.grade))<.001:
					var key_ := Vector2i((p*100.0).round())
					if not seen_junctions.has(key_):
						seen_junctions[key_]=true
						var eligible: Array = junction.legs.filter(_ordinary_approach)
						# If any approach is freeway, ramp, trail, or unlabeled,
						# this is not a confidently classified street crossing.
						if eligible.size()==junction.legs.size():
							findings.append_array(Audit.inspect_intersection(eligible,p,
								"junction:%d:%d"%[key_.x,key_.y],JUNCTION_PROFILE))
				if junction.kind!="through" or bool(edge.opening_a if start else edge.opening_b):
					continue
				var arm := _arm_position(frames,start)
				if not arm.is_finite() or p.distance_to(Vector2(edge.mid.x,edge.mid.z))>1.0:
					continue
				var link := "%s:%d,%d,%d" % [route,roundi(p.x*100),roundi(p.y*100),roundi(float(junction.grade)*100)]
				if ports.has(link):
					var old: Dictionary = ports[link]
					if old.id==str(row[9]) and Vector3(old.arm).distance_squared_to(arm)<.01:
						continue
					var center: Dictionary = edge.duplicate()
					var prev := Vector3(old.arm) if start else arm
					var next := arm if start else Vector3(old.arm)
					findings.append_array(Audit.inspect_through(prev,center,next,label,str(row[9]),profile))
					ports.erase(link)
				else:
					ports[link]={"arm":arm,"id":str(row[9])}
	var indexed := Audit.index(findings)
	for values: Array in indexed.bins.values():
		for issue: Dictionary in values:
			counts[issue.code]=int(counts.get(issue.code,0))+1
	indexed.merge({"by_code":counts,"rows_checked":rows_checked,"rows_excluded":rows_excluded,
		"rows_unmeasurable":rows_unmeasurable,"scan_ms":Time.get_ticks_msec()-started})
	return indexed


static func _ordinary_approach(leg: Dictionary) -> bool:
	var name_ := str(leg.route)
	return not name_.is_empty() and name_ not in EXCLUDED and float(leg.length)>=5.0 		and SpeedPolicy.road_class(leg.row) in ["local","collector","arterial"]


static func _profile(cls: String) -> Dictionary:
	if cls=="freeway":
		return FREEWAY
	# Shared geometry screening for the rest, separate from the official
	# freeway reference: ramps and local streets have different design regimes.
	return {"id":"festquest-"+cls+"-grade-screen","max_grade_pct":float(OTHER.get(cls,12.0)),
		"min_crest_k_m_per_pct":2.0,"min_sag_k_m_per_pct":2.0,
		"basis":"Game QA threshold. Road class and design criteria unverified; no DOT compliance conclusion."}


static func _arm_position(frames: Array,start: bool) -> Vector3:
	var a := Vector3(frames[0 if start else frames.size()-1].mid)
	for i in range(1,frames.size()):
		var b := Vector3(frames[i if start else frames.size()-1-i].mid)
		var d := Vector2(a.x-b.x,a.z-b.z).length()
		if d>=9.0:
			return a.lerp(b,9.0/d)
	return Vector3.INF
