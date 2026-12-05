## Source-backed regulatory signs share a tile-owned mesh and the traffic
## authority uses the same directed approach independently of visual LOD.
extends RefCounted

const Breakaway := preload("res://ff27/scripts/roads/rochester_breakaway_props.gd")
const Data := preload("res://ff27/data/rochester/rochester_stop_records.gd")
const TILE_M := 256.0
const QUERY_CELL_M := 48.0
const RANGE_M := 110.0
const MAX_DECK_ERROR_M := 2.55
const SIGN_WIDTH_M := 0.762
const SIGN_BOTTOM_M := 2.13
const RED := Color("#b31b26")
const WHITE := Color("#fffdf3")
const METAL := Color("#9aa1a1")
const SEGMENTS := {
	"S":["t","lu","mid","rl","b"],
	"T":["t","center"],
	"O":["t","lu","ll","ru","rl","b"],
	"P":["t","lu","ll","ru","mid"],
	"A":["t","lu","ll","ru","rl","mid"],
	"L":["lu","ll","b"],
	"W":["lu","ll","ru","rl","center_l","b"],
	"Y":["diag_l","diag_r","center_l"],
}

var by_tile: Dictionary={}
var by_cell: Dictionary={}
var _deck_at: Callable
var _standard: ArrayMesh
var _all_way: ArrayMesh
var _broken: Dictionary = {}
var _post_shape: CylinderShape3D


func configure(deck_at:Callable)->void:
	_deck_at=deck_at
	_broken.clear()
	by_tile.clear()
	by_cell.clear()
	for row:Array in Data.RECORDS:
		var point:=Vector2(row[0],row[1])
		var post:=Vector2(row[2],row[3])
		var cell:=_cell(point)
		var tile:=Vector2i(floori(post.x/TILE_M),floori(post.y/TILE_M))
		var items:Array=by_tile.get_or_add(tile,[])
		items.append(row)
		var candidates:Array=by_cell.get_or_add(cell,[])
		candidates.append(row)


func tile_guard_ready(tile:Vector2i,ready:Callable)->bool:
	for row:Array in by_tile.get(tile,[]):
		if not ready.call(Vector3(row[2],0.0,row[3])):
			return false
	return true


func mount_tile(root:Node3D,tile:Vector2i,origin:Vector2,sampler:Callable,guard:Callable=Callable())->void:
	var records:Array=by_tile.get(tile,[])
	if records.is_empty() or not sampler.is_valid():
		return
	var batches:Array=[[],[]]
	for row:Array in records:
		var point:=Vector2(row[2],row[3])
		var height:=float(sampler.call(point))
		if not is_finite(height):
			continue
		var form:=placement(row,origin,height)
		if guard.is_valid():
			# The post was sourced on the travel-right side of its approach.
			var out:=Vector2(-float(row[5]),float(row[4])).normalized()
			var safe:Vector3=guard.call(Vector3(point.x,height,point.y),out,0.065)
			if not safe.is_finite():
				continue
			form.origin=Vector3(safe.x-origin.x,safe.y-0.02,safe.z-origin.y)
		batches[int(row[13])].append({"form":form,"key":"%s:%s"%[row[10],row[8]]})
	var shafts := Breakaway.new()
	shafts.name = "StopSignPostCollisions"
	shafts.collision_layer = 1
	shafts.collision_mask = 0
	shafts.add_to_group("rochester_stop_sign_pole")
	root.add_child(shafts)
	if not is_instance_valid(_post_shape):
		_post_shape = CylinderShape3D.new()
		_post_shape.radius = 0.055
		_post_shape.height = SIGN_BOTTOM_M+SIGN_WIDTH_M
	for k in batches.size():
		var forms:Array=batches[k]
		if forms.is_empty():
			continue
		if _standard==null:
			_standard=prototype(false)
			_all_way=prototype(true)
		var mesh:=MultiMesh.new()
		mesh.transform_format=MultiMesh.TRANSFORM_3D
		mesh.mesh=_all_way if k>0 else _standard
		mesh.instance_count=forms.size()
		for i in forms.size():
			mesh.set_instance_transform(i,forms[i].form)
		var batch:=MultiMeshInstance3D.new()
		batch.name="RochesterStopAllWay" if k>0 else "RochesterStopSigns"
		batch.multimesh=mesh
		batch.set_meta(&"source_forms",forms)
		batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Bound rendering by streaming, plus a coarse distance greater
		# than the tile diagonal: a neighboring pole cannot fade just
		# because it is far from the MultiMesh instance's tile origin.
		batch.visibility_range_end=520.0
		root.add_child(batch)
		for i in forms.size():
			var form: Transform3D = forms[i].form
			var pole := CollisionShape3D.new()
			pole.shape = _post_shape
			pole.position = form.origin+Vector3.UP*(0.5*_post_shape.height)
			shafts.add_child(pole)
			var fixture := shafts.own_fixture(pole,form,_broken,forms[i].key,Breakaway.SIGN)
			Breakaway.register_batched(fixture,batch,i,form)


