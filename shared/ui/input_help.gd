extends RefCounted
## Input-specific help shared by tracker consumers.
static func chart(mode := "auto") -> String:
	if mode == "auto":
		mode = "controller" if not Input.get_connected_joypads().is_empty() else "touch" if UITouch.is_touch_device() or OS.has_feature("android") or OS.has_feature("ios") else "mouse"
	match mode:
		"touch": return "Tap a point or candle for details. Drag to select a range. Pinch to zoom; use two fingers to pan. Fit resets."
		"controller": return "Focus the chart and use left/right to inspect observations. Select the zoom or Fit buttons to change the view."
	return "Click a point or candle for details. Drag to select a range. Wheel zooms; middle drag pans. Fit resets."
