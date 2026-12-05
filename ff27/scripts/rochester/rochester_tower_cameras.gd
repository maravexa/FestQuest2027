## One in-world viewport over the existing traffic simulation. A site names
## source geography, not a real camera or an assertion about current service.
extends Node3D

signal view_changed(active:bool)

const Overlay := preload("res://shared/ui/overlay_host.gd")
const SafeRegion := preload("res://shared/ui/design/safe_region.gd")
const HIFLD := "res://ff27/data/rochester/rochester-radio-sites.json"
const PERMITS := "res://ff27/data/rochester/rochester-cell-tower-permits.json"
const TILE := 256.0
const INVALID_TILE := Vector2i(10000,10000)
const DETAILED_RING := 1
const START_SITE := "hifld-10799" # I-490 viewpoint, then approximate distance from downtown

var _sites: Array[Dictionary] = []
var _tile_sites: Dictionary = {}
var _road_tiles: Dictionary
var _height: Callable
var _resident: Callable
var _deck: Callable
var _camera: Camera3D
var _previous_camera: Camera3D
var _player: CharacterBody3D
var _original_input := false
var _original_mouse := Input.MOUSE_MODE_CAPTURED
var _bar: Control
var _mask: ColorRect
var _label: Label
var _state: Label
var _top: PanelContainer
var _bottom: PanelContainer
var _buttons: BoxContainer
var _next: Button
var _index := -1
var _anchor := Vector2.INF
var _eye := Vector3.INF
var _target := Vector3.INF
var _focal_road := ""
var _armed_at := 0
var _ready_frames := 0
var _live := false
var _materials: Array[StandardMaterial3D] = []
var _world_hud_layers: Dictionary = {}


func configure(roads: Dictionary,ground_height: Callable,resident: Callable,deck_height: Callable) -> void:
	_road_tiles=roads
	_height=ground_height
	_resident=resident
	_deck=deck_height
	var sources:=_read_sites(PERMITS)+_read_sites(HIFLD)
	var ids:Dictionary={}
	for entry:Variant in sources:
		if not entry is Dictionary or not entry.get("x") is float or not entry.get("z") is float:
			continue
		var point:=Vector2(entry.x,entry.z)
		if not point.is_finite() or point.x< -9216 or point.x>=9216 or point.y< -13312 or point.y>=6144:
			continue
		var id:=str(entry.get("id",""))
		if (not id.begins_with("hifld-") and not id.begins_with("faa-")) or ids.has(id):
			continue
		# High-confidence FAA/city geometry is read first; collapse co-location
		# across source inventories without inventing an extra physical pole.
		if _sites.any(func(previous:Dictionary)->bool: return Vector2(previous.point).distance_squared_to(point)<10.0*10.0):
			continue
		ids[id]=true
		var record:Dictionary=entry.duplicate()
		record.point=point
		var height:float=30.0
		for field:String in ["height_m","overall_height_m","support_height_m"]:
			if entry.get(field)!=null and float(entry[field])>0:
				height=float(entry[field])
				break
		record.tower_height=clampf(height,12.0,120.0)
		_sites.append(record)
	# Begin at an explicitly checked I-490 overlook; then stable city-to-region order.
	_sites.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		if a.id==START_SITE or b.id==START_SITE:
			return a.id==START_SITE and b.id!=START_SITE
		return Vector2(a.point).length_squared()<Vector2(b.point).length_squared())
	for i in _sites.size():
		_sites[i].label=str(_sites[i].get("label","%s Radio Site %02d"%[str(_sites[i].get("locality","Rochester")),i+1]))
		_tile_sites.get_or_add(tile_for(_sites[i].point),[]).append(_sites[i])
	set_process(false)
	set_process_input(false)


static func _read_sites(path:String)->Array:
	var file:=FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()>96*1024:
		return []
	var doc:Variant=JSON.parse_string(file.get_as_text())
	if not doc is Dictionary or doc.get("schema")!=1 or doc.get("epsg")!=26918 or not doc.get("sites") is Array:
		return []
	return doc.sites


func _set_world_hud_visible(show:bool)->void:
	if show:
		for layer:CanvasLayer in _world_hud_layers:
			if is_instance_valid(layer):
				layer.visible=_world_hud_layers[layer]
		_world_hud_layers.clear()
	else:
		var hud:=get_tree().get_first_node_in_group("overworld_hud")
		if is_instance_valid(hud):
			for child:Node in hud.get_children():
				if child is CanvasLayer:
					_world_hud_layers[child]=child.visible
					child.hide()


func available() -> bool:
	return not _sites.is_empty()


