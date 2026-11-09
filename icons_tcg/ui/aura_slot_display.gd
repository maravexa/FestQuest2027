## AuraSlotDisplay — a single active-effect row for the card preview's left-hand column.
## Mirror of GearSlotDisplay (same styleboxes, same shared duration badge) so the two flanks of the
## preview read as a matched pair.
##
## Fed one entry from ActiveEffectCollector.collect(): an aura bonus, a temporary buff, a
## permanent kill-trigger bonus, or a status effect — plus how many turns it has left.
##
## Laid out as a bulleted list item:
##
##     [3]  Bloodlust (Self)                  BONUS
##     +2 DMG
##
## The duration bullet is the row's list marker; the granting ability or card is the headline; the
## relation follows it as a dimmed qualifier; the classification is right-aligned trim. The name
## leads because it is the part a player recognises — the relation only makes sense once you know
## what it is qualifying. The detail line below is NOT indented under the header: it starts at the
## row's left edge and uses the panel's full width, with its stat modifiers coloured from the shared
## palette and set at double size (see STAT_EMPHASIS and CardTextMarkup).
class_name AuraSlotDisplay
extends PanelContainer

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

## The effect's own NAME — the ability or card granting it ("Bloodlust") — as the row's headline.
## It used to be the small parenthetical while a generic classification ("Kill bonus") took the
## lead; the name is the part a player actually recognises, so the two swapped.
var compact_inspection := false
var _compact_row: BoxContainer
var _compact_prose := false
var key_column_width := 0.0
var value_column_width := 0.0
var _compact_value: RichTextLabel
var _compact_width := 180.0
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

## How much larger a coloured stat modifier renders than the surrounding detail text. The numbers
## are what a player is scanning this column FOR — "does this creature hit harder or block more, and
## by how much" — so they are pulled out of the prose rather than set in it.
const STAT_EMPHASIS: int = 2

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _build_ui() -> void:
	if compact_inspection:
		_build_compact_ui()
		return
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

	# Wrapping title and optional relation share the header beside the duration.
	var title_flow: VBoxContainer = VBoxContainer.new()
	title_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_flow.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	title_flow.add_theme_constant_override("separation", 0)
	title_flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title_flow)

	# The effect's own name leads: a card title is the part the player is trying to read. BODY role
	# with the standard fake-bold outline — the same headline treatment as the gear column's names,
	# and responsive to viewport size (the old fixed 15px stayed tiny while the card beside it
	# scaled up).
	_name_label = Label.new()
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	UITextStandard.attach(_name_label, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT, "outlined": true})
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_flow.add_child(_name_label)

	# Relation AFTER the name, as a compact dimmed qualifier: "(Gear)", "(Special)", "(Self)".
	_kind_label = Label.new()
	# Top-aligned like the bullet, so the tag stays level with the title rather than drifting to the
	# vertical centre of a two-line row.
	_kind_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_kind_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_kind_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_kind_label, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "color": SOURCE_COLOR})
	title_flow.add_child(_kind_label)

	# Classification sits below the header so long names retain their width.
	_category_label = Label.new()
	_category_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_category_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_category_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_category_label, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "keep_color": true})
	content.add_child(_category_label)

	_detail_text = RichTextLabel.new()
	_detail_text.bbcode_enabled = true
	_detail_text.scroll_active = false
	_detail_text.fit_content = true
	_detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_text.visible = false
	UITextStandard.attach(_detail_text, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "keep_color": true})
	content.add_child(_detail_text)

func _build_compact_ui() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08,0.09,0.14,0.7)
	style.set_content_margin_all(3)
	add_theme_stylebox_override("panel",style)
	var row := BoxContainer.new()
	_compact_row = row
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation",6)
	add_child(row)
	_name_label = Label.new()
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_name_label,UITextStandard.Role.CAPTION,{"context":TEXT_CONTEXT})
	row.add_child(_name_label)
	_compact_value = RichTextLabel.new()
	_compact_value.bbcode_enabled = true; _compact_value.fit_content = true; _compact_value.scroll_active = false
	_compact_value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_compact_value,UITextStandard.Role.CAPTION,{"context":TEXT_CONTEXT,"keep_color":true})
	row.add_child(_compact_value)
	_detail_text = _compact_value

