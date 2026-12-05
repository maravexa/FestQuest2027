## Production-entry and shader A/B fixture, outside the three actual spotlights.
extends "res://tools/verify_festquest_rochester.gd"

const Atlas:=preload("res://ff27/scripts/roads/rochester_pavement_light_atlas.gd")
const ORIGIN:=Vector2(-1332,733)
const AIM:=Vector2(-1313,435)
const DISTANT_IDS:=[8267,8243,8188,24368,7991]
# Mean over a 7×7 8-bit pixel window: two code values above matching
# dark pavement. Far pools are only a few pixels tall at 1080p.
const VISIBLE_LUMA_GAIN:=2.0/255.0


func _exercise()->void:
	_test_bake()
	var tree:=get_tree()
	var deadline:=Time.get_ticks_msec()+140000
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()>deadline:
			_check("load production map",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var poles:Node3D=map.get_node("RoadLightingPilot")
	var lightfield:Node=poles.get_node("RochesterPavementLightAtlas")
	deadline=Time.get_ticks_msec()+95000
	while not lightfield._ready_to_render and not lightfield.metrics.has("error") and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	_check("real map uploads a sparse atlas and preserves the 3 actual spots",
		lightfield._ready_to_render and poles._spots.size()==3
		and lightfield.metrics.get("fixtures",0)>1450
		and lightfield.metrics.get("atlas_bytes",Atlas.MAX_BYTES+1)<Atlas.MAX_BYTES)
	print("FQ_PAVEMENT metrics=",JSON.stringify(lightfield.metrics))
	if OS.get_environment("FQ_PAVEMENT_CAPTURE")=="1" and lightfield._ready_to_render:
		await _native_capture(shell,map,poles,lightfield)
	tree.quit(int(_fail>0))


func _test_bake()->void:
	_check("full municipal catalogue keeps all pages within original GPU budget",
		Atlas.sample_density(3100,Vector2i(220,230))==24
		and Atlas.sample_density(10350,Vector2i(305,295))==20
		and Atlas.sample_density(15500,Vector2i(450,450))==16
		and Atlas.sample_density(Atlas.MAX_PAGES+1,Vector2i(512,512))==0)
	var road:={"center":Vector2(63.60,5.3),"height":101.25,"across":Vector2.RIGHT,
		"slope":Vector2(0.02,0.04),"elevated":false,"strength":0.90,"long":17.5,"cross":14.0}
	var bridge:Dictionary=road.duplicate()
	bridge.height=107.70
	bridge.elevated=true
	var only:Dictionary=Atlas.bake([bridge])
	var both:Dictionary=Atlas.bake([road,bridge])
	var empty:=_lookup(only,Vector3(63.6,101.25,5.3))
	_check("upper fixture has no contribution on pavement 6.45m below",empty<0.001
		and _lookup(only,Vector3(63.6,107.70,5.3))>0.7)
	_check("overlapping packed ground/deck fixtures preserve both physical surfaces but not air",
		_lookup(both,Vector3(63.6,101.36,5.3))>0.7
		and _lookup(both,Vector3(63.6,104.45,5.3))<0.001
		and _lookup(both,Vector3(63.6,107.64,5.3))>0.7)
	_check("lamp falloff interpolates continuously across a real 64m page boundary",
		absf(_lookup(both,Vector3(63.99,101.36,5.3))-_lookup(both,Vector3(64.01,101.36,5.3)))<0.002
		and _lookup(both,Vector3(64.01,101.36,5.3))>0.7)
	_check("elliptical footprint lights nearby concrete but has no long flat plane",
		_lookup(both,Vector3(59.0,101.50,9.0))>0.45 and _lookup(both,Vector3(45,101.0,10.3))==0.0)

	var far:Dictionary=road.duplicate()
	var distant_xz:=Vector2(18300.0,5.3)
	far.center=distant_xz
	var spread:Dictionary=Atlas.bake([road,far])
	_check("wide world lookup retains 8-bit sparse atlas slots across more than 255 cells",
		not spread.is_empty() and not spread.metrics.has("error") and spread.grid.z>255.0
		and spread.metrics.pages<20 and _lookup(spread,Vector3(distant_xz.x,101.25,distant_xz.y))>0.7)


## CPU reference implementation of the exact render addressing and filtering.
func _lookup(result:Dictionary,position:Vector3)->float:
	var flat:=Vector2(position.x,position.z)
	var cell:Vector2=(flat/64.0).floor()
	var grid:Vector4=result.grid
	var addr:=Vector2i(cell-Vector2(grid.x,grid.y))
	if addr.x<0 or addr.y<0 or addr.x>=int(grid.z) or addr.y>=int(grid.w):
		return 0.0
	var entry:Color=result.lookup.get_pixelv(addr)
	var out:=0.0
	for pair:Vector2 in [Vector2(entry.r,entry.g),Vector2(entry.b,entry.a)]:
		if pair.x<=0.0:
			continue
		var a:Vector2=(pair*255.0).round()-Vector2.ONE
		var texel:=a*float(result.layout.y)+(flat-cell*Atlas.CELL_M)*(float(result.layout.x)/Atlas.CELL_M)+Vector2.ONE*0.5
		var p:=Vector2i(texel.floor())
		var d:=texel-Vector2(p)
		var tap:Color=result.atlas.get_pixelv(p).lerp(result.atlas.get_pixelv(p+Vector2i.RIGHT),d.x)
		var second:Color=result.atlas.get_pixelv(p+Vector2i.DOWN).lerp(result.atlas.get_pixelv(p+Vector2i.ONE),d.x)
		tap=tap.lerp(second,d.y)
		var altitude:=tap.g/maxf(tap.r,0.001)
		out=maxf(out,minf(1.22,tap.r)*(1.0-smoothstep(0.72,2.15,absf(altitude-position.y))))
	return out


func _native_capture(shell:Node,map:Node3D,poles:Node3D,atlas:Node)->void:
	var tree:=get_tree()
	var clock:DayNightCycle=shell.get_node("DayNightCycle")
	clock.set_time_paused(true)
	clock.skip_to_phase(&"midnight")
	map.set_process(false)
	poles.set_process(false)
	var eye:=Vector3(ORIGIN.x,map._deck_height(ORIGIN,0,"Jefferson Avenue")+2.45,ORIGIN.y)
	var aim:=Vector3(AIM.x,map._deck_height(AIM,0,"Jefferson Avenue")+1.45,AIM.y)
	var camera:=Camera3D.new()
	shell.add_child(camera)
	camera.global_position=eye
	camera.look_at(aim)
	camera.fov=54.0
	camera.make_current()
	var key:Vector2i=map._tile_for(ORIGIN)
	for x in range(-1,2):
		for z in range(-2,2):
			var id:=key+Vector2i(x,z)
			if not map._loaded.has(id):
				await map._load_tile(id)
	var player: Node3D=MapContext.instance.player
	player.global_position=eye-Vector3.UP*2.45
	player.set_physics_process(false)
	map._update_drive_hud(player)
	poles._refresh(eye)
	poles._disable_spots() # Prove no real spotlight contributes to either frame.
	_check("actual three-light pool intentionally off for both identical renders",
		poles._spots.all(func(light:SpotLight3D)->bool:return not light.visible))
	var context:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var m:Dictionary={}
	var dp:Dictionary={}
	for state:float in [0.0,1.0,0.0,1.0]:
		poles._night_fill_preview=state
		poles._update_pavement()
		# Flush render and warm up both shader modes before using native counters.
		for i in 12:
			await RenderingServer.frame_post_draw
		var mark:=Time.get_ticks_usec()
		for i in 21:
			await RenderingServer.frame_post_draw
		var frame_time:=float(Time.get_ticks_usec()-mark)/21000.0
		var drew:=int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var series:Array=m.get_or_add(int(state),[])
		series.append(frame_time)
		dp[int(state)]=drew
		var img:=get_viewport().get_texture().get_image()
		img.save_png(context.path_join("jefferson-%s.png"%("atlas" if state>0.0 else "dark")))
	print("FQ_PAVEMENT frame_wall_ms_AABB=",JSON.stringify(m)," draw_counts=",JSON.stringify(dp))
	_check("fake pavement lighting adds no render objects or draw call",
		absi(int(dp[1])-int(dp[0]))<=2 and int(dp[1])>0)
	var on:=Image.load_from_file(context.path_join("jefferson-atlas.png"))
	var off:=Image.load_from_file(context.path_join("jefferson-dark.png"))
	var qualified:=0
	for f:Dictionary in poles._fixtures:
		if not f.get("city_id",0) in DISTANT_IDS:
			continue
		var head:Vector3=f.head
		var p:=Vector3(head.x,map._deck_height(Vector2(head.x,head.z),0,"Jefferson Avenue")+0.12,head.z)
		if p.distance_to(eye)<=maxf(105.0,poles.LIGHT_DISTANCE_M) or camera.is_position_behind(p):
			continue
		var pixel:=Vector2i(camera.unproject_position(p))
		var delta:=_light_gain(on,off,pixel)
		print("FQ_PAVEMENT City lamp ",f.city_id," distance=",snappedf(p.distance_to(eye),0.1),"m luma_gain=",snappedf(delta,0.001))
		if delta>=VISIBLE_LUMA_GAIN:
			qualified+=1
	_check("multiple source-backed pavement footprints illuminate at >96m with no real lights",qualified>=2)
	# Restore normal convention so daytime uses the fast zero-sample path.
	poles._night_fill_preview=-1.0
	clock.skip_to_phase(&"noon")
	poles._update_pavement()
	_check("daylight atlas sampling fast path returns to zero",atlas._strength<0.01)
	await tree.process_frame


func _light_gain(lit:Image,unlit:Image,p:Vector2i)->float:
	var sample:=0.0
	var count:=0
	for x in range(p.x-3,p.x+4):
		for y in range(p.y-3,p.y+4):
			if x>=0 and y>=0 and x<lit.get_width() and y<lit.get_height():
				sample+=lit.get_pixel(x,y).get_luminance()-unlit.get_pixel(x,y).get_luminance()
				count+=1
	return sample/maxi(1,count)
