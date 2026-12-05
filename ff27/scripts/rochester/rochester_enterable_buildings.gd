## Reusable occupied-footprint kit. The tile owns its hollow render shell,
## physics, vestibule paths and door records; there is no interior scene load.
## Instance batches and one static body per tile, no per-building script/process.
extends RefCounted

const Masonry := preload("res://ff27/scripts/rochester/rochester_masonry.gdshader")
const Frontage := preload("res://ff27/scripts/rochester/rochester_frontage_kit.gd")
const WindowLights := preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const Access := preload("res://ff27/scripts/rochester/rochester_building_access.gd")
const Park := Rect2(1820,175,1200,675)
const STANDARD_HOME := &"neighborhood_house"
const HISTORIC := [&"gothic_revival",&"victorian",&"tudor",&"rowhouse",&"porch_duplex"]
const TITLES := {
	&"gothic_revival":"Gothic Revival house", &"victorian":"Victorian house", &"tudor":"Tudor house",
	&"neighborhood_house":"House", &"rowhouse":"Rowhouse", &"porch_duplex":"Porched duplex", &"retail_strip":"Retail unit", &"big_box":"Warehouse",
}
const WALLS := {
	&"gothic_revival":Color("#867f74"),&"victorian":Color("#9ba29a"),&"tudor":Color("#d0bf9e"),
	&"neighborhood_house":Color("#aeb1a7"), &"rowhouse":Color("#a97466"),&"porch_duplex":Color("#a9ad98"),
	&"retail_strip":Color("#b7aaa0"),&"big_box":Color("#a7a69d"),
}
const ACCENT := {
	&"gothic_revival":Color("#665244"),&"victorian":Color("#733a42"),&"tudor":Color("#42352e"),
	&"neighborhood_house":Color("#4e5753"), &"rowhouse":Color("#57484a"),&"porch_duplex":Color("#3f6054"),
	&"retail_strip":Color("#3d545a"),&"big_box":Color("#747d80"),
}
const MATERIAL_FAMILY := {&"gothic_revival":1,&"victorian":2,&"tudor":4,
	&"neighborhood_house":2,&"rowhouse":0,&"porch_duplex":2,&"retail_strip":0,&"big_box":4}
const NEAR := 2.55
const THICK := 0.22
const DOOR_H := 2.24
const TILE := 256.0
const SOLID_GROUP := &"rochester_enterable_building_surface"

var _box := BoxMesh.new()
var _gable := PrismMesh.new()
var _material := StandardMaterial3D.new()
var _path_material := StandardMaterial3D.new()
var _masonry := ShaderMaterial.new()
var _drive_material := StandardMaterial3D.new()
var _compact_target: CompactFaces
var _frontage := Frontage.new()


class CompactFaces extends RefCounted:
	var vertices:=PackedVector3Array()

	func box(pose:Transform3D,h:Vector3)->void:
		var v:=[Vector3(-h.x,-h.y,-h.z),Vector3(h.x,-h.y,-h.z),Vector3(h.x,h.y,-h.z),Vector3(-h.x,h.y,-h.z),
			Vector3(-h.x,-h.y,h.z),Vector3(h.x,-h.y,h.z),Vector3(h.x,h.y,h.z),Vector3(-h.x,h.y,h.z)]
		for i:int in [0,1,2,0,2,3, 5,4,7,5,7,6, 4,0,3,4,3,7, 1,5,6,1,6,2, 3,2,6,3,6,7, 4,5,1,4,1,0]:
			vertices.append(pose*v[i])


func _init()->void:
	_masonry.shader=Masonry
	_material.vertex_color_use_as_albedo=true
	_material.roughness=0.87
	_material.cull_mode=BaseMaterial3D.CULL_DISABLED
	_path_material.albedo_color=Color("#98928b")
	_path_material.roughness=0.96
	_path_material.cull_mode=BaseMaterial3D.CULL_DISABLED
	_drive_material.albedo_color=Color("#c9c9bf")
	_drive_material.albedo_texture=preload("res://ff27/assets/rochester_surfaces/median_weathered_concrete.webp")
	_drive_material.roughness=0.94
	_drive_material.cull_mode=BaseMaterial3D.CULL_DISABLED