static func placement(row:Array,origin:Vector2,height:float)->Transform3D:
	# Local front +Z faces drivers, opposite the active travel vector.
	var front:=Vector3(-row[4],0.0,-row[5]).normalized()
	var basis:=Basis(Vector3.UP.cross(front),Vector3.UP,front)
	return Transform3D(basis,Vector3(row[2]-origin.x,height-0.02,row[3]-origin.y))


func approach(position:Vector3,heading:Vector3,source:StringName)->Dictionary:
	if not position.is_finite() or not heading.is_finite() or by_cell.is_empty():
		return {}
	var head:=Vector2(heading.x,heading.z).normalized()
	if head.is_zero_approx():
		return {}
	var eye:=Vector2(position.x,position.z)
	var end:=eye+head*RANGE_M
	var lo:=_cell(eye.min(end)-Vector2.ONE*9.0)
	var hi:=_cell(eye.max(end)+Vector2.ONE*9.0)
	var nearest:=RANGE_M
	var out:Dictionary={}
	for z in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var candidates:Array=by_cell.get(Vector2i(x,z),[])
			for row:Array in candidates:
				# A known directed road ID is authoritative. Never infer a
				# far stop by proximity on a frontage road or divided deck.
				if not source.is_empty() and StringName(row[8])!=source:
					continue
				var toward:=Vector2(row[4],row[5])
				if head.dot(toward)<0.85:
					continue
				var ref:=Vector2(row[0],row[1])
				var delta:=ref-eye
				var d:=delta.dot(toward)
				if d < -4.0 or d>=nearest:
					continue
				var side:=delta.dot(Vector2(-toward.y,toward.x))
				if side>0.75 or side < -float(row[12])-0.65:
					continue
				if source.is_empty() and (d>23.0 or absf(side)>3.25):
					continue
				if _deck_at.is_valid():
					var y:=float(_deck_at.call(ref,0.0,str(row[9])))
					if is_finite(y) and absf(position.y-y)>MAX_DECK_ERROR_M+maxf(d,0.0)*0.13:
						continue
				out={"key":"%s:%s"%[row[10],row[8]],"distance_m":d,
					"junction":Vector2(row[6],row[7]),"all_way":row[13],"stop_record":row[10],
					"approach_id":row[8],"road":row[9]}
				nearest=d
	return out


static func _cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/QUERY_CELL_M),floori(p.y/QUERY_CELL_M))