func natural_key_width() -> float:
	if not compact_inspection or _name_label==null:return 0.0
	return ceilf(_name_label.get_theme_font("font").get_string_size(_name_label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,_name_label.get_theme_font_size("font_size")).x)+2

func natural_value_width() -> float:
	if _compact_value==null:return 0.0
	return ceilf(_compact_value.get_theme_font("normal_font").get_string_size(_compact_value.get_parsed_text(),HORIZONTAL_ALIGNMENT_LEFT,-1,_compact_value.get_theme_font_size("normal_font_size")).x)+2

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
	if compact_inspection and _compact_value != null:
		_compact_width = maxf(48.0,px-6.0)
		var key_font := _name_label.get_theme_font("font")
		var value_font := _compact_value.get_theme_font("normal_font")
		var key_needed := key_font.get_string_size(_name_label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,_name_label.get_theme_font_size("font_size")).x
		var value_needed := value_font.get_string_size(_compact_value.get_parsed_text(),HORIZONTAL_ALIGNMENT_LEFT,-1,_compact_value.get_theme_font_size("normal_font_size")).x
		var key_width := minf(key_column_width if key_column_width>0 else key_needed,maxf(24,_compact_width-6-minf(value_column_width,_compact_width*.5)))
		_compact_row.vertical = false
		_name_label.custom_minimum_size.x = key_width
		_name_label.size.x = key_width
		_compact_value.custom_minimum_size.x = maxf(12,_compact_width-key_width-6.0)
		_compact_value.size.x = _compact_value.custom_minimum_size.x
		return
	if _detail_text == null or px <= 0.0:
		return
	_name_label.custom_minimum_size.x = 0
	_detail_text.custom_minimum_size.x = px
	_detail_text.size.x = px

## Populate this row from one ActiveEffectCollector entry:
## {category: String, label: String, detail: String, turns: int, source: String, source_kind: String}.
## An effect with ActiveEffectCollector.NO_DURATION turns shows the infinity glyph on its bullet.
func update_effect(effect: Dictionary) -> void:
	if compact_inspection:
		var category := str(effect.get("category",""))
		var label := str(effect.get("source",effect.get("label","")))
		if label.is_empty(): label = str(effect.get("label",""))
		_name_label.text = str(effect.get("compact_label",label))
		var value := str(effect.get("value",effect.get("detail","")))
		_compact_prose = not effect.has("value") and category in ["TYPE","ABILITY","AURA","BUFF","BONUS"]
		if not effect.has("value") and category == "STAT":
			value = value.replace("Current ","").replace("maximum ","max ").replace("printed ","print ")
		var turns := int(effect.get("turns",-1))
		if value.is_empty(): value = str(turns) if turns >= 0 else "On"
		_compact_value.text = CardTextMarkup.colorize(value)
		set_content_width(_compact_width+6.0)
		return
	var category: String = str(effect.get("category", ""))
	_category_label.text = category
	_category_label.add_theme_color_override("font_color", CATEGORY_COLORS.get(category, CATEGORY_FALLBACK_COLOR))

	# The headline is the granting ability or card. `label` is the fallback for the entries that
	# record no source (and is usually the same string anyway — the collector's _label_or already
	# prefers the source name), so a row is never left with a blank headline.
	var source: String = str(effect.get("source", ""))
	_name_label.text = source if source != "" else str(effect.get("label", ""))
	_kind_label.text = EffectSource.format_kind(str(effect.get("source_kind", "")))
	_kind_label.visible = not _kind_label.text.is_empty()

	# Every stat token in the detail is painted from the shared palette and rendered at DOUBLE the
	# caption size, so "+2 SHD" reads as the badge it is rather than as another word in the
	# sentence. CardTextMarkup also colours the element names and gives them their contrasting
	# border, and it leaves anything the collector already coloured alone (while still enlarging it
	# if that colour was a stat colour). Done here, at paint time, rather than in the collector: the
	# font size is a property of this widget, and the collector has no business knowing it.
	var detail: String = str(effect.get("detail", ""))
	_detail_text.text = CardTextMarkup.colorize(detail, {
		"stat_font_px": UITextStandard.size_for(UITextStandard.Role.CAPTION, _detail_text) * STAT_EMPHASIS,
	})
	_detail_text.visible = detail != ""

	TurnCounterBadge.set_bullet_value(
		_turn_badge, int(effect.get("turns", ActiveEffectCollector.NO_DURATION)))
