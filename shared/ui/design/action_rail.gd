extends RefCounted
## A readable, focus-following navigation rail. Its caller retains action ownership.
static func wrap(actions: Control, left := true) -> CollapsiblePanel:
	var parent := actions.get_parent() as Control
	var index := actions.get_index()
	var scroll := ScrollContainer.new()
	scroll.name = "ActionRailScroll"
	scroll.size_flags_horizontal = actions.size_flags_horizontal
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = actions.size_flags_stretch_ratio
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.remove_child(actions)
	parent.add_child(scroll)
	parent.move_child(scroll,index)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(actions)
	var wrapper := CollapsiblePanel.wrap(scroll,left)
	var compact_before := [false]
	var adapt := func() -> void:
		var width := actions.get_viewport_rect().size.x
		scroll.custom_minimum_size.x = minf(280,maxf(176,width * 0.25))
		var compact := width < 600
		if compact != compact_before[0]:
			compact_before[0] = compact
			wrapper.set_collapsed(compact)
	parent.resized.connect(adapt)
	adapt.call_deferred()
	return wrapper