static func prototype(all_way:bool)->ArrayMesh:
	var mesh:=SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat:=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true
	mat.roughness=0.56
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	mesh.set_material(mat)
	var cy:=SIGN_BOTTOM_M+SIGN_WIDTH_M*0.5
	for i in 4:
		var a:=float(i)*PI*0.5
		var b:=float(i+1)*PI*0.5
		var p:=Vector3(cos(a)*0.034,-0.27,sin(a)*0.028)
		var q:=Vector3(cos(b)*0.034,-0.27,sin(b)*0.028)
		_quad(mesh,p,q,q+Vector3.UP*(cy+0.36),p+Vector3.UP*(cy+0.36),METAL.darkened(0.15))
	var front:=Vector3(0,cy,0.050)
	var back:=Vector3(0,cy,0.037)
	_octagon(mesh,back,0.381,METAL)
	_octagon(mesh,front,0.381,RED)
	_octagon(mesh,front+Vector3.FORWARD*-0.0008,0.357,WHITE)
	_octagon(mesh,front+Vector3.FORWARD*-0.0016,0.324,RED)
	_word(mesh,"STOP",cy,0.054,0.177,0.113,0.032,0.022,WHITE)
	if all_way:
		var plaque_y:=SIGN_BOTTOM_M-0.116
		_rect(mesh,-0.236,plaque_y-0.073,0.472,0.146,0.051,WHITE)
		_rect(mesh,-0.228,plaque_y-0.064,0.456,0.128,0.052,RED)
		_word(mesh,"ALL WAY",plaque_y,0.054,0.073,0.048,0.011,0.011,WHITE)
	mesh.index()
	return mesh.commit()


static func _octagon(mesh:SurfaceTool,center:Vector3,width:float,tint:Color)->void:
	var diameter:=width/cos(PI/8.0)
	for i in 8:
		var a:=float(i)*PI/4.0+PI/8.0
		var b:=float(i+1)*PI/4.0+PI/8.0
		var p:=center+Vector3(cos(a),sin(a),0.0)*diameter
		var q:=center+Vector3(cos(b),sin(b),0.0)*diameter
		_triangle(mesh,center,q,p,Vector3.BACK,tint)


static func _word(mesh:SurfaceTool,word:String,y:float,z:float,h:float,w:float,gap:float,d:float,tint:Color)->void:
	var cursor:=-(float(word.length())*(w+gap)-gap)*0.5
	for glyph:String in word:
		var b:=y-h*0.5
		for part:String in SEGMENTS.get(glyph,[]):
			match part:
				"t":_rect(mesh,cursor,b+h-d,w,d,z,tint)
				"mid":_rect(mesh,cursor,b+h*0.49,w,d,z,tint)
				"b":_rect(mesh,cursor,b,w,d,z,tint)
				"lu":_rect(mesh,cursor,b+h*0.49,d,h*0.51,z,tint)
				"ll":_rect(mesh,cursor,b,d,h*0.51,z,tint)
				"ru":_rect(mesh,cursor+w-d,b+h*0.49,d,h*0.51,z,tint)
				"rl":_rect(mesh,cursor+w-d,b,d,h*0.51,z,tint)
				"center":_rect(mesh,cursor+(w-d)*0.5,b,d,h,z,tint)
				"center_l":_rect(mesh,cursor+(w-d)*0.5,b,d,h*0.51,z,tint)
				"diag_l":_slant(mesh,Vector3(cursor+d*0.5,b+h,z),Vector3(cursor+w*0.5,b+h*0.48,z),d,tint)
				"diag_r":_slant(mesh,Vector3(cursor+w-d*0.5,b+h,z),Vector3(cursor+w*0.5,b+h*0.48,z),d,tint)
		cursor+=w+gap


static func _slant(mesh:SurfaceTool,a:Vector3,b:Vector3,width:float,tint:Color)->void:
	var side:=Vector3(-(b-a).y,(b-a).x,0.0).normalized()*width*0.5
	_quad(mesh,a-side,a+side,b+side,b-side,tint)


static func _rect(mesh:SurfaceTool,x:float,y:float,w:float,h:float,z:float,tint:Color)->void:
	_quad(mesh,Vector3(x,y,z),Vector3(x,y+h,z),Vector3(x+w,y+h,z),Vector3(x+w,y,z),tint)


static func _quad(mesh:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,tint:Color)->void:
	var n:=-(b-a).cross(c-a).normalized()
	_triangle(mesh,a,b,c,n,tint)
	_triangle(mesh,c,d,a,n,tint)


static func _triangle(mesh:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,n:Vector3,tint:Color)->void:
	for point:Vector3 in [a,b,c]:
		mesh.set_normal(n)
		mesh.set_color(tint)
		mesh.add_vertex(point)
