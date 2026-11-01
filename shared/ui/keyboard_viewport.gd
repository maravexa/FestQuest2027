extends RefCounted
## Convert the platform keyboard's physical pixels into this UI viewport's coordinates.
static func covered_height(control: Control) -> float:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): return 0.0
	var physical := DisplayServer.window_get_size().y
	if physical <= 0: return 0.0
	return maxf(0.0, float(DisplayServer.virtual_keyboard_get_height()) * control.get_viewport_rect().size.y / float(physical))
