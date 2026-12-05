## On-deck outside barrier, not an in-carriageway median. Both the visible
## barrier and the collider use the actual crowned edge or walked fascia.
extends RefCounted

const Kit=preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Walk=preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const Steel=preload("res://ff27/scripts/roads/rochester_highway_divider_mesh.gd")
const HEIGHT:=1.08 # 42.5 in; game scale, not a physical crash-test assertion.
const TINT:=Color(.67,.66,.60)
const TOP:=Color(.73,.71,.65)
# NYSDOT bridge detail BD-RS2 is a visual reference, not surveyed hardware.
# Chosen deck IDs are in-game art assignments, never inferred from girder metal.
const STEEL_GAMEPLAY_BINS := {
	"1014820":true, # NY-104 over Kodak Park railroad
	"1023021":true, "1023022":true, # I-490 over NY-33
	"1023101":true, "1023102":true, # I-390 over NY-33A
	"1025841":true, "1025842":true, # I-390 over Rochester & Southern RR
	"1052080":true, # Dewitt Road over NY-104: narrow steel rails in state aerial
	"1052221":true, "1052222":true, # NY-104 over Culver Road
	"1070881":true, "1070882":true, # I-590 over South Winton Road
}
const ZINC:=Color(.66,.70,.72)
const POST_ZINC:=Color(.48,.52,.55)
const RAIL_LEVELS := [.33,.57,.80,1.025]
const POST_STEP:=2.20
const RAIL_HALF_W:=.060
const RAIL_HALF_H:=.055


static func steel_style(id:String,wrapped_walk:bool)->bool:
	return not wrapped_walk and STEEL_GAMEPLAY_BINS.has(id)


static func steel_material()->StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.vertex_color_use_as_albedo=true
	m.vertex_color_is_srgb=true
	m.metallic=.42
	m.roughness=.48
	return m


static func anchor(section:Dictionary,side:int,row:Array)->Vector3:
	var edge:Vector3=section.left if side==1 else section.right
	var other:Vector3=section.right if side==1 else section.left
	var out:=edge-other
	out.y=0.0
	var walk:=Kit.eligible_walk(row)
	if walk:
		# Exact formula of the shared sidewalk fascia, inset so no portion
		# of the rail hangs beyond the shelf or narrows the centerline.
		var miter:=out*.5/maxf(.1,float(section.width))
		return edge+miter*(Walk.WALK_WIDTH-.11)+Vector3.UP*(Walk.CURB_RISE+.012)
	return edge-out.normalized()*.25


static func emit(art:SurfaceTool,collision:SurfaceTool,shift:Vector3,r:Dictionary)->void:
	var a:Vector3=r.a
	var b:Vector3=r.b
	var aa:Vector3=r.out_a
	var bb:Vector3=r.out_b
	var walk:bool=r.wrapped_walk
	# Thick, chamfered concrete parapet. The vehicle-facing toe tapers
	# upwards; the outward face stays almost plumb. Never drives its
	# base below the visible deck into a tier below.
	var profile:=[Vector2(-.095,-.025),Vector2(-.095,.12),Vector2(-.089,.93),
		Vector2(-.060,HEIGHT),Vector2(.077,HEIGHT),Vector2(.097,.96),Vector2(.099,-.025)] if walk else [
		Vector2(-.225,-.025),Vector2(-.225,.11),Vector2(-.12,.34),Vector2(-.090,.99),
		Vector2(-.049,HEIGHT),Vector2(.130,HEIGHT),Vector2(.166,1.01),Vector2(.177,-.025)]
	for i in range(1,profile.size()):
		var p:Vector2=profile[i-1]
		var q:Vector2=profile[i]
		var start:=a+aa*p.x+Vector3.UP*p.y-shift
		var stop:=b+bb*p.x+Vector3.UP*p.y-shift
		var high_a:=a+aa*q.x+Vector3.UP*q.y-shift
		var high_b:=b+bb*q.x+Vector3.UP*q.y-shift
		var n:=aa.lerp(bb,.5).normalized()*signf(p.y-q.y)
		if absf(p.y-q.y)<.00001:n=Vector3.UP
		var color:=TOP if n.y>.5 else TINT.lerp(Color(.51,.50,.44),.24 if n.dot(aa)<0 else .07)
		_quad(art,start,stop,high_b,high_a,n,color)
	# Fewer physics triangles: a single beveled wall profile still gives
	# authoritative full height, but no tiny trim facets for sweep tests.
	var outer:=.097 if walk else .177
	var inner:=.095 if walk else .225
	var a_out:=a+aa*outer-shift
	var a_in:=a-aa*inner-shift
	var b_out:=b+bb*outer-shift
	var b_in:=b-bb*inner-shift
	var up:=Vector3.UP*HEIGHT
	var low:=Vector3.DOWN*.02
	_quad(collision,a_in+low,b_in+low,b_in+up,a_in+up,-aa,TINT)
	_quad(collision,a_out+low,b_out+low,b_out+up,a_out+up,aa,TINT)
	_quad(collision,a_in+up,b_in+up,b_out+up,a_out+up,Vector3.UP,TINT)


