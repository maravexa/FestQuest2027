## SoundButton — the speaker button that opens the global audio mixer, shared by every bar that
## carries one: the Icons & Minions ProfileBar (between the ">_" Dev Console button and DECK) and the
## in-match top bar (CombatLogController, left of the Exit X).
##
## It is a PanelContainer rather than a Button for the same reason the SHOP / DECK / ">_" buttons are:
## it has to carry the same branded fill + border + hover treatment as its neighbours, which a themed
## Button cannot do without fighting the theme. The glyph is a drawn SoundIcon, so one component
## serves both the 48 px bar button and the 22 px in-match one.
##
## Pressing it opens AudioSettingsPopup — the SAME modal every other audio entry point uses, over the
## same global mix (see docs/systems/audio.md). This button adds no audio state of its own; it only shows
## whether the game is currently silenced and offers the mixer.
##
## The crossed-out state tracks the MASTER channel (muted, or turned all the way down), because that
## is the one that means "the game is silent". Muting only the music while the effects still play is
## not silence, and painting the icon crossed-out for it would be a lie.
class_name SoundButton
extends PanelContainer

## Emitted when the button opens its mixer popup, for a host that wants to know (e.g. to suppress its
## own Esc handling while the modal is up).
signal popup_opened(popup: AudioSettingsPopup)

## Button chrome. Set these BEFORE add_child() — they are consumed in _ready(). The defaults match
## the ProfileBar's branded buttons (black fill, 3 px border, 10 px radius, 22/8 content margins);
## make_compact() swaps them for the thin in-match top bar.
var accent: Color = Color(0.88, 0.88, 0.92)
var accent_hover: Color = Color.WHITE
var fill: Color = Color.BLACK
var border_width: int = 3
var corner_radius: int = 10
var margin_h: int = 22
var margin_v: int = 8
var glyph_size: int = 48

## Where the mixer popup is parented. Left null it goes to the scene-tree root, which is what every
## host wants: the popup anchors full-rect and must cover the whole window, and a bar button is
## almost always inside a small container that a full-rect child would be squeezed into.
var popup_host: Node = null

var _icon: SoundIcon = null
## The open popup, so a second click can't stack a second copy of the mixer.
var _popup: AudioSettingsPopup = null


## A SoundButton sized for a thin in-match top bar: no wide side margins, a smaller glyph, and the
## square-ish shape the neighbouring filter dropdown and Exit button already use.
## Inset between the square tile's edge and its glyph, on both axes — see make_square.
const MARGIN: int = 3

static func make_compact(glyph: int = 22) -> SoundButton:
	var btn := SoundButton.new()
	btn.glyph_size = glyph
	btn.margin_h = 6
	btn.margin_v = 2
	btn.border_width = 2
	btn.corner_radius = 4
	btn.fill = Color(0.16, 0.16, 0.18, 0.9)
	return btn


## A compact SoundButton forced to an exact SQUARE of `size` px. Used by the in-match top bar, where
## this button sits in a row of three that have to read as one set of equal tiles rather than three
## differently-proportioned widgets. Equal margins on both axes are what make it square: the glyph
## fills whatever is left.
static func make_square(size: int) -> SoundButton:
	var btn := make_compact(maxi(1, size - MARGIN * 2))
	btn.margin_h = MARGIN
	btn.margin_v = MARGIN
	btn.custom_minimum_size = Vector2(size, size)
	return btn


func _init() -> void:
	# Every host of this button can be sitting over a paused tree (the CyberGIRL pauses its parent
	# layer, the pause menus pause the game), and the mixer has to stay operable there.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	tree_exiting.connect(_close_owned_popup)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_close_owned_popup())
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Battle radio"
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_theme_stylebox_override("panel", _box(accent))

	_icon = SoundIcon.new()
	_icon.color = accent
	_icon.custom_minimum_size = Vector2(glyph_size, glyph_size)
	add_child(_icon)

	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	# A PanelContainer is not focusable and reads no keys on its own — this is what puts the button
	# on the keyboard/controller focus walk and gives it a visible focus ring. See PanelButtonFocus.
	PanelButtonFocus.attach(self, open_popup)
	AudioMgr.mix_changed.connect(_on_mix_changed)
	_refresh_icon()


## The button's stylebox at a given border colour, so the rest and hover states share one builder.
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
	if _icon != null:
		_icon.color = colour


func _on_gui_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		open_popup()
		accept_event()


## Opens the shared mixer popup (or brings attention to the one already open — a second press must
## not stack two copies over each other).
func open_popup() -> void:
	if is_instance_valid(_popup):
		return
	var host: Node = popup_host if popup_host != null else get_tree().root
	_popup = preload("res://shared/ui/radio_dropdown.gd").new()
	host.add_child(_popup)
	_popup.closed.connect(func() -> void: _popup = null)
	popup_opened.emit(_popup)


func _close_owned_popup() -> void:
	# Root-parented mixers must not outlive the screen that opened them.
	if is_instance_valid(_popup):
		_popup._close()
	_popup = null

## Only the master channel's state changes the glyph, so the other two rows' traffic is ignored.
func _on_mix_changed(channel: StringName) -> void:
	if channel == &"master":
		_refresh_icon()


func _refresh_icon() -> void:
	if _icon != null:
		_icon.muted = is_silenced()


## True when the game is effectively silent: master muted, or master dragged to zero (which the mixer
## treats as a mute — see AudioMgr.SILENCE_EPSILON).
func is_silenced() -> bool:
	return AudioMgr.is_muted(&"master") or AudioMgr.get_volume(&"master") <= AudioMgr.SILENCE_EPSILON
