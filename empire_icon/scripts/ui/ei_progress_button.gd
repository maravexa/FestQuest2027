## EIProgressButton — a Button that paints a translucent progress overlay across itself, driven by a
## progress callable returning 0..1. Used for every timed Empire Icon action (research, civilization
## and building level-ups, unit/ship production) so the player sees task progress directly on the
## button that started it.
##
## Self-contained: it owns its overlay ColorRect and polls the getter each frame, so callers only set
## `progress_source` (and optionally `source_node`, a node it validity-checks before polling so a
## freed building can't crash the closure). The overlay is translucent, so the button's text/icon
## still read through it.
class_name EIProgressButton
extends Button

## Returns the current task progress 0..1 (≤0 hides the overlay). Set by the creator.
var progress_source: Callable = Callable()
## Optional node the progress is about; if set and it becomes invalid, the overlay simply hides
## (guards getter closures that capture a building which may be destroyed mid-task).
var source_node: Object = null

var _overlay: ColorRect = null


func _ready() -> void:
	_overlay = ColorRect.new()
	_overlay.color = Color(0.45, 0.85, 1.0, 0.33)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)


func _process(_delta: float) -> void:
	if _overlay == null or not progress_source.is_valid():
		return
	if source_node != null and not is_instance_valid(source_node):
		_overlay.visible = false
		return
	var frac: float = clampf(float(progress_source.call()), 0.0, 1.0)
	if frac <= 0.001:
		_overlay.visible = false
		return
	_overlay.visible = true
	# Fill left→right: span from the left edge (anchor 0) to `frac` of the button width.
	_overlay.anchor_right = frac
	_overlay.offset_right = 0.0
