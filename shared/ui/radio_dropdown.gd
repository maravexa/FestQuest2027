extends AudioSettingsPopup
## Console-style top sheet; music continues when dismissed. No gameplay pause mutation.
var frame: PanelContainer
var close_button: Button
func _ready() -> void:
	add_to_group("audio_radio_dropdown")
	resized.connect(_arrange)
	_arrange()
	close_button.grab_focus.call_deferred()
func _build() -> void:
	var catcher := ColorRect.new()
	catcher.color=Color(0,0,0,0.15)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter=Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed:
			catcher.accept_event();_close())
	add_child(catcher)
	frame=PanelContainer.new();MenuStyle.apply_popup_panel(frame);add_child(frame)
	var margin := MarginContainer.new()
	for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,12)
	frame.add_child(margin)
	var box := VBoxContainer.new();margin.add_child(box)
	var header := HBoxContainer.new();box.add_child(header)
	var title := Label.new();title.text="BATTLE RADIO";UITextStandard.attach(title,UITextStandard.Role.HEADER,{"base_size":26,"keep_color":true})
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL;header.add_child(title)
	close_button=preload("res://shared/ui/audio_transport.gd").button("×","Close radio",_close,MenuActionButton.Intent.CLOSE)
	header.add_child(close_button)
	var mixer := HBoxContainer.new()
	mixer.add_theme_constant_override("separation", 12)
	box.add_child(mixer)
	for channel: StringName in [&"master", &"music", &"sfx"]:
		var row := VBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mixer.add_child(row)
		var label := Label.new()
		label.text = "Effects" if channel == &"sfx" else str(channel).capitalize()
		UITextStandard.attach(label, UITextStandard.Role.BODY, {"base_size":18,"keep_color":true})
		row.add_child(label)
		var slider := HSlider.new()
		slider.name = str(channel) + "_volume"
		slider.min_value = 0; slider.max_value = 1; slider.step = 0.01
		slider.value = AudioMgr.get_volume(channel)
		slider.custom_minimum_size = Vector2(0, 48)
		slider.tooltip_text = label.text + " volume"
		slider.value_changed.connect(func(value: float): AudioMgr.set_volume(channel, value))
		row.add_child(slider)
	_radio=JukeboxPanel.new();_radio.radio_mode=true;_radio.compact_radio=true
	_radio.size_flags_vertical=Control.SIZE_EXPAND_FILL;box.add_child(_radio)
func _arrange() -> void:
	frame.position=Vector2(12,12)
	frame.size=Vector2(maxf(0,size.x-24),minf(520,maxf(260,size.y*0.60)))
