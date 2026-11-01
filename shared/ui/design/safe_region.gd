extends RefCounted
## Convert platform safe area and keyboard occlusion once into a control's coordinates.
static func insets(control: Control) -> Vector4:
 var viewport_size := control.get_viewport_rect().size
 var window_size := Vector2(DisplayServer.window_get_size())
 if window_size.x <= 0 or window_size.y <= 0: return Vector4.ZERO
 var safe := Rect2(DisplayServer.get_display_safe_area())
 var window := Rect2(Vector2(DisplayServer.window_get_position()),window_size)
 # Desktop safe area is the monitor work region; clip it to this window.
 var intersection := safe.intersection(window)
 var physical := Vector4.ZERO
 if intersection.has_area():
  physical = Vector4(maxf(0,intersection.position.x-window.position.x),maxf(0,intersection.position.y-window.position.y),maxf(0,window.end.x-intersection.end.x),maxf(0,window.end.y-intersection.end.y))
 if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): physical.w = maxf(physical.w,DisplayServer.virtual_keyboard_get_height())
 var factor := viewport_size/window_size
 return Vector4(physical.x*factor.x,physical.y*factor.y,physical.z*factor.x,physical.w*factor.y)