static func family_for(center:Vector2,size:Vector3,base_family:StringName,stable_id:StringName)->StringName:
	if base_family==&"house" and Park.has_point(center) and minf(size.x,size.z)>=5.1:
		var styles:=HISTORIC.duplicate()
		if minf(size.x,size.z)<6.75:
			styles.erase(&"porch_duplex")
		return styles[posmod(str(stable_id).hash(),styles.size())]
	if base_family==&"house" and minf(size.x,size.z)>=3.7:
		return STANDARD_HOME
	if base_family==&"storefront" and maxf(size.x,size.z)>=10.0 and minf(size.x,size.z)>=5.5:
		return &"retail_strip"
	if base_family==&"industrial" and maxf(size.x,size.z)>=18.0 and minf(size.x,size.z)>=8.0:
		return &"big_box"
	return &""


static func plan(id:StringName,center:Vector2,size:Vector3,yaw:float,base_family:StringName,
		roads:Dictionary,ground:Callable,blocked:Callable,sidewalk:Callable=Callable(),roadside:Callable=Callable(),source_cache:Array=[])->Dictionary:
	var family:=family_for(center,size,base_family,id)
	if family.is_empty():
		return {}
	var top:=float(ground.call(center))
	var low:=top
	for x in [-0.5,0.0,0.5]:
		for z in [-0.5,0.0,0.5]:
			var h:=float(ground.call(center+Vector2(x*size.x,z*size.z).rotated(-yaw)))
			if not is_finite(h):
				return {}
			top=maxf(top,h)
			low=minf(low,h)
	# A procedurally discovered cliff lot needs authored grading, not fake
	# doors leading into buried or floating floors.
	if top-low>(1.25 if family==STANDARD_HOME else 0.87):
		if base_family==&"house": Access.diagnostic("home.foundation_spread")
		return {}
	var floor_y:=top+0.07
	var doors:=Access.plan(center,size,yaw,floor_y,str(id).hash(),family,roads,ground,blocked,sidewalk,roadside,source_cache)
	if doors.is_empty():
		return {}
	return {"id":id,"center":center,"size":size,"yaw":yaw,"floor":floor_y,"low":low-0.18,
		"family":family,"base_family":base_family,"front":int(doors[0].side),"entries":doors}


static func enqueue(root:Node3D,plan_:Dictionary)->void:
	if not root.has_meta(&"rochester_building_plans"):
		root.set_meta(&"rochester_building_plans",[])
	var items:Array=root.get_meta(&"rochester_building_plans")
	items.append(plan_)


