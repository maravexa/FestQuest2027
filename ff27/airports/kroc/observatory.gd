extends Node3D

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const Runtime := preload("res://ff27/airports/kroc/runtime.gd")
const Scenery := preload("res://ff27/airports/kroc/scenery.gd")
const VIEWS := ["Observatory","Airfield","Follow jet"]
const RATES := [1,4,16]
var airport := Runtime.new()
var camera := Camera3D.new()
var seconds := 22.0
var view := 0
var rate := 0
var paused := false
var view_button := Button.new()
var rate_button := Button.new()
var pause_button := Button.new()
var readout := Label.new()


func _ready() -> void:
	add_child(airport)
	airport.add_child(Scenery.new())
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#a2c7db")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#ecf2ff")
	environment.ambient_light_energy = 0.75
	environment.fog_enabled = true
	environment.fog_light_color = Color("#c4d6de")
	environment.fog_density = 0.00005
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-53,-32,0)
	sun.light_energy = 0.85
	add_child(sun)
	camera.far = 9000
	get_viewport().msaa_3d = Viewport.MSAA_2X
	add_child(camera)
	camera.current = true
	_controls()
	_update_view()


func _controls() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	layer.add_child(panel)
	panel.position = Vector2(12,12)
	var padding := MarginContainer.new()
	for edge in ["left","right","top","bottom"]:
		padding.add_theme_constant_override("margin_"+edge,8)
	panel.add_child(padding)
	var column := VBoxContainer.new()
	padding.add_child(column)
	column.add_child(readout)
	var row := HBoxContainer.new()
	column.add_child(row)
	for button in [view_button,rate_button,pause_button]:
		row.add_child(button)
		button.custom_minimum_size = Vector2(70,44)
	view_button.text = VIEWS[view]
	view_button.tooltip_text = "Change viewpoint (V)"
	view_button.pressed.connect(_change_view)
	rate_button.text = "1×"
	rate_button.tooltip_text = "Change simulation speed (T)"
	rate_button.pressed.connect(_change_rate)
	pause_button.text = "Pause"
	pause_button.pressed.connect(_toggle_pause)


func _change_view() -> void:
	view = (view+1)%VIEWS.size()
	view_button.text = VIEWS[view]
	_update_view()


func _change_rate() -> void:
	rate = (rate+1)%RATES.size()
	rate_button.text = "%d×" % RATES[rate]


func _toggle_pause() -> void:
	paused = not paused
	pause_button.text = "Resume" if paused else "Pause"


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_V: _change_view()
			KEY_T: _change_rate()
			KEY_P: _toggle_pause()


func _process(delta: float) -> void:
	if not paused:
		seconds += delta*RATES[rate]
	_update_view()


func _update_view() -> void:
	var lookout := Layout.chart(549,365) + Vector3.UP*23
	airport.present(seconds,lookout)
	var first: Dictionary = airport.states[0]
	var second: Dictionary = airport.states[1]
	var active := second if first.is_empty() else first
	if first.get("phase","") == "At east stand" and not second.is_empty():
		active = second
	var target: Vector3 = active.get("position",Layout.chart(570,450))
	match view:
		0:
			camera.position = lookout
			camera.near = 1.5
			camera.fov = clampf(rad_to_deg(2.0*atan(135.0/maxf(2.0,lookout.distance_to(target)))),11,48)
			camera.look_at(target+Vector3.UP*3)
		1:
			camera.position = Vector3(-240,2850,350)
			camera.near = 80.0
			camera.fov = 56
			camera.look_at(Vector3(-240,0,-130),Vector3.FORWARD)
		2:
			camera.position = target + Vector3(47,22,59)
			camera.near = 1.0
			camera.fov = 43
			camera.look_at(target+Vector3.UP*2.5)
	readout.text = "KROC  •  %s  /  %s" % [first.get("phase","Away"),second.get("phase","Away")]
