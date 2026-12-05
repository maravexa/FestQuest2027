## Streamed low-poly sound-wall preview. NYSDOT supplies XY alignment only;
## foundation, texture and four metre nominal height are game assumptions.
extends RefCounted

const SOURCE := "res://ff27/data/rochester/rochester-i490-noise-walls.json"
const SharedSections = preload("res://ff27/scripts/roads/rochester_highway_divider_mesh.gd")
const Concrete = preload("res://ff27/scripts/roads/rochester_bridge_frame_mesh.gd")
const HEIGHT := 4.0
const HALF_WIDTH := 0.17
const FOOT_SEAT := 0.35
const EMPTY_ROAD_MARGIN := 0.45
const BIN_M := 8.0
const PIGMENT := Color(0.73,0.70,0.65)
const POST_PIGMENT := Color(0.66,0.64,0.60)
const TINT_END := Color(0.69,0.67,0.62)
const PANEL_M := 6.0
const POST_WIDTH_M := 0.42
const POST_LENGTH_M := 0.20
# Local north/south shoulder adjustments in game metres. NYSDOT XY stays
# immutable. Only these short windows clear baked neighbouring lane envelopes.
# [taper start, full offset start, full offset end, taper end, Z adjustment].
const FITS := {
	"490I43E14/0/0": [[1607.,1614.,1620.,1627.,-2.65],[1965.,1978.,2032.,2044.,-2.7]],
	"490I43E14/1/0": [[2275.,2290.,2334.,2348.,-3.6]],
	"490I43W14A/1/0": [[2985.,3003.,3010.,3024.,-1.3]],
	"490I43W14A/2/0": [[3059.,3061.,3069.,3088.,-1.8]],
}

var _tiles: Dictionary
var _material: StandardMaterial3D


func _init() -> void:
	# At most 12 affected tiles in this bounded inventory. No network calls.
	var bytes:=FileAccess.get_file_as_bytes(SOURCE)
	if bytes.is_empty() or bytes.size()>128*1024:
		return
	var data:Variant=JSON.parse_string(bytes.get_string_from_utf8())
	if data is Dictionary and data.get("version")==1 and data.get("epsg")==26918 and data.get("tiles") is Dictionary:
		_tiles=data.tiles


func mount_tile(root: Node3D,tile: Vector2i,origin:Vector2,ground:Callable)->Dictionary:
	var runs: Array=_tiles.get("%d,%d"%[tile.x,tile.y],[])
	if runs.is_empty():
		return {}
	var road:=_road_index(root.get_node_or_null("RochesterRoadDeck") as MeshInstance3D)
	var shift:=Vector3(origin.x,0.0,origin.y)
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mesh_length:=0.0
	var fitted_m:=0.0
	var blocked_length:=0.0
	var panels:=0
	var caps:=0
	var blocked:Array=[]
	var profile:=[Vector2(-HALF_WIDTH,0),Vector2(HALF_WIDTH,0),
		Vector2(HALF_WIDTH,HEIGHT+FOOT_SEAT),Vector2(-HALF_WIDTH,HEIGHT+FOOT_SEAT)]
	for run:Dictionary in runs:
		var frames:Array=[]
		for r:Array in run.frames:
			var p:=fitted_station(run.id,Vector2(r[0],r[1]))
			var n:=Vector2(r[3],r[4])
			var dx:float=(_tweak(float(r[0])+0.1,run.id)-_tweak(float(r[0])-0.1,run.id))*5.0
			var fitted_normal:=Vector2(n.x-dx*n.y,n.y).normalized()*n.length()
			n=fitted_normal
			# Sink the foundation across both faces on side slopes. This uses
			# the identical terrain triangles as the neighbouring tile.
			var base_y:=minf(float(ground.call(p-n*(POST_WIDTH_M*0.5))),
				minf(float(ground.call(p+n*(POST_WIDTH_M*0.5))),float(ground.call(p))))-FOOT_SEAT
			frames.append({"p":Vector3(p.x,base_y,p.y),"n":Vector3(n.x,0,n.y),"station":float(r[2])})
		var kept:Array[bool]=[]
		for i in range(1,frames.size()):
			var a:Dictionary=frames[i-1]
			var b:Dictionary=frames[i]
			var length:=float(b.station)-float(a.station)
			var safe:=not _blocks_pavement(a,b,shift,road)
			kept.append(safe)
			if not safe:
				blocked_length+=length
				blocked.append({"source":run.id,"at":Vector3(a.p).lerp(b.p,0.5),
					"length_m":length})
				continue
			SharedSections.append_steel_member(st,a,b,profile,PIGMENT,shift)
			mesh_length+=length
			if absf(_tweak(Vector3(a.p).lerp(Vector3(b.p),0.5).x,run.id))>0.005:
				fitted_m+=length
			for panel in range(ceili((float(a.station)-0.00001)/PANEL_M),ceili((float(b.station)-0.00001)/PANEL_M)):
				if panel==0:
					continue
				var station:=float(panel)*PANEL_M
				var t:=clampf((station-float(a.station))/length,0.0,1.0)
				var direction:=Vector3(b.p)-Vector3(a.p)
				direction.y=0.0
				direction=direction.normalized()
				var normal:=Vector3(a.n).lerp(Vector3(b.n),t).normalized()
				var point:=Vector3(a.p).lerp(Vector3(b.p),t)-shift
				SharedSections.append_steel_post(st,point,normal,direction,
					Vector3(POST_WIDTH_M,HEIGHT+FOOT_SEAT+0.06,POST_LENGTH_M),POST_PIGMENT)
				panels+=1
		for i in kept.size():
			if not kept[i]:
				continue
			# Interior tile splits share one station, with no endcaps at joins.
			if (i==0 and run.terminal_a) or (i>0 and not kept[i-1]):
				_cap(st,frames[i],Vector3(frames[i].p)-Vector3(frames[i+1].p),shift)
				caps+=1
			if (i+1==kept.size() and run.terminal_b) or (i+1<kept.size() and not kept[i+1]):
				_cap(st,frames[i+1],Vector3(frames[i+1].p)-Vector3(frames[i].p),shift)
				caps+=1
	var info={"metres":mesh_length,"screened_m":blocked_length,"obstructions":blocked,
		"caps":caps,"fitted_m":fitted_m,"pilasters":panels,"model_inferred":true}
	root.set_meta(&"rochester_noise_walls",info)
	if mesh_length<0.01:
		return info
	if _material==null:
		_material=Concrete.material()
	st.set_material(_material)
	st.index()
	var mesh:=st.commit()
	var visual:=MeshInstance3D.new()
	visual.name="RochesterSoundWalls"
	visual.mesh=mesh
	root.add_child(visual)
	var collision:=StaticBody3D.new()
	collision.name="RochesterSoundWallCollider"
	collision.add_to_group(&"rochester_sound_wall")
	var shape:=CollisionShape3D.new()
	var solid:=mesh.create_trimesh_shape()
	solid.backface_collision=true
	shape.shape=solid
	collision.add_child(shape)
	root.add_child(collision)
	return info


