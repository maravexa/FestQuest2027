## Verify Clinton's 2+2 WB lane-drop against georeferenced New York controls
## using the same road frames and keyboard-driven sedan as the normal game.
extends "res://tools/verify_rochester_culver_drive.gd"

const Fork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const CLINTON := "Exit 16 Interstate 490 Westbound to South Clinton Avenue"
const ORIGIN := Vector2(986.25,788.80)
const AXIS := Vector2(.46710628,.88420118)
const CROSS := Vector2(-.88420118,.46710628)


func _exercise() -> void:
	Engine.physics_ticks_per_second = 120
	Engine.time_scale = 2.0
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	var deadline := Time.get_ticks_msec() + 65000
	while router.current_map_id != &"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec() > deadline:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var sedan := map.get_node("Sedan") as CharacterBody3D
	_check_lane_frames(map._boot_data)
	if not OS.get_cmdline_user_args().has("sections-only"):
		var through := _world_path([
			Vector2(180,3.3),Vector2(100,3.4),Vector2(40,3.55),Vector2(0,3.7),
			Vector2(-56,3.85),Vector2(-115,3.85),Vector2(-175,3.9),
			Vector2(-235,4.0),Vector2(-290,4.2),Vector2(-335,4.4),
		])
		var turnoff := _world_path([
			Vector2(180,-3.8),Vector2(100,-3.7),Vector2(42,-3.7),Vector2(0,-3.7),
			Vector2(-56,-3.8),Vector2(-114,-3.85),Vector2(-159,-4.8),
			Vector2(-217,-6.1),Vector2(-276,-7.6),Vector2(-306,-8.4),Vector2(-337,-9.2),
		])
		_check_clinton_gps(map,WB)
		_check_clinton_gps(map,CLINTON)
		await _verify_movement(map,player,sedan,through,"Clinton stay westbound",WB,WB,20.0)
		await _verify_movement(map,player,sedan,turnoff,"Clinton exit westbound",WB,CLINTON,17.0)
		# This lower ramp continues another 100 m after the regular
		# exit acceptance path. Its source centerline goes UNDER BIN
		# 1077500 at (766.28,413.64); a short test can miss that bridge.
		var under_walkway:Array=turnoff.duplicate()
		under_walkway.append_array([
			Vector2(824.0,466.60),Vector2(815.29,454.55),Vector2(808.18,447.66),
			Vector2(791.82,434.39),Vector2(776.18,421.65),Vector2(766.28,413.64),
			Vector2(750.91,402.08),Vector2(734.83,386.81),Vector2(721.76,370.82),
		])
		await _drive_route(map,player,sedan,under_walkway,"Clinton lower ramp beneath BIN 1077500",WB,0.0,17.0)
		var ramp_finish:=Vector2(sedan.global_position.x,sedan.global_position.z)
		var bridge_crossing:=Vector2(766.28,413.64)
		# The end control is past a sloped turn. Exact stop distance isn't
		# required; remain on the signed ramp for another 55 m beyond it.
		_check("Clinton remains below the separate walkway and exits on the signed ramp",
			map.route_at(sedan.global_position)==CLINTON and
			(ramp_finish-bridge_crossing).dot(bridge_crossing.direction_to(under_walkway.back()))>55.0)
	tree.quit(0 if _fail == 0 else 1)


func _world_path(controls: Array) -> Array:
	var points: Array = []
	for section: Vector2 in controls:
		points.append(ORIGIN + AXIS*section.x + CROSS*section.y)
	return points


func _check_clinton_gps(map: Node3D, target: String) -> void:
	var start := Vector2(1024.00,860.12)
	var destination := Vector2(834.35,512.0) if target == WB else Vector2(851.06,512.0)
	var at := Vector3(start.x,map._deck_height(start,0.0,WB),start.y)
	var result: Dictionary = map.route_to_waypoint(at,destination)
	var roads: PackedStringArray = result.get("road_names",PackedStringArray())
	var allowed: bool = result.get("status","") == "ok" and roads.size() > 2 and roads[0] == WB and roads[-1] == target
	for name: String in roads:
		allowed = allowed and name in [WB,target]
	_check("Clinton GPS selects only the requested lower-deck branch: "+target,allowed)


func _check_lane_frames(data: RefCounted) -> void:
	var marks := {}
	var separation := {}
	var profiles := {}
	var mouth_sections:=0
	for rows: Array in data.roads.values():
		for row: Array in rows:
			var rule: Dictionary = Fork.get_spec(row)
			if rule.is_empty() or rule.site.id != "clinton_wb_exit":
				continue
			_check("Clinton binds only grade-zero carriageways",absf(float(row[4])) < .001 and absf(float(row[5])) < .001)
			for sec: Dictionary in data._sample_sections(row,{},false):
				var mid: Vector3 = sec.mid
				var station := (Vector2(mid.x,mid.z)-ORIGIN).dot(AXIS)
				var m: Dictionary = sec.lane_meta
				if rule.role == Fork.MAIN:
					for target: int in [150,0,-190]:
						var error := absf(station-float(target))
						if error < float(marks.get(target,{}).get("error",INF)):
							marks[target] = {"error":error,"lane":m}
					if sec.has("fork_before_mouth"):
						mouth_sections+=1
						separation["combined"] = sec
						separation["main"] = sec.get("fork_before_mouth",{})
				elif absf(station+302.0)<.05:
					separation["exit"] = sec
				if absf(float(row[4])) > .001 or absf(float(row[5])) > .001:
					profiles[str(row[9])] = true
	_check("Clinton has one canonical mouth, not two changes of shoulder 2.4 mm apart",mouth_sections==1)
	_check("No upper street became a fork surface",profiles.is_empty())
	for target: int in [150,0,-190]:
		var record: Dictionary = marks.get(target,{})
		var m: Dictionary = record.get("lane",{})
		var ink := absi(int(m.get("strip_code",0)))
		_check("Clinton %.0fm: two through plus two independently painted exit lanes" % target,
			float(record.get("error",INF)) < 6.0 and int(m.get("inventory_lanes",0))==2
			and int(m.get("merge_aux_count",0))==2 and (ink & Fork.SECOND_AUX)!=0
			and absf(float(m.get("paint_span",0.0))*2.0-7.498)<.03
			and absf(float(m.get("merge_outer_paint",0.0))-float(m.get("merge_gore",0.0))-7.498)<.04)
		if target in [0,150]:
			_check("Clinton auxiliary marks change at Averill, station %.0fm" % target,
				float(m.get("merge_paint_mix",-1.0)) == (1.0 if target == 0 else 0.0))
	if separation.size()!=3 or separation.main.is_empty():
		_check("Clinton has exact shared and independent 2-lane mouth sections",false)
		return
	var trunk := _edge(separation.main,-CROSS)
	var entry := _edge(separation.exit,CROSS)
	var outer := _edge(separation.exit,-CROSS)
	var common := _edge(separation.combined,-CROSS)
	_check("Clinton main/exit weld at the actual mouth (%.3f/%.3fm)" % [trunk.distance_to(entry),outer.distance_to(common)],
		trunk.distance_to(entry)<.026 and outer.distance_to(common)<.026)
	var ramp_code := absi(int(separation.exit.lane_meta.get("strip_code",0)))
	_check("Clinton independent exit keeps a two-lane divider",(ramp_code/8)%8 == 2)


func _edge(sec: Dictionary, side: Vector2) -> Vector3:
	var a: Vector3 = sec.left
	var b: Vector3 = sec.right
	return a if Vector2(a.x-b.x,a.z-b.z).dot(side)>0.0 else b
