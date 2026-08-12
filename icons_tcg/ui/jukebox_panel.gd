## JukeboxPanel — the Jukebox tab of the Player Profile screen (Profile / Stats / Achievements /
## Gallery / **Jukebox** / Settings). The audio counterpart of the concept-art gallery: a browser of
## every sound the game can play, with a live visualisation of whatever is playing.
##
## Layout is a fixed 80 / 20 split: the visualiser stage on the left, the file browser on the right.
## The browser filters between MUSIC and EFFECTS and lists the registered clips grouped by folder;
## clicking one plays it.
##
## What it browses is AudioMgr's REGISTRY, not the assets/audio/ folder tree. The registry is the set
## of clips the game can actually address (see docs/AUDIO.md — everything is played by StringName id,
## never by path), so a stray file on disk that nothing points at is unreachable in play and has no
## business appearing in a browser that claims to show the game's audio. A newly registered sound
## appears here with no change to this file.
##
## Playback is its OWN AudioStreamPlayer, not AudioMgr.play_sfx(): the manager's 50 ms repeat guard
## exists to collapse combat bursts and would silently swallow a player pressing the same clip twice
## in a row, and the manager has no "stop this" for a one-shot. It plays on the same bus (and with
## the same per-sound dB trim) as the manager would, so what you audition is what you hear in play.
## While a music track is auditioned the ambient menu loop is stopped and then restored on the way
## out — two music tracks at once is never what anyone wanted.
##
## VISUALISERS are pluggable, which is the point of the JukeboxVisualizer base class: this panel owns
## the analysis (a spectrum analyser and a PCM capture installed on the Master bus while the tab is
## visible) and pushes the results to whichever visualiser is selected. A custom one is a script that
## extends JukeboxVisualizer and overrides _draw(); register it with register_visualizer() and it
## joins the ◀ ▶ selector. It cannot affect playback — it only draws.
##
## Hosted by PlayerProfileController as one of its tab pages, so like the Gallery it carries no
## heading, background, or Back button.
class_name JukeboxPanel
extends Control

## The 80 / 20 split, as BoxContainer stretch ratios (4 : 1).
const STAGE_RATIO: float = 4.0
const BROWSER_RATIO: float = 1.0
## Floor on the browser column so the clip names stay readable on a narrow window, where 20% of the
## tab area would otherwise squeeze them to nothing.
const BROWSER_MIN_WIDTH: int = 240

## Spectrum resolution and the frequency span the bands are spread across, logarithmically (even
## spacing would give the top octave two thirds of the display and the bass a single bar).
const BAND_COUNT: int = 48
const FREQ_MIN: float = 30.0
const FREQ_MAX: float = 16000.0

## Dynamic range mapped onto a band's 0..1 energy: anything below -DB_FLOOR dB reads as silence.
const DB_FLOOR: float = 60.0

## How many mono samples the waveform window holds. ~46 ms at 44.1 kHz — long enough to show a
## couple of cycles of a bass note, short enough to still look live.
const SAMPLE_WINDOW: int = 2048

## Seconds of audio the capture effect buffers. It is drained every frame; this only has to cover a
## frame hitch without overflowing.
const CAPTURE_BUFFER: float = 0.1

## The bus the analysis effects are installed on. Master carries everything — music, effects, and the
## UI clicks — which is what a jukebox visualiser should react to.
const ANALYSIS_BUS: StringName = &"Master"

## Crossfade used when the ambient menu loop is stopped for (and restored after) an audition.
const AMBIENT_FADE: float = 0.3

## The two browser filters. Ids are matched against an entry's "kind".
const FILTERS: Array[Dictionary] = [
	{"kind": "music", "label": "MUSIC"},
	{"kind": "sfx", "label": "EFFECTS"},
]

## Folder → section heading in the browser, so the list reads by role rather than by path.
const GROUP_NAMES: Dictionary = {
	"music": "Music",
	"ui": "Interface",
	"element": "Element Attacks",
	"match": "Match Beats",
}