func mount_tile(root:Node3D,tile:Vector2i,slice:Callable=Callable())->void:
	var plans:Array=root.get_meta(&"rochester_building_plans",[])
	if plans.is_empty():
		return
	var owner:=StaticBody3D.new()
	owner.name="RochesterEnterableBuildingCollider"
	owner.collision_layer=1
	owner.collision_mask=0
	owner.add_to_group(SOLID_GROUP)
	root.add_child(owner)
	var walls:Array=[]
	var trims:Array=[]
	var peaks:Array=[]
	var leaf_rows:Array=[]
	var doors:Array=[]
	var paths:=PackedVector3Array()
	var driveways:=PackedVector3Array()
	var compact_faces:=CompactFaces.new()
	var presence:={}
	var fittings:={"panes":[],"reveals":[],"trim":[],"boxy":[],"roofs":[],"lit":[],"signs":[]}
	var tile_pos:=Vector3(tile.x*TILE,0,tile.y*TILE)
	for site:Dictionary in plans:
		if slice.is_valid():
			await slice.call()
			if not is_instance_valid(root):
				return
		var wall_begin:=walls.size()
		var gable_begin:=peaks.size()
		# No allocations for static residential box collision. The tile
		# owns the shared body; only animated leaves remain separate.
		_compact_target=compact_faces if site.family==STANDARD_HOME else null
		# No yield between setting and resetting this synchronous builder.
		_emit_site(site,tile_pos,owner,walls,trims,peaks,paths,driveways,leaf_rows,doors)
		_compact_target=null
		presence[site.id]={"family":site.family,"entries":site.entries.size(),"driveway":site.entries[0].has("driveway")}
		var material_code:=Color(float(MATERIAL_FAMILY[site.family])*0.25,0,0,1)
		for i in range(wall_begin,walls.size()):
			walls[i].append(material_code)
		for i in range(gable_begin,peaks.size()):
			peaks[i].append(material_code)
		var style:StringName=site.base_family
		var palette:={"band":WALLS[site.family].lightened(0.08),"wall":WALLS[site.family],"glass":Color("#506973"),
			"story":2.90 if style==&"house" else 4.45,"bay":2.8 if style!=&"industrial" else 5.0}
		Frontage.build(fittings,Vector3(site.center.x,site.floor,site.center.y)-tile_pos,
			Basis(Vector3.UP,site.yaw),site.size,palette,style,site.id,site.front,site.entries,site.family)
	if slice.is_valid():
		await slice.call()
		if not is_instance_valid(root):
			return
	var skin:=_batch(root,&"RochesterEnterableShells",_box,walls,true,0.0,true)
	_batch(root,&"RochesterEnterableTrim",_box,trims,false,185.0)
	_batch(root,&"RochesterEnterableGables",_gable,peaks,true,0.0,true)
	if slice.is_valid():
		await slice.call()
		if not is_instance_valid(root):
			return
	_batch(root,&"RochesterEnterableWindows",_box,fittings.panes,false,185.0)
	_batch(root,&"RochesterEnterableCasings",_frontage.surround_mesh(),fittings.reveals,false,170.0)
	_batch(root,&"RochesterEnterableFittings",_box,fittings.trim+fittings.boxy,false,185.0)
	WindowLights.mount(root,fittings.lit,&"RochesterEnterableWindowLights")
	var leaves:=_batch(root,&"RochesterEntryDoorLeaves",_box,leaf_rows,false,200.0)
	if leaves:
		for entry:Dictionary in doors:
			entry.multimesh=leaves.multimesh
	if not paths.is_empty():
		_mount_paths(root,owner,paths)
	if not driveways.is_empty():
		_mount_paths(root,owner,driveways,true)
	if not compact_faces.vertices.is_empty():
		_mount_static_mesh(owner,compact_faces.vertices)
	root.set_meta(&"rochester_residential_frontage",presence)
	if skin:
		skin.set_meta("procedural_lots",plans.size())
	root.set_meta(&"rochester_entry_doors",doors)


func _emit_site(site:Dictionary,tile_pos:Vector3,owner:StaticBody3D,walls:Array,trims:Array,peaks:Array,
		paths:PackedVector3Array,driveways:PackedVector3Array,leaf_rows:Array,doors:Array)->void:
	var dims:Vector3=site.size
	var p:=Vector3(site.center.x,site.floor,site.center.y)-tile_pos
	var basis:=Basis(Vector3.UP,site.yaw)
	var front:=basis*Basis(Vector3.UP,int(site.front)*PI*0.5)
	var w:=dims.x if int(site.front)%2==0 else dims.z
	var d:=dims.z if int(site.front)%2==0 else dims.x
	var family:StringName=site.family
	var shade:=float(posmod(str(site.id).hash(),11))*0.018
	var wall:Color=(Frontage.wall_color({},&"house",site.id) if family==STANDARD_HOME else WALLS[family]).darkened(shade)
	var trim:Color=ACCENT[family]
	var entry_width:=1.24 if site.base_family==&"house" else 1.64
	var footing:=float(site.floor-site.low)
	_piece(walls,owner,p,basis,Vector3(0,-footing*0.5,0),Vector3(dims.x,footing,dims.z),wall.darkened(0.32))
	# The ceiling is solid too; the upper architecture is intentionally
	# non-enterable. The whole ground floor is one empty room.
	var ceiling:=maxf(DOOR_H+0.54,minf(dims.y-0.6,3.18 if site.base_family==&"house" else (6.0 if family==&"big_box" else 4.2)))
	_piece(walls,owner,p,basis,Vector3(0,ceiling+0.12,0),Vector3(dims.x,0.24,dims.z),wall.lightened(0.12))
	for side in 4:
		var face:=basis*Basis(Vector3.UP,side*PI*0.5)
		var width:=dims.x if side%2==0 else dims.z
		var depth:=dims.z if side%2==0 else dims.x
		var openings:Array=site.entries.filter(func(entry:Dictionary)->bool:return entry.side==side)
		openings.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.offset<b.offset)
		var cursor:=-width*0.5
		var plane:=-depth*0.5+THICK*0.5
		for access:Dictionary in openings:
			var jamb:=float(access.offset)-entry_width*0.5
			_wall_run(walls,owner,p,face,cursor,jamb,plane,0.0,dims.y,wall)
			_wall_run(walls,owner,p,face,jamb,jamb+entry_width,plane,DOOR_H,dims.y,wall)
			_entry(trims,leaf_rows,doors,owner,p,face,depth,entry_width,trim,access,site)
			_path(paths,access.path,tile_pos,Access.WALK_HALF,access.banks)
			if access.has("driveway"):
				_path(driveways,access.driveway.path,tile_pos,float(access.driveway.half),access.driveway.banks)
			cursor=jamb+entry_width
		_wall_run(walls,owner,p,face,cursor,width*0.5,plane,0.0,dims.y,wall)
	var primary:Array=site.entries.filter(func(entry:Dictionary)->bool:return not entry.secondary)
	primary.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.offset<b.offset)
	# Joined rowhomes, duplex halves and retail suites have a real party
	# wall when each side has its own validated street entrance.
	if family in [&"rowhouse",&"porch_duplex",&"retail_strip"]:
		for i in range(primary.size()-1):
			var divider:float=(float(primary[i].offset)+float(primary[i+1].offset))*0.5
			_piece(walls,owner,p,front,Vector3(divider,ceiling*0.5,0),Vector3(0.18,ceiling,d-THICK),
				wall.lightened(0.28))
	_facade(trims,peaks,owner,site,p,front,w,d,trim,wall)


