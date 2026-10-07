extends Control
## Counted status badge shared by card faces and player portraits.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var status := "poison"
var count := 0
var _count_label: Label

func configure(kind: String, amount: int) -> void:
	status = kind
	count = amount
	visible = count != 0
	tooltip_text = "Frozen %d" % count if status == "frozen" else "Healing +%d per turn" % -count if count < 0 else "Poison %d" % count
	if _count_label != null:
		_count_label.text = "+%d" % -count if status == "poison" and count < 0 else str(count)
		_layout()
	queue_redraw()

func palette() -> Array[Color]:
	# Negative poison is Original's Purify regeneration counter, not poison damage.
	var element := 7 if status == "frozen" or status == "poison" and count < 0 else 2
	return [Adapter.element_color(element), Adapter.SECOND_COLORS[element]]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_label = Label.new()
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.add_theme_color_override("font_color", Color.WHITE)
	_count_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_count_label.add_theme_constant_override("outline_size", 4)
	add_child(_count_label)
	_count_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	configure(status, count)

func _layout() -> void:
	if _count_label == null:
		return
	var edge := minf(size.x, size.y)
	var point := maxi(16, roundi(edge * 0.62))
	if str(count).length() > 2:
		point = maxi(14, roundi(edge * 0.48))
	_count_label.add_theme_font_size_override("font_size", point)
	queue_redraw()

func _draw() -> void:
	if count == 0:
		return
	var center := size * 0.5
	var radius := maxf(1, minf(size.x, size.y) * 0.5 - 2)
	draw_circle(center, radius + 2, Color(0.04, 0.04, 0.04, 0.95))
	draw_circle(center, radius + 1, Color(0.93, 0.93, 0.98, 0.95))
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var pair := palette()
	for index in 64:
		var offset := Vector2.from_angle(TAU * index / 64.0)
		points.append(center + offset * radius)
		colors.append(pair[0].lerp(pair[1], clampf((offset.x + offset.y + 2) * 0.25, 0, 1)))
	draw_polygon(points, colors)
