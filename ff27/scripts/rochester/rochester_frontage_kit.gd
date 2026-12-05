## Procedural, physical-meter construction details for street-facing lots.
## Output is data for one batch per layer; no building updates every frame.
extends RefCounted

const WindowLights = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const MAX_PROJECTION_M := 0.21 # Inside BuildingPilot.FACADE_PAD_M on every face.
const DETAILS_VISIBLE_M := 185.0

const FINISHES := {
	&"brick_office": 0, &"stone_civic": 1, &"house": 2, &"glass_office": 3,
	&"storefront": 0, &"industrial": 4,
}
const SIGNS := {
	&"west_main_brick_west": "MAIN STREET OFFICES",
	&"west_main_corner_east": "NIGHT SHIFT COFFEE",
	&"west_main_civic_north": "WEST MAIN HALL",
	&"west_main_stone_east": "FITZHUGH HALL",
	&"west_main_brick_north": "MAIN & FITZHUGH",
	&"park_shops_1": "OXFORD BOOKS",
	&"park_shops_2": "PARK AVENUE BAKE SHOP",
}
const HOUSE_TINTS := [
	Color("#b7ad98"), Color("#8c9da1"), Color("#9fafa2"),
	Color("#c9bfaa"), Color("#b89d89"), Color("#aba2ad"),
]
const SHOP_TINTS := [Color("#33403c"), Color("#643e40"), Color("#304555"), Color("#46493e")]
var _surround: ArrayMesh


func surround_mesh() -> ArrayMesh:
	if _surround != null:
		return _surround
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A reveal runs back from an outer rectangular frame to its inner sash.
	# The glass lives at the rear end of this opening, not on its front face.
	var outer := [Vector2(-0.50,-0.50),Vector2(0.50,-0.50),Vector2(0.50,0.50),Vector2(-0.50,0.50)]
	var rim := [Vector2(-0.455,-0.45),Vector2(0.455,-0.45),Vector2(0.455,0.45),Vector2(-0.455,0.45)]
	var recess := [Vector2(-0.413,-0.41),Vector2(0.413,-0.41),Vector2(0.413,0.41),Vector2(-0.413,0.41)]
	for i in 4:
		var j := (i+1)%4
		_quad(s, _point(outer[i],-0.50),_point(outer[j],-0.50),_point(rim[j],-0.50),_point(rim[i],-0.50),Color.WHITE)
		_quad(s, _point(rim[i],-0.50),_point(rim[j],-0.50),_point(recess[j],0.48),_point(recess[i],0.48),
			Color(0.58,0.58,0.56) if i == 2 else Color(0.74,0.73,0.70))
	s.generate_normals()
	s.index()
	_surround = s.commit()
	return _surround


static func _point(xy: Vector2,z: float) -> Vector3:
	return Vector3(xy.x,xy.y,z)


static func _quad(s: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,color: Color) -> void:
	s.set_color(color)
	for v: Vector3 in [a,d,c,a,c,b]:
		s.add_vertex(v)


static func wall_color(style: Dictionary, family: StringName, id: StringName) -> Color:
	if family == &"house":
		return HOUSE_TINTS[posmod(str(id).hash(),HOUSE_TINTS.size())]
	return style.wall.lerp(Color("#76625a"), float(posmod(str(id).hash(),10))*0.018)