## The visualisations that ship with the game. `script` is loaded on selection, so a broken custom
## entry costs a warning rather than the tab. The first entry is the default.
const BUILTIN_VISUALIZERS: Array[Dictionary] = [
	{"id": &"waveform", "name": "Waveform", "script": "res://icons_tcg/ui/jukebox/vis_waveform.gd"},
	{"id": &"bars", "name": "Spectrum Bars", "script": "res://icons_tcg/ui/jukebox/vis_spectrum_bars.gd"},
]

## Visualisations added at run time via register_visualizer() — the mod seam. Static, so a mod can
## register at load time without holding a reference to a live panel.
static var _custom_visualizers: Array[Dictionary] = []

## Browser chrome, matched to the Gallery tab's palette so the two viewer tabs read as one system.
const TAB_IDLE_COLOR: Color = Color(0.78, 0.78, 0.82)
const ENTRY_COLOR: Color = Color(0.82, 0.82, 0.86)
const STAGE_BORDER: Color = Color(0.8, 0.6, 0.0, 0.55)

## Every registered clip: { id, kind, title, group, path }. Built once in _ready().
var _entries: Array[Dictionary] = []

## The active filter's kind ("music" / "sfx") and the entries it selects (a view over _entries).
var _filter: String = "music"
var _visible_entries: Array[Dictionary] = []

var _filter_buttons: Array[Button] = []
var _entry_list: VBoxContainer = null
## Entry-id → its row button, so the playing row can be highlighted without walking the tree.
var _entry_buttons: Dictionary = {}

## The audition player, and the id it is playing (&"" when stopped).
var _player: AudioStreamPlayer = null
var _playing_id: StringName = &""

## The ambient track that was playing when this tab took over, restored when it hands back. &"" means
## nothing was playing (or we have not taken over).
var _restore_track: StringName = &""
var _suppressed_ambient: bool = false

## The visualiser stage.
var _stage: PanelContainer = null
var _visualizer: JukeboxVisualizer = null
var _visualizer_index: int = 0
var _visualizer_label: Label = null
var _now_playing: Label = null

## The analysis effects, installed on the Master bus only while this tab is visible.
var _analyzer: AudioEffectSpectrumAnalyzer = null
var _analyzer_inst: AudioEffectSpectrumAnalyzerInstance = null
var _capture: AudioEffectCapture = null

## Rolling mono PCM window fed to the visualiser.
var _samples: PackedFloat32Array = PackedFloat32Array()


# ---------------------------------------------------------------------------
# Mod seam
# ---------------------------------------------------------------------------

## Registers a custom visualisation. `script_path` must point at a script extending
## JukeboxVisualizer; it is loaded lazily when the player selects it, so a bad path costs a warning
## and a fallback rather than breaking the tab. Re-registering an id replaces it.
static func register_visualizer(id: StringName, display_name: String, script_path: String) -> void:
	for i: int in _custom_visualizers.size():
		if _custom_visualizers[i]["id"] == id:
			_custom_visualizers[i] = {"id": id, "name": display_name, "script": script_path}
			return
	_custom_visualizers.append({"id": id, "name": display_name, "script": script_path})


## The built-in visualisations followed by any registered ones, in selector order.
static func visualizers() -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	all.assign(BUILTIN_VISUALIZERS)
	all.append_array(_custom_visualizers)
	return all


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	# The Player Profile screen sits over a paused tree (the CyberGIRL pauses its parent layer), and
	# a jukebox that only plays while the game is running would be silent exactly where it lives.
	process_mode = Node.PROCESS_MODE_ALWAYS

	_player = AudioStreamPlayer.new()
	_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_player.finished.connect(_on_playback_finished)
	add_child(_player)

	_build_entries()
	_build_ui()

	visibility_changed.connect(_on_visibility_changed)
	# Pages are built up front and toggled by the host, so the tab that happens to be active at build
	# time never fires visibility_changed — it has to take over here instead.
	if visible:
		_take_over()
	else:
		set_process(false)


func _exit_tree() -> void:
	_hand_back()