func _entry(trims:Array,leaf_rows:Array,doors:Array,owner:StaticBody3D,p:Vector3,face:Basis,
		depth:float,width:float,accent:Color,access:Dictionary,site:Dictionary)->void:
	var x:=float(access.offset)
	var z:=-depth*0.5+0.025
	for side in [-1.0,1.0]:
		_piece(trims,null,p,face,Vector3(x+side*(width*0.5+0.075),DOOR_H*0.5,z-0.087),
			Vector3(0.15,DOOR_H,0.15),accent.darkened(0.24))
	_piece(trims,null,p,face,Vector3(x,DOOR_H+0.083,z-0.087),Vector3(width+0.29,0.166,0.15),accent.darkened(0.24))
	var leaf_dimensions:=Vector3(width-0.035,DOOR_H-0.035,0.095)
	var local:=Vector3(x,DOOR_H*0.5,z)
	var leaf:=_piece(leaf_rows,owner,p,face,local,leaf_dimensions,accent,true)
	leaf.name="%s_door_%d"%[site.id,doors.size()]
	var hinge:=p+face*(local-Vector3(width*0.5,0,0))
	doors.append({"id":site.id,"type":site.family,"street":access.street,"source":access.source,
		"secondary":access.secondary,"side":access.side,"offset":access.offset,"position":p+face*local,"index":leaf_rows.size()-1,"shape":leaf,
		"hinge":hinge,"basis":face,"half":width*0.5,"dims":leaf_dimensions,"open":false,"busy":false})


