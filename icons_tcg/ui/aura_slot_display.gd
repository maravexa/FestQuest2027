## AuraSlotDisplay — a single active-effect row for the card preview's left-hand column.
## Mirror of GearSlotDisplay (same styleboxes, same shared duration badge) so the two flanks of the
## preview read as a matched pair.
##
## Fed one entry from ActiveEffectCollector.collect(): an aura bonus, a temporary buff, a
## permanent kill-trigger bonus, or a status effect — plus how many turns it has left.
##
## Laid out as a bulleted list item:
##
##     [3]  (Self)  Bloodlust                 BONUS
##     +2 DMG
##
## The duration bullet is the row's list marker; the relation is a compact tag; the granting
## ability or card is the headline beside it (wrapping, never ellipsized); the classification is
## right-aligned trim. Relation leads because it is fixed-width — the names then line up into a
## column rather than starting at a different x on every row. The detail line below is NOT indented
## under the header: it starts at the row's left edge and uses the panel's full width.
class_name AuraSlotDisplay
extends PanelContainer

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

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
	"TYPE":    Color("#B58BD8"),
	"ABILITY": Color("#D8D8E8"),
	"DEFENSE": Color("#7FC4D8"),
	"STAT":    Color("#C8B06A"),
	"AURA":    Color("#88CC88"),
	"BUFF":    Color("#88AAEE"),
	"BONUS":   Color("#DDBB66"),
	"PIPS":    Color("#E0864C"),
	"STATUS":  Color("#DD7777"),
}
const CATEGORY_FALLBACK_COLOR: Color = UITextStandard.COLOR_MUTED

## Dimmed tint for the "(Self)" relation beside the name — present but never competing with the
## name itself for attention.
const SOURCE_COLOR: Color = Color("#9AA4BE")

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

	# The row is two stacked bands: a HEADER (duration marker, relation, name, category) and the
	# detail line under it. The detail used to be indented inside a column that started to the right
	# of the marker, which cost it ~30px of every line and made long effect text wrap two or three
	# times in a panel that had the room. It now starts at the row's left edge and runs the full
	# width, with only the header keeping the marker's gutter.
	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 1)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)

	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 4)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(header)

	_turn_badge = TurnCounterBadge.build_bullet()
	header.add_child(_turn_badge)

	# Relation FIRST, as a compact left-hand tag: "(Gear)", "(Special)", "(Self)". It is the same
	# width every row, so the names beside it line up into a readable column instead of starting at
	# a different x on every line.
	_kind_label = Label.new()
	# Top-aligned like the bullet, so both tags stay level with the FIRST line of a name that wraps
	# rather than drifting to the vertical centre of a two-line row.
	_kind_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_kind_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_kind_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_kind_label, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "color": SOURCE_COLOR})
	header.add_child(_kind_label)

	# The effect's own name to the RIGHT of that tag, given the row's spare width and allowed to WRAP
	# rather than ellipsize: a card title is the part the player is trying to read, and trimming
	# "Enchanted Earth Corset" to "Enchanted Earth C…" hides exactly the word that identifies it.
	# BODY role with the standard fake-bold outline — the same headline treatment as the gear
	# column's names, and responsive to viewport size (the old fixed 15px stayed tiny while the
	# card beside it scaled up).
	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(_name_label, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT, "outlined": true})
	# WORD_SMART, not WORD: it breaks between words first and falls back to breaking INSIDE a word
	# that is too long for the column on its own, so no single long title can push the category tag
	# off the right edge of a narrow row.
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_name_label)

	# Classification tag, right-aligned so it labels the row without leading it.
	_category_label = Label.new()
	_category_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_category_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_category_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_category_label, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "keep_color": true})
	header.add_child(_category_label)

	_detail_text = RichTextLabel.new()
	_detail_text.bbcode_enabled = true
	_detail_text.scroll_active = false
	_detail_text.fit_content = true
	_detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_text.visible = false
	UITextStandard.attach(_detail_text, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "keep_color": true})
	content.add_child(_detail_text)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Pins the wrapping detail line to the width this row will actually get, BEFORE any text is put
## in it. A fit_content RichTextLabel reports the height its text needs at its CURRENT width, so a
## label still sitting at zero width measures every line as one character and demands a runaway
## height — which propagated all the way up to the preview panel. Assigning `size` as well as the
## minimum is what forces the immediate re-shape: the minimum alone only takes effect at the next
## layout pass, one frame too late for the panel that is being measured right now.
func set_content_width(px: float) -> void:
	if _detail_text == null or px <= 0.0:
		return
	_detail_text.custom_minimum_size.x = px
	_detail_text.size.x = px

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