static func build(set: Dictionary, center: Vector3, yaw: Basis, size: Vector3,
		style: Dictionary, family: StringName, id: StringName, entrance: int, real_entries: Array = [], geometry_family: StringName = &"") -> void:
	var house := family == &"house"
	var industry := family == &"industrial"
	var shop := family in [&"brick_office",&"storefront",&"glass_office"]
	var seed := str(id).hash()
	var floors := clampi(roundi(size.y/float(style.story)),1 if industry else 2,8)
	if family == &"storefront":
		floors = 2
	elif house:
		floors = 2 if size.y < 7.5 else 3
	var bottom_story := minf(size.y*0.52, 3.25 if house else (4.7 if industry else 4.05))
	var upper_step := (size.y-bottom_story-0.48)/maxi(1,floors-1)
	var painted: Color = SHOP_TINTS[posmod(seed,SHOP_TINTS.size())]
	var trim: Color = style.band
	if real_entries.is_empty():
		if house:
			_house_roof(set, center, yaw, size, trim, seed, entrance)
		else:
			_flat_roof(set, center, yaw, size, trim, family, seed)
	for side in 4:
		var face := yaw * Basis(Vector3.UP,side*PI*0.5)
		var w := size.x if side%2 == 0 else size.z
		var d := size.z if side%2 == 0 else size.x
		var front := side == entrance
		var civic := family == &"stone_civic"
		if real_entries.is_empty():
			_box_at(set.trim, center, face, Vector3(0.0,0.23,-d*0.5-0.027), Vector3(w,0.46,0.06),
				style.wall.darkened(0.30))
		if not house:
			var belt := bottom_story + 0.10
			_box_at(set.trim, center, face, Vector3(0.0,belt,-d*0.5-0.068),Vector3(w+0.1,0.23,0.14),trim)
		else:
			for corner: float in [-1.0,1.0]:
				_box_at(set.boxy, center, face, Vector3(corner*(w*0.5-0.09),size.y*0.5,-d*0.5-0.035),
					Vector3(0.18,size.y,0.09),trim)
		var bays := clampi(roundi(w/float(style.bay)),2,8)
		# Keep one centered entrance, surrounded by readable bays, on the main street only.
		if house:
			bays = 3 if front else mini(3,bays)
		if front and bays%2 == 0:
			bays = mini(bays+1,7)
		var step := w / bays
		if front and civic:
			for boundary in range(1,bays):
				var column_x := float(boundary)*step-w*0.5
				var column_h := minf(size.y-0.64,bottom_story + upper_step)
				_box_at(set.trim,center,face,Vector3(column_x,column_h*0.5,-d*0.5-0.095),
					Vector3(0.42,column_h,0.22),trim.lightened(0.12))
				for y: float in [0.24,column_h-0.16]:
					_box_at(set.boxy,center,face,Vector3(column_x,y,-d*0.5-0.115),
						Vector3(0.59,0.25,0.18),trim)
			_box_at(set.trim,center,face,Vector3(0.0,bottom_story+upper_step,-d*0.5-0.106),
				Vector3(w+0.08,0.29,0.21),trim)
		for floor_number in floors:
			var ground := floor_number == 0
			var show_display := ground and front and shop
			if ground and industry and not front:
				continue
			if ground and front and real_entries.is_empty():
				_entrance(set,center,face,d,w,bottom_story,trim,painted,family,id)
			for bay in bays:
				if geometry_family==&"victorian" and front and floor_number==1 and bay==bays-1:
					continue # The actual Victorian upper bay supplies its own glazing.
				var x := (bay+0.5)*step-w*0.5
				if ground and front and real_entries.is_empty() and bay == floori(float(bays)*0.5):
					continue
				var y := bottom_story*0.52 if ground else bottom_story+(floor_number-0.47)*upper_step
				var pane_w := step*(0.82 if show_display else (0.79 if family==&"glass_office" else 0.62))
				var pane_h := bottom_story*(0.68 if show_display else 0.52) if ground else upper_step*(0.74 if family==&"glass_office" else 0.60)
				if ground and industry:
					y = bottom_story*0.76
					pane_h = bottom_story*0.25
				if house:
					pane_w = minf(pane_w,1.13)
				if not ground and family in [&"brick_office",&"stone_civic"]:
					pane_w = minf(pane_w,pane_h*0.87)
				# Do not paste glass or casing over physical door openings.
				if ground and real_entries.any(func(entry:Dictionary)->bool:
					return entry.side==side and absf(float(entry.offset)-x)<pane_w*0.5+0.96):
					continue
				var frame := Color("#364c51") if family == &"glass_office" else trim
				if show_display and family != &"glass_office":
					frame = painted.lightened(0.18)
				var glass: Color = style.glass
				if posmod(seed+13*side+17*floor_number+31*bay,11) < 2:
					glass = glass.lightened(0.14)
				var occupancy := 70 if show_display else (43 if house else 38)
				_window(set,center,face,Vector3(x,y,-d*0.5),Vector2(pane_w,pane_h),glass,frame,
					WindowLights.tint_index(seed,side,floor_number,bay,occupancy),family,show_display)


