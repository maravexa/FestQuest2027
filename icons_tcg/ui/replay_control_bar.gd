## ReplayControlBar — the replay playback controls, shaped as a hand of cards.
##
## A replay watcher holds no cards, so this takes the player-hand slot instead (mounted through
## `CardBattleController.mount_hand_panel`) and turns each "card" into a playback control. That is
## the same trick `AdminControlBar` plays for the tournament leader, and it is here for a concrete
## reason: the controls used to float over the board as a fixed bar, permanently covering the match
## they were controlling. In the hand slot they inherit the hand panel's slide, so the same press
## that tucks a hand away tucks the controls away — and the board underneath is finally watchable.
##
## Two layouts, mirroring HandAreaController:
##   EXPANDED  — [▼ HIDE][ ↻ · ▶/II · ×N , centred ][progress readout]
##   COLLAPSED — a slim bar: "▲ REPLAY" + the progress readout on the left, play/pause on the right.
##
## The collapsed bar deliberately keeps play/pause and the progress line. Hiding the controls to
## watch the board must not cost the ability to pause what you are watching, which is precisely
## when you most want to.
##
## Pure UI: it emits intent and owns no playback state. ReplayPlaybackScreen wires it.
class_name ReplayControlBar
extends PanelContainer

signal restart_pressed
signal play_toggled
signal speed_pressed
## The bar wants the hand panel opened / shut. The host controller runs the actual slide, exactly
## as it does for HandAreaController's own controls.
signal expand_requested
signal collapse_requested

## Card footprint, matching AdminControlBar so a repurposed hand slot reads the same in both places.
const CARD_W: float = 104.0
const CARD_H: float = 146.0
const CARD_BG: Color = Color("#2A2A3E")
const CARD_BORDER: Color = Color("#444466")
const CARD_BORDER_HOVER: Color = Color("#7A7AA8")
## The play/pause card is the primary control and wears the accent the END box wears in the hand.
const ACCENT: Color = Color("#5CE65C")

enum Mode { EXPANDED, COLLAPSED }

var _mode: int = Mode.EXPANDED
var _playing: bool = false
var _progress_text: String = ""
var _speed_text: String = "×1"

# EXPANDED subtree.
var _expanded_root: HBoxContainer = null
var _play_label: Label = null
var _speed_label: Label = null
var _progress_label: Label = null

# COLLAPSED subtree.
var _collapsed_root: HBoxContainer = null
var _bar_progress_label: Label = null
var _bar_play_button: Button = null


## The collapsed bar is the same height the hand's is, so the board reserves one footprint either
## way and nothing shifts when the two swap.
static func collapsed_height() -> float:
	return HandAreaController.collapsed_height()


func _ready() -> void:
	_build_ui()


func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Transparent: the hand panel this is mounted into already draws the visible plate.
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	# Both layouts live in the tree at once; only one is visible, so a mode swap is instant and the
	# bar is already painted while the panel is still travelling to its new height.
	var stack: Control = Control.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.clip_contents = false
	add_child(stack)

	_build_expanded(stack)
	_build_collapsed(stack)
	_apply_mode()


# ---------------------------------------------------------------------------
# EXPANDED
# ---------------------------------------------------------------------------

func _build_expanded(parent: Control) -> void:
	_expanded_root = HBoxContainer.new()
	_expanded_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_expanded_root.add_theme_constant_override("separation", int(HandAreaController.ROOT_SEPARATION))
	parent.add_child(_expanded_root)

	# Left flank: HIDE, in the slot the hand's SP box occupies.
	_expanded_root.add_child(_build_side_box(_make_flat_button(
		"▼\nHIDE", "Hide the controls and watch the board", 16,
		func() -> void: collapse_requested.emit()), CARD_BORDER))

	var cards: HBoxContainer = HBoxContainer.new()
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	cards.add_theme_constant_override("separation", int(HandAreaController.CARD_SEPARATION))
	_expanded_root.add_child(cards)

	cards.add_child(_make_control_card("↻", "RESTART", CARD_BORDER, restart_pressed))
	var play_card: Control = _make_control_card("▶", "PLAY", ACCENT, play_toggled)
	_play_label = play_card.get_meta("caption_label") as Label
	cards.add_child(play_card)
	var speed_card: Control = _make_control_card("×1", "SPEED", CARD_BORDER, speed_pressed)
	_speed_label = speed_card.get_meta("glyph_label") as Label
	cards.add_child(speed_card)

	# Right flank: the progress readout, balancing the HIDE box so the cards sit centred.
	_progress_label = Label.new()
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_progress_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_progress_label, UITextStandard.Role.CAPTION,
		{"color": Color(0.82, 0.82, 0.9)})
	_expanded_root.add_child(_build_side_box(_progress_label, CARD_BORDER))


## One flanking plate at the hand's own side-box width, so the card strip between them is centred
## exactly as the hand's is.
func _build_side_box(content: Control, border: Color) -> Control:
	var plate: PanelContainer = PanelContainer.new()
	plate.custom_minimum_size = Vector2(HandAreaController.SIDE_BOX_WIDTH, 0)
	plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.09, 0.85)
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(4)
	plate.add_theme_stylebox_override("panel", sb)
	plate.add_child(content)
	return plate