func viewing() -> bool:
	return _index>=0


func stream_anchor() -> Vector2:
	return _anchor


func camera_tile() -> Vector2i:
	return tile_for(_anchor) if _anchor.is_finite() else INVALID_TILE


func traffic_anchor() -> Vector3:
	return _target if _live else Vector3.INF


static func tile_for(point:Vector2)->Vector2i:
	return Vector2i(floori(point.x/TILE),floori(point.y/TILE))


func open(player: CharacterBody3D) -> bool:
	if viewing() or not available() or not is_instance_valid(player) or not player.is_input_enabled() 			or not player.is_on_floor() or get_tree().paused or GameplayInputGuard.blocked(self):
		return false
	_previous_camera=get_viewport().get_camera_3d()
	if not is_instance_valid(_previous_camera):
		return false
	_player=player
	_original_input=player.is_input_enabled()
	_original_mouse=Input.mouse_mode
	player.set_input_enabled(false)
	_set_world_hud_visible(false)
	# One Camera3D in the same World3D; no extra Viewport or per-feed render.
	_camera=Camera3D.new()
	_camera.name="LiveRadioCamera"
	_camera.near=0.45
	_camera.far=9000.0
	_camera.fov=49.0
	add_child(_camera)
	if not is_instance_valid(_bar):
		_make_overlay()
	_bar.show()
	_next.grab_focus()
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	_select(0)
	set_process(true)
	set_process_input(true)
	view_changed.emit(true)
	return true


func close(restore_player:=true) -> void:
	if not viewing():
		return
	_index=-1
	_live=false
	_anchor=Vector2.INF
	_eye=Vector3.INF
	set_process(false)
	set_process_input(false)
	if is_instance_valid(_previous_camera):
		_previous_camera.make_current()
	if is_instance_valid(_camera):
		if _camera.is_current():
			_camera.clear_current(true)
		_camera.queue_free()
	_camera=null
	_previous_camera=null
	if is_instance_valid(_bar):
		_bar.hide()
	_set_world_hud_visible(true)
	if restore_player and is_instance_valid(_player):
		_player.set_input_enabled(_original_input)
	Input.mouse_mode=_original_mouse
	_player=null
	view_changed.emit(false)


func _select(index:int) -> void:
	_index=posmod(index,_sites.size())
	var site:=_sites[_index]
	var p:Vector2=site.point
	var street:=_nearest_view_road(p)
	var aim:Vector2=street.get("aim",p+Vector2(90,75))
	_focal_road=str(street.get("road",""))
	# Prioritize the user's selected scene; from a tall rural tower the
	# first useful street may be multiple cells from the pole.
	_anchor=aim if p.distance_to(aim)>240.0 else p.lerp(aim,0.56)
	var above:float=float(site.tower_height)
	var outward:Vector2=(aim-p).normalized()*2.4
	_eye=Vector3(p.x+outward.x,_height.call(p.x,p.y)+above+1.35,p.y+outward.y)
	var ground:float=_height.call(aim.x,aim.y)
	if not street.is_empty():
		ground=_deck.call(aim,float(street.level),_focal_road)
	_target=Vector3(aim.x,ground+1.2,aim.y)
	_camera.fov=clampf(rad_to_deg(2.0*atan(82.0/maxf(70.0,p.distance_to(aim)))),23.0,53.0)
	_armed_at=Time.get_ticks_msec()
	_ready_frames=0
	_live=false
	_mask.show()
	_label.text=str(site.label)
	_state.text="Preparing view…  ·  %d/%d"%[_index+1,_sites.size()]


func _nearest_view_road(point: Vector2) -> Dictionary:
	var center:=tile_for(point)
	var best:=INF
	var selected:Dictionary={}
	var inner:=INF
	for x in range(-3,4):
		for z in range(-3,4):
			var tile:=center+Vector2i(x,z)
			for row:Array in _road_tiles.get("%d,%d"%[tile.x,tile.y],[]):
				if row.size()<8:
					continue
				var road:=str(row[7])
				var low:=road.to_lower()
				if road.is_empty() or low.contains("driveway") or low.contains("parking") or low.contains("trail") \
						or low.contains("walkway") or low.contains("alley") or low.begins_with("path"):
					continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				if a.distance_squared_to(b)<14.0*14.0:
					continue
				var midpoint:=a.lerp(b,0.5)
				var distance:=midpoint.distance_to(point)
				if distance<45 or distance>750:
					continue
				var major:bool=road.begins_with("I-") or road.begins_with("P-") or road.begins_with("US-")
				var width:=float(row[6])
				var score:=absf(distance-105.0)-clampf(width,2.0,18.0)*6.0-(108.0 if major else 0.0)
				if low.begins_with("exit ") or low.contains("connecting road"):
					score+=82.0
				if score<best or is_equal_approx(score,best) and distance<inner:
					best=score
					inner=distance
					selected={"aim":midpoint,"road":road,"level":lerpf(float(row[4]),float(row[5]),0.5)}
	return selected


