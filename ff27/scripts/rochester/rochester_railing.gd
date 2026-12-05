## Shared railing finishes and member UVs. Art choice has no effect on collision.
extends RefCounted

enum Finish { GALVANIZED_STEEL, WEATHERED_TIMBER }
const DIR := "res://ff27/assets/rochester_surfaces/"
const SCANS := [
	[preload(DIR+"rail_galvanized_color.webp"),preload(DIR+"rail_galvanized_rough.webp"),
		preload(DIR+"rail_galvanized_normal.webp")],
	[preload(DIR+"rail_weathered_timber_color.webp"),preload(DIR+"rail_weathered_timber_rough.webp"),
		preload(DIR+"rail_weathered_timber_normal.webp")],
]


static func make_material(finish: Finish) -> StandardMaterial3D:
	var wood := finish==Finish.WEATHERED_TIMBER
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Weathered timber railing" if wood else "Galvanized steel railing"
	mat.albedo_texture=SCANS[finish][0]
	mat.roughness_texture=SCANS[finish][1]
	mat.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.normal_enabled=true
	mat.normal_texture=SCANS[finish][2]
	mat.normal_scale=0.62 if wood else 0.34
	mat.albedo_color=Color("#ddbe9a") if wood else Color("#9ca6a8")
	mat.metallic=0.0 if wood else 0.72
	mat.roughness=0.85 if wood else 0.64
	mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


## V follows the member axis for both beams and posts, so the real wood grain
## does not run across the members. Global station offsets avoid a per-box repeat.
static func member(tool: SurfaceTool,a:Vector3,b:Vector3,width:float,depth:float,station:float)->void:
	var along:=a.direction_to(b)
	var side:=along.cross(Vector3.UP).normalized()
	if side.length_squared()<0.1:
		side=Vector3.RIGHT
	var up:=side.cross(along).normalized()
	var s:=side*width*0.5
	var u:=up*depth*0.5
	_side(tool,a-s-u,b-s-u,b+s-u,a+s-u,-up,width,station)
	_side(tool,a+s+u,b+s+u,b-s+u,a-s+u,up,width,station)
	_side(tool,a-s+u,b-s+u,b-s-u,a-s-u,-side,depth,station)
	_side(tool,a+s-u,b+s-u,b+s+u,a+s+u,side,depth,station)
	_side(tool,a-s-u,a-s+u,a+s+u,a+s-u,-along,width,station)
	_side(tool,b+s-u,b+s+u,b-s+u,b-s-u,along,width,station+a.distance_to(b))


static func _side(tool:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,w:float,s:float)->void:
	var end:=s+a.distance_to(b)
	var p:=[a,b,c,a,c,d]
	var tex:=[Vector2(0,s),Vector2(0,end),Vector2(w,end),Vector2(0,s),Vector2(w,end),Vector2(w,s)]
	var order:=[0,1,2,3,4,5] if -(b-a).cross(c-a).dot(n)>=0 else [0,2,1,3,5,4]
	for i: int in order:
		tool.set_normal(n)
		tool.set_uv(tex[i]*Vector2(2.1,1.25))
		tool.add_vertex(p[i])
