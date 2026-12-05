## Standalone check: godot --headless --path . --script tools/verify_editor_hierarchy.gd
extends SceneTree

const Hierarchy := preload("res://shared/ui/design/editor_hierarchy.gd")

func _initialize() -> void:
	var failures: int = 0
	for ink: Color in [Hierarchy.FIELD_LABEL, Hierarchy.VALUE, Hierarchy.HELP]:
		if Hierarchy.contrast_ratio(ink, Hierarchy.GROUP_SURFACE) < Hierarchy.MIN_TEXT_CONTRAST:
			push_error("Editor text misses its shared surface contrast target: %s" % ink)
			failures += 1
	for accent: Color in [Color("#C9A227"), Color("#CC2222"), Color("#297FCC"), Color("#9B5DE5"), Color("#64E3F4"), Color.BLACK]:
		var heading := Hierarchy.heading_color(accent)
		var style := Hierarchy.group_style(accent)
		if Hierarchy.contrast_ratio(heading, style.bg_color) < Hierarchy.MIN_TEXT_CONTRAST:
			push_error("Editor accent misses its shared surface contrast target: %s" % accent)
			failures += 1
		if style.border_width_left != 3 or style.border_color != heading or style.content_margin_left <= style.border_width_left:
			push_error("Editor group is missing its padded leading rail: %s" % accent)
			failures += 1
	if Hierarchy.heading_color(Color("#64E3F4")) != Color("#64E3F4"):
		push_error("A readable local accent should not be changed")
		failures += 1
	print("EDITOR_HIERARCHY checks: %d failures" % failures)
	quit(0 if failures == 0 else 1)
