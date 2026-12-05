extends Node
## Render from the shipped menu and character selection, with real streamed cells, on a
## private display. Never run against a player's save. These are repeatable inspection
## positions, *not* a test of steering physics or actual-device FPS. See the runner.
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	var tree := get_tree()
	var scratch := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if scratch.is_empty() or not OS.get_user_data_dir().begins_with(scratch+"/"):
		tree.quit(2)
		return
	var density := OS.get_environment("FQ_TERRAIN_TIER")
	if density in ["0","1","2"]:
		VideoSettings.set_value(&"terrain_density",int(density))
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press("Enter the Overworld")
	await tree.scene_changed
	_press("Start Game")
	await tree.scene_changed
	var router: MapRouter = tree.current_scene.get_node("MapRouter")
	var controller := tree.current_scene.get_node("OverworldController")
	while router._transitioning or router.current_map_id != &"fq_rochester" or controller._booting:
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	if OS.get_environment("FQ_ROAD_AUDIT_DOT")=="1":
		await _capture_dot(map,scratch)
		return

	var profile := OS.get_environment("FQ_ROCHESTER_RENDER_TIER")
	if profile in ["0","1","2"]:
		VideoSettings.set_value(&"rochester_rendering",int(profile))
	var clock := tree.current_scene.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	var configured_shadows := OS.get_environment("FQ_ART_SHADOWS")
	if configured_shadows in ["0","1","2"]:
		VideoSettings.set_value(&"shadow_quality",int(configured_shadows))
	if OS.get_environment("FQ_ART_MSAA") == "2":
		get_viewport().msaa_3d = Viewport.MSAA_2X
	VideoSettings.set_value(&"object_shadows", true)
	VideoSettings.apply_object_shadows_to_tree(tree)
	clock.skip_to_phase(&"noon")
	if OS.get_environment("FQ_AUDIT_KEEP_FOG")!="1":
		clock.set_fog_enabled(false)

	player.set_physics_process(false)
	# The test avatar anchors tile streaming at the camera. It must not
	# obscure the external view or cast an implausible nearby shadow.
	player.hide()
	var camera := Camera3D.new()
	map.add_child(camera)
	camera.fov = 62.0
	camera.near = 0.12
	camera.current = true
	# name, eye XZ, look-at XZ, name, grade, height above eye deck, target height offset, time
	var shots := [
		["arrival",Vector2(-114.8,-272.8),Vector2(-104.0,-282.5),"West Main Street",0,2.05,-1.75,"noon"],
		["rear-west-main",Vector2(-119.7,-265.8),Vector2(-111.0,-277.5),"West Main Street",0,1.2,-1.4,"noon"],
		["curb-park-low",Vector2(2124.5,384.8),Vector2(2150.5,390.5),"Park Avenue",0,2.08,-1.1,"noon"],
		["01-sidewalk", Vector2(-126,-268), Vector2(-91,-279), "West Main Street",0,1.65,-2.5,"noon"],
		["02-four-way", Vector2(-119,-276), Vector2(-75,-288), "West Main Street",0,2.3,-1,"noon"],
		["03-junction-oblique", Vector2(-116,-259), Vector2(-86,-286), "West Main Street",0,13,-12.7,"noon"],
		["04-residential", Vector2(2119,382), Vector2(2162,397), "Park Avenue",0,2.3,-1.2,"noon"],
		["11-oxford-paint",Vector2(2120,403),Vector2(2150,393),"Park Avenue",0,16.0,-13.0,"noon"],
		["12-state-dashes",Vector2(-441,-914),Vector2(-389,-856),"State Street",0,6.0,-3.5,"noon"],
		["05-ramp-merge", Vector2(-27,148), Vector2(31,166), "to Interstate 490 Eastbound",0,2.6,-1.2,"noon"],
		["downtown-i490-lanes", Vector2(83,179), Vector2(185,193),"I-490",0,5.0,-4.4,"noon"],
		["06-overpass-upper", Vector2(5296.48,1229.01), Vector2(5340,1244), "I-490",1,1.7,-0.7,"noon"],
		["07-overpass-lower", Vector2(5292.57,1237.45), Vector2(5329,1229.7), "S-590",0,1.7,0.45,"noon"],
		["08-highway-curve", Vector2(5430,1296), Vector2(5520,1337), "I-490",0,3,-1.9,"noon"],
		["09-streetlight",Vector2(-126,-268),Vector2(-85,-285),"West Main Street",0,1.7,-1.2,"midnight"],
		["10-lamp-pool",Vector2(-107,-271.5),Vector2(-106.3,-283.3),"West Main Street",0,2.6,-2.25,"midnight"],
	]
	if OS.get_environment("FQ_ROAD_AUDIT_CORRIDOR") == "1":
		# Matching before/after cameras use the same XZ, optics and solar time.
		# Negative grade selects terrain for views below a bridge; deck views
		# follow the drive surface so a corrected bridge stays in frame.
		shots = [
			["broad-west-cockpit",Vector2(203,-185.8),Vector2(318,-191),"S-31",0.60,1.49,-1.3,"noon"],
			["broad-east-cockpit",Vector2(384,-195.4),Vector2(263,-188),"S-31",0.24,1.49,-1.1,"noon"],
			["broad-river-south",Vector2(260,-124),Vector2(264,-189),"",-1,2.30,8.5,"noon"],
			["broad-river-north",Vector2(289,-223),Vector2(275,-189),"",-1,3.60,7.0,"noon"],
			["south-ramp-lower",Vector2(491,375),Vector2(519,399),"South Avenue to Interstate 490 Eastbound",0,1.49,-0.5,"noon"],
			["south-ramp-upper",Vector2(512.8,382.5),Vector2(520,430),"South Avenue",0.13,2.2,-2.0,"noon"],
			["south-ramp-overview",Vector2(485,443),Vector2(515,398),"",-1,35.0,-32.0,"noon"],
			["south-broad-frontages",Vector2(421,-211),Vector2(395,-174),"",-1,12.0,-9.0,"noon"],
			["south-brick-frontages",Vector2(375.4,-297.45),Vector2(393.94,-302.8),"",-1,2.6,0.4,"noon"],
			["east-broad-commercial",Vector2(473.78,-205.03),Vector2(478.03,-186.27),"",-1,2.6,1.0,"noon"],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_CIVIC")=="1":
		shots=[
			["veterans-arch",Vector2(-480,-4473),Vector2(-491,-4431.6),"",-1,23.0,5.5,"noon"],
			["park-ave-footprints",Vector2(2120,393),Vector2(2190,407),"Park Avenue",0,9.1,-4.9,"noon"],
			["charlotte-buildings",Vector2(618,-11524),Vector2(652,-11583),"Lake Avenue",0,2.4,-1.0,"noon"],
			["park-night-streetscape",Vector2(2119,384),Vector2(2170,392),"Park Avenue",0,2.4,-1.0,"midnight"],
		]
		var signals:Node=map._signal_network
		if is_instance_valid(signals) and not signals.sites.is_empty():
			var sites:Array=signals.sites.values()
			sites.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
				return Vector2(a.center.x,a.center.z).distance_squared_to(Vector2.ZERO)<Vector2(b.center.x,b.center.z).distance_squared_to(Vector2.ZERO))
			var sample:Dictionary=sites[0]
			var center:Vector3=sample.center
			var stop:Array=sample.stops.values()[0]
			var mid:Vector3=(stop[0]+stop[1])*0.5
			var approach:=Vector2(mid.x-center.x,mid.z-center.z).normalized()
			var lateral:=Vector2(approach.y,-approach.x)
			var target:=Vector2(center.x,center.z)
			shots.append(["verified-city-signal",target+approach*32.0+lateral*2.2,target,"",-1,2.2,-1.1,"midnight"])
	if OS.get_environment("FQ_ROAD_AUDIT_TERRAIN")=="1":
		for vista:Array in [
			["lower-gorge-terrain",Vector2(-1040,-2850),Vector2(-1134,-3002),35.0,-27.0],
			["cobbs-hill-terrain",Vector2(3370,1398),Vector2(3520,1509),22.0,3.0],
			["high-falls-terrain",Vector2(-71,-869),Vector2(-49,-956),12.0,-9.0],
			["canal-terrain",Vector2(-3338,4280),Vector2(-3160,4221),17.0,-3.0],
		]:
			var base_y:float=map.elevation_at(vista[1].x,vista[1].y)
			var target_y:float=map.elevation_at(vista[2].x,vista[2].y)
			shots.append([vista[0],vista[1],vista[2],"",-1,vista[3],target_y+vista[4]-base_y-vista[3],"noon"])
	if OS.get_environment("FQ_ROAD_AUDIT_DIVIDERS")=="1":
		shots.append_array([
			["i490-central-divider",Vector2(-169,99),Vector2(-148,94),"I-490",0,2.35,-0.60,"noon"],
			["i490-east-rigid-divider",Vector2(7204,3439),Vector2(7230,3437),"I-490",0,3.8,-2.0,"noon"],
			["ny590-steel-terminal",Vector2(5697.5,-3943),Vector2(5691,-3935),"S-590",0,1.8,-1.25,"noon"],
		])
	if OS.get_environment("FQ_ROAD_AUDIT_BRIDGES")=="1":
		# Same crossing and lower carriageway as the real two-tier car drive.
		shots.append(["north-street-under-deck",Vector2(901.15,-1016.96),Vector2(863,-1013),"I-490",0,1.6,2.2,"noon"])
		shots.append(["north-street-lower-approach",Vector2(928.0,-1019.77),Vector2(878,-1014.8),"I-490",0,1.7,1.25,"noon"])
		shots.append(["north-street-wing-seat",Vector2(898.0,-1014.0),Vector2(887.8,-1028.2),"I-490",0,1.6,1.85,"noon"])
		var under_eye:=Vector2(-587,-130)
		var under_y:float=map.elevation_at(under_eye.x,under_eye.y)+1.7
		shots.append(["i490-west-main-underpass",under_eye,Vector2(-571,-129),"",-1,1.7,158.8-under_y,"noon"])
		var east_eye:=Vector2(192,197)
		var east_y:float=map.elevation_at(east_eye.x,east_eye.y)+1.6
		shots.append(["i490-exchange-bridge-frame",east_eye,Vector2(207,200),"",-1,1.6,159.1-east_y,"noon"])
		shots.append(["west-main-city-night",Vector2(-126,-268),Vector2(-85,-285),"West Main Street",0,1.7,-1.2,"midnight"])
	if OS.get_environment("FQ_ROAD_AUDIT_FORD")=="1":
		shots.append(["ford-exchange-approach",Vector2(-280.3,1129.0),Vector2(-179,1220),"Ford Street",0,1.75,-1.8,"noon"])
		var bank := Vector2(-273,1219)
		var bank_y: float = map.elevation_at(bank.x,bank.y)+5.4
		shots.append(["ford-river-profile",bank,Vector2(-220,1183),"",-1,5.4,160.6-bank_y,"noon"])
	if OS.get_environment("FQ_ROAD_AUDIT_GATES")=="1":
		shots.append(["gates-westbound-three-decks",Vector2(-5535,-792),Vector2(-5644,-796),"I-490",0,1.9,1.3,"noon"])
		shots.append(["gates-eastbound-crossing",Vector2(-5669,-576),Vector2(-5510,-558),"I-490",0,1.9,.5,"noon"])
	if OS.get_environment("FQ_ROAD_AUDIT_SURVEY")=="1":
		shots.append_array([
			["ames-surveyed-deck",Vector2(-2964.87,-563.41),Vector2(-3095,-565.25),"I-490",1,2.8,-.5,"noon"],
			["genesee-surveyed-deck",Vector2(-2826.91,3364.94),Vector2(-2670,3454),"I-390",.37,2.8,-.5,"noon"],
			["ridge-surveyed-deck",Vector2(5391.59,-5605.88),Vector2(5391,-5510),"S-590",0,2.1,-.5,"noon"]])
	if OS.get_environment("FQ_ROAD_AUDIT_STEEL")=="1":
		var near_eye:=Vector2(-4415.0,1472.0)
		var out_eye:=Vector2(-4429.2,1448.8)
		var here_y:float=map.elevation_at(out_eye.x,out_eye.y)
		shots=[
			["gates-steel-underdeck",near_eye,Vector2(-4434.5,1475.2),"I-390",0,2.0,-1.35,"noon"],
			["gates-steel-outside",out_eye,Vector2(-4423.7,1476.0),"",-1,180.0-here_y,-3.0,"noon"],
		]
	var aerial := OS.get_environment("FQ_ROAD_AUDIT_AERIAL") == "1"
	if aerial:
		# Clouds/weather can sit between an inspection camera and the road.
		# Disable them only in this disposable capture project profile.
		VideoSettings.set_value(&"clouds", false)
		var clouds := tree.current_scene.get_node_or_null("Environment/SkyClouds") as Node3D
		if clouds:
			clouds.hide()
		var weather := tree.current_scene.get_node_or_null("Environment/WeatherSystem") as Node3D
		if weather:
			weather.hide()
	if aerial:
		# Extra final field: orthographic vertical footprint in metres (zero
		# for oblique perspective). Anchor streaming on the subject, not the eye.
		shots = [
			["aerial-gates-plan",Vector2(-5525,-694),Vector2(-5525,-694),"",-1,300.0,-300.0,"noon",325.0],
			["aerial-gates-oblique",Vector2(-5730,-844),Vector2(-5525,-694),"",-1,145.0,0.0,"noon",0.0],
			["aerial-ames-oblique",Vector2(-3031,-433),Vector2(-2964.87,-563.41),"",-1,90.0,0.0,"noon",0.0],
			["aerial-ridge-oblique",Vector2(5280,-5720),Vector2(5391.59,-5605.88),"",-1,105.0,0.0,"noon",0.0],
			["aerial-west-main-plan",Vector2(-96,-282),Vector2(-96,-282),"",-1,160.0,-160.0,"noon",138.0],
			["aerial-east-i490-oblique",Vector2(7107,3390),Vector2(7243,3442),"",-1,53.0,0.0,"noon",0.0],
		]
		var requested:=OS.get_environment("FQ_ROAD_AUDIT_AERIAL_POINT")
		if not requested.is_empty():
			var parts:=requested.split(",")
			if parts.size()!=2 or not parts[0].strip_edges().is_valid_float() or not parts[1].strip_edges().is_valid_float():
				push_error("FQ_ROAD_AUDIT_AERIAL_POINT expects world X,Z in metres")
				tree.quit(2)
				return
			var point:=Vector2(parts[0].to_float(),parts[1].to_float())
			if not point.is_finite() or not map._in_bounds(map._tile_for(point)):
				push_error("Aerial target is outside the map")
				tree.quit(2)
				return
			shots=[
				["aerial-custom-plan",point,point,"",-1,250.0,-250.0,"noon",220.0],
				["aerial-custom-oblique",point+Vector2(-116.0,-106.0),point,"",-1,69.0,0.0,"noon",0.0],
			]
	# Fixed cameras through the same NY-31 lane and block before/after the
	# skyline correction; aerial mode keeps the residency anchor on the site.
	if OS.get_environment("FQ_ROAD_AUDIT_LANDMARKS")=="1" and aerial:
		shots=[
			["legacy-tower-road",Vector2(423.0,-204.5),Vector2(505.0,-221.95),"S-31",0.0,1.9,0.0,"noon",0.0],
			["legacy-tower-block",Vector2(500.0,-214.0),Vector2(500.0,-214.0),"",-1,340.0,-340.0,"noon",300.0],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_NORTH_CLEARANCE") == "1":
		# Exact fixed camera from the player-reported shoulder occlusion;
		# the extra deck height is absolute so A/B stays aligned after cuts.
		var north := Vector2(875.7,-1005.9)
		shots = [
			["north-street-clearance",north,Vector2(889,-1030),"",-1,
				163.0-float(map.elevation_at(north.x,north.y)),-2.8,"noon"],
			["north-street-i490-edge",Vector2(928.0,-1019.77),Vector2(878,-1014.8),"I-490",0,1.7,1.25,"noon"],
		]
	# Regression angles fixed to the NYSDOT BINs and companion source rows.
	if OS.get_environment("FQ_ROAD_AUDIT_COMPANIONS")=="1":
		shots=[
			["allen-creek-driver",Vector2(7062.20,2756.13),Vector2(7028.68,2695.99),"I-490",0,1.65,0.4,"noon"],
			["allen-creek-oblique",Vector2(6973,2758),Vector2(7028.68,2695.99),"",-1,44.0,-45.0,"noon"],
			["browncroft-driver",Vector2(6060.78,-256.0),Vector2(6044.79,-328.23),"S-590",0,1.65,-0.8,"noon"],
			["browncroft-underpass",Vector2(6076.26,-329.33),Vector2(6027.57,-328.22),"S-286",0,1.65,1.0,"noon"],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_BAY")=="1":
		shots=[
			["irondequoit-bay-east-landing",Vector2(6878.78,-6411.49),Vector2(6998.88,-6441.43),"S-104",1.,1.65,1.4,"noon",0.0],
			["irondequoit-bay-west-landing",Vector2(6300.98,-6254.87),Vector2(6392.0,-6277.43),"S-104",0.,1.65,-0.4,"noon",0.0],
			["irondequoit-bay-south-oblique",Vector2(6765.0,-6085.0),Vector2(6610.0,-6340.0),"",-1.,103.,-78.0,"noon",0.0],
			["irondequoit-bay-truss-and-piers",Vector2(6594.,-6180.),Vector2(6610.0,-6340.0),"",-1.,8.,10.,"noon",0.0],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_OXFORD")=="1":
		aerial = true
		var oxford := Vector2(2150.62,392.96)
		var five_corners := Vector2(-799.99,-1338.75)
		shots = [
			["oxford-sidewalk-and-signals",Vector2(2119.0,382.5),oxford,"",-1,2.15,0.0,"noon",0.0],
			["oxford-magnolia-row",Vector2(2159.0,386.0),Vector2(2122.1,463.0),"",-1,13.0,0.0,"noon",0.0],
			["oxford-junction-plan",oxford,oxford,"",-1,145.0,-145.0,"noon",92.0],
			["five-corners-audit-plan",five_corners,five_corners,"",-1,155.0,-155.0,"noon",130.0],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_EXIT16")=="1":
		# These are independent visual inspections, not physics measurements.
		# Eye-height and exact overhead views make overlap regressions visible.
		aerial=true
		var inspection_clouds:=tree.current_scene.get_node_or_null("Environment/SkyClouds") as Node3D
		if inspection_clouds:
			inspection_clouds.hide()
		shots=[
			["exit16-alexander-driver",Vector2(964,775),Vector2(943,737),"I-490",0.,1.8,1.3,"noon",0.0],
			["exit16-averill-driver",Vector2(1042,895),Vector2(1018,873),"I-490",0.,1.8,1.5,"noon",0.0],
			["exit16-pedestrian-bridge-aerial",Vector2(762,435),Vector2(762,435),"",-1.,174.,-174.,"noon",145.0],
			["exit16-byron-aerial",Vector2(708.3,494.8),Vector2(708.3,494.8),"",-1.,160.,-160.,"noon",120.],
			["exit16-byron-oblique",Vector2(770,543),Vector2(708.3,494.8),"",-1.,36.,-36.,"noon",0.],
			["exit17-goodman-forks-aerial",Vector2(1183,1128),Vector2(1183,1128),"",-1.,245.,-245.,"noon",280.0],
			["exit17-goodman-gore",Vector2(1604,1230),Vector2(1645,1279),"",-1.,45.,-45.,"noon",0.0],
			["exit18-monroe-gore",Vector2(1988,1312),Vector2(1945,1272),"",-1.,42.,-42.,"noon",0.0],
			["exit18-monroe-wall-aerial",Vector2(2188,1253),Vector2(2188,1253),"",-1.,255.,-255.,"noon",325.0],
			["exit19-culver-aerial",Vector2(3394,1138),Vector2(3394,1138),"",-1.,245.,-245.,"noon",280.0],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_SOUTH_REFERENCE")=="1":
		aerial=true
		var inspection_clouds:=tree.current_scene.get_node_or_null("Environment/SkyClouds") as Node3D
		if inspection_clouds:
			inspection_clouds.hide()
		shots=[
			["south-avenue-curved-connector-north-up",Vector2(645,295),Vector2(645,295),"",-1.,380.,-380.,"noon",570.],
		]
	if OS.get_environment("FQ_ROAD_AUDIT_EXIT21")=="1":
		aerial=true
		var inspection_clouds:=tree.current_scene.get_node_or_null("Environment/SkyClouds") as Node3D
		if inspection_clouds:
			inspection_clouds.hide()
		var exit21:=Vector2(5658,1220)
		var gates:=Vector2(-4771,-677)
		shots=[
			["exit21-northbound-alignment",exit21,exit21,"",-1.,290.,-290.,"noon",410.],
			["exit21-northbound-oblique",Vector2(5745,1268),Vector2(5650,1172),"",-1.,76.,-76.,"noon",0.],
			["exit21-northbound-driver",Vector2(5615.93,1214.60),Vector2(5624.43,1189.06),"Exit 21 Interstate 490 Westbound to State Route 590 Northbound",0.,1.72,1.3,"noon",0.],
			["exit21-ny590-merged-deck",Vector2(5698,1099),Vector2(5698,1099),"",-1.,180.,-180.,"noon",148.],
			["gates-restricted-connection",gates,gates,"",-1.,210.,-210.,"noon",200.],
		]
	var summary := []
	var wanted := OS.get_environment("FQ_ROAD_AUDIT_VIEWS").split(",",false)
	for shot: Array in shots:
		if not wanted.is_empty() and not wanted.has(str(shot[0])):
			continue
		var pt: Vector2 = shot[1]
		var at: Vector2 = shot[2]
		clock.skip_to_phase(StringName(shot[7]))
		var h := float(map.elevation_at(pt.x,pt.y)) if float(shot[4]) < 0.0 else float(map._deck_height(pt,shot[4],shot[3]))
		var center:=at if aerial else pt
		var aim_y:float=map.elevation_at(at.x,at.y) if aerial else h+float(shot[5])+float(shot[6])
		if str(shot[0]).ends_with("-gore"):
			aim_y=map._deck_height(at,0.0,"I-490")
		elif str(shot[0]).begins_with("exit21") and str(shot[0]).ends_with("-driver"):
			aim_y=map._deck_height(at,0.0,str(shot[3]))+1.3
		elif str(shot[0]).begins_with("exit16") and str(shot[0]).ends_with("-driver"):
			aim_y=map._deck_height(at,0.0,"I-490")+1.3
		player.global_position = Vector3(center.x,(aim_y if aerial else h)+0.9,center.y)
		camera.global_position = Vector3(pt.x,h+float(shot[5]),pt.y)
		if aerial and float(shot[8])>0.0:
			camera.projection=Camera3D.PROJECTION_ORTHOGONAL
			camera.size=float(shot[8])
			# A vertical camera needs horizontal up; north is negative Z.
			camera.look_at(Vector3(at.x,aim_y,at.y),Vector3.FORWARD)
		else:
			camera.projection=Camera3D.PROJECTION_PERSPECTIVE
			camera.look_at(Vector3(at.x,aim_y,at.y))
		camera.make_current()
		var deadline:=Time.get_ticks_msec()+90000
		var settled_frames:=0
		var expected:Vector2i=map._tile_for(center)
		while Time.get_ticks_msec()<deadline and settled_frames<11:
			await RenderingServer.frame_post_draw
			if _local_camera_tiles_ready(map,expected):
				settled_frames+=1
			else:
				settled_frames=0
		if settled_frames<11 or get_viewport().get_camera_3d() != camera:
			print("FQ_CAMERA_FAIL ",shot[0]," loaded=",map._loaded.size()," waiting=",map._queue.size()," center=",map._center," expected=",expected," camera=",get_viewport().get_camera_3d())
			tree.quit(1)
			return
		var us: Array[float] = []
		var last := Time.get_ticks_usec()
		for frame in range(120):
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			us.append((now-last)*0.001)
			last = now
		us.sort()
		var img := get_viewport().get_texture().get_image()
		if aerial and (img.get_width()<1280 or img.get_height()<720):
			push_error("Aerial captures require an inspection-resolution viewport")
			tree.quit(1)
			return
		if img.save_png(scratch+"/"+str(shot[0])+".png") != OK:
			tree.quit(1)
			return
		if OS.get_environment("FQ_MEDIAN_WEAR_PROOF")=="1" and shot[0]=="i490-east-rigid-divider":
			var finishes:=_median_materials(map)
			if finishes.is_empty():
				print("FQ_MEDIAN_PROOF_FAIL no streamed divider materials")
				tree.quit(1)
				return
			for preset:Array in [["clean",0.0],["worn",0.50],["heavy",1.0]]:
				for finish:ShaderMaterial in finishes:
					finish.set_shader_parameter("wear_override",preset[1])
				for frame:int in range(5):
					await RenderingServer.frame_post_draw
				var snap:=get_viewport().get_texture().get_image()
				if snap.save_png(scratch+"/median-"+str(preset[0])+".png")!=OK:
					tree.quit(1)
					return
			for finish:ShaderMaterial in finishes:
				finish.set_shader_parameter("wear_override",-1.0)
			print("FQ_MEDIAN_PROOF three rendered finishes; defaults restored")
		var surveyed:Dictionary={"ames-surveyed-deck":167.83,"genesee-surveyed-deck":171.59,"ridge-surveyed-deck":127.83,
			"irondequoit-bay-west-landing":98.835,"irondequoit-bay-east-landing":103.31}
		if surveyed.has(shot[0]):
			await tree.physics_frame
			var expected_y:float=surveyed[shot[0]]
			var rp:=Vector3(pt.x,expected_y,pt.y)
			var sray:=PhysicsRayQueryParameters3D.create(rp+Vector3.UP*.7,rp-Vector3.UP*.7)
			var hit:=map.get_world_3d().direct_space_state.intersect_ray(sray)
			if hit.is_empty() or not hit.collider.is_in_group("rochester_road_surface") or absf(hit.position.y-expected_y)>.55:
				print("FQ_SURVEY_RAY_FAIL ",shot[0]," expected ",expected_y," hit ",hit)
				tree.quit(1)
				return
			print("FQ_SURVEY_RAY ",shot[0]," geometry=",hit.position.y," USGS=",expected_y)
		if shot[0]=="irondequoit-bay-truss-and-piers":
			await tree.physics_frame
			var world:=map.get_world_3d().direct_space_state
			var side:=Vector3(.240,0.,.970)
			var lanes:=0
			var barriers:=0
			for course:Array in [[Vector3(6696.68,101.88,-6366.49),-1.],
					[Vector3(6696.68,101.85,-6352.65),1.]]:
				var mid:Vector3=course[0]
				for offset:float in [-4.05,0.,4.05]:
					var point:=mid+side*offset
					var lane:=world.intersect_ray(PhysicsRayQueryParameters3D.create(point+Vector3.UP*.8,point-Vector3.UP*.7))
					if not lane.is_empty() and lane.collider.is_in_group("rochester_road_surface"):lanes+=1
				# Ray to the exterior, then toward the one common median.
				for sign_:float in [course[1],-course[1]]:
					var base:=mid+Vector3.UP*.50
					var edge:=world.intersect_ray(PhysicsRayQueryParameters3D.create(base,base+side*sign_*12.))
					if not edge.is_empty() and edge.collider.is_in_group("rochester_bridge_edge_barrier"):barriers+=1
			var pier:=world.intersect_ray(PhysicsRayQueryParameters3D.create(
				Vector3(6510.,80.5,-6313.70),Vector3(6550.,80.5,-6313.70)))
			var pier_hit:bool=not pier.is_empty() and pier.collider.is_in_group("rochester_structure_support")
			print("FQ_BAY_BRIDGE_PHYSICS travel_lane_hits=",lanes," rail_hits=",barriers," pier_hit=",pier_hit)
			if lanes<6 or barriers<4 or not pier_hit:
				tree.quit(1)
				return
		if shot[0]=="ford-exchange-approach":
			await tree.physics_frame
			var tested := _ford_contact_check(map)
			print("FQ_FORD_CONTACT ",tested)
			if tested<8:
				tree.quit(1)
				return
		if shot[0]=="gates-westbound-three-decks":
			await tree.physics_frame
			var probe:=Vector2(-5626.42,-794.46)
			var actual:Array[float]=[]
			var w:=map.get_world_3d().direct_space_state
			for spec:Array in [["I-390",0],["I-490",1],["Exit 9A Interstate 490 Eastbound to State Route 390 Northbound",2]]:
				var target:=Vector3(probe.x,map._deck_height(probe,spec[1],spec[0]),probe.y)
				var ray:=PhysicsRayQueryParameters3D.create(target+Vector3.UP*.95,target-Vector3.UP*.55)
				var hit:=w.intersect_ray(ray)
				if hit.is_empty() or not hit.collider.is_in_group("rochester_road_surface"):
					print("FQ_GATES_MISSING_SURFACE ",spec)
					tree.quit(1)
					return
				actual.append(hit.position.y)
			print("FQ_GATES_PHYSICS ",actual)
			if minf(actual[1]-actual[0],actual[2]-actual[1])-.65<5.0:
				tree.quit(1)
				return
		if shot[0]=="gates-westbound-three-decks" and OS.get_environment("FQ_GATES_RIDE")=="1":
			if not await _drive_gates(map,player):
				tree.quit(1)
				return
			camera.make_current()
		var divider_m:=0.0
		var divider_terminals:=0
		var bridge_bays:=0
		var bridge_supports:=0
		for cell:Vector2i in map._loaded:
			if (cell-expected).abs().x>1 or (cell-expected).abs().y>1:
				continue
			var features: Dictionary=map._loaded[cell].get_meta("highway_dividers",{})
			divider_m+=float(features.get("metres",0))
			divider_terminals+=int(features.get("terminals",0))
			var bridge: Dictionary=map._loaded[cell].get_meta("bridge_framing",{})
			bridge_bays+=int(bridge.get("bays",0))
			bridge_supports+=int(bridge.get("supports",0))
		var row := {"local_bridge_bays":bridge_bays,"local_bridge_supports":bridge_supports,"local_divider_m":divider_m,"local_divider_terminals":divider_terminals,"anchor":shot[0],"x":pt.x,"z":pt.y,"tiles":map._loaded.size(),"remaining_outer_tiles":map._queue.size(),"resolution":str(img.get_size()),"calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),"present_p50_ms":us[59],"present_p95_ms":us[113],"present_p99_ms":us[118],"present_max_ms":us[119]}
		if aerial:
			row["look_x"]=at.x
			row["look_z"]=at.y
			row["eye_y"]=camera.global_position.y
			row["look_y"]=aim_y
			row["projection"]="nadir" if float(shot[8])>0.0 else "oblique"
			row["ortho_size_m"]=float(shot[8])
		summary.append(row)
		print("FQ_CAMERA ",JSON.stringify(row))
	if summary.is_empty():
		push_error("No capture anchors matched")
		tree.quit(2)
		return
	var drive := {}
	if OS.get_environment("FQ_ROAD_AUDIT_SKIP_DRIVE") != "1":
		drive = await _stream_corridor(map, player, camera, clock)
	if OS.get_environment("FQ_ROAD_AUDIT_SKIP_DRIVE") != "1" and drive.is_empty():
		tree.quit(1)
		return
	var report := FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"fixed_cameras":summary, "moving_camera":drive, "renderer":RenderingServer.get_video_adapter_name(), "method":RenderingServer.get_current_rendering_method(),"rochester_rendering":VideoSettings.rochester_rendering(), "terrain_density":VideoSettings.terrain_density(), "shadow_quality":VideoSettings.shadow_quality(),"msaa_3d":int(get_viewport().msaa_3d), "engine":Engine.get_version_info().string}, "  "))
	report.close()
	tree.quit(0)
func _capture_dot(map: Node3D,scratch: String) -> void:
	var tree := get_tree()
	var nav: Node = map._navigation
	if map.road_audit_status()!="unavailable" or not map._road_audit_data.is_empty():
		print("FQ_DOT_FAIL audit started in ordinary play")
		tree.quit(1)
		return
	await _tap(KEY_B)
	if not map.can_dev_fast_travel():
		print("FQ_DOT_FAIL real dev toggle did not activate")
		tree.quit(1)
		return
	var deadline := Time.get_ticks_msec()+115000
	while Time.get_ticks_msec()<deadline and (map.road_audit_status()!="ready" or nav._minimap._audit_issues.is_empty()):
		await tree.process_frame
	if map.road_audit_status()!="ready" or nav._minimap._audit_issues.is_empty():
		print("FQ_DOT_FAIL audit never published map=",map.road_audit_status()," minimap ",nav._minimap._audit_status)
		tree.quit(1)
		return
	await RenderingServer.frame_post_draw
	if get_viewport().get_texture().get_image().save_png(scratch+"/dot-dev-minimap.png")!=OK:
		tree.quit(1)
		return
	var mini_count: int = nav._minimap._audit_issues.size()
	await _tap(KEY_M)
	deadline=Time.get_ticks_msec()+5000
	while Time.get_ticks_msec()<deadline and (not nav.is_map_open() or nav._map_view._audit_issues.is_empty()):
		await tree.process_frame
	if not nav.is_map_open() or nav._map_view._audit_issues.is_empty():
		print("FQ_DOT_FAIL M map did not populate")
		tree.quit(1)
		return
	nav._map_view._select_audit_index(0)
	await RenderingServer.frame_post_draw
	if get_viewport().get_texture().get_image().save_png(scratch+"/dot-dev-full-map.png")!=OK:
		tree.quit(1)
		return
	var data: Dictionary = map._road_audit_data
	var out := {"rows":data.rows_checked,"findings":data.count,"by_code":data.by_code,
		"scan_ms":data.scan_ms,"full_map_flags_shown":nav._map_view._audit_issues.size(),
		"minimap_flags_shown":mini_count,"resolved_details":not nav._map_view._audit_selected.is_empty(),
		"rochester_rendering":VideoSettings.rochester_rendering(),"terrain_density":VideoSettings.terrain_density()}
	await _tap(KEY_M)
	await _tap(KEY_B)
	await tree.create_timer(.6).timeout
	if map.road_audit_status()!="unavailable" or not nav._minimap._audit_issues.is_empty():
		print("FQ_DOT_FAIL audit markers leaked outside Dev")
		tree.quit(1)
		return
	out["hidden_outside_dev"]=true
	var report := FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	report.store_string(JSON.stringify(out,"  "))
	report.close()
	print("FQ_DOT_RENDER ",JSON.stringify(out))
	tree.quit(0)


func _tap(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode=key
	event.physical_keycode=key
	event.pressed=true
	Input.parse_input_event(event)
	await get_tree().process_frame
	var release := event.duplicate() as InputEventKey
	release.pressed=false
	Input.parse_input_event(release)
	await get_tree().process_frame


func _drive_gates(map:Node3D,player:CharacterBody3D)->bool:
	# Short, nearly straight WB segment. The vehicle starts already at speed;
	# after mounting, horizontal and vertical motion are production physics.
	var bike:=map.get_node("Motorcycle") as CharacterBody3D
	var start:=Vector2(-5650,-794.59)
	var target:=Vector2(-5583,-795.82)
	var dir:=start.direction_to(target)
	var physical:=Vector3(dir.x,0,dir.y)
	var y:float=map._deck_height(start,1,"I-490")
	bike.reset_developer_motion()
	bike.global_position=Vector3(start.x,y+.44,start.y)
	bike.rotation.y=atan2(-dir.x,-dir.y)
	player.global_position=bike.global_position+Vector3(0,1,1.2)
	for i in 12: await get_tree().physics_frame
	if not bike.try_enter(player):
		print("FQ_GATES_RIDE mount failed")
		return false
	map._occupied=bike
	# An unoccupied parked vehicle sleeps. Let the production mounted physics
	# settle from the test placement; do not count its initial drop as roadway.
	var steady:=0
	for i in 90:
		await get_tree().physics_frame
		steady=steady+1 if bike.is_on_floor() else 0
		if steady>=6:break
	if steady<6:
		print("FQ_GATES_RIDE no initial wheel contact")
		Input.action_release("move_forward")
		bike.release_driver(false)
		map._occupied=null
		return false
	bike._forward_speed=27.0
	bike._motion=physical*27.0
	bike.velocity=bike._motion
	Input.action_press("move_forward",.48)
	var tick:=0
	var missed:=0
	var longest:=0
	var streak:=0
	var launch:=false
	var peak:=0.0
	var along:=0.0
	while tick<220 and along<65.0:
		await get_tree().physics_frame
		tick+=1
		along=(Vector2(bike.global_position.x,bike.global_position.z)-start).dot(dir)
		peak=maxf(peak,Vector2(bike.get_real_velocity().x,bike.get_real_velocity().z).length()*2.23694)
		if along>1:
			streak=0 if bike.is_on_floor() else streak+1
			if streak==1:
				print("FQ_GATES_CONTACT_LOSS tick=",tick," at=",bike.global_position," motion=",bike.get_real_velocity())
			longest=maxi(longest,streak)
			missed+=int(not bike.is_on_floor())
			launch=launch or bike._crest_airborne
	Input.action_release("move_forward")
	bike.release_driver(false)
	map._occupied=null
	player.set_physics_process(false)
	player.hide()
	print("FQ_GATES_RIDE metres=",along," peak_mph=",peak," physics_ticks=",tick," airborne_ticks=",missed," longest_air=",longest," artificial_launch=",launch)
	return along>=65 and peak>48 and longest<=2 and not launch


func _ford_contact_check(map: Node3D) -> int:
	var fit: Dictionary = map._vertical_alignment.repairs._paths.get("ford_genesee", {})
	if fit.is_empty():
		return 0
	var count := 0
	var world := map.get_world_3d().direct_space_state
	for tile: Vector2i in map._loaded:
		for road: Array in map._roads.get("%d,%d" % [tile.x, tile.y], []):
			if road[7]!="Ford Street" or not map._vertical_alignment.repairs.matches_segment(
					Vector2(road[0],road[1]),Vector2(road[2],road[3]),road[7],road[4],road[5]):
				continue
			var frames: Array = map._sample_production_sections(road)
			if frames.size()<2:
				continue
			var index := (frames.size()-1)/2
			var center: Vector3 = Vector3(frames[index].mid).lerp(frames[index+1].mid,.47)
			var q := PhysicsRayQueryParameters3D.create(center+Vector3.UP*.40,center-Vector3.UP*.40)
			var hit := world.intersect_ray(q)
			if hit.is_empty() or not hit.collider.is_in_group("rochester_road_surface") \
					or absf(hit.position.y-center.y)>.07:
				print("FQ_FORD_CONTACT_FAIL ",center," got ",hit)
				return 0
			count+=1
	return count

# Fixed cameras require the complete local 3×3, not the entire outer scenery
# queue; the distant terrain remains visible while the outer cells finish.
func _local_camera_tiles_ready(map:Node3D,expected:Vector2i)->bool:
	if map._center!=expected:
		return false
	for dx:int in range(-1,2):
		for dz:int in range(-1,2):
			var cell:=expected+Vector2i(dx,dz)
			if map._in_bounds(cell) and not map._loaded.has(cell):
				return false
	return true


# Scripted camera along the actual Plymouth ramp and I-490 centerline. The player
# anchors production streaming; no steering, crash, collision, or input claim.
func _stream_corridor(map: Node3D, player: CharacterBody3D, camera: Camera3D, clock: DayNightCycle) -> Dictionary:
	clock.skip_to_phase(&"noon")
	var audit_mph := 55.0
	var chosen_mph := OS.get_environment("FQ_ART_MPH")
	if chosen_mph.is_valid_float():
		audit_mph = clampf(float(chosen_mph),10.0,155.0)
	var route := PackedVector2Array([Vector2(-164.4,107.2),Vector2(-154.8,110.6),Vector2(-101,125.7),Vector2(-50.2,139.9),Vector2(-36.5,145.2),Vector2(20.2,162.8),Vector2(99.3,182.9),Vector2(137.6,190.3),Vector2(173.3,195.4),Vector2(211.5,200.1),Vector2(256,204.6),Vector2(279.2,206.8),Vector2(360.5,213.8),Vector2(397.9,217.8),Vector2(427.7,223.1),Vector2(453.8,231.9),Vector2(478.1,243.2),Vector2(498.8,256)])
	var lengths := PackedFloat32Array([0.0])
	for i in range(1, route.size()):
		lengths.append(lengths[-1] + route[i-1].distance_to(route[i]))
	var position_camera := func(point: Vector2, heading: Vector2) -> void:
		var h := float(map._deck_height(point,0.0,"I-490"))
		player.global_position = Vector3(point.x,h+0.9,point.y)
		camera.global_position = Vector3(point.x,h+1.75,point.y)
		camera.look_at(camera.global_position + Vector3(heading.x,-0.014,heading.y))
	position_camera.call(route[0],route[0].direction_to(route[1]))
	var deadline:=Time.get_ticks_msec()+90000
	var expected:Vector2i=map._tile_for(route[0])
	while Time.get_ticks_msec()<deadline and (not _local_camera_tiles_ready(map,expected) or not map._queue.is_empty()):
		await RenderingServer.frame_post_draw
	if not _local_camera_tiles_ready(map,expected):
		return {}
	var frame_ms: Array[float] = []
	var centers := {}
	var max_queue := 0
	var missing_center_frames := 0
	var peak_draws := 0
	var peak_tris := 0
	var stalls: Array[Dictionary] = []
	var start := Time.get_ticks_usec()
	var last := start
	var leg := 1
	while true:
		var dist_m := minf((Time.get_ticks_usec()-start)*0.000001*audit_mph*0.44704,lengths[-1])
		while leg+1 < route.size() and lengths[leg] < dist_m:
			leg += 1
		var point := route[leg-1].lerp(route[leg],inverse_lerp(lengths[leg-1],lengths[leg],dist_m))
		var preceding_center: Vector2i = map._center
		var preceding_queue: int = map._queue.size()
		position_camera.call(point,route[leg-1].direction_to(route[leg]))
		await RenderingServer.frame_post_draw
		var tick := Time.get_ticks_usec()
		var present_ms := (tick-last)*0.001
		frame_ms.append(present_ms)
		if present_ms >= 33.333:
			stalls.append({"present_ms":present_ms,"m":snappedf(dist_m,0.1),"center":str(map._center),
				"changed_center":preceding_center!=map._center,"queue_before":preceding_queue,"queue_after":map._queue.size(),
				"process_ms":1000*Performance.get_monitor(Performance.TIME_PROCESS),"physics_ms":1000*Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)})
		last = tick
		centers[str(map._center)] = true
		max_queue = maxi(max_queue,map._queue.size())
		if not map.ready_for_motion(player.global_position):
			missing_center_frames += 1
		peak_draws = maxi(peak_draws,int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		peak_tris = maxi(peak_tris,int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		if dist_m >= lengths[-1]:
			break
	frame_ms.sort()
	var n := frame_ms.size()
	var result := {"meters":lengths[-1],"mph":audit_mph,"samples":n,"centers":centers.size(),"center_not_loaded_frames":missing_center_frames,"peak_queued_tiles":max_queue,"peak_draw_calls":peak_draws,"peak_primitives":peak_tris,"present_p50_ms":frame_ms[ceili(n*0.50)-1],"present_p95_ms":frame_ms[ceili(n*0.95)-1],"present_p99_ms":frame_ms[ceili(n*0.99)-1],"present_max_ms":frame_ms[-1]}
	stalls.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.present_ms>b.present_ms)
	result["intervals_over_33ms"] = stalls.size()
	result["slowest_over_33ms"] = stalls.slice(0,mini(5,stalls.size()))
	print("FQ_DRIVE ",JSON.stringify(result))
	return result

func _press(name: String) -> void:
	for node in get_tree().current_scene.find_children("*","Button",true,false):
		if node.text == name and node.visible and not node.disabled:
			node.pressed.emit()
			return
	get_tree().quit(1)


func _median_materials(root:Node)->Array[ShaderMaterial]:
	var found:Array[ShaderMaterial]=[]
	for node:Node in root.find_children("RochesterHighwayDividers","MeshInstance3D",true,false):
		var finish:ShaderMaterial=(node as MeshInstance3D).material_override as ShaderMaterial
		if finish!=null and not found.has(finish):
			found.append(finish)
	return found
