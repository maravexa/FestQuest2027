## ResponsiveFontGroup — scales a set of registered Control fonts with a container's live width, so
## form text stays proportional as the window / panel resizes.
##
## NOT a replacement for, nor replaced by, UITextStandard — the two solve different problems and
## both stay. UITextStandard answers "how big should this ROLE of text be so it stays legible on
## this window" (a project-wide floor, applied per label). This answers "shrink these particular
## controls until they FIT this box" (a local constraint, applied to a registered set). Text that
## must fit a box needs both: take the role's size as the base you register here, so the fit starts
## from the standard rather than from a hardcoded number.
##
## A consumer registers each control with a BASE size (the size it should show at `reference_width`),
## then calls apply(width) whenever the container resizes. The card editor's right-hand form column
## uses it; the deck builder's forms could adopt it. Pulled out of card_editor_controller, which
## carried the registry + scaling inline.
class_name ResponsiveFontGroup
extends RefCounted

## Width (px) at which a registered control shows its base size.
var reference_width: float = 740.0
## A flat multiplier applied on top of the width scale (e.g. to shrink everything a notch to fit).
var extra_scale: float = 1.0

var _registry: Array[Dictionary] = []   # {node, base}
var _last_scale: float = -1.0


func _init(p_reference_width: float = 740.0, p_extra_scale: float = 1.0) -> void:
	reference_width = p_reference_width
	extra_scale = p_extra_scale


## Registers `node` so its font scales with apply(width); base_size is the size at reference_width.
## Applies the base size right away and returns the node so calls can be chained.
func register(node: Control, base_size: int) -> Control:
	_registry.append({"node": node, "base": base_size})
	node.add_theme_font_size_override("font_size", base_size)
	return node


## Re-scales every registered control's font for the given container width. Width is clamped to a
## 0.6–2.0 band of the reference before the flat extra_scale. Guarded on the resulting scale so the
## relayout it triggers (taller text → resized) settles instead of looping.
func apply(width: float) -> void:
	if width <= 0.0:
		return
	var scale: float = clampf(width / reference_width, 0.6, 2.0) * extra_scale
	if is_equal_approx(scale, _last_scale):
		return
	_last_scale = scale
	for entry: Dictionary in _registry:
		var node: Control = entry["node"]
		if is_instance_valid(node):
			node.add_theme_font_size_override("font_size", maxi(8, int(round(float(entry["base"]) * scale))))