func _facade(trims:Array,peaks:Array,owner:StaticBody3D,site:Dictionary,p:Vector3,face:Basis,w:float,d:float,
		trim:Color,wall:Color)->void:
	var h:=float(site.size.y)
	var front_z:=-d*0.5
	var seed:=str(site.id).hash()
	var style:StringName=site.family
	if style==STANDARD_HOME:
		var rise:=minf(2.7,w*(0.16+float(posmod(seed,9))*0.012))
		_piece(peaks,null,p,face,Vector3(0,h+rise*0.5,0),Vector3(w+0.10,rise,d),wall)
		_roof_pair(trims,p,face,w+0.27,d+0.27,h,rise,trim,owner)
		return
	if style in [&"gothic_revival",&"victorian",&"tudor",&"porch_duplex"]:
		var rise:float={&"gothic_revival":0.46,&"victorian":0.35,&"tudor":0.49,&"porch_duplex":0.24}[style]*w
		_piece(peaks,null,p,face,Vector3(0,h+rise*0.5,0),Vector3(w+0.12,rise,d),wall)
		_roof_pair(trims,p,face,w+0.45,d+0.5,h,rise,trim,owner)
		if style!=&"porch_duplex":
			var peak_w:=w*(0.60 if style==&"victorian" else 0.56)
			var gable_face:=face*Basis(Vector3.UP,PI*0.5)
			var gable_pos:=p+face*Vector3(-w*0.15,0,front_z+0.40)
			var gable_h:=rise*(0.54 if style==&"victorian" else 0.68)
			_piece(peaks,null,gable_pos,face,Vector3(0,h+gable_h*0.5,0),Vector3(peak_w,gable_h,1.1),wall.lightened(0.10))
			_roof_pair(trims,gable_pos,face,peak_w+0.22,1.35,h,gable_h,trim.darkened(0.16),owner)
			if style==&"tudor":
				for at:float in [-0.42,-0.26,-0.12,0.0,0.12,0.26,0.42]:
					_piece(trims,null,gable_pos,face,Vector3(at*peak_w,h+gable_h*0.5*(1.0-absf(at)*2.0),-0.55),
						Vector3(0.12,gable_h*(1.0-absf(at)*2.0),0.10),trim)
				for at:float in [-0.47,0.47]:
					_piece(trims,null,p,face,Vector3(w*at,h*0.73,front_z-0.052),Vector3(0.18,h*0.50,0.11),trim)
			elif style==&"gothic_revival":
				var pointed:=gable_pos+face*Vector3(0,h+gable_h*0.32,-0.56)
				_piece(trims,null,pointed,gable_face,Vector3(0,0,0),Vector3(0.13,1.03,0.73),Color("#3e4c51"))
				_roof_pair(trims,pointed,face,0.83,0.21,0.49,0.55,trim)
			else:
				# A visible projecting bay above the front path.
				var bottom_story:=minf(h*0.52,3.25)
				var upper_step:=(h-bottom_story-0.48)/(1 if h<7.5 else 2)
				var bay_pos:=Vector3(w/3.0,bottom_story+upper_step*0.53,front_z-0.31)
				_piece(trims,null,p,face,bay_pos,Vector3(1.31,1.55,0.58),wall.darkened(0.08))
				_piece(trims,null,p,face,bay_pos+Vector3(0,0,-0.31),Vector3(0.90,1.06,0.044),Color("#4d646d"))
		if style in [&"porch_duplex",&"victorian"]:
			var porch_w:=w*(0.87 if style==&"porch_duplex" else 0.52)
			_canopy(trims,p,face,porch_w,front_z,trim,style==&"porch_duplex")
	elif style==&"rowhouse":
		_piece(trims,null,p,face,Vector3(0,h-0.28,front_z-0.13),Vector3(w+0.20,0.31,0.33),trim)
		for i in 7:
			_piece(trims,null,p,face,Vector3(w*((i+0.5)/7.0-0.5),h-0.50,front_z-0.11),
				Vector3(0.13,0.20,0.20),trim.lightened(0.20))
		for entry:Dictionary in site.entries:
			if not entry.secondary:
				var division:=float(entry.offset)
				_piece(trims,null,p,face,Vector3(division,DOOR_H+0.30,front_z-0.10),Vector3(0.73,0.21,0.19),trim.lightened(0.15))
		_piece(trims,owner,p,face,Vector3(0,h+0.12,0),Vector3(w+0.055,0.24,d+0.055),trim.darkened(0.25))
	else:
		_piece(trims,owner,p,face,Vector3(0,h+0.14,0),Vector3(w+0.18,0.28,d+0.18),trim)
		if style==&"retail_strip":
			_canopy(trims,p,face,w-0.28,front_z,trim,false)
			for i in range(maxi(1,floori(w/3.7))):
				var n:=maxi(1,floori(w/3.7))
				var at:=w*((i+0.5)/n-0.5)
				_piece(trims,null,p,face,Vector3(at,3.45,front_z-0.12),Vector3(w/n*0.62,0.51,0.15),
					trim.lightened(0.20+posmod(i+seed,6)*0.028))
		else:
			for i in range(maxi(1,mini(5,floori(w/5.4)))):
				var x:=w*((i+0.6)/maxi(1,mini(5,floori(w/5.4)))-0.5)
				var clear:=true
				for item:Dictionary in site.entries:
					if item.side==site.front and absf(x-float(item.offset))<2.45:
						clear=false
				if clear:
					_piece(trims,null,p,face,Vector3(x,1.62,front_z-0.115),Vector3(2.8,3.24,0.115),trim.darkened(0.23))
					for stripe in 6:
						_piece(trims,null,p,face,Vector3(x,stripe*0.46+0.31,front_z-0.19),Vector3(2.68,0.035,0.035),trim.lightened(0.12))


