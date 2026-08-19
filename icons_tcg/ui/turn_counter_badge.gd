## TurnCounterBadge — the shared duration badge for the card preview panels, in two shapes:
##
##   build() / set_value()               a centred "N TURNS LEFT" plate. GearSlotDisplay's potion
##                                       slot. Hidden entirely when there is nothing to count.
##   build_bullet() / set_bullet_value() a square bullet carrying the number alone, sized to sit at
##                                       the LEFT of a text row like an unordered-list marker.
##                                       AuraSlotDisplay's active-effect rows.
##
## Both wear the same plate and ink, so the two flanks of the preview can never drift apart.
##
## Pure builder: no instances of this class are ever created. Every node is MOUSE_FILTER_IGNORE so
## the badges honour the preview's "never blocks board interaction" invariant.
class_name TurnCounterBadge
extends RefCounted

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

## Light grey plate matching the card-face badges in CardDetailCreaturePanel.
const PLATE_COLOR: Color = Color(0.82, 0.82, 0.82, 0.9)
## Dark ink on the light plate.
const NUMBER_COLOR: Color = Color(0.12, 0.12, 0.16, 1.0)
const NUMBER_FONT_SIZE: int = 18

## Bullet geometry + type size. Square, so a 1-digit and a 2-digit count occupy the same marker
## column and the text beside them stays aligned down the list.
const BULLET_SIZE: float = 22.0
const BULLET_FONT_SIZE: int = 13

## Shown on a bullet in place of a number when the effect has no duration. An effect that never
## expires is information — "this one is permanent" — not an absence of information, which is why
## the bullet renders this rather than hiding the way the centred badge does.
const INFINITE_GLYPH: String = "∞"

## Builds a hidden badge. Add the returned CenterContainer to a VBox, keep the reference, and
## drive it with set_value(). The number Label is stashed in the container's metadata so
## set_value() can find it without depending on child indices.
static func build(caption: String = "TURNS LEFT") -> CenterContainer:
	var center: CenterContainer = CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.visible = false

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(column)

	var plate: PanelContainer = PanelContainer.new()
	plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_style: StyleBoxFlat = StyleBoxFlat.new()
	plate_style.bg_color = PLATE_COLOR
	plate_style.set_corner_radius_all(3)
	plate_style.set_content_margin_all(2)
	plate_style.content_margin_left = 8
	plate_style.content_margin_right = 8
	plate.add_theme_stylebox_override("panel", plate_style)
	column.add_child(plate)

	var number: Label = Label.new()
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.add_theme_font_size_override("font_size", NUMBER_FONT_SIZE)
	number.add_theme_color_override("font_color", NUMBER_COLOR)
	number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(number)

	# SECTION micro-header on the dark column background (the old 9px #888888 was both below the
	# size floor and below the contrast floor).
	var caption_label: Label = Label.new()
	caption_label.text = caption
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(caption_label, UITextStandard.Role.SECTION, {"context": TEXT_CONTEXT})
	column.add_child(caption_label)

	center.set_meta(&"number_label", number)
	return center

## Builds a bullet badge: a fixed-size square plate holding the turn count (or the infinity glyph),
## meant to be the FIRST child of a row's HBox so it reads as that row's list marker. Always
## visible — drive it with set_bullet_value().
static func build_bullet() -> PanelContainer:
	var plate: PanelContainer = PanelContainer.new()
	plate.custom_minimum_size = Vector2(BULLET_SIZE, BULLET_SIZE)
	# Pinned to the TOP of the row rather than centred on it, so the marker lines up with the first
	# line of text however many lines the effect's detail runs to.
	plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_style: StyleBoxFlat = StyleBoxFlat.new()
	plate_style.bg_color = PLATE_COLOR
	plate_style.set_corner_radius_all(3)
	plate_style.set_content_margin_all(0)
	plate.add_theme_stylebox_override("panel", plate_style)

	var number: Label = Label.new()
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.add_theme_font_size_override("font_size", BULLET_FONT_SIZE)
	number.add_theme_color_override("font_color", NUMBER_COLOR)
	number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(number)

	plate.set_meta(&"number_label", number)
	return plate

## Sets a bullet built by build_bullet(). `turns` of 0 or less means "no duration" and renders as
## INFINITE_GLYPH — unlike set_value(), which hides the centred badge in that case.
static func set_bullet_value(badge: PanelContainer, turns: int) -> void:
	if badge == null:
		return
	var number: Label = badge.get_meta(&"number_label") as Label
	if number != null:
		number.text = str(turns) if turns > 0 else INFINITE_GLYPH

## Sets the badge to `turns` and shows it. A value of 0 or less hides the badge entirely —
## callers use that for "no potion equipped" and for effects with no duration.
static func set_value(badge: CenterContainer, turns: int) -> void:
	if badge == null:
		return
	if turns <= 0:
		badge.visible = false
		return
	var number: Label = badge.get_meta(&"number_label") as Label
	if number != null:
		number.text = str(turns)
	badge.visible = true