## Flattens AudioMgr's registry into the browser's rows. Music first (it is the default filter), then
## the sound effects in registry order — which is already grouped by folder, so the sections come out
## in a stable order without sorting.
func _build_entries() -> void:
	_entries.clear()
	for id: StringName in AudioMgr.music_ids():
		var path: String = AudioMgr.music_path(id)
		_entries.append({
			"id": id, "kind": "music", "title": String(id).capitalize(),
			"group": "music", "path": path,
		})
	for id: StringName in AudioMgr.sound_ids():
		var path: String = AudioMgr.sound_path(id)
		_entries.append({
			"id": id, "kind": "sfx", "title": String(id).capitalize(),
			# The folder under sfx/ is the grouping: assets/audio/sfx/<group>/<file>.ogg.
			"group": path.get_base_dir().get_file(), "path": path,
		})


func _build_ui() -> void:
	var root: HBoxContainer = HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 16)
	add_child(root)

	root.add_child(_build_stage())
	root.add_child(_build_browser())

	_set_visualizer(0)
	_refresh_filter_buttons()
	_rebuild_list()
	_refresh_now_playing()


## The left 80%: the visualiser inside a framed stage, over a footer carrying the now-playing line
## and the ◀ ▶ visualiser selector.
func _build_stage() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = STAGE_RATIO
	column.add_theme_constant_override("separation", 10)

	_stage = PanelContainer.new()
	_stage.add_theme_stylebox_override("panel", MenuStyle.popup_panel_stylebox(STAGE_BORDER))
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_stage)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	column.add_child(footer)

	_now_playing = Label.new()
	_now_playing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_now_playing.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_now_playing.clip_text = true
	_now_playing.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_now_playing.add_theme_font_size_override("font_size", 20)
	_now_playing.add_theme_color_override("font_color", MenuStyle.COIN_GOLD)
	footer.add_child(_now_playing)

	var prev: Button = _make_small_button("◀", 44)
	prev.pressed.connect(func() -> void: _step_visualizer(-1))
	footer.add_child(prev)

	_visualizer_label = Label.new()
	_visualizer_label.custom_minimum_size = Vector2(190, 0)
	_visualizer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_visualizer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_visualizer_label.clip_text = true
	_visualizer_label.add_theme_font_size_override("font_size", 18)
	_visualizer_label.add_theme_color_override("font_color", TAB_IDLE_COLOR)
	footer.add_child(_visualizer_label)

	var next: Button = _make_small_button("▶", 44)
	next.pressed.connect(func() -> void: _step_visualizer(1))
	footer.add_child(next)

	return column


## The right 20%: the MUSIC / EFFECTS filter over the scrolling clip list, with Stop pinned beneath.
func _build_browser() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = BROWSER_RATIO
	column.custom_minimum_size = Vector2(BROWSER_MIN_WIDTH, 0)
	column.add_theme_constant_override("separation", 10)

	var filter_row: HBoxContainer = HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 8)
	column.add_child(filter_row)
	_filter_buttons.clear()
	for entry: Dictionary in FILTERS:
		var btn: Button = Button.new()
		btn.text = String(entry["label"])
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MenuStyle.style_menu_button(btn, 16, 0, 40)
		var kind: String = String(entry["kind"])
		btn.pressed.connect(func() -> void: _set_filter(kind))
		_filter_buttons.append(btn)
		filter_row.add_child(btn)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)

	_entry_list = VBoxContainer.new()
	_entry_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_entry_list)

	var stop: Button = Button.new()
	stop.text = "STOP"
	stop.focus_mode = Control.FOCUS_NONE
	MenuStyle.style_menu_button(stop, 16, 0, 40)
	stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stop.pressed.connect(stop_playback)
	column.add_child(stop)

	return column


## A square-ish icon button for the visualiser selector.
func _make_small_button(text: String, width: int) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	MenuStyle.style_menu_button(btn, 18, width, 40)
	btn.custom_minimum_size = Vector2(width, 40)
	return btn


# ---------------------------------------------------------------------------
# Browser
# ---------------------------------------------------------------------------

func _set_filter(kind: String) -> void:
	if kind == _filter:
		return
	_filter = kind
	_refresh_filter_buttons()
	_rebuild_list()


func _refresh_filter_buttons() -> void:
	for i: int in _filter_buttons.size():
		var active: bool = String(FILTERS[i]["kind"]) == _filter
		var colour: Color = MenuStyle.COIN_GOLD if active else TAB_IDLE_COLOR
		_filter_buttons[i].add_theme_color_override("font_color", colour)
		_filter_buttons[i].add_theme_color_override("font_pressed_color", colour)
		_filter_buttons[i].add_theme_color_override("font_hover_color",
			MenuStyle.COIN_GOLD if active else Color(0.92, 0.92, 0.96))


