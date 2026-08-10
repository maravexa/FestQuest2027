## AuraSlotDisplay — a single active-effect row for the card preview's left-hand column.
## Mirror of GearSlotDisplay (same styleboxes, same font sizes, same shared duration badge) so
## the two flanks of the preview read as a matched pair.
##
## Fed one entry from ActiveEffectCollector.collect(): an aura bonus, a temporary buff, a
## permanent kill-trigger bonus, or a status effect — plus how many turns it has left.
class_name AuraSlotDisplay
extends PanelContainer

var _category_label: Label = null
var _effect_label: Label = null
var _detail_text: RichTextLabel = null  # BBCode so stat tokens keep their palette colors
var _turn_badge: CenterContainer = null
var _row_style: StyleBoxFlat = null

## Per-category tint for the small uppercase label on the left of the header.
## Keys are string literals rather than ActiveEffectCollector.CAT_* so this const initializer
## stays free of cross-class references — keep them in sync with that script's CAT_ constants.
## The AURA green matches the card face's existing inline aura line.
const CATEGORY_COLORS: Dictionary = {
	"AURA":   Color("#88CC88"),
	"BUFF":   Color("#88AAEE"),
	"BONUS":  Color("#DDBB66"),
	"STATUS": Color("#DD7777"),
}
const CATEGORY_FALLBACK_COLOR: Color = Color("#888888")

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Matches GearSlotDisplay's equipped-row plate so both columns share one visual language.
	_row_style = StyleBoxFlat.new()
	_row_style.bg_color = Color(0.1, 0.1, 0.18, 0.6)
	_row_style.border_width_bottom = 1
	_row_style.border_color = Color(0.3, 0.3, 0.5, 0.4)
	_row_style.content_margin_left = 6
	_row_style.content_margin_right = 6
	_row_style.content_margin_top = 3
	_row_style.content_margin_bottom = 3
	add_theme_stylebox_override("panel", _row_style)

	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 1)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)

	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 6)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(header)

	_category_label = Label.new()
	_category_label.add_theme_font_size_override("font_size", 11)
	_category_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_category_label)

	_effect_label = Label.new()
	_effect_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_effect_label.add_theme_font_size_override("font_size", 11)
	_effect_label.add_theme_color_override("font_color", Color.WHITE)
	_effect_label.clip_text = true
	_effect_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_effect_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_effect_label)

	_detail_text = RichTextLabel.new()
	_detail_text.bbcode_enabled = true
	_detail_text.scroll_active = false
	_detail_text.fit_content = true
	_detail_text.add_theme_font_size_override("normal_font_size", 10)
	_detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_text.visible = false
	content.add_child(_detail_text)

	_turn_badge = TurnCounterBadge.build()
	content.add_child(_turn_badge)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Populate this row from one ActiveEffectCollector entry:
## {category: String, label: String, detail: String, turns: int}.
## An effect with ActiveEffectCollector.NO_DURATION turns simply shows no badge.
func update_effect(effect: Dictionary) -> void:
	var category: String = str(effect.get("category", ""))
	_category_label.text = category
	_category_label.add_theme_color_override("font_color", CATEGORY_COLORS.get(category, CATEGORY_FALLBACK_COLOR))

	_effect_label.text = str(effect.get("label", ""))

	var detail: String = str(effect.get("detail", ""))
	_detail_text.bbcode_text = detail
	_detail_text.visible = detail != ""

	TurnCounterBadge.set_value(_turn_badge, int(effect.get("turns", ActiveEffectCollector.NO_DURATION)))
