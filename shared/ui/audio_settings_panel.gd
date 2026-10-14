## AudioSettingsPanel — the Master / Music / Sound Effects mixer rows, as one reusable control.
##
## Three equal-height rows, each with a label/readout/mute header and a full-width volume slider.
## It is a pure view over AudioMgr: it never stores a level of its own, writes every change straight
## through, and repaints from the `mix_changed` signal — so two copies open at once (a pause menu
## behind a mini-game settings popup) can never disagree, and a change made anywhere shows up here.
##
## The audio mix is GLOBAL by design. Unlike controls and video, which MiniGameSettings scopes per
## mini-game, turning the music down means turning it down everywhere — so this same panel is shown
## from every settings entry point rather than being re-implemented per screen. Hosts:
##   • MiniGameSettingsPopup's Audio tab (embedded directly)
##   • AudioSettingsPopup, the framed modal used by the title screen, the CyberGIRL Settings screen
##     and the Icons TCG Player Profile → Settings → AUDIO button
##
## Runs on PROCESS_MODE_ALWAYS: every one of those hosts appears over a paused tree.
class_name AudioSettingsPanel
extends VBoxContainer

## Width reserved for the "100%" / "Muted" readout, wide enough for the longest string so the mute
## button doesn't shift sideways as the value changes.
const READOUT_WIDTH: int = 78

## Size multiplier applied to every font / control size this panel builds. Set BEFORE add_child()
## — consumed in _build. 1.0 is the embedded look (the MiniGameSettingsPopup Audio tab);
## AudioSettingsPopup passes >1 so the full-screen mixer reads at full-screen size.
var ui_scale: float = 1.0

## An authored px size through the panel's scale and the touch density lift, in that order.
func _px(authored: int) -> int:
	return UITouch.font_px(roundi(float(authored) * ui_scale))

## channel → { slider: HSlider, readout: Label, mute: Button }.
var _rows: Dictionary = {}

## True while _refresh_row is writing a slider's value, so the resulting value_changed is ignored
## instead of being written back to AudioMgr as if the player had dragged it.
var _syncing: bool = false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_theme_constant_override("separation", 10)

func _ready_separation() -> void:
	add_theme_constant_override("separation", roundi(10.0 * ui_scale))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_ready_separation()
	_build()
	AudioMgr.mix_changed.connect(_on_mix_changed)


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _build() -> void:
	var hint := Label.new()
	hint.text = "Audio settings apply to the whole game, not just this screen."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", _px(13))
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	add_child(hint)

	for channel: StringName in AudioMgr.CHANNELS:
		add_child(_build_row(channel))
		_refresh_row(channel)


func _build_row(channel: StringName) -> VBoxContainer:
	var row := VBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	row.add_child(header)
	row.add_theme_constant_override("separation", 12)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var name_label := Label.new()
	name_label.text = AudioMgr.channel_label(channel)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_font_size_override("font_size", _px(16))
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(name_label)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.custom_minimum_size = Vector2(120, 28)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(_on_slider_changed.bind(channel))
	# The slider is the preview: releasing it on a non-music channel ticks a sound so the player
	# hears the level they just picked. Music needs no preview — it is already audible.
	slider.drag_ended.connect(_on_slider_released.bind(channel))
	row.add_child(slider)

	var readout := Label.new()
	readout.add_theme_font_size_override("font_size", _px(15))
	readout.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	readout.custom_minimum_size = Vector2(roundi(float(READOUT_WIDTH) * ui_scale), 0)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(readout)

	var mute := Button.new()
	mute.toggle_mode = true
	mute.clip_text = true
	MenuStyle.style_menu_button(mute, roundi(14.0 * ui_scale), roundi(96.0 * ui_scale), roundi(34.0 * ui_scale))
	mute.size_flags_horizontal = Control.SIZE_SHRINK_END
	# The global click hook would fire on every mute press; this button's own toggle sound is more
	# informative, and playing it on unmute (when sound has just come back) is the useful half.
	mute.set_meta(AudioMgr.NO_CLICK_META, true)
	mute.pressed.connect(_on_mute_pressed.bind(channel))
	header.add_child(mute)

	_rows[channel] = {"slider": slider, "readout": readout, "mute": mute, "label": name_label}
	slider.resized.connect(_fit_slider.bind(channel))
	_fit_slider.call_deferred(channel)
	return row