func _process(_dt:float) -> void:
	if not _resident.is_valid() or not is_instance_valid(_player) or not is_instance_valid(_camera):
		close()
		return
	if _live:
		return
	# Camera does not reveal a partially loaded station. Timeout remains
	# cancellable rather than falling back to an invented screenshot.
	var focus:=camera_tile()
	var ready:=true
	for x in range(-1,2):
		for z in range(-1,2):
			ready=ready and bool(_resident.call(focus+Vector2i(x,z)))
	_ready_frames=_ready_frames+1 if ready else 0
	if _ready_frames<2:
		if Time.get_ticks_msec()-_armed_at>12000:
			_state.text="Still preparing this area…  ·  %d/%d"%[_index+1,_sites.size()]
		return
	_camera.global_position=_eye
	_camera.look_at(_target)
	_camera.make_current()
	_mask.hide()
	_live=true
	_state.text="LIVE GAME FEED  ·  %d/%d"%[_index+1,_sites.size()]
	if not _focal_road.is_empty():
		_state.text+="  ·  "+_focal_road
	_state.tooltip_text="Live simulated traffic, not physical cameras."


func _input(event: InputEvent) -> void:
	if not viewing() or not Overlay.is_active(_bar):
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("toggle_map"):
		get_viewport().set_input_as_handled()
		close()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_BRACKETLEFT or event.keycode==KEY_BRACKETRIGHT:
			get_viewport().set_input_as_handled()
			_select(_index+(-1 if event.keycode==KEY_BRACKETLEFT else 1))
	# Underlying controller shortcuts (Build Mode, the cheat console, etc.)
	# must not open a second screen while this observation UI owns focus.
	for action:StringName in [&"interact",&"open_inventory",&"open_character",&"build_toggle"]:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			get_viewport().set_input_as_handled()
			return


func _style() -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=Color(0.024,0.054,0.076,0.94)
	style.border_color=Color("#589aa3")
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.set_content_margin_all(10)
	return style


func _make_overlay() -> void:
	_bar=Control.new()
	_bar.name="RochesterTowerCameraOverlay"
	_bar.mouse_filter=Control.MOUSE_FILTER_STOP
	_bar.hide()
	add_child(_bar)
	_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mask=ColorRect.new()
	_mask.color=Color(0.026,0.057,0.078,0.97)
	_mask.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_bar.add_child(_mask)
	_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_top=PanelContainer.new()
	_top.add_theme_stylebox_override("panel",_style())
	_bar.add_child(_top)
	var titles:=VBoxContainer.new()
	_top.add_child(titles)
	_label=Label.new()
	UITextStandard.attach(_label,UITextStandard.Role.HEADER)
	titles.add_child(_label)
	_state=Label.new()
	_state.add_theme_color_override("font_color",Color("#a2eaeb"))
	UITextStandard.attach(_state,UITextStandard.Role.BODY)
	titles.add_child(_state)
	_bottom=PanelContainer.new()
	_bottom.add_theme_stylebox_override("panel",_style())
	_bar.add_child(_bottom)
	_buttons=HBoxContainer.new()
	_buttons.add_theme_constant_override("separation",8)
	_bottom.add_child(_buttons)
	_add_button("Previous",func()->void: _select(_index-1))
	_next=_add_button("Next",func()->void: _select(_index+1))
	_add_button("Exit",close)
	_bar.resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	Overlay.own(_bar,true,self)
	_layout.call_deferred()


func _add_button(label:String,callback:Callable)->Button:
	var b:=Button.new()
	b.text=label
	b.custom_minimum_size=Vector2(72.0,44.0)
	UITextStandard.attach(b,UITextStandard.Role.BODY)
	b.pressed.connect(callback)
	_buttons.add_child(b)
	return b


func _layout() -> void:
	if not is_instance_valid(_bar):
		return
	var safe:=SafeRegion.insets(_bar)
	var viewport:=_bar.get_viewport_rect().size
	var margin:=clampf(viewport.x*0.02,8.0,24.0)
	_top.position=Vector2(safe.x+margin,safe.y+margin)
	_top.size=_top.get_combined_minimum_size()
	_bottom.size=_bottom.get_combined_minimum_size()
	_bottom.position=Vector2(maxf(safe.x+margin,(viewport.x-_bottom.size.x)*0.5),
		maxf(safe.y+margin,viewport.y-safe.w-margin-_bottom.size.y))


