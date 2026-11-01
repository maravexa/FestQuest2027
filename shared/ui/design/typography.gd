extends RefCounted
const Tokens = preload("res://shared/ui/design/tokens.gd")
static func lines(font: Font, value: String, width: float, point_size: int) -> PackedStringArray:
	var result := PackedStringArray()
	for paragraph in value.split("\n"):
		var line := ""
		for word in paragraph.split(" ", false):
			var candidate := word if line.is_empty() else line + " " + word
			if not line.is_empty() and font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, point_size).x > width:
				result.append(line); line = word
			else: line = candidate
		result.append(line)
	return result
static func fits(font: Font, value: String, rect: Vector2, point_size: int) -> bool:
	var wrapped := lines(font, value, rect.x, point_size)
	if wrapped.size() > 2 or font.get_height(point_size) * wrapped.size() > rect.y: return false
	for line in wrapped:
		if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, point_size).x > rect.x: return false
	return true
static func tile_size(font: Font, value: String, rect: Vector2, text_scale: float) -> int:
	var best := roundi(Tokens.TILE_STEPS[0] * text_scale)
	for step in Tokens.TILE_STEPS:
		var candidate := roundi(step * text_scale)
		if fits(font,value,rect,candidate): best = candidate
	return best
