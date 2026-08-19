## HoverInfoCard — the shared "what am I pointing at" popup: an optional portrait beside a title
## and sub-line, over a body of plain or BBCode rows.
##
## The 2026 text audit found this shape rebuilt per site, and the sites knew it — `ei_research_popup.gd`
## carries a comment describing itself as mirroring "TDPreviewController / EIHud build-details".
## What actually differed was only the portrait size and the body's wrap width.
##
## SCOPE, deliberately: this replaces the Empire Icon hover popup and the Empire Icon HUD's
## build-details card. `TDPreviewPopup` keeps its own body — its tower view is a two-column ATTACK /
## DEFENSE stance comparison with per-frame live fields, which is a genuinely different widget
## rather than this one wearing a hat. Its simpler creep view could adopt this later; forcing the
## stance columns through a generic card would trade real duplication for a worse abstraction.
##
## Text sizing/colour comes from UITextStandard roles, so every adopter inherits the legibility
## floors (docs/TEXT_LEGIBILITY_AUDIT.md) rather than restating them.
##
## Usage:
##     var card := HoverInfoCard.new()
##     parent.add_child(card)
##     card.set_header("Barracks", "Trains melee infantry", tex, faction_color)
##     card.add_line("Garrison: 4")
##     card.add_rich_line(cost_markup)
class_name HoverInfoCard
extends PanelContainer

## Default wrap width for the sub-line and body rows. Both EI sites had settled on ~230-280 px.
const DEFAULT_BODY_WIDTH: int = 260
const DEFAULT_PORTRAIT_PX: int = 44
## Header tint — the warm gold both EI popups used for the name.
const TITLE_COLOR: Color = Color("#FFF2B3")

var _header: HBoxContainer = null
var _portrait_rect: TextureRect = null
var _title_label: Label = null
var _subtitle_label: Label = null
var _body: VBoxContainer = null
var _body_width: int = DEFAULT_BODY_WIDTH
## Single reusable row for hosts that refresh one block of text every tick (see set_body_text).
var _body_text_label: Label = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_popup_panel(self)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)

	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 8)
	_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_header)

	# Built once and reused. Hover cards refresh continuously while the pointer sits on something,
	# so set_header() must be an assignment, never a rebuild.
	_portrait_rect = TextureRect.new()
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_rect.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_rect.visible = false
	_header.add_child(_portrait_rect)

	var titlecol: VBoxContainer = VBoxContainer.new()
	titlecol.add_theme_constant_override("separation", 0)
	titlecol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	titlecol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_child(titlecol)

	_title_label = Label.new()
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_title_label, UITextStandard.Role.HEADER, {"color": TITLE_COLOR})
	titlecol.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.visible = false
	UITextStandard.attach(_subtitle_label, UITextStandard.Role.CAPTION)
	titlecol.add_child(_subtitle_label)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 2)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_body)


## Sets the wrap width used by the sub-line and every body row added afterwards.
func set_body_width(px: int) -> void:
	_body_width = maxi(px, 80)
	_subtitle_label.custom_minimum_size = Vector2(_body_width, 0)


## Header content. `portrait` may be null (the slot then takes no space); `subtitle` may be "".
func set_header(title: String, subtitle: String = "", portrait: Texture2D = null,
		portrait_tint: Color = Color.WHITE, portrait_px: int = DEFAULT_PORTRAIT_PX) -> void:
	_title_label.text = title
	_subtitle_label.text = subtitle
	_subtitle_label.visible = subtitle != ""
	_subtitle_label.custom_minimum_size = Vector2(_body_width, 0)

	_portrait_rect.visible = portrait != null
	_portrait_rect.texture = portrait
	_portrait_rect.modulate = portrait_tint
	_portrait_rect.custom_minimum_size = (
		Vector2(portrait_px, portrait_px) if portrait != null else Vector2.ZERO)


## Drops every body row (the header is left alone).
func clear_body() -> void:
	for child: Node in _body.get_children():
		_body.remove_child(child)
		child.queue_free()


## A plain body row.
func add_line(text: String, color: Color = UITextStandard.COLOR_PRIMARY) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(_body_width, 0)
	UITextStandard.attach(lbl, UITextStandard.Role.BODY, {"color": color})
	_body.add_child(lbl)
	return lbl


## A BBCode body row — for text that tints parts of itself (per-resource costs, stat colours).
func add_rich_line(bbcode: String) -> RichTextLabel:
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = false
	rtl.fit_content = true
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.custom_minimum_size = Vector2(_body_width, 0)
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rtl.text = bbcode
	UITextStandard.attach(rtl, UITextStandard.Role.BODY, {"keep_color": true})
	_body.add_child(rtl)
	return rtl


## Recolours the card's frame — Empire Icon tints it by the hovered entity's rarity tier.
func set_border_color(color: Color) -> void:
	MenuStyle.apply_popup_panel(self, color)


## Sets the body to one block of text, reusing a single Label.
##
## This is the per-frame path: a hover card refreshes while the pointer rests on something, and
## tearing down and rebuilding rows every tick would churn nodes for no reason. Hosts that build a
## body once (a details card opened on click) should use clear_body() + add_line()/add_rich_line()
## instead. Mixing the two on one card is not supported — set_body_text owns the body.
func set_body_text(text: String, color: Color = UITextStandard.COLOR_PRIMARY) -> void:
	if _body_text_label == null:
		clear_body()
		_body_text_label = add_line("", color)
	_body_text_label.text = text
