## Integration test: start the shipped map, select a street pin while paused,
## exercise the owner's movement inputs and both presentations. No mock roads.
extends "res://tools/verify_festquest_rochester.gd"

const Nav = preload("res://ff27/scripts/rochester/rochester_navigation.gd")

func _exercise()->void:
	var tree:=get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:MapRouter=shell.get_node("MapRouter")
	var start:=Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-start>65_000:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var nav:CanvasLayer=map._navigation
	map._update_drive_hud(player)
	_check("M opens the real map in a paused scene",map.open_rochester_map() and tree.paused)
	var chosen:=Nav.SOUTH_BROAD_PAINT_PILOT
	_check("choose the South & Broad waypoint while paused",nav.set_waypoint(chosen,"South & Broad"))
	var route:PackedVector2Array=nav._map_view._route
	var heights:PackedFloat32Array=nav._route_progress._heights
	var origin:Vector2=nav.current_map_position()
	var length:float=nav._route_route_m
	_check("the production click uses a connected street route, longer than a straight line",
		nav._route_status=="ok" and route.size()>8 and length>origin.distance_to(chosen)+20.0)
	_check("map and minimap use the same route with routed mileage",
		nav._minimap._route==route and nav._waypoint_readout.text.contains("South & Broad")
		and nav._waypoint_readout.text.contains(" mi") and not nav._waypoint_readout.text.contains("straight-line"))
	if route.size()<8 or heights.size()!=route.size():
		nav.close_map()
		tree.quit(1)
		return
	nav.close_map()
	var halfway:=clampi(route.size()/4,3,13)
	for i in range(1,halfway+1):
		var at:=route[i]
		nav.update_navigation(Vector3(at.x,heights[i],at.y),Vector2.UP,"Central Business District","")
	_check("following the route trims driven streets and reduces real remaining distance",
		nav._route_route_m<length-15.0 and nav._minimap._route.size()<route.size()
		and nav._minimap._route==nav._map_view._route and nav._gps_banner.visible)
	var detour_xy:=Nav.PARK_AVENUE_PILOT
	var detour:=Vector3(detour_xy.x,map._deck_height(detour_xy,0.0,"Park Avenue"),detour_xy.y)
	nav.update_navigation(detour,Vector2.UP,"Neighborhood of the Arts","Park Avenue")
	_check("a one-frame excursion does not immediately discard the route",
		nav._off_route_since>=0 and not nav._route_result_origin.is_equal_approx(detour))
	nav._off_route_since=Time.get_ticks_msec()-900
	nav.update_navigation(detour,Vector2.UP,"Neighborhood of the Arts","Park Avenue")
	_check("a sustained missed turn builds a new legal route from the current road",
		nav._route_result_origin.is_equal_approx(detour) and nav._route_status=="ok"
		and nav._map_view._route[0].distance_to(detour_xy)<45.0 and nav._waypoint==chosen)
	var unreachable:=Vector2.INF
	for target:Vector2 in [Vector2(-8950,-5930),Vector2(8800,-5900),Vector2(-8900,5950),Vector2(8700,6030)]:
		if map.route_to_waypoint(detour,target).get("status")=="off_network":
			unreachable=target
			break
	_check("real sparse outskirts offer an in-bounds off-network case",unreachable.is_finite())
	if unreachable.is_finite():
		nav.set_waypoint(unreachable)
		_check("an off-network pin stays visible but never draws pretend directions or mileage",
			nav._waypoint==unreachable and nav._map_view._route.is_empty() and nav._minimap._waypoint_distance.is_empty()
			and nav._waypoint_readout.text.contains("No nearby road") and not nav._gps_banner.visible)
	nav.clear_waypoint()
	_check("Clear removes both markers, paths and turn banner",
		nav._waypoint==Vector2.INF and nav._map_view._route.is_empty() and nav._minimap._route.is_empty()
		and not nav._gps_banner.visible)
	tree.quit(0 if _fail==0 else 1)
