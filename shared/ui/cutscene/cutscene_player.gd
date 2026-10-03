## CutscenePlayer — plays a CutsceneDefinition (the 2D path; 3D is a stub).
##
## Layers, from back to front: a dark backdrop, the background slideshow (two TextureRects that
## cross-fade on a background change), the reusable DialogueBox, a full-screen click-catcher (so a
## click anywhere — including on the text box — advances), the Next / Skip controls and timer bar,
## and finally the SceneTransition overlay that plays the chosen intro (reveal) and outro (cover).
##
## Advance is either MANUAL (Next button / click / Space-Enter) or on a TIMER (each beat auto-advances
## after its text finishes revealing). Emits `finished` once the outro transition has fully covered the
## screen, so a caller can load the next scene with no flash. Runs while the SceneTree is paused
## (process_mode ALWAYS), so it can play over a paused game layer.
##
## Standalone use:
##     var player := CutscenePlayer.play_for(self, my_def)
##     player.finished.connect(func(): get_tree().change_scene_to_file(next_scene))
class_name CutscenePlayer
extends Control

## Emitted after the outro transition completes (screen fully covered). The caller frees the player
## / changes scene. For 3D-stub cutscenes it fires when the viewer dismisses the placeholder.
signal finished
## Emitted whenever the shown beat changes (index into def.beats). Handy for editors / debugging.
signal beat_changed(index: int)

const _BG_CROSSFADE_SECONDS := 0.35

var _def: CutsceneDefinition = null
var _index: int = -1
var _transitioning: bool = false
var _finishing: bool = false

# Layers.
var _backdrop: ColorRect
var _bg_back: TextureRect
var _bg_front: TextureRect
var _dialogue: DialogueBox
var _click_catcher: Control
var _next_btn: Button
var _skip_btn: Button
var _timer_bar: ProgressBar
var _stub_layer: Control
var _transition: SceneTransition
var _music: AudioStreamPlayer

# Timing (wall-clock, pause-proof).
var _beat_ready_ms: int = -1   # when the current beat's text finished revealing; -1 = not yet
var _bg_fade_active: bool = false
var _bg_fade_start_ms: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	set_process(false)


## Instantiate the player into `host`'s viewport on a high CanvasLayer and start `def`. When
## `auto_free` is true (the default), the wrapping layer frees itself once the cutscene finishes —
## the right behaviour for an in-place preview. A caller that wants to swap to another scene should
## pass false and act on the `finished` signal.
static func play_for(host: Node, def: CutsceneDefinition, auto_free: bool = true) -> CutscenePlayer:
	var layer := CanvasLayer.new()
	layer.name = "CutsceneLayer"
	layer.layer = 220
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var player := CutscenePlayer.new()
	layer.add_child(player)
	host.get_viewport().add_child(layer)
	if auto_free:
		player.finished.connect(player._free_wrapping_layer.bind(layer))
	player.play(def)
	return player


## Frees the CanvasLayer that play_for wrapped this player in (auto_free path).
func _free_wrapping_layer(layer: CanvasLayer) -> void:
	if is_instance_valid(layer):
		layer.queue_free()


# ──────────────────────────────────────────────────────────────────────────
# Build
# ──────────────────────────────────────────────────────────────────────────

