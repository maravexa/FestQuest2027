## Shared formatter for the player's name over the profile banner. The editor preview and every
## ProfileBar use this same path, so font family, weight, color and optional outline cannot drift.
class_name ProfileBannerTextFormatter
extends RefCounted

const FONT_OPTIONS: Array[Dictionary] = [
	{"id": &"default", "label": "Default", "families": []},
	{"id": &"sans", "label": "Sans Serif", "families": ["sans-serif", "Noto Sans", "DejaVu Sans", "Arial"]},
	{"id": &"serif", "label": "Serif", "families": ["serif", "Noto Serif", "DejaVu Serif", "Times New Roman"]},
	{"id": &"mono", "label": "Monospace", "families": ["monospace", "Noto Sans Mono", "DejaVu Sans Mono", "Courier New"]},
]

const WEIGHT_OPTIONS: Array[Dictionary] = [
	{"label": "Normal", "value": 0.0},
	{"label": "Medium", "value": 0.25},
	{"label": "Bold", "value": 0.6},
	{"label": "Heavy", "value": 1.0},
]

static func apply_to(label: Label, style: Dictionary) -> void:
	if label == null:
		return
	label.add_theme_color_override("font_color", style.get("font_color", Color(0.8, 0.8, 0.82)))
	var border_enabled: bool = bool(style.get("font_border_enabled", true))
	label.add_theme_constant_override("outline_size",
		int(style.get("font_border_thickness", 12)) if border_enabled else 0)
	label.add_theme_color_override("font_outline_color",
		style.get("font_border_color", Color(0, 0, 0, 0.8)))

	var base: Font = ThemeDB.fallback_font
	var font_id: StringName = StringName(style.get("font", &"default"))
	for option: Dictionary in FONT_OPTIONS:
		if option["id"] == font_id and not (option["families"] as Array).is_empty():
			var system_font: SystemFont = SystemFont.new()
			system_font.font_names = PackedStringArray(option["families"])
			base = system_font
			break
	var variation: FontVariation = FontVariation.new()
	variation.base_font = base
	variation.variation_embolden = float(style.get("font_weight", 0.0))
	label.add_theme_font_override("font", variation)

static func font_label(font_id: StringName) -> String:
	for option: Dictionary in FONT_OPTIONS:
		if option["id"] == font_id:
			return str(option["label"])
	return "Default"