static func fitted_station(id:String,p:Vector2)->Vector2:
	return Vector2(p.x,p.y+_tweak(p.x,id))


static func _tweak(x:float,id:String)->float:
	var dz:=0.0
	for item:Array in FITS.get(id,[]):
		dz+=float(item[4])*smoothstep(item[0],item[1],x)*(1.0-smoothstep(item[2],item[3],x))
	return dz


func _cap(st:SurfaceTool,frame:Dictionary,direction:Vector3,shift:Vector3)->void:
	var p:=Vector3(frame.p)-shift
	var width:=Vector3(frame.n)*HALF_WIDTH
	var up:=Vector3.UP*(HEIGHT+FOOT_SEAT)
	direction.y=0.0
	var outward:=direction.normalized()
	var v:=[p-width,p+width,p+width+up,p-width+up]
	for indices:Array in [[0,1,2],[0,2,3]]:
		if (v[indices[1]]-v[indices[0]]).cross(v[indices[2]]-v[indices[0]]).dot(outward)>0.0:
			indices.reverse()
		for i:int in indices:
			st.set_color(TINT_END)
			st.set_normal(outward)
			st.add_vertex(v[i])


func _road_index(roads:MeshInstance3D)->Dictionary:
	var by_cell:Dictionary={}
	if not is_instance_valid(roads) or roads.mesh==null:
		return by_cell
	var faces:=roads.mesh.get_faces()
	for i in range(0,faces.size(),3):
		var a:=faces[i]
		var b:=faces[i+1]
		var c:=faces[i+2]
		var p:=Vector2(a.x,a.z)
		var q:=Vector2(b.x,b.z)
		var r:=Vector2(c.x,c.z)
		if absf((q-p).cross(r-p))<0.001:
			continue
		var low:=(p.min(q).min(r)/BIN_M).floor()
		var high:=(p.max(q).max(r)/BIN_M).floor()
		var record:=[i,PackedVector2Array([p,q,r]),minf(a.y,minf(b.y,c.y)),maxf(a.y,maxf(b.y,c.y))]
		for x in range(int(low.x),int(high.x)+1):
			for z in range(int(low.y),int(high.y)+1):
				by_cell.get_or_add(Vector2i(x,z),[]).append(record)
	return by_cell


func _blocks_pavement(a:Dictionary,b:Dictionary,shift:Vector3,road:Dictionary)->bool:
	var u:=Vector3(a.p)-shift
	var v:=Vector3(b.p)-shift
	var p:=Vector2(u.x,u.z)
	var q:=Vector2(v.x,v.z)
	var w0:=Vector2(a.n.x,a.n.z)*(POST_WIDTH_M*0.5+EMPTY_ROAD_MARGIN)
	var w1:=Vector2(b.n.x,b.n.z)*(POST_WIDTH_M*0.5+EMPTY_ROAD_MARGIN)
	var polygon:=PackedVector2Array([p-w0,q-w1,q+w1,p+w0])
	var low:=polygon[0].min(polygon[1]).min(polygon[2]).min(polygon[3])
	var high:=polygon[0].max(polygon[1]).max(polygon[2]).max(polygon[3])
	low=(low/BIN_M).floor()
	high=(high/BIN_M).floor()
	var base:=minf(u.y,v.y)-0.10
	var top:=maxf(u.y,v.y)+HEIGHT+FOOT_SEAT+0.08
	var tested:Dictionary={}
	for x in range(int(low.x),int(high.x)+1):
		for z in range(int(low.y),int(high.y)+1):
			for piece:Array in road.get(Vector2i(x,z),[]):
				if tested.has(piece[0]) or piece[2]>top or piece[3]<base:
					continue
				tested[piece[0]]=true
				if not Geometry2D.intersect_polygons(polygon,piece[1]).is_empty():
					return true
	return false