static func _window(set: Dictionary, center: Vector3, face: Basis, local: Vector3, aperture: Vector2,
		glass: Color, frame: Color, light: int, family: StringName, display: bool) -> void:
	_box_at(set.panes,center,face,local+Vector3.FORWARD*0.021, Vector3(aperture.x*0.88,aperture.y*0.87,0.023),glass)
	_box_at(set.reveals,center,face,local+Vector3.FORWARD*0.092,Vector3(aperture.x,aperture.y,0.14),frame)
	WindowLights.place(set.lit, face, center + face*(local+Vector3.FORWARD*0.038),aperture.x*0.86,aperture.y*0.86,light)
	if family != &"glass_office":
		_box_at(set.boxy,center,face,local+Vector3(0,-aperture.y*0.5-0.01,-0.10),Vector3(aperture.x+0.13,0.075,0.19),frame.darkened(0.09))
	var rail := frame.darkened(0.17)
	if family == &"house" or display:
		_box_at(set.boxy,center,face,local+Vector3(0,aperture.y*0.12,-0.166),Vector3(aperture.x*0.89,0.042,0.039),rail)
		_box_at(set.boxy,center,face,local+Vector3(0,0,-0.165),Vector3(0.051,aperture.y*0.89,0.039),rail)


## For a solid fallback shell that cannot safely connect to the public
## street, reuse the house face without registering an interactive door.
static func closed_house_door(set:Dictionary,center:Vector3,face:Basis,depth:float,width:float,id:StringName)->void:
	var tint:=wall_color({},&"house",id)
	_entrance(set,center,face,depth,width,2.9,tint.darkened(0.12),tint.darkened(0.48),&"house",id)


static func _entrance(set: Dictionary, center: Vector3, face: Basis, d: float, w: float, story: float,
		trim: Color, accent: Color, family: StringName, id: StringName) -> void:
	var house := family == &"house"
	var civic := family == &"stone_civic"
	var industrial := family == &"industrial"
	var door_w := 1.16 if house else (4.2 if industrial else minf(w*0.19,2.2))
	var door_h := 2.16 if house else (minf(story-0.4,3.4) if industrial else story*0.79)
	var face_z := -d*0.5
	var portal := Color("#50473e") if civic else accent
	_box_at(set.panes,center,face,Vector3(0,door_h*0.50+0.08,face_z-0.027),Vector3(door_w,door_h,0.043),portal)
	_box_at(set.reveals,center,face,Vector3(0,door_h*0.5+0.08,face_z-0.095),Vector3(door_w+0.29,door_h+0.11,0.17),trim)
	if not industrial:
		var lit_glass := Color("#648589")
		_box_at(set.boxy,center,face,Vector3(0,door_h*0.75,face_z-0.059),
			Vector3(door_w*0.63,door_h*0.34,0.035),lit_glass)
		_box_at(set.boxy,center,face,Vector3(door_w*0.22,1.09,face_z-0.078),Vector3(0.035,0.11,0.065),Color("#b1a38d"))
	_box_at(set.trim,center,face,Vector3(0,0.09,face_z-0.10),Vector3(door_w+0.4,0.17,0.20),trim.darkened(0.19))
	if civic:
		var nameplate: String = SIGNS.get(id,"")
		if not nameplate.is_empty():
			var y := minf(story-0.10,door_h+0.33)
			_box_at(set.trim,center,face,Vector3(0,y,face_z-0.10),Vector3(door_w+1.45,0.48,0.17),trim)
			_box_at(set.boxy,center,face,Vector3(0,y,face_z-0.180),Vector3(door_w+0.91,0.27,0.021),portal)
			set.signs.append([center+face*Vector3(0,y,face_z-0.197),face,nameplate])
		return
	if house:
		_box_at(set.trim,center,face,Vector3(0,door_h+0.24,face_z-0.095),
			Vector3(door_w+0.79,0.23,0.21),trim)
		return
	# A modest fascia with no copyrighted brand art. Only one sign node per
	# selected lot; a low far visibility range means no text cost at skyline distance.
	var sign_text: String = SIGNS.get(id,"")
	if not sign_text.is_empty():
		var y := story*0.875
		_box_at(set.trim,center,face,Vector3(0,y,face_z-0.089),Vector3(minf(w*0.88,9.1),0.48,0.14),accent)
		set.signs.append([center+face*Vector3(0,y,face_z-0.166),face,sign_text])
	elif industrial:
		for j in 9:
			_box_at(set.boxy,center,face,Vector3(0,(j+0.5)*door_h/9.0,face_z-0.066),
				Vector3(door_w*0.87,0.031,0.035),trim.darkened(0.27))


