## RarityXPBar — a reusable level + XP progress widget tinted by the subject's rarity tier.
##
## Extracted from Empire Icon's per-unit progression popup so every layer with a level/XP subject
## (EI units & ships, IconsTD towers, …) renders the same bar. The fill AND the level label are
## coloured by the level's rarity tier (Common→copper, Odd→silver, Rare→gold, Exotic→purple) via the
## shared Constants.RARITY_COLORS, so one glance reads both how full the bar is and which tier it is.
##
## A 1-based `level` maps to a rarity exactly like EILibrary.level_rarity (the rarity ladder is the
## same Common→Exotic list); the static helpers expose that mapping so callers can tint matching chrome
## (a board float, a popup border) with the identical colour without duplicating the ladder.
##
## Instantiated from code (no scene): `var bar := RarityXPBar.new(); add_child(bar); bar.set_progress(…)`.
class_name RarityXPBar
extends VBoxContainer

## The rarity tier for each 1-based level (index 0 = level 1). Mirrors EILibrary.CIV_TIERS / the
## Constants.Rarity ladder — kept here so any leveling UI shares one source of truth for the colour.
const RARITY_BY_LEVEL: Array[int] = [
	Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC,
]

var _level_label: Label = null
var _bar: ProgressBar = null
var _xp_label: Label = null

## `show_level_label` / `show_xp_label` toggle the caption rows around the bar (the bar itself always
## shows); `bar_height` sizes the fill. Defaults match the Empire Icon unit popup it was lifted from.
func _init(show_level_label: bool = true, show_xp_label: bool = true, bar_height: float = 12.0) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 2)

	if show_level_label:
		_level_label = Label.new()
		_level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_level_label.add_theme_font_size_override("font_size", UITouch.font_px(14))
		add_child(_level_label)

	_bar = ProgressBar.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.custom_minimum_size = Vector2(200, bar_height)
	_bar.show_percentage = false
	add_child(_bar)

	if show_xp_label:
		_xp_label = Label.new()
		_xp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_xp_label.add_theme_font_size_override("font_size", UITouch.font_px(12))
		_xp_label.add_theme_color_override("font_color", Color(0.78, 0.80, 0.86))
		add_child(_xp_label)

# ---------------------------------------------------------------------------
# Static rarity mapping (shared so matching chrome tints with the same colour)
# ---------------------------------------------------------------------------

## The rarity tier (Constants.Rarity) a 1-based level maps to, clamped to the valid range.
static func rarity_for_level(level: int) -> int:
	var idx: int = clampi(level - 1, 0, RARITY_BY_LEVEL.size() - 1)
	return RARITY_BY_LEVEL[idx]

## The rarity COLOUR for a 1-based level — copper / silver / gold / purple.
static func rarity_color_for_level(level: int) -> Color:
	return Constants.RARITY_COLORS.get(rarity_for_level(level), Color.WHITE)

## The rarity display name for a 1-based level ("Common" … "Exotic").
static func rarity_name_for_level(level: int) -> String:
	return RarityBadge.get_rarity_display_name(rarity_for_level(level))

# ---------------------------------------------------------------------------
# Update
# ---------------------------------------------------------------------------

## Refreshes the widget for a subject at `level` with `xp` toward `xp_to_next`. When `is_max` the bar
## fills solid and the captions read "Max level" instead of an XP count. Cheap — safe to call per frame.
func set_progress(level: int, xp: int, xp_to_next: int, is_max: bool) -> void:
	var col: Color = rarity_color_for_level(level)
	if _level_label != null:
		_level_label.add_theme_color_override("font_color", col)
		_level_label.text = "Level %d — %s" % [level, rarity_name_for_level(level)]
	_apply_fill_color(col)
	if is_max:
		_bar.min_value = 0.0
		_bar.max_value = 1.0
		_bar.value = 1.0
	else:
		_bar.min_value = 0.0
		_bar.max_value = float(maxi(xp_to_next, 1))
		_bar.value = float(xp)
	if _xp_label != null:
		_xp_label.text = "Max level" if is_max else "XP: %d / %d" % [xp, xp_to_next]

## Paints the bar's fill in the rarity colour over a dark, rarity-edged backing.
func _apply_fill_color(col: Color) -> void:
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(2)
	_bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.13, 0.16, 0.9)
	bg.set_corner_radius_all(2)
	bg.set_border_width_all(1)
	bg.border_color = col.darkened(0.4)
	_bar.add_theme_stylebox_override("background", bg)
