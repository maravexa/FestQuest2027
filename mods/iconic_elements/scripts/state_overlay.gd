extends Control
## Large, shape-coded card-art state marker. Counted/trait details remain in the
## smaller pips; this makes the states that change how a card acts readable at a glance.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")

var state := "frozen"
var count := 1
var _label: Label

func configure(kind: String, amount: int = 1) -> void:
	state = kind
	count = amount
	visible = amount != 0
	tooltip_text = Adapter.state_label(kind, amount)
	if _label != null:
		_label.text = str(amount) if kind == "frozen" else Adapter.state_overlay_glyph(kind) + (" %d" % amount if absi(amount) > 1 else "")
	queue_redraw()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	add_child(_label)
	resized.connect(_layout)
	configure(state, count)

func _layout() -> void:
	if _label != null:
		_label.add_theme_font_size_override("font_size", maxi(24, roundi(minf(size.x, size.y) * 0.34)))
	queue_redraw()

func _draw() -> void:
	if count == 0:
		return
	var color := Adapter.state_color(state)
	var center := size * 0.5
	var radius := maxf(4.0, minf(size.x, size.y) * 0.42)
	var shape := Adapter.state_overlay_shape(state)
	if shape == "triangle":
		var points := PackedVector2Array([
			center + Vector2(0, -radius),
			center + Vector2(radius * 0.9, radius * 0.72),
			center + Vector2(-radius * 0.9, radius * 0.72)])
		draw_colored_polygon(points, Color(color, 0.72))
		draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[0]]), color.lightened(0.3), 5.0, true)
	elif shape == "diamond":
		var points := PackedVector2Array([center + Vector2(0, -radius), center + Vector2(radius, 0),
			center + Vector2(0, radius), center + Vector2(-radius, 0)])
		draw_colored_polygon(points, Color(color, 0.72))
		draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[3], points[0]]), color.lightened(0.3), 5.0, true)
	else:
		draw_circle(center, radius, Color(color, 0.72))
		draw_arc(center, radius, 0, TAU, 64, color.lightened(0.3), 5.0, true)