## Four closed box profiles on slim anchored uprights. Emit the same member
## envelopes into physics so gaps below / between rails are real, not hidden
## concrete walls. No stand-alone rail instances or per-post physics bodies.
static func emit_steel(art:SurfaceTool,collision:SurfaceTool,shift:Vector3,r:Dictionary)->int:
	var a:Vector3=r.a
	var b:Vector3=r.b
	var sta0:=float(r.sta0)
	var sta1:=float(r.sta1)
	var fa:={"p":a,"n":r.out_a,"station":sta0}
	var fb:={"p":b,"n":r.out_b,"station":sta1}
	for level:float in RAIL_LEVELS:
		var profile:=[Vector2(-RAIL_HALF_W,level-RAIL_HALF_H),Vector2(-RAIL_HALF_W,level+RAIL_HALF_H),
			Vector2(RAIL_HALF_W,level+RAIL_HALF_H),Vector2(RAIL_HALF_W,level-RAIL_HALF_H)]
		Steel.append_steel_member(art,fa,fb,profile,ZINC,shift)
		Steel.append_steel_member(collision,fa,fb,profile,ZINC,shift)
	var direction:=b-a
	direction.y=0.0
	direction=direction.normalized()
	if absf(sta1-sta0)<.00001 or direction==Vector3.ZERO:
		return 0
	var low:=minf(sta0,sta1)
	var high:=maxf(sta0,sta1)
	# Stable bridge-relative phase. Own [low,high), independent of the
	# segment/tile orientation; contiguous fragments never double a post.
	var first:=ceili((low-.00001)/POST_STEP)
	var last:=ceili((high-.00001)/POST_STEP)
	for id in range(first,last):
		var t:=clampf((id*POST_STEP-sta0)/(sta1-sta0),0.0,1.0)
		var n:=Vector3(r.out_a).lerp(r.out_b,t).normalized()
		var at:=a.lerp(b,t)-shift
		for target:SurfaceTool in [art,collision]:
			Steel.append_steel_post(target,at+n*.081-Vector3.UP*.008,n,direction,Vector3(.106,1.074,.12),POST_ZINC)
			Steel.append_steel_post(target,at+n*.061-Vector3.UP*.012,n,direction,Vector3(.211,.047,.214),POST_ZINC)
	return last-first


static func _quad(mesh:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,tint:Color)->void:
	for tri:Array in [[a,b,c],[a,c,d]]:
		var normal:Vector3=(tri[1]-tri[0]).cross(tri[2]-tri[0])
		if normal.length_squared()<1e-10:continue
		normal=normal.normalized()
		if normal.dot(n)>0.0:tri.reverse()
		else:normal=-normal
		for p:Vector3 in tri:
			mesh.set_normal(normal)
			mesh.set_color(tint)
			mesh.add_vertex(p)