## Track and handle scale with the allocated row height, not just its invisible hit area.
func _fit_slider(channel: StringName) -> void:
	var widgets: Dictionary = _rows[channel]
	var slider: HSlider = widgets["slider"]
	var thickness: int = clampi(roundi(slider.size.y * 0.55), 10, 80)
	if int(slider.get_meta("track_thickness", -1)) == thickness:
		return
	slider.set_meta("track_thickness", thickness)
	for kind: String in ["slider", "grabber_area", "grabber_area_highlight"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.16, 0.17, 0.22) if kind == "slider" else MenuStyle.POPUP_BORDER_GOLD.darkened(0.2 if kind == "grabber_area" else 0)
		style.set_corner_radius_all(mini(thickness / 2, 12))
		style.content_margin_top = thickness / 2.0
		style.content_margin_bottom = thickness / 2.0
		slider.add_theme_stylebox_override(kind, style)
	var handle := GradientTexture2D.new()
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color.WHITE, Color(0.85, 0.85, 0.9)])
	handle.gradient = gradient
	handle.width = clampi(thickness / 2, 14, 28)
	handle.height = thickness + 10
	slider.add_theme_icon_override("grabber", handle)
	slider.add_theme_icon_override("grabber_highlight", handle)
	var font_size: int = clampi(roundi(slider.get_parent().size.y / 6), 18, 28)
	(widgets["label"] as Label).add_theme_font_size_override("font_size", font_size)
	(widgets["readout"] as Label).add_theme_font_size_override("font_size", font_size)

# ---------------------------------------------------------------------------
# UI → AudioMgr
# ---------------------------------------------------------------------------

func _on_slider_changed(value: float, channel: StringName) -> void:
	if _syncing:
		return
	AudioMgr.set_volume(channel, value)


## Ticks a preview sound when the player lets go of a non-music slider, so a level set in silence
## is still audible. Skipped when the drag was cancelled, when the channel is muted (a preview that
## plays nothing is just confusing) and for music (the track itself is the preview).
func _on_slider_released(value_changed: bool, channel: StringName) -> void:
	if not value_changed or channel == &"music":
		return
	if AudioMgr.is_muted(channel) or AudioMgr.is_muted(&"master"):
		return
	AudioMgr.play_sfx(&"ui_confirm")


func _on_mute_pressed(channel: StringName) -> void:
	AudioMgr.toggle_muted(channel)
	# Confirm audibly on the way back ON. Muting has its own obvious feedback: the silence.
	if not AudioMgr.is_muted(channel) and not AudioMgr.is_muted(&"master"):
		AudioMgr.play_sfx(&"ui_toggle")


# ---------------------------------------------------------------------------
# AudioMgr → UI
# ---------------------------------------------------------------------------

func _on_mix_changed(channel: StringName) -> void:
	_refresh_row(channel)
	# Muting or unmuting the master changes what the other two rows effectively do, so their
	# readouts are repainted alongside it.
	if channel == &"master":
		for other: StringName in AudioMgr.CHANNELS:
			if other != &"master":
				_refresh_row(other)


func _refresh_row(channel: StringName) -> void:
	var row: Dictionary = _rows.get(channel, {})
	if row.is_empty():
		return
	_syncing = true
	(row["slider"] as HSlider).value = AudioMgr.get_volume(channel)
	_syncing = false

	var muted: bool = AudioMgr.is_muted(channel)
	var readout: Label = row["readout"]
	readout.text = AudioMgr.volume_display(channel)
	# Grey the readout when this channel is inaudible — either muted itself, or drowned by a muted
	# master — so "80%" never reads as "you can hear this".
	var audible: bool = not muted and not AudioMgr.is_muted(&"master")
	readout.add_theme_color_override("font_color",
		MenuStyle.POPUP_BORDER_GOLD if audible else Color(0.55, 0.55, 0.6))

	var mute_btn: Button = row["mute"]
	mute_btn.button_pressed = muted
	mute_btn.text = "Unmute" if muted else "Mute"


## Repaints every row. For a host that shows this panel again after it was hidden.
func refresh() -> void:
	for channel: StringName in AudioMgr.CHANNELS:
		_refresh_row(channel)
