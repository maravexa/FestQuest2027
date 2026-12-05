## Shared visual roles for opt-in editor inspectors. The existing responsive
## text systems own size; each screen supplies its own category accent.
extends RefCounted

const GROUP_SURFACE := Color("#1B2230")
const FIELD_LABEL := Color("#B9C4D6")
const VALUE := Color("#F2F4FA")
const HELP := Color("#A9B5CB")
const MIN_TEXT_CONTRAST := 4.5

static func contrast_ratio(first: Color, second: Color) -> float:
	var a := first.srgb_to_linear().get_luminance()
	var b := second.srgb_to_linear().get_luminance()
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


## Preserve semantic hue where it already reads. Dark attack colors, for
## example, stay recognizable but do not stay dark red on dark slate.
static func heading_color(accent: Color) -> Color:
	var ink := accent
	ink.a = 1.0
	for i in range(11):
		var candidate := ink.lerp(VALUE, i / 10.0)
		if contrast_ratio(candidate, GROUP_SURFACE) >= MIN_TEXT_CONTRAST:
			return candidate
	return VALUE


static func group_style(accent: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = GROUP_SURFACE
	style.border_color = heading_color(accent)
	style.border_width_left = 3
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style
