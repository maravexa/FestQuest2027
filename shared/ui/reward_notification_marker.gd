class_name RewardNotificationMarker
extends Control
## Small double-ring marker for a button that has an unclaimed reward.

const DEFAULT_COLOR := Color("FFD24A")

var marker_color: Color = DEFAULT_COLOR:
	set(value):
		marker_color = value
		queue_redraw()


func _init() -> void:
	name = "RewardNotificationMarker"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(14, 14)


func _draw() -> void:
	var centre := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 1.0
	draw_arc(centre, radius, 0.0, TAU, 24, marker_color, 2.0, true)
	draw_arc(centre, radius * 0.48, 0.0, TAU, 16, marker_color, 2.0, true)


## Pins a marker inside the right edge of a button. Without an explicit color it inherits the
## button's normal font color, which navigation buttons set to their semantic accent.
static func attach_to(button: Button, color: Color = Color.TRANSPARENT) -> RewardNotificationMarker:
	var marker := RewardNotificationMarker.new()
	marker.marker_color = button.get_theme_color("font_color") if color.a <= 0.0 else color
	marker.set_anchors_preset(Control.PRESET_CENTER_RIGHT, true)
	marker.anchor_left = 1.0
	marker.anchor_right = 1.0
	marker.anchor_top = 0.5
	marker.anchor_bottom = 0.5
	marker.offset_left = -20.0
	marker.offset_right = -6.0
	marker.offset_top = -7.0
	marker.offset_bottom = 7.0
	button.add_child(marker)
	return marker
