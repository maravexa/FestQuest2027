## Production-menu drive checks for I-490 at Culver and Monroe.
## XY anchors are in projected metres, sampled from the shipped road graph.
## The AI test driver supplies only keyboard actions after placing the car.
extends "res://tools/verify_festquest_rochester.gd"

const WB := "I-490"
const EXIT := "Exit 19 Interstate 490 Westbound to Culver Road"
const ENTRANCE := "Culver Road to Interstate 490 Eastbound"
const WEST_ENTRANCE := "Culver Road to Interstate 490 Westbound"
const MONROE_EXIT := "Exit 18 Interstate 490 Westbound to Monroe Avenue"
const MONROE_EB_ENTRANCE := "Monroe Avenue to Interstate 490 Eastbound"
const CULVER_EB_EXIT := "Exit 19 Interstate 490 Eastbound to Culver Road"

const THROUGH := [
	Vector2(3690.0, 1085.33), Vector2(3632.98, 1093.93), Vector2(3556.73, 1103.82),
	Vector2(3410.22, 1119.33), Vector2(3328.0, 1126.64), Vector2(3229.02, 1135.45),
	Vector2(3103.62, 1147.49), Vector2(3072.0, 1150.31), Vector2(3039.0, 1153.25),
]
const EXIT_ROUTE := [
	Vector2(3690.0, 1085.33), Vector2(3632.98, 1093.93), Vector2(3556.73, 1103.82),
	Vector2(3410.22, 1119.33), Vector2(3355.49, 1117.65), Vector2(3328.0, 1117.70),
	Vector2(3290.29, 1117.76), Vector2(3228.27, 1119.97), Vector2(3185.57, 1124.11),
	Vector2(3093.16, 1132.94), Vector2(3072.0, 1134.95), Vector2(3047.0, 1137.32),
]
const ENTRY_ROUTE := [
	Vector2(3027.0, 1185.02), Vector2(3072.0, 1180.48), Vector2(3102.86, 1177.37),
	Vector2(3143.02, 1173.71), Vector2(3226.14, 1170.82), Vector2(3304.24, 1166.99),
	Vector2(3328.0, 1164.52), Vector2(3380.27, 1159.10), Vector2(3428.9, 1157.82),
	Vector2(3500.10, 1150.77), Vector2(3552.09, 1143.59), Vector2(3584.0, 1137.23),
	Vector2(3630.0, 1128.06),
]
const WEST_ENTRY_ROUTE := [
	Vector2(2984.0, 1143.65), Vector2(2901.11, 1152.04), Vector2(2816.0, 1164.19),
	Vector2(2790.25, 1167.86), Vector2(2729.30, 1180.32), Vector2(2660.0, 1186.73),
	Vector2(2594.03, 1192.83), Vector2(2560.0, 1196.17), Vector2(2535.0, 1198.62),
]
const MONROE_EXIT_ROUTE := [
	Vector2(2670.0, 1185.81), Vector2(2594.03, 1192.83), Vector2(2560.0, 1196.17),
	Vector2(2527.65, 1199.34), Vector2(2510.42, 1201.04), Vector2(2451.57, 1201.11),
	Vector2(2357.75, 1205.22), Vector2(2312.79, 1205.95), Vector2(2304.0, 1206.59),
	Vector2(2268.98, 1209.15), Vector2(2236.55, 1212.71), Vector2(2220.0, 1214.56),
]
const EB_LINK := [
	Vector2(2308.0, 1249.55), Vector2(2334.41, 1246.41), Vector2(2397.53, 1237.57),
	Vector2(2477.44, 1222.47), Vector2(2523.03, 1217.21), Vector2(2560.0, 1213.76),
	Vector2(2594.63, 1210.52), Vector2(2606.22, 1209.44), Vector2(2710.78, 1208.21),
	Vector2(2805.77, 1205.80), Vector2(2868.96, 1199.52), Vector2(2901.63, 1196.19),
	Vector2(2980.0, 1189.28),
]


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
			_check("normal menus enter Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var sedan := map.get_node("Sedan") as CharacterBody3D
	var args := OS.get_cmdline_user_args()
	if args.has("east-link"):
		_check_gps(map, EB_LINK, MONROE_EB_ENTRANCE, CULVER_EB_EXIT, [WB])
		await _verify_movement(map, player, sedan, EB_LINK, "Monroe entrance to Culver exit eastbound", MONROE_EB_ENTRANCE, CULVER_EB_EXIT, 18.0)
		tree.quit(0 if _fail == 0 else 1)
		return
	if args.has("monroe-exit"):
		_check_gps(map, MONROE_EXIT_ROUTE, WB, MONROE_EXIT)
		await _verify_movement(map, player, sedan, MONROE_EXIT_ROUTE, "Monroe take Exit 18 westbound", WB, MONROE_EXIT, 18.0)
		tree.quit(0 if _fail == 0 else 1)
		return
	if args.has("west-entrance"):
		_check_gps(map, WEST_ENTRY_ROUTE, WEST_ENTRANCE, WB)
		await _verify_movement(map, player, sedan, WEST_ENTRY_ROUTE, "Culver merge westbound", WEST_ENTRANCE, WB, 18.0)
		tree.quit(0 if _fail == 0 else 1)
		return
	_check_gps(map, THROUGH, WB, WB)
	_check_gps(map, EXIT_ROUTE, WB, EXIT)
	_check_gps(map, ENTRY_ROUTE, ENTRANCE, WB)
	await _verify_movement(map, player, sedan, THROUGH, "Culver stay westbound", WB, WB, 22.0)
	await _verify_movement(map, player, sedan, EXIT_ROUTE, "Culver take Exit 19 westbound", WB, EXIT, 15.0)
	await _verify_movement(map, player, sedan, ENTRY_ROUTE, "Culver merge eastbound", ENTRANCE, WB, 15.0)
	tree.quit(0 if _fail == 0 else 1)


func _verify_movement(map: Node3D, player: CharacterBody3D, sedan: CharacterBody3D,
		way: Array, label: String, from_road: String, to_road: String, initial_speed: float) -> void:
	await _drive_route(map, player, sedan, way, label, from_road, 0.0, initial_speed)
	var final := Vector2(sedan.global_position.x, sedan.global_position.z)
	_check("%s arrives on the correct branch: %s" % [label, to_road],
		final.distance_to(way.back()) <= 3.6 and map.route_at(sedan.global_position) == to_road)


func _check_gps(map: Node3D, way: Array, from_road: String, to_road: String, via: Array = []) -> void:
	var start: Vector2 = way.front()
	var destination: Vector2 = way.back()
	var origin := Vector3(start.x, map._deck_height(start, 0.0, from_road), start.y)
	var target: float = map._deck_height(destination, 0.0, to_road)
	var result: Dictionary = map._boot_data.road_router.route(origin, destination, target)
	var names: PackedStringArray = result.get("road_names", PackedStringArray())
	var unique := {}
	var allowed: Dictionary = {}
	for name: String in [from_road, to_road] + via:
		allowed[name] = true
	for name: String in names:
		unique[name] = true
	_check("I-490 GPS %s → %s has only legal traversed links: %s" % [from_road, to_road, str(unique.keys())],
		result.get("status") == "ok" and names.size() >= 2 and names[0] == from_road
		and names[names.size() - 1] == to_road and unique == allowed)