func source_sites() -> Array[Dictionary]:
	return _sites.duplicate(true)


func mount_tile(root:Node3D,tile:Vector2i,sample:Callable) -> void:
	for site: Dictionary in _tile_sites.get(tile,[]):
		var p:Vector2=site.point
		var base:float=sample.call(p)
		if not is_finite(base):
			continue
		var assembly:=Node3D.new()
		assembly.name="RadioSite_%s"%site.id
		assembly.position=Vector3(p.x-float(tile.x)*TILE,base,p.y-float(tile.y)*TILE)
		assembly.set_meta(&"radio_source_site",site.id)
		root.add_child(assembly)
		var lattice:bool=site.get("structure")=="GTOWER" or site.get("kind")=="tower"
		_mount_tower(assembly,float(site.tower_height),lattice)


func _mount_tower(tower:Node3D,h:float,guyed:bool)->void:
	if _materials.is_empty():
		for color:Color in [Color("#7d9198"),Color("#d3dadd"),Color("#596066"),Color("#5b1210")]:
			var m:=StandardMaterial3D.new()
			m.albedo_color=color
			m.roughness=0.71
			m.metallic=0.48 if _materials.is_empty() else 0.2
			_materials.append(m)
		_materials[3].emission_enabled=true
		_materials[3].emission=Color("#c63029")
		_materials[3].emission_energy_multiplier=0.45
	var pieces:Array[Array]=[[],[],[],[]]
	pieces[2].append(Transform3D(Basis.from_scale(Vector3(3.2,0.8,3.2)),Vector3(0,0.18,0)))
	if guyed:
		for i in 3:
			var a:=TAU*float(i)/3.0
			var direction:=Vector3(cos(a),0,sin(a))
			var next:=Vector3(cos(a+TAU/3.0),0,sin(a+TAU/3.0))
			pieces[0].append(_bar_segment(direction*1.18,Vector3.UP*h+direction*0.42,0.115))
			for band in 12:
				var t:=float(band)/12.0
				var t2:=float(band+1)/12.0
				var low:=direction*lerpf(1.18,0.42,t)+Vector3.UP*t*h
				var edge:=next*lerpf(1.18,0.42,t)+Vector3.UP*t*h
				var upper:=next*lerpf(1.18,0.42,t2)+Vector3.UP*t2*h
				pieces[0].append(_bar_segment(low,edge,0.075))
				pieces[0].append(_bar_segment(low,upper,0.066))
			# The real snapshot reports guyed type but not anchor sites, so
			# only model the mast and close-in bracing, not invented cables over streets.
	else:
		pieces[0].append(Transform3D(Basis.from_scale(Vector3(0.95,h,0.95)),Vector3(0,h*0.5,0)))
	for i in 3:
		var a:=TAU*float(i)/3.0
		var direction:=Vector3(cos(a),0,sin(a))
		var axis:=Vector3.UP*(h-1.4)
		pieces[0].append(_bar_segment(axis,axis+direction*1.48,0.11))
		for side in [-0.41,0.41]:
			var position:=axis+direction*1.38+direction.cross(Vector3.UP)*float(side)
			pieces[1].append(Transform3D(Basis(Vector3.UP,-a)*Basis.from_scale(Vector3(0.25,2.0,0.39)),position))
	pieces[3].append(Transform3D(Basis.from_scale(Vector3(0.31,0.44,0.31)),Vector3(0,h+0.2,0)))
	for i in pieces.size():
		var piece:=MultiMesh.new()
		piece.transform_format=MultiMesh.TRANSFORM_3D
		var cube:=BoxMesh.new()
		cube.size=Vector3.ONE
		piece.mesh=cube
		piece.instance_count=pieces[i].size()
		for j in pieces[i].size():
			piece.set_instance_transform(j,pieces[i][j])
		var mesh:=MultiMeshInstance3D.new()
		mesh.multimesh=piece
		mesh.material_override=_materials[i]
		tower.add_child(mesh)


static func _bar_segment(a:Vector3,b:Vector3,width:float)->Transform3D:
	var d:=b-a
	var y:=d.normalized()
	var x:=y.cross(Vector3.FORWARD if absf(y.dot(Vector3.RIGHT))>0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(x*width,d,x.cross(y).normalized()*width),(a+b)*0.5)