## Repopulates the list for the active filter, one heading per folder group.
func _rebuild_list() -> void:
	for child: Node in _entry_list.get_children():
		_entry_list.remove_child(child)
		child.queue_free()
	_entry_buttons.clear()
	_visible_entries.clear()

	var current_group: String = ""
	for entry: Dictionary in _entries:
		if String(entry["kind"]) != _filter:
			continue
		var group: String = String(entry["group"])
		if group != current_group:
			current_group = group
			_entry_list.add_child(_make_group_header(group))
		_visible_entries.append(entry)
		var btn: Button = _make_entry_button(entry)
		_entry_buttons[entry["id"]] = btn
		_entry_list.add_child(btn)
	_refresh_entry_highlight()


func _make_group_header(group: String) -> Control:
	var label: Label = Label.new()
	label.text = String(GROUP_NAMES.get(group, group.capitalize())).to_upper()
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.62, 0.62, 0.7))
	return label


## One clip row. The tooltip carries the id and the source path, so the browser doubles as the answer
## to "which file is this?" when a placeholder needs replacing (see docs/AUDIO.md).
func _make_entry_button(entry: Dictionary) -> Button:
	var btn: Button = Button.new()
	btn.text = String(entry["title"])
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.tooltip_text = "%s\n%s" % [String(entry["id"]), String(entry["path"])]
	MenuStyle.style_menu_button(btn, 16, 0, 38)
	# style_menu_button leaves buttons SHRINK_CENTER, which with clip_text on and no minimum width
	# collapses them to bare stylebox margins — blank boxes with the label gone (Button's minimum
	# size drops the text width when clip_text is set). The row has to FILL the column instead; the
	# collapsed minimum is then a feature, since a long id can no longer widen the whole browser.
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_text = true
	var id: StringName = entry["id"]
	btn.pressed.connect(func() -> void: play_entry(id))
	return btn


## Paints the playing row gold and the rest neutral.
func _refresh_entry_highlight() -> void:
	for key: Variant in _entry_buttons:
		var btn: Button = _entry_buttons[key]
		var active: bool = (key == _playing_id)
		var colour: Color = MenuStyle.COIN_GOLD if active else ENTRY_COLOR
		btn.add_theme_color_override("font_color", colour)
		btn.add_theme_color_override("font_pressed_color", colour)
		btn.add_theme_color_override("font_hover_color",
			MenuStyle.COIN_GOLD if active else Color.WHITE)


# ---------------------------------------------------------------------------
# Playback
# ---------------------------------------------------------------------------

## Auditions one registered clip. Music loops (and displaces the ambient menu loop); a sound effect
## is a one-shot. Pressing the clip that is already playing restarts it, which is what a browser
## should do — the manager's repeat guard, which exists for combat bursts, would swallow it.
func play_entry(id: StringName) -> void:
	var entry: Dictionary = _find_entry(id)
	if entry.is_empty():
		return
	var is_music: bool = String(entry["kind"]) == "music"
	var stream: AudioStream = AudioMgr.get_music_stream(id) if is_music else AudioMgr.get_sound_stream(id)
	if stream == null:
		push_warning("JukeboxPanel: '%s' has no loadable stream" % id)
		return

	# Two music tracks at once is never right: hand the ambient loop off while auditioning, and
	# remember it so _hand_back() can put it back. Auditioning an EFFECT hands it straight back —
	# the ambient loop is not in the way of a one-shot, and the alternative is a screen that stays
	# silent after a music audition until the player thinks to press STOP.
	if is_music:
		if AudioMgr.current_music() != &"":
			_restore_track = AudioMgr.current_music()
			_suppressed_ambient = true
			AudioMgr.stop_music(AMBIENT_FADE)
	else:
		_restore_ambient()

	_player.stop()
	# Same bus and same per-sound trim the manager would have used, so an audition is honest about
	# how the clip sits in the mix.
	_player.bus = &"Music" if is_music else &"SFX"
	_player.volume_db = 0.0 if is_music else AudioMgr.sound_db(id)
	_player.stream = stream
	_player.play()
	_playing_id = id
	_refresh_entry_highlight()
	_refresh_now_playing()