static func _flat_roof(set: Dictionary, center: Vector3, yaw: Basis, size: Vector3, trim: Color,
		family: StringName, seed: int) -> void:
	var office := family == &"glass_office"
	var inset := 0.11 if office else 0.0
	var h := 0.40 if office else 0.66
	for side in 4:
		var face := yaw * Basis(Vector3.UP,side*PI*0.5)
		var w := size.x if side%2 == 0 else size.z
		var d := size.z if side%2 == 0 else size.x
		_box_at(set.trim,center,face,Vector3(0,size.y+0.5*h,-d*0.5+inset+0.065),Vector3(w,h,0.26),trim)
		_box_at(set.trim,center,face,Vector3(0,size.y+h,-d*0.5+inset+0.045),Vector3(w+0.16,0.115,0.35),trim.lightened(0.08))
	if size.x > 10.0 and size.z > 10.0:
		var equip := Vector3(size.x*0.27,1.12+float(posmod(seed,5))*0.13,size.z*0.26)
		_box_at(set.trim,center,yaw,Vector3(size.x*0.11,size.y+equip.y*0.5,size.z*0.08),equip,Color("#666c68"))
		_box_at(set.boxy,center,yaw,Vector3(size.x*0.11,size.y+equip.y+0.1,size.z*0.08),Vector3(equip.x*0.94,0.24,equip.z*0.63),Color("#424a48"))


static func _house_roof(set: Dictionary, center: Vector3, yaw: Basis, size: Vector3, trim: Color,
		seed: int, entrance: int) -> void:
	var front_gable := (posmod(seed,5) != 0) != (entrance%2 != 0)
	var ridge := yaw if front_gable else yaw * Basis(Vector3.UP,PI*0.5)
	var width := size.x if front_gable else size.z
	var depth := size.z if front_gable else size.x
	var rise := width*(0.28+float(posmod(seed,5))*0.022)
	var shingles := Color("#404445").lerp(Color("#6b5549"),float(posmod(seed,7))*0.1)
	_box_at(set.roofs,center,ridge,Vector3(0,size.y+rise*0.5,0),Vector3(width+0.38,rise,depth+0.38),shingles)
	_box_at(set.trim,center,yaw,Vector3(0,size.y-0.09,0),Vector3(size.x+0.40,0.19,size.z+0.40),trim)
	var chimney_h := rise*0.88+0.4
	_box_at(set.trim,center,ridge,Vector3(width*0.18,size.y+chimney_h*0.5,depth*0.21),
		Vector3(0.89,chimney_h,0.71),Color("#775344"))
	_box_at(set.boxy,center,ridge,Vector3(width*0.18,size.y+chimney_h+0.055,depth*0.21),
		Vector3(1.04,0.13,0.86),trim.darkened(0.13))


static func _box_at(batch: Array, base: Vector3, face: Basis, spot: Vector3, dimensions: Vector3, tint: Color) -> void:
	batch.append([Transform3D(face.scaled_local(dimensions),base+face*spot),tint])
