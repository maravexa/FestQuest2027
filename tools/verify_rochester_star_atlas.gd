extends Node
## Render the actual sky resources on an empty skyline, isolated from city streaming.
const Celestials := preload("res://ff27/scripts/rochester/rochester_celestials.gd")
var _fail := 0
var _cam: Camera3D
var _sky := Celestials.new()
var _mat: ShaderMaterial
var _output := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_output = OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if _output.is_empty() or DisplayServer.get_name() == "headless":
		get_tree().quit(2)
		return
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	add_child(env)
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.make_current()
	var sun := DirectionalLight3D.new()
	add_child(sun)
	_sky.bind(true,sun,env)
	_mat = env.environment.sky.sky_material
	var high := _mat != null
	_check("scoped sky material loaded",high)
	if not high:
		get_tree().quit(2)
		return
	var polaris := _catalog(37.95456,89.26411)
	var vega := _catalog(279.2347,38.7837)
	_set_time("2027-08-01T12:00")
	var crescent := float(_mat.get_shader_parameter("lunar_lit_fraction"))
	_check("Aug 1 daylight shader retains thin crescent",crescent>0.0 and crescent<0.02 and absf(crescent-float(_sky.sample.lit))<0.00001)
	_check("noon entry avoids both atlas loads",_sky._star_tier==-1 and not _sky._high_pending)
	_set_time("2027-08-01T23:13")
	var frame := Celestials.local_to_j2000(_sky.utc_seconds).transposed()
	var pole := frame*polaris
	var summer := frame*vega
	var winter_frame := Celestials.local_to_j2000(_sky.utc_seconds+182.0*86400.0).transposed()
	_check("Polaris shows true north at Rochester's latitude",absf(rad_to_deg(asin(pole.y))-43.1566)<0.9 and pole.z < -0.70 and absf(pole.x)<0.02)
	_check("Vega is high on a summer night, below horizon six months later",summer.y>0.94 and (winter_frame*vega).y<0.0)
	var later := Celestials.local_to_j2000(_sky.utc_seconds+6.0*3600.0).transposed()
	_check("meridian stars travel west over the next six hours",(later*vega).x< -0.70)
	var timeout := Time.get_ticks_msec()+10000
	while _sky._star_tier!=1 and Time.get_ticks_msec()<timeout:
		await get_tree().process_frame
		_sky.poll_star_atlas()
	_check("catalog high = 8192px",(_mat.get_shader_parameter("catalog_stars") as Texture2D).get_width()==8192)
	_sky.apply_sky(0)
	_check("catalog low = 2048px",(_mat.get_shader_parameter("catalog_stars") as Texture2D).get_width()==2048)
	_sky.apply_sky(2)
	_cam.fov=56
	_cam.look_at(summer)
	var summer_picture := await _capture("01-rochester-summer-triangle")
	var center := summer_picture.get_size()/2
	_check("catalogued Vega is bright at projected pixel",summer_picture.get_pixelv(center).get_luminance()>0.6)
	var day := "2027-08-01T12:00"
	_set_time(day)
	_cam.fov=18
	_cam.look_at(_sky.sun_direction)
	var sun_picture := await _capture("02-noon-sun")
	# The sun is white/yellow against the blue daytime gradient. Measure disk
	# diameter on a raster, not just the parameter that was sent to the GPU.
	var row := sun_picture.get_height()/2
	var col := sun_picture.get_width()/2
	var radius := 0
	for x in range(col, mini(col+200,sun_picture.get_width())):
		var core := sun_picture.get_pixel(x,row)
		if core.r < 0.93 or core.g < 0.90: break
		radius+=1
	var expected := tan(float(_mat.get_shader_parameter("sun_size")))*sun_picture.get_height()/(2.0*tan(deg_to_rad(_cam.fov*0.5)))
	_check("noon disk radius measured %d px vs %.1f expected" % [radius,expected],absf(radius-expected)<maxf(3,expected*0.22))
	_set_time("2027-08-17T00:23")
	_check("Aug 17 shader retains illuminated full Moon",float(_mat.get_shader_parameter("lunar_lit_fraction"))>0.99)
	_cam.look_at(_sky.moon_direction)
	var moon_picture := await _capture("03-full-moon")
	row = moon_picture.get_height()/2
	col = moon_picture.get_width()/2
	radius=0
	for x in range(col, mini(col+200,moon_picture.get_width())):
		if moon_picture.get_pixel(x,row).get_luminance()<0.22: break
		radius+=1
	expected = tan(float(_mat.get_shader_parameter("moon_size")))*moon_picture.get_height()/(2.0*tan(deg_to_rad(_cam.fov*0.5)))
	_check("full moon radius measured %d px vs %.1f expected" % [radius,expected], absf(radius-expected)<maxf(3,expected*0.25))
	_check("horizon illusion limited to render diameter",Celestials.disk_scale(0.0)>Celestials.disk_scale(1.0) and Celestials.disk_scale(1.0)>1.0)
	get_tree().quit(1 if _fail else 0)


func _set_time(stamp: String) -> void:
	_check(stamp,_sky.set_local_datetime(stamp))
	_sky.update_sample()
	_sky.apply_sky(2)
	var day := _sky.sun_direction.y>0.0
	_mat.set_shader_parameter("sun_direction",_sky.sun_direction)
	_mat.set_shader_parameter("star_intensity",0.0 if day else 1.0)
	_mat.set_shader_parameter("sky_top_color",Color(0.16,0.35,0.62) if day else Color(0.012,0.020,0.038))
	_mat.set_shader_parameter("sky_horizon_color",Color(0.45,0.65,0.85) if day else Color(0.03,0.04,0.065))


func _catalog(ra: float, dec: float) -> Vector3:
	ra=deg_to_rad(ra)
	dec=deg_to_rad(dec)
	return Vector3(cos(dec)*cos(ra),cos(dec)*sin(ra),sin(dec))


func _capture(label: String) -> Image:
	for j in range(4): await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	_check(label,im.save_png(_output.path_join(label+".png"))==OK)
	return im


func _check(label: String, state: bool) -> void:
	print("FQ_CELESTIAL ", "PASS " if state else "FAIL ",label)
	if not state: _fail+=1