func _build() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.03, 0.03, 0.05, 1.0)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)

	_bg_back = _make_bg_rect()
	add_child(_bg_back)
	_bg_front = _make_bg_rect()
	add_child(_bg_front)

	_dialogue = DialogueBox.new()
	_dialogue.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_dialogue.offset_top = -240.0
	_dialogue.offset_left = 60.0
	_dialogue.offset_right = -60.0
	_dialogue.offset_bottom = -48.0
	_dialogue.visible = false
	add_child(_dialogue)
	_dialogue.reveal_finished.connect(_on_reveal_finished)

	# Click-catcher above the content (so clicking the text box advances) but below the buttons.
	_click_catcher = Control.new()
	_click_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_click_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_click_catcher.gui_input.connect(_on_catcher_input)
	add_child(_click_catcher)

	_timer_bar = ProgressBar.new()
	_timer_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_timer_bar.show_percentage = false
	_timer_bar.min_value = 0.0
	_timer_bar.max_value = 1.0
	_timer_bar.custom_minimum_size = Vector2(0, 4)
	_timer_bar.offset_bottom = 4.0
	_timer_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_bar.visible = false
	add_child(_timer_bar)

	_skip_btn = Button.new()
	_skip_btn.text = "Skip  ⏭"
	MenuStyle.style_menu_button(_skip_btn, 16, 120, 36)
	_skip_btn.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_skip_btn.offset_left = -160.0
	_skip_btn.offset_top = 16.0
	_skip_btn.offset_right = -24.0
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_skip_btn.pressed.connect(_finish)
	add_child(_skip_btn)

	_next_btn = Button.new()
	_next_btn.text = "Next  ▶"
	MenuStyle.style_menu_button(_next_btn, 18, 150, 46)
	_next_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_next_btn.offset_left = -190.0
	_next_btn.offset_top = -300.0
	_next_btn.offset_right = -64.0
	_next_btn.offset_bottom = -254.0
	_next_btn.focus_mode = Control.FOCUS_NONE
	_next_btn.pressed.connect(_on_advance_input)
	add_child(_next_btn)

	_music = AudioStreamPlayer.new()
	_music.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music)

	_transition = SceneTransition.new()
	add_child(_transition)


func _make_bg_rect() -> TextureRect:
	var r := TextureRect.new()
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.visible = false
	return r


# ──────────────────────────────────────────────────────────────────────────
# Playback
# ──────────────────────────────────────────────────────────────────────────

## Starts playing `def`. 3D cutscenes show a stub. Safe to call once per player instance.
func play(def: CutsceneDefinition) -> void:
	_def = def
	if def == null:
		_finish()
		return

	if def.cutscene_type == CutsceneDefinition.CutsceneType.THREE_D:
		_show_3d_stub()
		return

	if def.music != null:
		_music.stream = def.music
		AudioMgr.play_stream(_music)

	_next_btn.visible = def.advance_mode == CutsceneDefinition.AdvanceMode.MANUAL
	_skip_btn.visible = def.allow_skip
	_timer_bar.visible = def.advance_mode == CutsceneDefinition.AdvanceMode.TIMER

	if def.beat_count() == 0:
		_finish()
		return

	set_process(true)
	await _start_with_intro()


## Pre-covers the screen, shows the first beat under the cover, then plays the intro to reveal it.
func _start_with_intro() -> void:
	_transitioning = true
	if def_intro() != SceneTransition.Kind.NONE:
		_transition.cover_now(_def.transition_color)
	_go_to_beat(0)
	await _transition.play_in(def_intro(), _def.transition_seconds, _def.transition_color)
	_transitioning = false


func def_intro() -> int:
	return _def.intro_transition


func def_outro() -> int:
	return _def.outro_transition


## Moves to beat `i`: swaps background (cross-fading) when the beat sets one, shows or hides the
## dialogue line, and (re)arms the auto-timer baseline.
func _go_to_beat(i: int) -> void:
	if _def == null or i < 0 or i >= _def.beat_count():
		return
	_index = i
	var beat: CutsceneBeat = _def.beats[i]

	if beat.background != null:
		var fill_mode: int = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		if beat.background_fill == CutsceneBeat.BackgroundFill.CONTAIN:
			fill_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_set_background(beat.background, fill_mode)

	if beat.dialogue != null and not beat.dialogue.is_empty():
		_dialogue.visible = true
		_dialogue.show_line(beat.dialogue)
		# A line with a typewriter arms the timer on reveal_finished; otherwise it's ready now.
		_beat_ready_ms = -1 if beat.dialogue.chars_per_second > 0.0 else Time.get_ticks_msec()
	else:
		_dialogue.clear()
		_dialogue.visible = false
		_beat_ready_ms = Time.get_ticks_msec()

	beat_changed.emit(i)


## Swaps the front background to `tex`, demoting the previous one to the back layer and cross-fading
## the new one in over it.
func _set_background(tex: Texture2D, fill_mode: int) -> void:
	_bg_back.texture = _bg_front.texture
	_bg_back.stretch_mode = _bg_front.stretch_mode
	_bg_back.modulate.a = 1.0
	_bg_back.visible = _bg_back.texture != null

	_bg_front.texture = tex
	_bg_front.stretch_mode = fill_mode as TextureRect.StretchMode
	_bg_front.visible = tex != null
	_bg_front.modulate.a = 0.0

	_bg_fade_active = true
	_bg_fade_start_ms = Time.get_ticks_msec()


