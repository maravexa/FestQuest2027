## Rochester-only supplemental projected lightfield. One sparse, once-built
## atlas plus one page table; do not add render objects or lights per fixture.
extends Node

const EMPTY:=preload("res://ff27/assets/rochester_surfaces/pavement_atlas_empty.tres")
const CELL_M := 64.0
# Select a single density for the full build. Shared analytic gutters still
# use the same samples on both sides of a page seam.
const SAMPLE_OPTIONS := [24,20,16]
const ATLAS_COLUMNS := 64
const SAMPLE_BUDGET_USEC := 1900
# Keep the existing memory ceiling while admitting the expanded road network.
# Slot coordinates are 1-based bytes and 0 indicates an empty page.
const MAX_PAGES := ATLAS_COLUMNS*255
const MAX_BYTES := 21*1024*1024
# The page table's world extents are not packed into 8-bit values. Only
# each pixel's atlas slot is 8-bit. Rochester is roughly 289 cells wide.
const MAX_LOOKUP_AXIS := 512
const TINT := Color(1.0,0.85,0.65)
const CIVIC_LONG_M := 17.5
const CIVIC_CROSS_M := 14.0
const SPAN_LONG_M := 5.3
const SPAN_CROSS_M := 4.8
const INVALID_SLOT := Vector4(0,0,0,0)
const NEAR_GLOBAL := [&"roc_pavement_near_a",&"roc_pavement_near_b",&"roc_pavement_near_c"]

## The frame callback retains this independent CPU job until its id is
## reaped, even after the outgoing Node (and its world) have been freed.
## A rendered texture is only ever created by the currently attached owner.
class BakeJob extends RefCounted:
	var _receiver: WeakRef
	var _tree: WeakRef
	var _generation := 0
	var _id := -1
	var _cancelled := false
	var _lock := Mutex.new()
	var _result: Dictionary = {}

	func start(receiver: Node, tree: SceneTree,
			generation: int, rows: Array[Dictionary], raster:Callable) -> void:
		_receiver=weakref(receiver)
		_tree=weakref(tree)
		_generation=generation
		_id=WorkerThreadPool.add_task(_work.bind(rows,raster),false,"Rochester pavement lightfield")
		_schedule(tree)

	func _work(rows: Array[Dictionary],raster:Callable) -> void:
		_result=raster.call(rows,_is_cancelled)

	func cancel() -> void:
		_receiver=null
		_lock.lock()
		_cancelled=true
		_lock.unlock()

	func _is_cancelled() -> bool:
		_lock.lock()
		var stop:=_cancelled
		_lock.unlock()
		return stop

	func _schedule(tree:SceneTree)->void:
		# A lambda explicitly retains this RefCounted until the next frame.
		# Connecting a weak Object method directly does not guarantee that.
		var keep:=self
		tree.process_frame.connect(func()->void:keep._poll(),CONNECT_ONE_SHOT)

	func _poll() -> void:
		if _id<0:
			return
		if not WorkerThreadPool.is_task_completed(_id):
			var tree:SceneTree=_tree.get_ref()
			if is_instance_valid(tree):
				_schedule(tree)
			return
		# Reap only *after* the pool reports completion: no scene-thread
		# join on the VR transition or when the world is replaced.
		WorkerThreadPool.wait_for_task_completion(_id)
		_id=-1
		var receiver: Node=null
		if _receiver!=null:
			receiver=_receiver.get_ref()
		if is_instance_valid(receiver):
			receiver.call(&"_publish",self,_generation,_result)
		_result={}


static var _owner := 0
var _generation := 0
var _job: BakeJob
var _ready_to_render := false
var _near := [INVALID_SLOT,INVALID_SLOT,INVALID_SLOT]
var _strength := -1.0
var _view := -1.0
var metrics: Dictionary = {}


