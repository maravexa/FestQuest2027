## Adversarial paint witness. Render the production strip into ArrayMesh and
## reconstruct the physical x of u=0 (middle divider of our two-lane stencil).
## Does not reuse the generator's paint_shift to predict the observed stripe.
extends Node
const Road=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
func emitted(shift:float)->Dictionary:
	var top:=SurfaceTool.new();var fascia:=SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES);fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
	var f={"left":Vector3(5,0,0),"right":Vector3(-5,0,0),"mid":Vector3.ZERO,"width":5.0,"station":0.0,
		"lane_meta":{"pos_m":5.0,"neg_m":5.0,"paint_span":3.7,"paint_shift":shift,"strip_code":21}}
	var n:=f.duplicate(true)
	for key:String in ["left","right","mid"]:n[key]+=Vector3(0,0,10)
	n.station=10.0
	Road.emit_strip(top,fascia,f,n,Vector3.ZERO,21.,.18)
	var mesh:=top.commit();var arrays:=mesh.surface_get_arrays(0)
	var pos:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX];var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var codes:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV2]
	var x:=INF
	for i in [0,6]:
		var j:int=i+1
		var code:=roundi(codes[i].y)
		if ((code>>3)&7)!=2 or (code&4)==0 or uv[i].x*uv[j].x>0.:continue
		x=lerpf(pos[i].x,pos[j].x,-uv[i].x/(uv[j].x-uv[i].x))
	return {"mesh_unindexed_vertices":pos,"emitted_centre_divider_x":x}
func _ready()->void:
	var baseline:=emitted(0.0);var altered:=emitted(1.25)
	var expected_x:=0.0 # known stencil, separate from material/generation constants.
	var unchanged_geometry:bool=baseline.mesh_unindexed_vertices==altered.mesh_unindexed_vertices
	var clean:bool=absf(baseline.emitted_centre_divider_x-expected_x)<.05
	var caught:bool=absf(altered.emitted_centre_divider_x-expected_x)>.5
	print("FQ_STRIPE_ADVERSARY geometry_unchanged=%s baseline_x=%.3f altered_x=%.3f caught=%s"%[unchanged_geometry,baseline.emitted_centre_divider_x,altered.emitted_centre_divider_x,caught])
	get_tree().quit(0 if unchanged_geometry and clean and caught else 1)