## One card-shaped control: a big glyph over a small caption, bordered like a hand card.
func _make_control_card(glyph: String, caption: String, border: Color, fire: Signal) -> Control:
	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(CARD_W, CARD_H)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.tooltip_text = caption.capitalize()
	_style_card_button(btn, border)
	btn.pressed.connect(func() -> void: fire.emit())

	var col: VBoxContainer = VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 2)
	btn.add_child(col)

	var glyph_label: Label = Label.new()
	glyph_label.text = glyph
	glyph_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(glyph_label, UITextStandard.Role.TITLE,
		{"color": border if border != CARD_BORDER else Color.WHITE, "base_size": 40})
	col.add_child(glyph_label)

	var caption_label: Label = Label.new()
	caption_label.text = caption
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(caption_label, UITextStandard.Role.CAPTION,
		{"color": Color(0.78, 0.78, 0.84)})
	col.add_child(caption_label)

	# The play card relabels both halves as it toggles; the speed card only its glyph.
	btn.set_meta("glyph_label", glyph_label)
	btn.set_meta("caption_label", caption_label)
	return btn


func _style_card_button(btn: Button, border: Color) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = CARD_BG
	normal.border_color = border
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(4)
	normal.set_content_margin_all(2)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = CARD_BG.lightened(0.12)
	hover.border_color = CARD_BORDER_HOVER if border == CARD_BORDER else border.lightened(0.2)
	var pressed: StyleBoxFlat = normal.duplicate()
	pressed.bg_color = CARD_BG.darkened(0.2)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("pressed", pressed)


# ---------------------------------------------------------------------------
# COLLAPSED — the slim bar
# ---------------------------------------------------------------------------

func _build_collapsed(parent: Control) -> void:
	_collapsed_root = HBoxContainer.new()
	_collapsed_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_collapsed_root.add_theme_constant_override("separation", 8)
	parent.add_child(_collapsed_root)

	var expand: Button = _make_flat_button("▲ REPLAY", "Show the playback controls", 18,
		func() -> void: expand_requested.emit())
	expand.custom_minimum_size = Vector2(HandAreaController.SIDE_BOX_WIDTH + 40.0, 0)
	expand.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_collapsed_root.add_child(expand)

	# Progress stays on the slim bar: hiding the controls should not cost you the ability to see
	# where in the match you are.
	_bar_progress_label = Label.new()
	_bar_progress_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bar_progress_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_progress_label.clip_text = true
	UITextStandard.attach(_bar_progress_label, UITextStandard.Role.CAPTION,
		{"color": Color(0.82, 0.82, 0.9)})
	_collapsed_root.add_child(_bar_progress_label)

	# …nor the ability to pause it, which is exactly when you most want to.
	var plate: PanelContainer = PanelContainer.new()
	plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plate.custom_minimum_size = Vector2(96, 0)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.09, 0.85)
	sb.border_color = ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(4)
	plate.add_theme_stylebox_override("panel", sb)
	_collapsed_root.add_child(plate)

	_bar_play_button = _make_flat_button("▶", "Play / pause", 20,
		func() -> void: play_toggled.emit())
	_bar_play_button.add_theme_color_override("font_color", ACCENT)
	plate.add_child(_bar_play_button)


func _make_flat_button(text: String, tooltip: String, font_px: int, on_press: Callable) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_text = true
	btn.tooltip_text = tooltip
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_size_override("font_size", UITouch.font_px(font_px))
	btn.add_theme_color_override("font_color", Color(0.82, 0.82, 0.9))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.pressed.connect(on_press)
	return btn


# ---------------------------------------------------------------------------
# Host-driven state
# ---------------------------------------------------------------------------

## Swaps between the full strip and the slim bar. Called by the hand panel's slide, so the two
## always agree about which shape the panel is currently the height of.
func set_collapsed(collapsed: bool) -> void:
	var want: int = Mode.COLLAPSED if collapsed else Mode.EXPANDED
	if _mode == want:
		return
	_mode = want
	_apply_mode()


func is_collapsed() -> bool:
	return _mode == Mode.COLLAPSED


func _apply_mode() -> void:
	if _expanded_root != null:
		_expanded_root.visible = _mode == Mode.EXPANDED
	if _collapsed_root != null:
		_collapsed_root.visible = _mode == Mode.COLLAPSED


## Play/pause state — repaints both layouts' buttons so a mode swap needs no extra call.
func set_playing(playing: bool) -> void:
	_playing = playing
	if _play_label != null:
		_play_label.text = "PAUSE" if playing else "PLAY"
	var glyph: String = "II" if playing else "▶"
	if _bar_play_button != null:
		_bar_play_button.text = glyph
	# The expanded play card's glyph lives beside its caption.
	if _play_label != null:
		var card: Node = _play_label.get_parent().get_parent()
		if card != null and card.has_meta("glyph_label"):
			(card.get_meta("glyph_label") as Label).text = glyph


func set_speed_text(text: String) -> void:
	_speed_text = text
	if _speed_label != null:
		_speed_label.text = text


func set_progress(text: String) -> void:
	_progress_text = text
	if _progress_label != null:
		_progress_label.text = text
	if _bar_progress_label != null:
		_bar_progress_label.text = text