## Stops the audition and restores the ambient loop it displaced.
func stop_playback() -> void:
	if _player != null:
		_player.stop()
	_playing_id = &""
	_restore_ambient()
	_refresh_entry_highlight()
	_refresh_now_playing()


## A one-shot effect ending clears the highlight. Music loops, so this never fires for it.
func _on_playback_finished() -> void:
	_playing_id = &""
	_refresh_entry_highlight()
	_refresh_now_playing()


func _find_entry(id: StringName) -> Dictionary:
	for entry: Dictionary in _entries:
		if entry["id"] == id:
			return entry
	return {}


func _refresh_now_playing() -> void:
	if _now_playing == null:
		return
	if _playing_id == &"":
		_now_playing.text = "Nothing playing — pick a clip from the browser."
		_now_playing.add_theme_color_override("font_color", Color(0.65, 0.65, 0.72))
		return
	var entry: Dictionary = _find_entry(_playing_id)
	var suffix: String = "  (looping)" if String(entry.get("kind", "")) == "music" else ""
	# "▶" rather than a music note: the project font has no ♪ glyph and renders it as tofu, while the
	# triangle is the same one the visualiser selector's arrows already draw from.
	_now_playing.text = "▶  %s%s" % [String(entry.get("title", _playing_id)), suffix]
	_now_playing.add_theme_color_override("font_color", MenuStyle.COIN_GOLD)


## Puts back the ambient track this tab stopped, if it stopped one.
func _restore_ambient() -> void:
	if not _suppressed_ambient:
		return
	_suppressed_ambient = false
	if _restore_track != &"":
		AudioMgr.play_music(_restore_track, AMBIENT_FADE)
	_restore_track = &""


# ---------------------------------------------------------------------------
# Visualiser selection
# ---------------------------------------------------------------------------

func _step_visualizer(delta: int) -> void:
	var count: int = visualizers().size()
	if count <= 1:
		return
	_set_visualizer(posmod(_visualizer_index + delta, count))


## Swaps in the visualisation at `index`. A registered script that fails to load or is not a
## JukeboxVisualizer warns and leaves the current one up — a bad mod must not blank the tab.
func _set_visualizer(index: int) -> void:
	var list: Array[Dictionary] = visualizers()
	if list.is_empty() or index < 0 or index >= list.size():
		return
	var entry: Dictionary = list[index]
	var script: Script = load(String(entry["script"])) as Script
	if script == null:
		push_warning("JukeboxPanel: visualiser '%s' failed to load from %s" % [entry["id"], entry["script"]])
		return
	var instance: Variant = script.new()
	if not (instance is JukeboxVisualizer):
		push_warning("JukeboxPanel: visualiser '%s' does not extend JukeboxVisualizer" % entry["id"])
		if instance is Node:
			(instance as Node).free()
		return

	if _visualizer != null:
		_visualizer.queue_free()
	_visualizer = instance as JukeboxVisualizer
	_visualizer.accent = MenuStyle.COIN_GOLD
	_visualizer.accent_dim = STAGE_BORDER
	_stage.add_child(_visualizer)
	_visualizer_index = index
	if _visualizer_label != null:
		_visualizer_label.text = String(entry["name"])


# ---------------------------------------------------------------------------
# Analysis — installed on the Master bus only while this tab is on screen
# ---------------------------------------------------------------------------

func _on_visibility_changed() -> void:
	if visible:
		_take_over()
	else:
		_hand_back()


## Entering the tab: note what the ambient loop is (so an audition can hand it back), install the
## analysis effects, and start feeding the visualiser.
func _take_over() -> void:
	_restore_track = AudioMgr.current_music()
	_install_effects()
	set_process(true)


## Leaving the tab (or being freed): stop the audition, restore the ambient loop, and take the
## analysis effects back off the Master bus. Leaving them installed would tax every screen in the
## game for a tab nobody is looking at.
func _hand_back() -> void:
	set_process(false)
	if _player != null:
		_player.stop()
	_playing_id = &""
	_restore_ambient()
	_remove_effects()
	_samples = PackedFloat32Array()
	_refresh_entry_highlight()
	_refresh_now_playing()