func prepare(fixtures: Array[Dictionary],map: Node3D,keep_previous: bool = false) -> void:
	if not is_inside_tree():
		return
	_cancel()
	var frame_tree:=get_tree()
	var generation:=_generation
	_owner=get_instance_id()
	# Exceptional damaged-fixture rebuilds publish a complete replacement
	# without disabling the unchanged street lighting across the whole city.
	if not keep_previous:
		_ready_to_render=false
		metrics={}
		_near=[INVALID_SLOT,INVALID_SLOT,INVALID_SLOT]
		for parameter: StringName in NEAR_GLOBAL:
			RenderingServer.global_shader_parameter_set(parameter,INVALID_SLOT)
		_push_state(0.0,420.0)
	var rows: Array[Dictionary]=[]
	var slice_started:=Time.get_ticks_usec()
	for fixture: Dictionary in fixtures:
		if not _owns(generation) or not is_instance_valid(map):
			return
		var shape: Dictionary=_receiver(fixture,map)
		if not shape.is_empty():
			rows.append(shape)
		if Time.get_ticks_usec()-slice_started>=SAMPLE_BUDGET_USEC:
			# Cache the tree before the first yield. During VR handoff the
			# coroutine may resume one last time after this Node is detached.
			await frame_tree.process_frame
			slice_started=Time.get_ticks_usec()
	if rows.is_empty() or not _owns(generation):
		return
	# Worker receives no Nodes, Callable to Nodes, or RenderingServer access.
	_job=BakeJob.new()
	_job.start(self,frame_tree,generation,rows,_raster_call())


## Creating the callback in a static method prevents it retaining a
## scene instance. The pool only sees plain rows and this pure function.
static func _raster_call()->Callable:
	return func(rows:Array[Dictionary],cancel:Callable)->Dictionary:
		return bake(rows,cancel)


func _owns(generation:int)->bool:
	return _generation==generation and is_inside_tree() and _owner==get_instance_id()


func _publish(job:BakeJob,generation:int,result:Dictionary)->void:
	if job!=_job or not _owns(generation):
		return
	_job=null
	if result.is_empty():
		return
	metrics=result.metrics
	if metrics.has("error"):
		push_warning("Rochester lighting atlas: "+JSON.stringify(metrics))
		return
	RenderingServer.global_shader_parameter_set(&"roc_pavement_page",ImageTexture.create_from_image(result.lookup))
	RenderingServer.global_shader_parameter_set(&"roc_pavement_atlas",ImageTexture.create_from_image(result.atlas))
	RenderingServer.global_shader_parameter_set(&"roc_pavement_grid",result.grid)
	RenderingServer.global_shader_parameter_set(&"roc_pavement_layout",result.layout)
	_ready_to_render=true


func _cancel()->void:
	_generation+=1
	if _job!=null:
		_job.cancel()
		_job=null


func _exit_tree()->void:
	_cancel()
	if _owner!=get_instance_id():
		return
	_owner=0
	RenderingServer.global_shader_parameter_set(&"roc_pavement_state",Vector2.ZERO)
	RenderingServer.global_shader_parameter_set(&"roc_pavement_page",EMPTY)
	RenderingServer.global_shader_parameter_set(&"roc_pavement_atlas",EMPTY)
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


