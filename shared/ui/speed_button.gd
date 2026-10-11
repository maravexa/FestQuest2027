## SpeedButton — the animation-speed cycler on the in-match top bar, sitting beside the SoundButton
## and built to match it (same PanelContainer chrome, same compact form, same "one press, no menu"
## contract).
##
## It is a CYCLER, not a popup: pacing is a thing you change mid-match because the current pace is
## wrong right now, so burying it behind a modal — where it lived, in Settings → Video → Animation
## Speed — costs more attention than the setting is worth. One press steps to the next speed and the
## glyph says which one you landed on.
##
## It adds NO state of its own. The value lives in MiniGameSettings (per-game, persisted to user://)
## and this button is one more writer of it; the Settings popup's own row and this button stay in
## lockstep because both read and write the same key and both repaint on `video_changed`.
##
## The order it cycles is SLOWEST → FASTEST → wrap, which is why it does not simply increment the
## stored index: MiniGameSettings lists the options fastest-first (Instant / Fast / Slow), and a
## button whose glyph gains chevrons as you press it has to walk that list backwards.
class_name SpeedButton
extends PanelContainer

## Emitted after a press has changed the setting, carrying the new option index.
signal speed_changed(index: int)

## The per-game video setting this button drives. Defaults to the Icons & Minions pacing knob; the
## constructor takes an override so another mini-game can adopt the button without a subclass.
var game: StringName = &"tcg"
var key: StringName = &"animation_speed"
var descending_cycle := true
var glyphs: Dictionary = GLYPHS
var display_names: Array[String] = []

## Chrome — set BEFORE add_child(), consumed in _ready(). Defaults mirror SoundButton.make_compact()
## so the two buttons read as a pair on the top bar.
var accent: Color = Color(0.88, 0.88, 0.92)
var accent_hover: Color = Color.WHITE
var fill: Color = Color(0.16, 0.16, 0.18, 0.9)
var border_width: int = 2
var corner_radius: int = 4
var margin_h: int = 6
var margin_v: int = 2
var glyph_size: int = 22

## Glyph and tooltip per option INDEX as MiniGameSettings stores it (0 = Instant, 1 = Fast,
## 2 = Slow). Keyed by index rather than by label so a renamed option does not silently fall back to
## a blank button; a NEW option would show its own name with a single chevron until it is added here.
const GLYPHS: Dictionary = {
	0: ">>>",
	1: ">>",
	2: ">",
}

## When > 0 the button renders as a square tile of this many px — see make_square.
var square_size: int = 0
## Inset between a square tile's edge and its glyph, on both axes. Matches SoundButton.MARGIN.
const SQUARE_MARGIN: int = 3
## Never shrink the fitted glyph below this, however narrow the tile: past it the chevrons stop
## being readable and the button would be worse than a wider one.
const MIN_SQUARE_FONT: int = 9

var _label: Label = null

## A SpeedButton sized for the thin in-match top bar, matching SoundButton.make_compact().
static func make_compact(p_game: StringName = &"tcg", p_key: StringName = &"animation_speed", glyph: int = 22) -> SpeedButton:
	var btn := SpeedButton.new()
	btn.game = p_game
	btn.key = p_key
	btn.glyph_size = glyph
	return btn


## A SpeedButton forced to an exact SQUARE of `size` px, to sit in the top bar's row of equal tiles
## beside SoundButton.make_square().
##
## The compact form reserves 2.2x the glyph width so the bar does not reflow as the state cycles
## through ">", ">>", ">>>". A square has no such spare width, so square mode instead SHRINKS the
## font until the widest glyph fits the tile — measured against the real theme font in _ready()
## rather than estimated, so it fits whatever font the active UI theme supplies.
static func make_square(p_game: StringName, p_key: StringName, size: int) -> SpeedButton:
	var btn := make_compact(p_game, p_key, size)
	btn.margin_h = SQUARE_MARGIN
	btn.margin_v = SQUARE_MARGIN
	btn.square_size = size
	btn.custom_minimum_size = Vector2(size, size)
	return btn