func _install_effects() -> void:
	var bus: int = AudioServer.get_bus_index(String(ANALYSIS_BUS))
	if bus < 0:
		push_warning("JukeboxPanel: audio bus '%s' not found — visualiser will stay flat" % ANALYSIS_BUS)
		return
	if _analyzer == null:
		_analyzer = AudioEffectSpectrumAnalyzer.new()
		AudioServer.add_bus_effect(bus, _analyzer)
	if _capture == null:
		_capture = AudioEffectCapture.new()
		_capture.buffer_length = CAPTURE_BUFFER
		AudioServer.add_bus_effect(bus, _capture)
	# The analyser's live instance only exists once the effect is on a bus, and its index is whatever
	# position it landed in — resolved by identity so another effect added meanwhile can't shift it.
	var idx: int = _effect_index(bus, _analyzer)
	if idx >= 0:
		_analyzer_inst = AudioServer.get_bus_effect_instance(bus, idx) as AudioEffectSpectrumAnalyzerInstance


func _remove_effects() -> void:
	var bus: int = AudioServer.get_bus_index(String(ANALYSIS_BUS))
	if bus >= 0:
		# Highest index first: removing the lower one would renumber the other.
		var indices: Array[int] = []
		for effect: AudioEffect in [_analyzer, _capture]:
			var idx: int = _effect_index(bus, effect)
			if idx >= 0:
				indices.append(idx)
		indices.sort()
		indices.reverse()
		for idx: int in indices:
			AudioServer.remove_bus_effect(bus, idx)
	_analyzer = null
	_analyzer_inst = null
	_capture = null


## The position of `effect` on `bus`, or -1. Compared by identity rather than by remembering the
## index we added it at, because anything else may add or remove a bus effect in between.
func _effect_index(bus: int, effect: AudioEffect) -> int:
	if effect == null:
		return -1
	for i: int in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) == effect:
			return i
	return -1


func _process(_delta: float) -> void:
	if _visualizer == null:
		return
	_pull_samples()
	# A silenced master still pushes signal through the effect chain (the mute is applied to the
	# bus's output, not to its buffer), so the analysis has to be gated explicitly — a visualiser
	# dancing to audio the player cannot hear would read as a bug.
	var silent: bool = AudioMgr.is_muted(&"master") or AudioMgr.get_volume(&"master") <= AudioMgr.SILENCE_EPSILON
	if silent:
		var flat: PackedFloat32Array = PackedFloat32Array()
		flat.resize(BAND_COUNT)
		_visualizer.push_analysis(flat, PackedFloat32Array(), 0.0)
		return
	var bands: PackedFloat32Array = _read_bands()
	var peak: float = 0.0
	for value: float in bands:
		peak = maxf(peak, value)
	_visualizer.push_analysis(bands, _samples, peak)


## Drains the capture buffer into the rolling mono window, oldest samples falling off the front.
func _pull_samples() -> void:
	if _capture == null:
		return
	var available: int = _capture.get_frames_available()
	if available <= 0:
		return
	var frames: PackedVector2Array = _capture.get_buffer(available)
	for frame: Vector2 in frames:
		_samples.append((frame.x + frame.y) * 0.5)
	if _samples.size() > SAMPLE_WINDOW:
		_samples = _samples.slice(_samples.size() - SAMPLE_WINDOW)


## Reads BAND_COUNT logarithmically-spaced bands off the analyser, each mapped from magnitude to a
## 0..1 energy over DB_FLOOR dB of range. A magnitude of zero gives -inf dB, which clamps to 0.
func _read_bands() -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(BAND_COUNT)
	if _analyzer_inst == null:
		return out
	var ratio: float = FREQ_MAX / FREQ_MIN
	var low: float = FREQ_MIN
	for i: int in BAND_COUNT:
		var high: float = FREQ_MIN * pow(ratio, float(i + 1) / float(BAND_COUNT))
		var magnitude: float = _analyzer_inst.get_magnitude_for_frequency_range(low, high,
			AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_MAX).length()
		out[i] = clampf((DB_FLOOR + linear_to_db(magnitude)) / DB_FLOOR, 0.0, 1.0)
		low = high
	return out