func _canopy(trims:Array,p:Vector3,face:Basis,width:float,z:float,trim:Color,posts:bool)->void:
	# Posts are on the perimeter and never in the standard entry clearance.
	_piece(trims,null,p,face,Vector3(0,2.68,z-0.34),Vector3(width,0.18,0.91),trim)
	if not posts:
		return
	for side:float in [-1.0,1.0]:
		_piece(trims,null,p,face,Vector3(side*(width*0.5-0.13),1.31,z-0.63),Vector3(0.14,2.6,0.14),trim)
	_piece(trims,null,p,face,Vector3(0,-0.11,z-0.46),Vector3(width,0.22,0.99),trim.darkened(0.20))


func _roof_pair(trims:Array,p:Vector3,face:Basis,width:float,depth:float,h:float,rise:float,tint:Color,owner:StaticBody3D=null)->void:
	var slope:=atan2(rise,width*0.5)
	var length:=Vector2(rise,width*0.5).length()+0.11
	for side:float in [-1.0,1.0]:
		var tilted:=face*Basis(Vector3.BACK,-side*slope)
		var part:=p+face*Vector3(side*width*0.25,h+rise*0.5+0.05,0)
		_piece(trims,owner,part,tilted,Vector3.ZERO,Vector3(length,0.13,depth),tint)


func _wall_run(out:Array,owner:StaticBody3D,p:Vector3,face:Basis,one:float,two:float,z:float,low:float,high:float,tint:Color)->void:
	if two-one<0.005 or high-low<0.005:
		return
	_piece(out,owner,p,face,Vector3((one+two)*0.5,(low+high)*0.5,z),Vector3(two-one,high-low,THICK),tint)


func _piece(out:Array,owner:StaticBody3D,p:Vector3,basis:Basis,delta:Vector3,size:Vector3,tint:Color,moving_leaf:=false)->CollisionShape3D:
	var at:=p+basis*delta
	out.append([Transform3D(basis.scaled_local(size),at),tint])
	if not owner:
		return null
	if _compact_target!=null and not moving_leaf:
		_compact_target.box(Transform3D(basis,at),size*0.5)
		return null
	var state:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=size
	state.shape=box
	state.transform=Transform3D(basis,at)
	owner.add_child(state)
	return state


func _path(vertices:PackedVector3Array,walk:PackedVector3Array,tile_pos:Vector3,half:=Access.WALK_HALF,banks:PackedVector2Array=PackedVector2Array())->void:
	for i in range(walk.size()-1):
		var a:=walk[i]-tile_pos
		var b:=walk[i+1]-tile_pos
		var side:=Vector3(b.z-a.z,0,a.x-b.x).normalized()*half
		var left:=Vector3(banks[i].x,0,banks[i].y) if banks.size()==walk.size() else side
		var right:=Vector3(banks[i+1].x,0,banks[i+1].y) if banks.size()==walk.size() else side
		var top:=[a+left,b+right,a-left,b-right]
		vertices.append_array(PackedVector3Array([top[0],top[1],top[2],top[2],top[1],top[3]]))
		# Short retained edges hide even the deepest allowed grade transition and
		# remain in the same tile collision/mesh as the walking surface.
		var bottom:=Vector3.DOWN*0.72
		for edge:int in [0,2]:
			var pa:Vector3=top[edge]
			var pb:Vector3=top[edge+1]
			vertices.append_array(PackedVector3Array([pa,pb,pa+bottom,pa+bottom,pb,pb+bottom]))


