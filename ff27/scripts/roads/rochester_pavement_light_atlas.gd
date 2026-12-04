## Rochester-only supplemental projected lightfield. One sparse, once-built
## atlas plus one page table; do not add render objects or lights per fixture.
extends Node

const CELL_M := 64.0
const SAMPLES := 24
const STEP_M := CELL_M/float(SAMPLES)
const PAGE := SAMPLES+2 # Duplicate analytic samples across both neighbor gutters.
const ATLAS_COLUMNS := 32
const SAMPLE_BUDGET_USEC := 1900
const MAX_PAGES := 3200
const TINT := Color(1.0,0.85,0.65)
const CIVIC_LONG_M := 17.5
const CIVIC_CROSS_M := 14.0
const SPAN_LONG_M := 5.3
const SPAN_CROSS_M := 4.8
const INVALID_SLOT := Vector4(0,0,0,0)
const NEAR_GLOBAL := [&"roc_pavement_near_a",&"roc_pavement_near_b",&"roc_pavement_near_c"]

static var _owner := 0
var _task := -1
var _ready_to_render := false
var _baked := {}
var _near := [INVALID_SLOT,INVALID_SLOT,INVALID_SLOT]
var _strength := -1.0
var _view := -1.0
var metrics: Dictionary = {}


func prepare(fixtures: Array[Dictionary],map: Node3D) -> void:
	_owner=get_instance_id()
	for parameter: StringName in NEAR_GLOBAL:
		RenderingServer.global_shader_parameter_set(parameter,INVALID_SLOT)
	_push_state(0.0,420.0)
	var rows: Array[Dictionary]=[]
	var slice_started:=Time.get_ticks_usec()
	for fixture: Dictionary in fixtures:
		if not is_inside_tree() or not is_instance_valid(map):
			return
		var shape: Dictionary=_receiver(fixture,map)
		if not shape.is_empty():
			rows.append(shape)
		if Time.get_ticks_usec()-slice_started>=SAMPLE_BUDGET_USEC:
			await get_tree().process_frame
			slice_started=Time.get_ticks_usec()
	if rows.is_empty() or not is_inside_tree():
		return
	# Only CPU-owned arrays and Image resources enter the worker; all scene,
	# terrain and RenderingServer interaction stays on the main thread.
	var answer: Dictionary={}
	_task=WorkerThreadPool.add_task(func()->void:
		answer.result=bake(rows),false,"Rochester pavement lightfield")
	while not WorkerThreadPool.is_task_completed(_task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(_task)
	_task=-1
	if not is_inside_tree() or _owner!=get_instance_id():
		return
	_baked=answer.result
	if _baked.is_empty():
		return
	metrics=_baked.metrics
	RenderingServer.global_shader_parameter_set(&"roc_pavement_page",ImageTexture.create_from_image(_baked.lookup))
	RenderingServer.global_shader_parameter_set(&"roc_pavement_atlas",ImageTexture.create_from_image(_baked.atlas))
	RenderingServer.global_shader_parameter_set(&"roc_pavement_grid",_baked.grid)
	_ready_to_render=true
	# Images are only needed until uploading; the RenderingServer holds
	# the textures and metrics are lightweight. No second CPU atlas.
	_baked={}

func _exit_tree()->void:
	if _task>=0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task=-1
	if _owner!=get_instance_id():
		return
	_owner=0
	RenderingServer.global_shader_parameter_set(&"roc_pavement_state",Vector2.ZERO)
	RenderingServer.global_shader_parameter_set(&"roc_pavement_page",null)
	RenderingServer.global_shader_parameter_set(&"roc_pavement_atlas",null)
	for parameter: StringName in NEAR_GLOBAL:
		RenderingServer.global_shader_parameter_set(parameter,INVALID_SLOT)


func update_state(amount:float,view:float,assignments:Array[int],fixtures:Array[Dictionary])->void:
	if _owner!=get_instance_id():
		return
	_push_state(amount if _ready_to_render else 0.0,view)
	for i in NEAR_GLOBAL.size():
		var value:=INVALID_SLOT
		if amount>0.0 and i<assignments.size() and assignments[i]>=0 and assignments[i]<fixtures.size():
			var f:Dictionary=fixtures[assignments[i]]
			var h:Vector3=f.head
			var base:Vector3=f.base
			value=Vector4(h.x,base.y,h.z,4.8 if f.elevated else 11.5)
		if _near[i]!=value:
			_near[i]=value
			RenderingServer.global_shader_parameter_set(NEAR_GLOBAL[i],value)


func _push_state(amount:float,view:float)->void:
	if is_equal_approx(_strength,amount) and is_equal_approx(_view,view):
		return
	_strength=amount
	_view=view
	RenderingServer.global_shader_parameter_set(&"roc_pavement_state",Vector2(amount,view))


func _receiver(fixture:Dictionary,map:Node3D)->Dictionary:
	var elevated:bool=fixture.elevated
	var level:float=fixture.get("level",1.0 if elevated else 0.0)
	var head:Vector3=fixture.head
	var center:=Vector2(head.x,head.z)
	var across3:Vector3=fixture.outward
	var across:=Vector2(across3.x,across3.z).normalized()
	var route:String=fixture.street
	var y_of:Callable=func(p:Vector2)->float:
		return map._deck_height(p,level,route) if elevated else map._grade.sample(p)
	var y:float=y_of.call(center)
	var sx:float=y_of.call(center+Vector2(5,0))
	var sz:float=y_of.call(center+Vector2(0,5))
	if not is_finite(y) or not is_finite(sx) or not is_finite(sz):
		return {}
	return {"center":center,"across":across,"height":y,
		"slope":Vector2(clampf((sx-y)/5.0,-0.31,0.31),clampf((sz-y)/5.0,-0.31,0.31)),
		"elevated":elevated,"strength":0.53 if elevated else 0.89,
		"long":SPAN_LONG_M if elevated else CIVIC_LONG_M,
		"cross":SPAN_CROSS_M if elevated else CIVIC_CROSS_M}


## Explicit CPU reference; also used in the shipping bake, not per pixel live.
static func _energy(f:Dictionary,p:Vector2)->float:
	var v:Vector2=p-f.center
	var a:float=v.dot(f.across)
	var b:float=v.dot(Vector2(-f.across.y,f.across.x))
	var t:float=pow(a/float(f.cross),2)+pow(b/float(f.long),2)
	if t>=1.0:
		return 0.0
	# Elliptic cobrahead throw, fuller into the roadway. Cubic shoulders
	# taper without a visible hard circle; the short spill touches sidewalks.
	var falloff:=1.0-t
	return falloff*falloff*(1.0+0.12*clampf(-a/9.0,-1.0,1.0))*float(f.strength)


static func bake(rows:Array[Dictionary])->Dictionary:
	var begin:=Time.get_ticks_msec()
	var pages:Dictionary={}
	var minimum:=Vector2i(10000,10000)
	var maximum:=Vector2i(-10000,-10000)
	for f:Dictionary in rows:
		var center:Vector2=f.center
		var border:float=maxf(f.cross,f.long)+STEP_M # affected gutter samples too
		var low:=Vector2i(((center-Vector2.ONE*border)/CELL_M).floor())
		var high:=Vector2i(((center+Vector2.ONE*border)/CELL_M).floor())
		for x in range(low.x,high.x+1):
			for z in range(low.y,high.y+1):
				var addr:=Vector3i(x,z,int(f.elevated))
				var local:Array=pages.get_or_add(addr,[])
				local.append(f)
				minimum=minimum.min(Vector2i(x,z))
				maximum=maximum.max(Vector2i(x,z))
	if pages.is_empty() or pages.size()>MAX_PAGES:
		return {}
	var table_size:=maximum-minimum+Vector2i.ONE
	if table_size.x>255 or table_size.y>255:
		return {}
	var used_rows:=ceili(float(pages.size())/ATLAS_COLUMNS)
	var image:=Image.create(ATLAS_COLUMNS*PAGE,used_rows*PAGE,false,Image.FORMAT_RGH)
	var lookup:=Image.create(table_size.x,table_size.y,false,Image.FORMAT_RGBA8)
	var order:=pages.keys()
	order.sort()
	var lit_texels:=0
	var max_candidates:=0
	var upper_pages:=0
	for i in order.size():
		var key:Vector3i=order[i]
		var x:=i%ATLAS_COLUMNS
		var y:=int(float(i)/ATLAS_COLUMNS)
		var idx:=Vector2i(key.x,key.y)-minimum
		var address:=lookup.get_pixelv(idx)
		if key.z==0:
			address.r=float(x+1)/255.0
			address.g=float(y+1)/255.0
		else:
			address.b=float(x+1)/255.0
			address.a=float(y+1)/255.0
			upper_pages+=1
		lookup.set_pixelv(idx,address)
		var candidates: Array=pages[key]
		max_candidates=maxi(max_candidates,candidates.size())
		var first: Vector2=Vector2(key.x,key.y)*CELL_M-Vector2.ONE*(STEP_M*0.5)
		# Write candidate footprints only within their conservative texel bounds.
		# Keep premultiplied elevation so bilinear filtering cannot edge-blend
		# valid heights with empty texels, including the cell gutters.
		var a:=PackedFloat32Array()
		var h:=PackedFloat32Array()
		a.resize(PAGE*PAGE)
		h.resize(PAGE*PAGE)
		for f:Dictionary in candidates:
			var center:Vector2=f.center
			var r:float=maxf(f.long,f.cross)
			var lo:=Vector2i(((center-Vector2.ONE*r-first)/STEP_M).floor()).max(Vector2i.ZERO)
			var hi:=Vector2i(((center+Vector2.ONE*r-first)/STEP_M).ceil()).min(Vector2i(PAGE-1,PAGE-1))
			for py in range(lo.y,hi.y+1):
				for px in range(lo.x,hi.x+1):
					var p:=first+Vector2(px,py)*STEP_M
					var power:=_energy(f,p)
					if power<=0.001:
						continue
					var k:=py*PAGE+px
					var slope:Vector2=f.slope
					a[k]+=power
					h[k]+=power*(float(f.height)+slope.dot(p-center))
		for py in PAGE:
			for px in PAGE:
				var k:=py*PAGE+px
				if a[k]>0.001:
					image.set_pixel(x*PAGE+px,y*PAGE+py,Color(a[k],h[k],0,1))
					lit_texels+=1
	return {"atlas":image,"lookup":lookup,"grid":Vector4(minimum.x,minimum.y,table_size.x,table_size.y),
		"metrics":{"fixtures":rows.size(),"pages":pages.size(),"elevated_pages":upper_pages,
			"atlas_bytes":image.get_data_size()+lookup.get_data_size(),"lit_texels":lit_texels,
			"max_page_candidates":max_candidates,"bake_ms":Time.get_ticks_msec()-begin}}