static func bake(rows:Array[Dictionary],cancel:Callable=Callable())->Dictionary:
	var begin:=Time.get_ticks_msec()
	# Conservative padding fits the tent filter even at the coarsest tier.
	var gutter:=CELL_M/float(SAMPLE_OPTIONS.back())*0.5+0.002
	var pages:Dictionary={}
	var minimum:=Vector2i(10000,10000)
	var maximum:=Vector2i(-10000,-10000)
	for source_index in rows.size():
		if source_index%32==0 and cancel.is_valid() and cancel.call():
			return {}
		var f:Dictionary=rows[source_index]
		var center:Vector2=f.center
		var across:Vector2=f.across
		var along:=Vector2(-across.y,across.x)
		var cross_scale:=float(f.cross)
		var long_scale:=float(f.long)
		# True axis bounds for this oriented ellipse. Also project each page
		# onto its local axes so near-empty square corners take no atlas slot.
		# Include the 1/2 texel gutter on both sides used by actual samples.
		var extent:=Vector2(
			Vector2(across.x*cross_scale,along.x*long_scale).length(),
			Vector2(across.y*cross_scale,along.y*long_scale).length())
		extent+=Vector2.ONE*gutter
		var low:=Vector2i(((center-extent)/CELL_M).floor())
		var high:=Vector2i(((center+extent)/CELL_M).floor())
		var projected_half:float=(CELL_M*0.5+gutter)*(absf(across.x)+absf(across.y))
		for x in range(low.x,high.x+1):
			for z in range(low.y,high.y+1):
				var offset:Vector2=(Vector2(x,z)+Vector2.ONE*0.5)*CELL_M-center
				if absf(offset.dot(across))>cross_scale+projected_half \
						or absf(offset.dot(along))>long_scale+projected_half:
					continue
				var addr:=Vector3i(x,z,int(f.elevated))
				var local:Array=pages.get_or_add(addr,[])
				local.append(f)
				minimum=minimum.min(Vector2i(x,z))
				maximum=maximum.max(Vector2i(x,z))
	if pages.is_empty():
		return {}
	if pages.size()>MAX_PAGES:
		return {"metrics":{"error":"page_budget","fixtures":rows.size(),"pages":pages.size()}}
	var table_size:=maximum-minimum+Vector2i.ONE
	if table_size.x>MAX_LOOKUP_AXIS or table_size.y>MAX_LOOKUP_AXIS:
		return {"metrics":{"error":"lookup_extent","fixtures":rows.size(),"pages":pages.size(),
			"table_width":table_size.x,"table_height":table_size.y}}
	var samples:=sample_density(pages.size(),table_size)
	if samples==0:
		return {"metrics":{"error":"atlas_allocation","fixtures":rows.size(),"pages":pages.size()}}
	var used_rows:=ceili(float(pages.size())/ATLAS_COLUMNS)
	var page:=samples+2
	var step:=CELL_M/float(samples)
	var image_size:=Vector2i(ATLAS_COLUMNS*page,used_rows*page)
	var image:=Image.create(image_size.x,image_size.y,false,Image.FORMAT_RGH)
	var lookup:=Image.create(table_size.x,table_size.y,false,Image.FORMAT_RGBA8)
	var order:=pages.keys()
	order.sort()
	var lit_texels:=0
	var max_candidates:=0
	var upper_pages:=0
	for i in order.size():
		if i%8==0 and cancel.is_valid() and cancel.call():
			return {}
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
		var first: Vector2=Vector2(key.x,key.y)*CELL_M-Vector2.ONE*(step*0.5)
		# Write candidate footprints only within their conservative texel bounds.
		# Keep premultiplied elevation so bilinear filtering cannot edge-blend
		# valid heights with empty texels, including the cell gutters.
		var a:=PackedFloat32Array()
		var h:=PackedFloat32Array()
		a.resize(page*page)
		h.resize(page*page)
		for f:Dictionary in candidates:
			var center:Vector2=f.center
			var r:float=maxf(f.long,f.cross)
			var lo:=Vector2i(((center-Vector2.ONE*r-first)/step).floor()).max(Vector2i.ZERO)
			var hi:=Vector2i(((center+Vector2.ONE*r-first)/step).ceil()).min(Vector2i(page-1,page-1))
			for py in range(lo.y,hi.y+1):
				for px in range(lo.x,hi.x+1):
					var p:=first+Vector2(px,py)*step
					var power:=_energy(f,p)
					if power<=0.001:
						continue
					var k:=py*page+px
					var slope:Vector2=f.slope
					a[k]+=power
					h[k]+=power*(float(f.height)+slope.dot(p-center))
		for py in page:
			for px in page:
				var k:=py*page+px
				if a[k]>0.001:
					image.set_pixel(x*page+px,y*page+py,Color(a[k],h[k],0,1))
					lit_texels+=1
	return {"atlas":image,"lookup":lookup,"grid":Vector4(minimum.x,minimum.y,table_size.x,table_size.y),
		"layout":Vector2(samples,page),
		"metrics":{"fixtures":rows.size(),"pages":pages.size(),"elevated_pages":upper_pages,"samples_per_cell":samples,
			"atlas_bytes":image.get_data_size()+lookup.get_data_size(),"lit_texels":lit_texels,
			"max_page_candidates":max_candidates,"bake_ms":Time.get_ticks_msec()-begin}}

## Pick the highest uniform density that keeps every page and the lookup.
## Never pick a different resolution for adjacent cells.
static func sample_density(page_count:int,table_size:Vector2i)->int:
	var image_rows:=ceili(float(page_count)/ATLAS_COLUMNS)
	if image_rows>255 or page_count<=0:
		return 0
	for samples:int in SAMPLE_OPTIONS:
		var page:=samples+2
		if 4*(ATLAS_COLUMNS*image_rows*page*page+table_size.x*table_size.y)<=MAX_BYTES:
			return samples
	return 0