func _mount_paths(root:Node3D,owner:StaticBody3D,vertices:PackedVector3Array,drive:=false)->void:
	var mesh:=SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0,vertices.size(),3):
		var normal:=Plane(vertices[i],vertices[i+1],vertices[i+2]).normal
		for j in range(i,i+3):
			var v:=vertices[j]
			mesh.set_uv(Vector2(v.x+v.y*absf(normal.z),v.z+v.y*absf(normal.x))*0.35)
			mesh.set_normal(normal)
			mesh.add_vertex(v)
	var ribbon:=MeshInstance3D.new()
	ribbon.name="RochesterResidentialDriveways" if drive else "RochesterEntryPaths"
	ribbon.mesh=mesh.commit()
	ribbon.material_override=_drive_material if drive else _path_material
	root.add_child(ribbon)
	_mount_static_mesh(owner,vertices)


static func _mount_static_mesh(owner:StaticBody3D,vertices:PackedVector3Array)->void:
	var slab:=CollisionShape3D.new()
	var collider:=ConcavePolygonShape3D.new()
	collider.set_faces(vertices)
	collider.backface_collision=true
	slab.shape=collider
	owner.add_child(slab)


func _batch(root:Node3D,id:StringName,mesh:Mesh,forms:Array,casts:bool,range_end:=0.0,weathered:=false)->MultiMeshInstance3D:
	if forms.is_empty():
		return null
	var multi:=MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.use_colors=true
	multi.use_custom_data=weathered
	multi.mesh=mesh
	multi.instance_count=forms.size()
	for i in forms.size():
		multi.set_instance_transform(i,forms[i][0])
		multi.set_instance_color(i,forms[i][1])
		if weathered:
			multi.set_instance_custom_data(i,forms[i][2])
	var instance:=MultiMeshInstance3D.new()
	instance.name=id
	instance.multimesh=multi
	instance.material_override=_masonry if weathered else _material
	instance.visibility_range_end=range_end
	if casts:
		instance.add_to_group(ProfilerGroups.BUILDINGS)
		VideoSettings.apply_object_shadows_to(instance)
	else:
		instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(instance)
	return instance


static func nearest(loaded:Dictionary,at:Vector3)->Dictionary:
	var p:=Vector2i((Vector2(at.x,at.z)/TILE).floor())
	var nearest_distance:=NEAR*NEAR
	var result:={}
	for x in range(p.x-1,p.x+2):
		for z in range(p.y-1,p.y+2):
			var tile:Node3D=loaded.get(Vector2i(x,z))
			if not is_instance_valid(tile):
				continue
			for door:Dictionary in tile.get_meta(&"rochester_entry_doors",[]):
				var world_at:Vector3=tile.position+door.position-Vector3(0,1.02,0)
				var local:Vector3=door.basis.inverse()*(at-world_at)
				var separation:=local.length_squared()
				if absf(local.y)<1.40 and absf(local.x)<float(door.half)+0.80 and separation<nearest_distance:
					nearest_distance=separation
					result=door
	return result


static func toggle(door:Dictionary,at:Vector3)->bool:
	if door.is_empty() or door.busy or not is_instance_valid(door.shape):
		return false
	var leaf:CollisionShape3D=door.shape
	var tile:=leaf.get_parent().get_parent() as Node3D
	var body_local:Vector3=Vector3(at.x,0,at.z)-Vector3(tile.position.x,0,tile.position.z)
	var threshold:Vector3=door.position
	var relative:Vector3=door.basis.inverse()*(body_local-Vector3(threshold.x,0,threshold.z))
	var opening:bool=not door.open
	# Don't close on someone standing astride the threshold. Shared E input
	# remains available from either side as soon as they step back.
	if not opening and absf(relative.z)<0.72 and absf(relative.x)<door.half+0.40:
		return false
	var multi:MultiMesh=door.multimesh
	var start:=PI*0.50 if door.open else 0.0
	var finish:=PI*0.50 if opening else 0.0
	var mesh_index:int=door.index
	door.busy=true
	var animation:=tile.create_tween()
	animation.tween_method(func(angle:float)->void:
		var basis:Basis=door.basis*Basis(Vector3.UP,angle)
		var center:Vector3=door.hinge+basis*Vector3(door.half,0,0)
		multi.set_instance_transform(mesh_index,Transform3D(basis.scaled_local(door.dims),center)),
		start,finish,0.24)
	animation.tween_callback(func()->void:
		if is_instance_valid(leaf):
			leaf.set_deferred(&"disabled",opening)
		door.open=opening
		door.busy=false)
	return true