func _init() -> void:
	# The top bar can be sitting over a paused tree (the CyberGIRL pauses its parent layer), and the
	# pacing control has to stay operable there — same reason SoundButton always processes.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_theme_stylebox_override("panel", _box(accent))

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", accent)
	if square_size > 0:
		var inner: int = maxi(1, square_size - SQUARE_MARGIN * 2)
		var fitted: int = _fit_font_size(inner)
		_label.add_theme_font_size_override("font_size", fitted)
		_label.custom_minimum_size = Vector2(inner, inner)
	else:
		_label.add_theme_font_size_override("font_size", glyph_size)
		# Wide enough for the three-chevron state so the bar does not reflow as the player cycles.
		_label.custom_minimum_size = Vector2(glyph_size * 2.2, glyph_size)
	add_child(_label)

	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	# A PanelContainer is not focusable and reads no keys on its own — this is what puts the button
	# on the keyboard/controller focus walk and gives it a visible focus ring. See PanelButtonFocus.
	PanelButtonFocus.attach(self, cycle)
	MiniGameSettings.video_changed.connect(_on_video_changed)
	_refresh()


func _box(border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(corner_radius)
	style.content_margin_left = margin_h
	style.content_margin_right = margin_h
	style.content_margin_top = margin_v
	style.content_margin_bottom = margin_v
	return style


func _on_hover(hovering: bool) -> void:
	var colour: Color = accent_hover if hovering else accent
	add_theme_stylebox_override("panel", _box(colour))
	if _label != null:
		_label.add_theme_color_override("font_color", colour)


func _on_gui_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		cycle()
		accept_event()


## Steps to the next speed, slowest → fastest → wrap. See the class comment for why this walks the
## option list backwards.
func cycle() -> void:
	var count: int = _option_count()
	if count <= 0:
		return
	var direction := -1 if descending_cycle else 1
	var next: int = posmod(MiniGameSettings.video_index(game, key) + direction, count)
	MiniGameSettings.set_video(game, key, next)
	speed_changed.emit(next)


## Repaints when the value changes anywhere — this button, the Settings popup's own row, or a reset.
func _on_video_changed(p_game: StringName, p_key: StringName) -> void:
	# A reset emits an empty key to mean "every value in this game changed".
	if p_game == game and (p_key == key or p_key == &""):
		_refresh()


func _refresh() -> void:
	if _label == null:
		return
	var idx: int = MiniGameSettings.video_index(game, key)
	_label.text = str(glyphs.get(idx, ">"))
	var display := display_names[idx] if idx >= 0 and idx < display_names.size() \
		else MiniGameSettings.video_display(game, key)
	tooltip_text = "Animation speed: %s (click to change)" % display


## How many options the setting actually declares. Read from MiniGameSettings rather than from
## GLYPHS: the spec is the authority on the value range, and cycling past it would be clamped back
## by set_video into a state the button could never leave.
func _option_count() -> int:
	for spec: Dictionary in MiniGameSettings.video_specs_for(game):
		if StringName(str(spec.get("key", ""))) == key:
			return (spec.get("options", []) as Array).size()
	return 0



## The largest font size at which the WIDEST glyph still fits `inner` px, measured against the
## label's own theme font. Walks down from glyph_size and floors at MIN_SQUARE_FONT.
func _fit_font_size(inner: int) -> int:
	var widest: String = ""
	for value: Variant in GLYPHS.values():
		if str(value).length() > widest.length():
			widest = str(value)
	var font: Font = _label.get_theme_font(&"font")
	if font == null or widest == "":
		return maxi(MIN_SQUARE_FONT, inner / 2)
	var size: int = glyph_size
	while size > MIN_SQUARE_FONT:
		if font.get_string_size(widest, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= float(inner):
			break
		size -= 1
	return size
