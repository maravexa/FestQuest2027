extends RefCounted
## Stable role sizes. Containers reflow instead of shrinking form text with panel width.
var text_scale := 1.0
var _entries: Array[Dictionary] = []
func register(control: Control, points: int) -> Control:
	_entries.append({"control":control,"points":points})
	control.add_theme_font_size_override("font_size",roundi(points * text_scale))
	return control
func apply(_available_width: float) -> void:
	for entry in _entries:
		if is_instance_valid(entry.control) and not entry.control.has_meta("editor_semantic_size"):
			entry.control.add_theme_font_size_override("font_size",roundi(entry.points * text_scale))
