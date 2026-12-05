## On-deck outside barrier, not an in-carriageway median. Both the visible
## barrier and the collider use the actual crowned edge or walked fascia.
extends RefCounted

const Kit=preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Walk=preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const HEIGHT:=1.08 # 42.5 in; game scale, not a physical crash-test assertion.
const TINT:=Color(.67,.66,.60)
const TOP:=Color(.73,.71,.65)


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
