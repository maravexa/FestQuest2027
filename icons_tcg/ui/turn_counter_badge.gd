## TurnCounterBadge — a small centered "N TURNS LEFT" badge for the card preview panels.
## Shared by GearSlotDisplay (the potion slot's remaining duration) and AuraSlotDisplay (a
## temporary buff's remaining duration) so the two flanks of the preview can never drift apart.
##
## Pure builder: no instances of this class are ever created. build() returns a CenterContainer
## that owns the badge; set_value() updates and shows/hides it. Every node is MOUSE_FILTER_IGNORE
## so the badge honours the preview's "never blocks board interaction" invariant.
class_name TurnCounterBadge
extends RefCounted

## Light grey plate matching the card-face badges in CardDetailCreaturePanel.
const PLATE_COLOR: Color = Color(0.82, 0.82, 0.82, 0.9)
## Dark ink on the light plate.
const NUMBER_COLOR: Color = Color(0.12, 0.12, 0.16, 1.0)
const CAPTION_COLOR: Color = Color("#888888")
const NUMBER_FONT_SIZE: int = 18
const CAPTION_FONT_SIZE: int = 9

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

	var caption_label: Label = Label.new()
	caption_label.text = caption
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.add_theme_font_size_override("font_size", CAPTION_FONT_SIZE)
	caption_label.add_theme_color_override("font_color", CAPTION_COLOR)
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(caption_label)

	center.set_meta(&"number_label", number)
	return center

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
