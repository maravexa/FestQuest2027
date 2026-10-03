## Doubles a deck panel over the inventory while preserving its docked layout slot.
class_name DeckPanelExpander
extends Control

signal expansion_changed(expanded: bool)

var _content: Control
var _toggle: Button
var _expanded: bool = false
var _floating: Control
var _docked_minimum: Vector2

static func wrap(content: Control) -> DeckPanelExpander:
	var wrapper := DeckPanelExpander.new()
	wrapper.size_flags_horizontal = content.size_flags_horizontal
	wrapper.size_flags_vertical = content.size_flags_vertical
	wrapper.size_flags_stretch_ratio = content.size_flags_stretch_ratio
	var parent: Node = content.get_parent()
	var index: int = content.get_index()
	parent.remove_child(content)
	parent.add_child(wrapper)
	parent.move_child(wrapper, index)
	wrapper._content = content
	wrapper.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.minimum_size_changed.connect(wrapper.update_minimum_size)
	wrapper._toggle = Button.new()
	wrapper._toggle.text = "‹‹"
	wrapper._toggle.tooltip_text = "Expand panel (8 cards across)"
	wrapper._toggle.custom_minimum_size = Vector2(36, 34)
	wrapper._toggle.add_theme_font_size_override("font_size", 20)
	wrapper._toggle.z_index = 0
	wrapper._toggle.pressed.connect(func() -> void: wrapper.set_expanded(not wrapper._expanded))
	wrapper.add_child(wrapper._toggle)
	wrapper.resized.connect(wrapper._layout_floating)
	wrapper.visibility_changed.connect(wrapper._on_visibility_changed)
	return wrapper

func set_expanded_ratio(ratio: float) -> void:
	size_flags_stretch_ratio = ratio

func set_expansion_enabled(enabled: bool) -> void:
	if not enabled:
		set_expanded(false)
	_toggle.visible = enabled

func is_expanded() -> bool:
	return _expanded

func set_expanded(value: bool) -> void:
	if value == _expanded:
		return
	if value:
		_docked_minimum = _content.get_combined_minimum_size()
	_expanded = value
	if value:
		if _floating == null:
			# Stay in the owning screen's canvas: later menus cover the panel and arrows.
			_floating = Control.new()
			_floating.mouse_filter = Control.MOUSE_FILTER_STOP
			add_child(_floating)
			var background := ColorRect.new()
			background.color = Color(0.035, 0.035, 0.045, 1)
			background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			background.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_floating.add_child(background)
		_floating.show()
		_content.reparent(_floating, false)
		_toggle.reparent(_floating, false)
	else:
		_content.reparent(self, false)
		_toggle.reparent(self, false)
		_floating.hide()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_toggle.text = "››" if value else "‹‹"
	_toggle.tooltip_text = "Restore panel (4 cards across)" if value else "Expand panel (8 cards across)"
	_layout_floating()
	update_minimum_size()
	expansion_changed.emit(value)

func _on_visibility_changed() -> void:
	# Reopening a screen starts with content safely back in its docked slot.
	if not is_visible_in_tree() and _expanded:
		set_expanded(false)

func _layout_floating() -> void:
	if not _expanded:
		return
	_floating.position = Vector2(-size.x, 0)
	_floating.size = Vector2(size.x * 2.0, size.y)

func _get_minimum_size() -> Vector2:
	if _expanded:
		return _docked_minimum
	return _content.get_combined_minimum_size() if _content != null else Vector2.ZERO
