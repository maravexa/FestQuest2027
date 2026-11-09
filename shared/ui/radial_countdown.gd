extends Control
## Clockwise progress to a UTC deadline, with a compact time label.
var deadline := 0
var period := 86400.0
var remaining := 0
var fraction := 0.0
var _label: Label
static func short_time(seconds: int) -> String:
	if seconds >= 3600: return "%dh" % int(seconds / 3600.0)
	if seconds >= 60: return "%dm" % int(seconds / 60.0)
	return "%ds" % maxi(0,seconds)
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new(); _label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size",14)
	add_child(_label)
	tick()
func tick(now: int = -1) -> void:
	if now < 0: now = int(Time.get_unix_time_from_system())
	remaining = maxi(0,deadline-now)
	fraction = clampf(1.0-remaining/period,0.0,1.0)
	if _label != null: _label.text = short_time(remaining)
	queue_redraw()
func _draw() -> void:
	var center := size*0.5
	var radius := minf(size.x,size.y)*0.5-2.0
	draw_arc(center,radius,-PI*0.5,TAU-PI*0.5,64,Color("28435c"),3,true)
	if fraction > 0: draw_arc(center,radius,-PI*0.5,-PI*0.5+TAU*fraction,64,Color("61a9e8"),3,true)