## The advance entry point shared by the Next button, clicks and keys.
func _on_advance_input() -> void:
	if _transitioning or _finishing or _def == null or _stub_layer != null:
		return
	if _dialogue.visible and _dialogue.is_revealing():
		_dialogue.skip_reveal()
		return
	# Timer-mode beats advance on the clock; clicks only fast-forward the typewriter (handled above).
	if _def.advance_mode == CutsceneDefinition.AdvanceMode.MANUAL:
		_advance_to_next()


func _advance_to_next() -> void:
	if _index + 1 >= _def.beat_count():
		_finish()
	else:
		_go_to_beat(_index + 1)


func _on_reveal_finished() -> void:
	# Arm the auto-advance timer once the current line is fully shown.
	_beat_ready_ms = Time.get_ticks_msec()


func _hold_seconds_for_current() -> float:
	if _def == null or _index < 0 or _index >= _def.beat_count():
		return _def.default_beat_seconds if _def != null else 4.0
	var beat: CutsceneBeat = _def.beats[_index]
	return beat.hold_seconds if beat.hold_seconds > 0.0 else _def.default_beat_seconds


func _finish() -> void:
	if _finishing:
		return
	_finishing = true
	set_process(false)
	_next_btn.visible = false
	_skip_btn.visible = false
	_timer_bar.visible = false
	if _stub_layer == null:
		await _play_outro()
	if _music.playing:
		_music.stop()
	finished.emit()


func _play_outro() -> void:
	_transitioning = true
	await _transition.play_out(def_outro(), _def.transition_seconds, _def.transition_color)
	_transitioning = false


# ──────────────────────────────────────────────────────────────────────────
# Per-frame: background cross-fade + auto-advance timer
# ──────────────────────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()

	if _bg_fade_active:
		var f: float = clampf(float(now - _bg_fade_start_ms) / 1000.0 / _BG_CROSSFADE_SECONDS, 0.0, 1.0)
		_bg_front.modulate.a = f
		if f >= 1.0:
			_bg_fade_active = false
			_bg_back.visible = false
			_bg_back.texture = null

	if _transitioning or _finishing or _def == null:
		return
	if _def.advance_mode != CutsceneDefinition.AdvanceMode.TIMER or _beat_ready_ms < 0:
		return

	var hold: float = _hold_seconds_for_current()
	var elapsed: float = float(now - _beat_ready_ms) / 1000.0
	_timer_bar.value = clampf(elapsed / maxf(hold, 0.01), 0.0, 1.0)
	if elapsed >= hold:
		_advance_to_next()


# ──────────────────────────────────────────────────────────────────────────
# Input
# ──────────────────────────────────────────────────────────────────────────

func _on_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_on_advance_input()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		if _def != null and (_def.allow_skip or _stub_layer != null):
			get_viewport().set_input_as_handled()
			_finish()
	elif key.keycode == KEY_SPACE or key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		get_viewport().set_input_as_handled()
		_on_advance_input()


# ──────────────────────────────────────────────────────────────────────────
# 3D stub
# ──────────────────────────────────────────────────────────────────────────

## 3D cutscenes are deferred. Show a clear placeholder with a Continue button that finishes the
## cutscene (so a 3D entry authored in the editor still plays through without breaking a flow).
func _show_3d_stub() -> void:
	_next_btn.visible = false
	_timer_bar.visible = false
	_skip_btn.visible = false

	_stub_layer = CenterContainer.new()
	_stub_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_stub_layer)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	_stub_layer.add_child(box)

	var title := Label.new()
	MenuStyle.style_heading(title, "3D CUTSCENE", 48)
	box.add_child(title)

	var msg := Label.new()
	msg.text = "3D cutscenes are not implemented yet.\nThis entry is reserved for a future 3D scene renderer."
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.add_theme_color_override("font_color", Color(0.75, 0.75, 0.82))
	box.add_child(msg)

	var cont := Button.new()
	cont.text = "Continue"
	MenuStyle.style_menu_button(cont, 18, 200, 48)
	cont.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cont.pressed.connect(_finish)
	box.add_child(cont)
