## Terrain-only smoke. Run in a disposable project, never the game checkout.
## Both providers consume the same 2 m unconditioned elevation array.
## Neither loads Rochester roads, terrain seats, collision, art, or streaming.
extends SceneTree
const SIDE:=256
const STEP:=2.0
func _initialize()->void:
	call_deferred("_exercise")
func _exercise()->void:
	if not ClassDB.class_exists(&"Terrain3D"):
		push_error("Terrain3D did not register")
		quit(2)
		return
	var values:=FileAccess.get_file_as_bytes("res://ground.f32")
	assert(values.size()==SIDE*SIDE*4)
	var heights:=values.to_float32_array()
	var img:=Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RF,values)
	var test_root:=Node3D.new()
	root.add_child(test_root)
	var camera:=Camera3D.new()
	camera.current=true
	camera.far=1200.
	test_root.add_child(camera)
	camera.position=Vector3(235,195,212)
	camera.look_at(Vector3(265,153,295))
	var use_clipmap:=OS.get_environment("FQ_GROUND_PROVIDER")!="native"
	var started:=Time.get_ticks_usec()
	var err:=0.0
	if use_clipmap:
		var terrain:Node3D=ClassDB.instantiate(&"Terrain3D")
		terrain.set("region_size",SIDE)
		terrain.set("vertex_spacing",STEP)
		terrain.set("collision_mode",0)
		terrain.set("free_editor_textures",false)
		test_root.add_child(terrain)
		var data:Variant=terrain.get("data")
		var images:Array[Image]=[img,null,null]
		data.import_images(images,Vector3.ZERO,0.,1.)
		for j in range(2,SIDE-2,17):
			for i in range(2,SIDE-2,17):
				var valid_height:=float(data.get_height(Vector3(i*STEP,0,j*STEP)))
				if not is_finite(valid_height):
					err=INF
				else:
					err=maxf(err,absf(valid_height-heights[j*SIDE+i]))
	else:
		var vertices:=PackedVector3Array()
		var normals:=PackedVector3Array()
		var indices:=PackedInt32Array()
		vertices.resize(SIDE*SIDE)
		normals.resize(SIDE*SIDE)
		for j in range(SIDE):
			for i in range(SIDE):
				var n:=j*SIDE+i
				vertices[n]=Vector3(i*STEP,heights[n],j*STEP)
				var left:=heights[j*SIDE+maxi(0,i-1)]
				var right:=heights[j*SIDE+mini(SIDE-1,i+1)]
				var top:=heights[maxi(0,j-1)*SIDE+i]
				var bottom:=heights[mini(SIDE-1,j+1)*SIDE+i]
				normals[n]=Vector3(left-right,STEP*2.,top-bottom).normalized()
				if i+1<SIDE and j+1<SIDE:
					indices.append_array(PackedInt32Array([n,n+1,n+SIDE,n+1,n+1+SIDE,n+SIDE]))
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=vertices
		arrays[Mesh.ARRAY_NORMAL]=normals
		arrays[Mesh.ARRAY_INDEX]=indices
		var m:=ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var model:=MeshInstance3D.new()
		model.mesh=m
		test_root.add_child(model)
	print("FQ_PROVIDER ",JSON.stringify({"provider":"clipmap" if use_clipmap else "native","source_samples":heights.size(),
		"max_sample_error_m":err,"setup_ms":(Time.get_ticks_usec()-started)*.001}))
	if DisplayServer.get_name()!="headless":
		var sun:=DirectionalLight3D.new()
		sun.rotation_degrees=Vector3(-38,28,0)
		test_root.add_child(sun)
		for frame in range(8):
			await RenderingServer.frame_post_draw
		var screen:=root.get_texture().get_image()
		screen.save_png("user://"+("clipmap" if use_clipmap else "native")+".png")
	quit(0 if err<0.001 else 1)
