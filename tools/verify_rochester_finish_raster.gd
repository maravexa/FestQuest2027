## Requires a real renderer. Isolated fixture drives the shipping shader with the
## same signed cross-section and station coordinates used by the map, then samples pixels.
extends Node3D

const Kit=preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const ShaderWalk=preload("res://ff27/scripts/roads/rochester_walk_surface.gdshader")
const Concrete=preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
var mesh_node:MeshInstance3D
var viewer:Camera3D

func _ready() -> void:
	call_deferred("_run")

func _quad(material:Material,w:float,z0:float,z1:float,offset:float,code:float,clearance:=1.0) -> MeshInstance3D:
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for vertex:Vector3 in [Vector3(-w,0,z0),Vector3(w,0,z0),Vector3(-w,0,z1),
			Vector3(w,0,z0),Vector3(w,0,z1),Vector3(-w,0,z1)]:
		tool.set_uv(Vector2(vertex.x,vertex.z))
		tool.set_uv2(Vector2(w,code))
		tool.set_color(Color(clearance,1,1))
		tool.set_normal(Vector3.UP)
		tool.add_vertex(vertex+Vector3.RIGHT*offset)
	var item:=MeshInstance3D.new()
	item.mesh=tool.commit()
	item.material_override=material
	add_child(item)
	return item

func _run() -> void:
	var dir:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if dir.is_empty() or RenderingServer.get_current_rendering_method()=="dummy":
		get_tree().quit(2)
		return
	var world:=WorldEnvironment.new()
	world.environment=Environment.new()
	world.environment.background_mode=Environment.BG_COLOR
	world.environment.background_color=Color("#303e32")
	world.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color=Color.WHITE
	world.environment.ambient_light_energy=1.0
	add_child(world)
	var sun:=DirectionalLight3D.new();add_child(sun)
	sun.rotation_degrees=Vector3(-60,25,0)
	mesh_node=_quad(Kit.asphalt(),5.1,-20,20,0,21)
	var walk:=ShaderMaterial.new()
	walk.shader=ShaderWalk;walk.set_shader_parameter("scan",Concrete)
	_quad(walk,1.1,-20,20,6.2,0)
	viewer=Camera3D.new()
	add_child(viewer)
	viewer.global_position=Vector3(0,15,0)
	viewer.look_at_from_position(viewer.position,Vector3.ZERO,Vector3.FORWARD)
	viewer.keep_aspect=Camera3D.KEEP_WIDTH
	viewer.projection=Camera3D.PROJECTION_ORTHOGONAL
	viewer.size=15.2
	viewer.make_current()
	for i in range(8):
		await RenderingServer.frame_post_draw
	var img:=get_viewport().get_texture().get_image()
	# One short independent piece verifies clearance suppresses both lane colors.
	_quad(Kit.asphalt(),1.0,2.0,8.0,-6.2,75,0.0)
	for i in range(3):
		await RenderingServer.frame_post_draw
	img=get_viewport().get_texture().get_image()
	var mask_ink:=_read(img,-6.2+0.105,4.0)
	var mask_plain:=_read(img,-6.2+0.29,4.0)
	var a:=_read(img,-4.42,0)
	var b:=_read(img,4.42,0)
	var dash:=_read(img,0,0)
	var gap:=_read(img,0,4.1)
	var walk_col:=_read(img,6.2,1.1)
	var joint:=_read(img,6.2,0)
	var foot_range:=_grain_range(img,6.0)
	var road_range:=_grain_range(img,1.8)
	var path:=dir+"/finish-material-validation.png"
	var result:=img.save_png(path)
	# An identical world-space section switches from an in-road profile to a
	# junction patch. No surface detail at its mouth may depend on that choice.
	var apron:=_quad(Kit.asphalt(),1.0,-7.0,-1.0,-6.25,72,0.46)
	for i in range(3):
		await RenderingServer.frame_post_draw
	var a_img:=get_viewport().get_texture().get_image()
	apron.hide()
	_quad(Kit.asphalt(),1.0,-7.0,-1.0,-6.25,0,1.0)
	for i in range(3):
		await RenderingServer.frame_post_draw
	var b_img:=get_viewport().get_texture().get_image()
	var seam_error:=0.0
	for i in range(19):
		for j in range(13):
			var x:float=-6.91+i*0.071
			var z:float=-3.16-j*0.11
			seam_error=maxf(seam_error,absf(_read(a_img,x,z).get_luminance()-_read(b_img,x,z).get_luminance()))
	# Real lane-profile patch at a deterministic station: compare it with a
	# shader rendered at the exact same world position without a lane profile.
	var inside_patch:=_mean_sample(img,3.4,2.0)
	var outside_patch:=_mean_sample(img,3.4,-3.9)
	mesh_node.hide()
	_quad(Kit.asphalt(),5.1,-20,20,0,0)
	for frame in range(3):
		await RenderingServer.frame_post_draw
	var anonymous:=get_viewport().get_texture().get_image()
	var repaired_contrast:=_mean_sample(anonymous,3.4,2.0)-inside_patch
	var outside_variation:=absf(_mean_sample(anonymous,3.4,-3.9)-outside_patch)
	print("FQ_FINISH_REPAIR contrast=",repaired_contrast," nearby_unrepaired_delta=",outside_variation)

	print("FQ_FINISH_RASTER left=",a.to_html()," right=",b.to_html()," dash=",dash.to_html(),
		" gap=",gap.to_html()," footway=",walk_col.to_html()," joint=",joint.to_html()," masked_line=",mask_ink.to_html()," concrete_grain_range=",foot_range," asphalt_grain_range=",road_range," apron_to_patch_max_luma_delta=",seam_error," file=",path)
	var good:=a.r>a.b*1.19 and b.b>b.r*0.75 and b.get_luminance()>gap.get_luminance()*1.8 \
		and dash.get_luminance()>gap.get_luminance()*1.7 and walk_col.get_luminance()>gap.get_luminance()*1.15 \
		and foot_range>0.04 and road_range>0.04 and mask_ink.r<mask_plain.r*1.5 and mask_ink.r<mask_ink.b*1.15 and seam_error<0.009 and repaired_contrast>0.018 and outside_variation<0.022
	get_tree().quit(0 if good and result==OK else 1)


func _read(img:Image,x:float,z:float)->Color:
	var xy:=viewer.unproject_position(Vector3(x,0,z))
	return img.get_pixelv(Vector2i(xy.round()))

func _grain_range(img:Image,center_x:float)->float:
	# Entirely inside a slab, away from seams/paint, this must NOT be constant.
	var values:=PackedFloat32Array()
	for i in range(31):
		for j in range(19):
			values.append(_read(img,center_x+(i-15)*0.021,0.28+j*0.029).get_luminance())
	values.sort()
	return values[int(values.size()*0.9)]-values[int(values.size()*0.1)]


func _mean_sample(img: Image, x: float, z: float) -> float:
	var amount:=0.0
	for i in range(7):
		for j in range(7):
			amount+=_read(img,x+(i-3)*0.04,z+(j-3)*0.045).get_luminance()
	return amount/49.0
