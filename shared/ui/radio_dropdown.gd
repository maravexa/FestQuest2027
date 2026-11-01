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
	var title := Label.new();title.text="BATTLE RADIO";title.add_theme_font_size_override("font_size",26)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL;header.add_child(title)
	var volume := HSlider.new()
	volume.min_value=0;volume.max_value=1;volume.step=0.01
	volume.value=AudioMgr.get_volume(&"music");volume.custom_minimum_size=Vector2(140,56)
	volume.tooltip_text="Music volume"
	volume.value_changed.connect(func(value: float): AudioMgr.set_volume(&"music",value))
	header.add_child(volume)
	close_button=preload("res://shared/ui/audio_transport.gd").button("×","Close radio",_close)
	header.add_child(close_button)
	_radio=JukeboxPanel.new();_radio.radio_mode=true;_radio.compact_radio=true
	_radio.size_flags_vertical=Control.SIZE_EXPAND_FILL;box.add_child(_radio)
func _arrange() -> void:
	frame.position=Vector2(12,12)
	frame.size=Vector2(maxf(0,size.x-24),minf(520,maxf(260,size.y*0.60)))
