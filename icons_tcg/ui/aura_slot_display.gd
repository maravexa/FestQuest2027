## AuraSlotDisplay — a single active-effect row for the card preview's left-hand column.
## Mirror of GearSlotDisplay (same styleboxes, same shared duration badge) so the two flanks of the
## preview read as a matched pair.
##
## Fed one entry from ActiveEffectCollector.collect(): an aura bonus, a temporary buff, a
## permanent kill-trigger bonus, or a status effect — plus how many turns it has left.
##
## Laid out as a bulleted list item:
##
##     [3]  Bloodlust (Self)          BONUS
##          +2 DMG
##
## The duration bullet is the row's list marker; the granting ability or card is the headline; the
## relation and the classification are small trim. It reads top-down as "what is this, who gave it
## to me, how long does it last" in one line instead of four.
class_name AuraSlotDisplay
extends PanelContainer

## The effect's own NAME — the ability or card granting it ("Bloodlust") — as the row's headline.
## It used to be the small parenthetical while a generic classification ("Kill bonus") took the
## lead; the name is the part a player actually recognises, so the two swapped.
var _name_label: Label = null
## The relation, in small parentheses beside the name: "(Self)", "(Ally)", "(Enemy)".
var _kind_label: Label = null
var _category_label: Label = null
var _detail_text: RichTextLabel = null  # BBCode so stat tokens keep their palette colors
var _turn_badge: PanelContainer = null
var _row_style: StyleBoxFlat = null

## Per-category tint for the small uppercase tag at the right of the header.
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

## Dimmed tint for the "(Self)" relation beside the name — present but never competing with the
## name itself for attention.
const SOURCE_COLOR: Color = Color("#9AA4BE")

## Headline type size for the effect name, and the thick text outline that fakes a bold weight over
## the engine's regular font — the same trick AchievementButton uses for its titles.
const NAME_FONT_SIZE: int = 15
const NAME_OUTLINE_SIZE: int = 3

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

	# The row is a bulleted list item: duration marker on the LEFT, text to its right. The marker
	# used to be a centred "N / TURNS LEFT" stack UNDER the text, which cost three lines per effect
	# and put the least specific information in the most prominent place.
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)

	_turn_badge = TurnCounterBadge.build_bullet()
	row.add_child(_turn_badge)

	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 1)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(content)

	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 4)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(header)

	# Name first and largest: it is what the player recognises.
	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", NAME_FONT_SIZE)
	_name_label.add_theme_color_override("font_color", Color.WHITE)
	_name_label.add_theme_constant_override("outline_size", NAME_OUTLINE_SIZE)
	_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_name_label)

	# Relation, small, immediately beside the name. Expands so the category tag is pushed to the
	# row's right edge.
	_kind_label = Label.new()
	_kind_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kind_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_kind_label.add_theme_font_size_override("font_size", 10)
	_kind_label.add_theme_color_override("font_color", SOURCE_COLOR)
	_kind_label.clip_text = true
	_kind_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_kind_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_kind_label)

	# Classification tag, right-aligned so it labels the row without leading it.
	_category_label = Label.new()
	_category_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_category_label.add_theme_font_size_override("font_size", 10)
	_category_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_category_label)

	_detail_text = RichTextLabel.new()
	_detail_text.bbcode_enabled = true
	_detail_text.scroll_active = false
	_detail_text.fit_content = true
	_detail_text.add_theme_font_size_override("normal_font_size", 10)
	_detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_text.visible = false
	content.add_child(_detail_text)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Populate this row from one ActiveEffectCollector entry:
## {category: String, label: String, detail: String, turns: int, source: String, source_kind: String}.
## An effect with ActiveEffectCollector.NO_DURATION turns shows the infinity glyph on its bullet.
func update_effect(effect: Dictionary) -> void:
	var category: String = str(effect.get("category", ""))
	_category_label.text = category
	_category_label.add_theme_color_override("font_color", CATEGORY_COLORS.get(category, CATEGORY_FALLBACK_COLOR))

	# The headline is the granting ability or card. `label` is the fallback for the entries that
	# record no source (and is usually the same string anyway — the collector's _label_or already
	# prefers the source name), so a row is never left with a blank headline.
	var source: String = str(effect.get("source", ""))
	_name_label.text = source if source != "" else str(effect.get("label", ""))
	_kind_label.text = EffectSource.format_kind(str(effect.get("source_kind", "")))

	var detail: String = str(effect.get("detail", ""))
	_detail_text.bbcode_text = detail
	_detail_text.visible = detail != ""

	TurnCounterBadge.set_bullet_value(
		_turn_badge, int(effect.get("turns", ActiveEffectCollector.NO_DURATION)))
