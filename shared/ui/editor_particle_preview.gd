extends HBoxContainer
var popup: Control
static func wrap(field: Control, resolve: Callable) -> Control:
	var row := new();row.set_meta("editor_audio_preview",true);row.add_theme_constant_override("separation",8)
	field.size_flags_horizontal=Control.SIZE_EXPAND_FILL;row.add_child(field)
	row.add_child(preload("res://shared/ui/audio_transport.gd").button("▶","Preview particle",func():row.open_preview(resolve)))
	row.visibility_changed.connect(func():if not row.is_visible_in_tree():row.close_preview())
	return row
func open_preview(resolve: Callable) -> void:
	close_preview()
	popup=Control.new();popup.set_meta("blocks_gameplay_input",true);popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);popup.z_index=100
	get_tree().root.add_child(popup)
	var shade:=ColorRect.new();shade.color=Color(0,0,0,0.7);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);popup.add_child(shade)
	shade.gui_input.connect(func(e):if e is InputEventMouseButton and e.pressed:close_preview())
	var panel:=PanelContainer.new();panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left=24;panel.offset_right=-24;panel.offset_top=24;panel.offset_bottom=-24;popup.add_child(panel)
	var box:=VBoxContainer.new();panel.add_child(box)
	var header=preload("res://shared/ui/editor_popup_header.gd").new();header.configure("PARTICLE PREVIEW",close_preview);box.add_child(header)
	var data:Dictionary=resolve.call()
	var viewer:=ParticleProfileButton.new();viewer.size_flags_vertical=Control.SIZE_EXPAND_FILL
	viewer.configure(data.get("id",&""),data.get("label","Particle preview"),data.get("preset"));box.add_child(viewer)
	header.close_button.grab_focus()
func _input(event: InputEvent) -> void:
	if is_instance_valid(popup) and event.is_action_pressed("ui_cancel"):get_viewport().set_input_as_handled();close_preview()
func close_preview() -> void:
	if is_instance_valid(popup):popup.queue_free()
	popup=null
func _exit_tree() -> void:close_preview()
