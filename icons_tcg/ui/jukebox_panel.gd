## JukeboxPanel — the Jukebox tab of the Player Profile screen (Profile / Stats / Achievements /
## Gallery / **Jukebox** / Settings). The audio counterpart of the concept-art gallery: a browser of
## every sound the game can play, with a live visualisation of whatever is playing.
##
## Layout is a fixed 80 / 20 split: the visualiser stage on the left, the file browser on the right.
## Both the browser and the control block beneath the stage fold away (CollapsiblePanel), so the
## visualiser can be given the entire tab and then brought back without losing any panel state.
## The browser filters between MUSIC and EFFECTS and lists the registered clips grouped by folder;
## clicking one plays it.
##
## What it browses is AudioMgr's REGISTRY, not the assets/audio/ folder tree. The registry is the set
## of clips the game can actually address (see docs/systems/audio.md — everything is played by StringName id,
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
## PALETTES are the second ◀ ▶ selector, and they are orthogonal to the first: every visualiser draws
## from the same two colours (`accent` / `accent_dim`), so a palette repaints whichever one is up
## without either knowing about the other. The list is Default (the screen's gold) followed by one
## palette per guild of every season the profile has UNLOCKED — the same season gate every other menu
## asks (StatsMgr), so a palette can never advertise a season the player has not reached. CYCLE walks
## the list on a timer, HOLD is how long a palette stays up, and FADE is how long it takes to become
## the next one; the crossfade runs on the colours themselves, so it works for a modded visualiser
## that has never heard of palettes.
##
## MENU MUSIC is the toggle for the ambient loop the rest of the game keeps running. Auditioning a
## music clip already displaces it for the duration, but auditioning a sound EFFECT does not — the
## loop plays under it, which is right for judging a clip in context and wrong for judging it at all.
## The toggle silences it until it is switched back on (or the tab is left, which restores it).
##
## Hosted by PlayerProfileController as one of its tab pages, so like the Gallery it carries no
## heading, background, or Back button.
class_name JukeboxPanel
extends Control

## Audio popups use the panel as a radio: only unlocked music is listed and selection replaces the
## live soundtrack through AudioMgr. The profile Jukebox keeps its full audition/effects behavior.
var radio_mode: bool = false
var compact_radio := false
var _transport_play: Button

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

## Onset detection. Flux is the mean RISE in band energy since the last frame — a hit shows up in it
## while a sustained chord does not — and a beat is a frame whose flux stands out against the recent
## past. The threshold is a multiple of the running mean rather than a fixed level, because a fixed
## one is either deaf on a quiet track or constantly firing on a loud one.
const FLUX_WINDOW: int = 43          # ~0.7 s of history at 60 Hz
const BEAT_THRESHOLD: float = 1.8    # flux must exceed this multiple of the running mean
const BEAT_FLOOR: float = 0.004      # …and this absolute floor, so near-silence cannot "beat"
const BEAT_LOCKOUT: float = 0.12     # seconds before another beat may fire (~500 BPM ceiling)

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
	{"id": &"radial", "name": "Radial Spectrum", "script": "res://icons_tcg/ui/jukebox/vis_radial_spectrum.gd"},
	{"id": &"ring", "name": "Circular Wave", "script": "res://icons_tcg/ui/jukebox/vis_circular_wave.gd"},
	{"id": &"kaleido", "name": "Kaleidoscope", "script": "res://icons_tcg/ui/jukebox/vis_kaleidoscope.gd"},
	{"id": &"vector", "name": "Vectorscope", "script": "res://icons_tcg/ui/jukebox/vis_vectorscope.gd"},
	{"id": &"pulse", "name": "Pulse Rings", "script": "res://icons_tcg/ui/jukebox/vis_pulse_rings.gd"},
	{"id": &"splash", "name": "Particle Splash", "script": "res://icons_tcg/ui/jukebox/vis_particle_splash.gd"},
	{"id": &"tunnel", "name": "Starfield Tunnel", "script": "res://icons_tcg/ui/jukebox/vis_starfield.gd"},
	{"id": &"waterfall", "name": "Spectrogram", "script": "res://icons_tcg/ui/jukebox/vis_waterfall.gd"},
]

## Visualisations added at run time via register_visualizer() — the mod seam. Static, so a mod can
## register at load time without holding a reference to a live panel.
static var _custom_visualizers: Array[Dictionary] = []

## Height of every switch in the footer control grid, and of the browser column's action buttons.
## Comfortably above UITouch's 48 px finger target and well above the 40/32 px these used to be,
## but not the 80 px a one-control-per-row layout needed: the grid is THREE columns wide now, so
## the same five switches cost two short rows instead of five tall ones. The visualiser stage is
## the point of this screen and has to stay the biggest thing on it.
const CONTROL_HEIGHT: int = 56
## Widths inside one control cell. Fixed rather than content-sized so every cell's caption, arrows
## and value line up column-to-column across the grid.
const CAPTION_WIDTH: int = 88
const ARROW_WIDTH: int = 50
const CELL_MIN_WIDTH: int = 250
## Floor for the visualiser stage, so a short window squeezes the controls rather than the art.
const STAGE_MIN_HEIGHT: int = 220

## Palette cycling: how long a palette holds before the next one takes over, in seconds, and how long
## that handover takes. Both are player-set from the footer; these are the defaults and the bounds
## the ◀ ▶ steppers move between.
const HOLD_DEFAULT: float = 15.0
const HOLD_MIN: float = 5.0
const HOLD_MAX: float = 120.0
const HOLD_STEP: float = 5.0

const FADE_DEFAULT: float = 2.0
## Zero is a legal fade — an instant snap is what a fast cycle wants — so the transition maths has to
## survive a zero divisor rather than assuming a duration.
const FADE_MIN: float = 0.0
const FADE_MAX: float = 10.0
const FADE_STEP: float = 0.5

## Value floors/targets applied to an authored guild colour before it is drawn with. Brightness is
## the card's business and legibility is ours: the authored set spans pure black (Redfang's accent)
## to bone white (Black Banner's), and both of those are unreadable as a trace on a near-black stage.
const PALETTE_PRIMARY_VALUE: float = 0.9
const PALETTE_SECONDARY_VALUE: float = 0.5
const PALETTE_SECONDARY_ALPHA: float = 0.55

## Below this saturation an accent colour carries no identity once it is dimmed (pure black, bone
## white, pearl), and the guild's fill colour is used for the secondary instead.
const PALETTE_MIN_SATURATION: float = 0.15

## The Rainbow palette. Its two colours are not a fixed pair like every other palette's: the hue
## walks the wheel, and the secondary sits RAINBOW_SPREAD of a turn behind the primary. That spread
## is what makes it an actual rainbow rather than one colour cycling — a visualiser ramps between
## its two colours, so holding them apart on the wheel puts a slice of spectrum across the figure.
const RAINBOW_PERIOD: float = 14.0        # seconds for a full turn of the wheel
## Kept under half a turn so the hue-wheel ramp has an unambiguous shortest arc between the two.
const RAINBOW_SPREAD: float = 0.42        # how far behind the primary the secondary sits, 0..1
const RAINBOW_SATURATION: float = 0.85
const RAINBOW_SECONDARY_VALUE: float = 0.8
## Higher than the guild palettes' dim alpha: both ends of this palette are meant to be seen, and
## fading one of them out would leave a single-hue display with a ghost.
const RAINBOW_SECONDARY_ALPHA: float = 0.75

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
## True while a music audition is holding the ambient loop off — the loop comes back when the
## audition ends.
var _suppressed_ambient: bool = false
## True while the player has silenced the ambient loop with the MENU MUSIC toggle. It outranks
## _suppressed_ambient: an audition ending must never undo a deliberate silence.
var _menu_music_off: bool = false
var _menu_music_button: Button = null

## The visualiser stage.
## The fold wrapper around the now-playing line + control grid beneath the stage. Kept so the
## panel can query/drive the fold (see set_controls_collapsed).
var _controls_wrap: CollapsiblePanel = null
var _stage: PanelContainer = null
## The stage's own stylebox, kept so the frame can be tinted with the palette without rebuilding it.
var _stage_style: StyleBoxFlat = null
var _visualizer: JukeboxVisualizer = null
var _visualizer_index: int = 0
var _visualizer_label: Label = null
var _now_playing: Label = null

## Palettes: { id, name, primary, secondary }. Rebuilt whenever the tab takes over, since a season
## can be unlocked while the panel is alive.
var _palettes: Array[Dictionary] = []
var _palette_index: int = 0
var _palette_label: Label = null

## The colours actually being drawn with, and the crossfade that is moving them. `_fade_elapsed` < 0
## means no transition is running.
var _primary: Color = MenuStyle.COIN_GOLD
var _secondary: Color = STAGE_BORDER
var _fade_from_primary: Color = MenuStyle.COIN_GOLD
var _fade_from_secondary: Color = STAGE_BORDER
var _fade_elapsed: float = -1.0

## Cycling state and its two player-set durations.
var _cycle_enabled: bool = false
## Where the Rainbow palette's hue has got to, 0..1 around the wheel.
var _rainbow_phase: float = 0.0
var _hold_elapsed: float = 0.0
var _hold_seconds: float = HOLD_DEFAULT
var _fade_seconds: float = FADE_DEFAULT
var _cycle_button: Button = null
var _hold_label: Label = null
var _fade_label: Label = null

## False until the saved preferences have been applied, so building the panel (and restoring into
## it) cannot write its own defaults back over what the player saved.
var _prefs_ready: bool = false

## The analysis effects, installed on the Master bus only while this tab is visible.
var _analyzer: AudioEffectSpectrumAnalyzer = null
var _analyzer_inst: AudioEffectSpectrumAnalyzerInstance = null
var _capture: AudioEffectCapture = null

## Rolling mono PCM window fed to the visualiser, and the same window as L/R pairs.
var _samples: PackedFloat32Array = PackedFloat32Array()
var _stereo: PackedVector2Array = PackedVector2Array()

## Onset detection state: last frame's bands (to difference against) and a rolling window of recent
## flux values (to compare this frame against, so the threshold follows the material).
var _prev_bands: PackedFloat32Array = PackedFloat32Array()
var _flux_history: PackedFloat32Array = PackedFloat32Array()
## Seconds left before another beat may fire.
var _beat_lockout: float = 0.0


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
	for toggle: Signal in [DevTools.button_visible_changed, DevTools.deck_editor_enabled_changed, DevTools.card_editor_enabled_changed]:
		toggle.connect(func(_enabled: bool) -> void:
			if not DevTools.is_dev_tools_enabled() and str(_playing_id).begins_with("elements_private/"): stop_playback()
			_build_entries()
			_rebuild_list())
	if radio_mode:
		AudioMgr.music_changed.connect(_on_radio_music_changed)
		_playing_id = AudioMgr.current_music()
		_refresh_entry_highlight()
		_refresh_now_playing()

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
func _private_elements_provider() -> Script:
	var path := "res://mods/iconic_elements/scripts/semantic_av.gd"
	return load(path) if ResourceLoader.exists(path) else null

func _build_entries() -> void:
	_entries.clear()
	for id: StringName in AudioMgr.music_ids(true):
		var path: String = AudioMgr.music_path(id)
		_entries.append({
			"id": id, "kind": "music", "title": AudioMgr.music_title(id),
			"group": AudioMgr.music_group(id), "path": path,
		})
	for id: StringName in AudioMgr.sound_ids():
		var path: String = AudioMgr.sound_path(id)
		_entries.append({
			"id": id, "kind": "sfx", "title": String(id).capitalize(),
			# The folder under sfx/ is the grouping: assets/audio/sfx/<group>/<file>.ogg.
			"group": path.get_base_dir().get_file(), "path": path,
		})

	var provider := _private_elements_provider()
	if provider != null: _entries.append_array(provider.jukebox_entries())


func _build_ui() -> void:
	var root: HBoxContainer = HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 16)
	add_child(root)

	root.add_child(_build_stage())
	var browser: Control = _build_browser()
	root.add_child(browser)
	# The browser folds to a slim slice (see CollapsiblePanel), giving the visualiser the full
	# width; its filter / playing state lives on this controller and survives the fold. The control
	# block below the stage folds the same way (downward), so the two together hand the visualiser
	# the whole tab — the point of both folds.
	if compact_radio:
		browser.hide()
		var fit := func() -> void: custom_minimum_size.y = root.get_combined_minimum_size().y
		root.minimum_size_changed.connect(fit)
		fit.call_deferred()
	else: CollapsiblePanel.wrap(browser, false)

	_build_palettes()
	_select_palette(0, false)
	_set_visualizer(0)
	_restore_prefs()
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
	_stage_style = MenuStyle.popup_panel_stylebox(STAGE_BORDER)
	_stage.add_theme_stylebox_override("panel", _stage_style)
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The stage is the only child of this column that expands, so it takes every pixel the
	# now-playing line and the control grid do not — and never drops below STAGE_MIN_HEIGHT.
	_stage.custom_minimum_size = Vector2(0, 80 if compact_radio else STAGE_MIN_HEIGHT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_stage)

	# Now-playing line + every switch, as ONE block so they fold together: with the browser also
	# folded (see _build_ui) the visualiser then has the entire tab. The stage is the column's only
	# expanding child, so whatever this block gives up it takes.
	var deck: VBoxContainer = VBoxContainer.new()
	deck.add_theme_constant_override("separation", 10)
	column.add_child(deck)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	deck.add_child(footer)

	_now_playing = Label.new()
	_now_playing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_now_playing.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_now_playing.clip_text = true
	_now_playing.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_now_playing.add_theme_font_size_override("font_size", UITouch.font_px(20))
	_now_playing.add_theme_color_override("font_color", MenuStyle.COIN_GOLD)
	footer.add_child(_now_playing)

	if compact_radio:
		var row := Control.new()
		row.name = "RadioFooter"
		deck.add_child(row)
		var center := CenterContainer.new()
		center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(center)
		var transport := HBoxContainer.new()
		transport.name = "RadioTransport"
		center.add_child(transport)
		var chrome := preload("res://shared/ui/audio_transport.gd")
		transport.add_child(chrome.button("◀", "Previous track", _step_track.bind(-1)))
		_transport_play = chrome.button("▶", "Play / pause battle music", _toggle_music)
		transport.add_child(_transport_play)
		transport.add_child(chrome.button("▶|", "Next track", _step_track.bind(1)))
		var selectors := VBoxContainer.new()
		selectors.name = "RadioSelectors"
		selectors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(selectors)
		_visualizer_label = _radio_selector(selectors, "Visualization", _step_visualizer)
		_palette_label = _radio_selector(selectors, "Palette", _step_palette)
		selectors.add_theme_constant_override("separation", 4)
		var arrange := func() -> void:
			# Two measured selector rows; transport shares the palette's baseline.
			var selector_height := selectors.get_combined_minimum_size().y
			var transport_height := transport.get_combined_minimum_size().y
			var narrow := row.size.x < 600
			row.custom_minimum_size.y = selector_height + (transport_height + 4 if narrow else 0)
			center.position = Vector2(0, 0 if narrow else selector_height-transport_height)
			center.size = Vector2(row.size.x, transport_height)
			var width := minf(436, row.size.x if narrow else row.size.x / 3.0)
			selectors.position = Vector2(row.size.x-width, transport_height+4 if narrow else 0)
			selectors.size = Vector2(width,selector_height)
		row.resized.connect(arrange)
		selectors.minimum_size_changed.connect(arrange)
		transport.minimum_size_changed.connect(arrange)
		arrange.call_deferred()
		UITextStandard.attach(_now_playing, UITextStandard.Role.BODY, {"base_size":20,"keep_color":true})
	else:
		var controls := _build_control_grid()
		deck.add_child(controls)
		_controls_wrap = CollapsiblePanel.wrap_edge(deck, CollapsiblePanel.Edge.BOTTOM)
	return column


func _radio_selector(parent: Control, caption: String, step: Callable) -> Label:
	var row := HBoxContainer.new()
	row.name = caption + "Selector"
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var chrome := preload("res://shared/ui/audio_transport.gd")
	row.add_child(chrome.button("◀", "Previous " + caption.to_lower(), step.bind(-1)))
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.tooltip_text = caption
	UITextStandard.attach(label, UITextStandard.Role.BODY, {"base_size":18,"keep_color":true})
	row.add_child(label)
	row.add_child(chrome.button("▶", "Next " + caption.to_lower(), step.bind(1)))
	return label


## The stage footer's control block: every switch the jukebox offers, in a THREE-COLUMN grid of
## self-contained cells — caption ◀ value ▶ — so the five of them cost two short rows.
##
## It was one four-column grid with a row per switch plus a spanning cycle button, which lined up
## nicely but stood ~450 px tall and ate the visualiser stage above it. Same alignment, a fifth of
## the height: each cell is built identically, so the captions, arrows and values still land in the
## same places across every column.
func _build_control_grid() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_SHRINK_END
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)

	_visualizer_label = _add_control_cell(grid, "VISUALS", func(step: int) -> void: _step_visualizer(step))
	_palette_label = _add_control_cell(grid, "PALETTE", func(step: int) -> void: _step_palette(step))

	# The cycle toggle takes the third cell of the first row: it is the palette switch's companion
	# (it rotates through them), so it belongs beside it rather than under everything.
	_cycle_button = Button.new()
	_cycle_button.tooltip_text = "Rotate through every unlocked palette"
	MenuStyle.style_menu_button(_cycle_button, 16, 0, CONTROL_HEIGHT)
	_cycle_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cycle_button.custom_minimum_size = Vector2(CELL_MIN_WIDTH, UITouch.button_height(CONTROL_HEIGHT))
	_cycle_button.clip_text = true
	_cycle_button.pressed.connect(func() -> void: set_cycle_enabled(not _cycle_enabled))
	grid.add_child(_cycle_button)

	_hold_label = _add_control_cell(grid, "HOLD", func(step: int) -> void:
		set_hold_seconds(_hold_seconds + float(step) * HOLD_STEP))
	_fade_label = _add_control_cell(grid, "FADE", func(step: int) -> void:
		set_fade_seconds(_fade_seconds + float(step) * FADE_STEP))

	_refresh_cycle_button()
	_refresh_duration_labels()
	return grid


## One grid cell: caption ◀ value ▶ on a single line. Returns the centre label so the caller can
## keep writing the live value into it.
func _add_control_cell(grid: GridContainer, caption: String, step: Callable) -> Label:
	var cell: HBoxContainer = HBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.custom_minimum_size = Vector2(CELL_MIN_WIDTH, 0)
	cell.add_theme_constant_override("separation", 6)
	grid.add_child(cell)

	var cap: Label = _make_caption(caption)
	cap.custom_minimum_size = Vector2(CAPTION_WIDTH, UITouch.button_height(CONTROL_HEIGHT))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cell.add_child(cap)

	var prev: Button = _make_small_button("◀", ARROW_WIDTH, CONTROL_HEIGHT)
	prev.pressed.connect(func() -> void: step.call(-1))
	cell.add_child(prev)

	var label: Label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size = Vector2(0, UITouch.button_height(CONTROL_HEIGHT))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	label.add_theme_color_override("font_color", TAB_IDLE_COLOR)
	cell.add_child(label)

	var next: Button = _make_small_button("▶", ARROW_WIDTH, CONTROL_HEIGHT)
	next.pressed.connect(func() -> void: step.call(1))
	cell.add_child(next)
	return label


## The dim little word that names a control.
func _make_caption(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", UITouch.font_px(14))
	label.add_theme_color_override("font_color", Color(0.62, 0.62, 0.7))
	return label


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
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MenuStyle.style_menu_button(btn, 16, 0, CONTROL_HEIGHT)
		var kind: String = String(entry["kind"])
		btn.pressed.connect(func() -> void: _set_filter(kind))
		_filter_buttons.append(btn)
		filter_row.add_child(btn)
	filter_row.visible = not radio_mode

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
	stop.tooltip_text = "Stop the current music" if radio_mode else "Stop the auditioned clip"
	MenuStyle.style_menu_button(stop, 16, 0, CONTROL_HEIGHT)
	stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stop.pressed.connect(stop_playback)
	column.add_child(stop)

	# Beneath STOP because it is the other half of the same question — STOP silences what the jukebox
	# is playing, this silences what the rest of the game is playing under it.
	_menu_music_button = Button.new()
	_menu_music_button.tooltip_text = "Silence the game's ambient menu loop while you listen"
	MenuStyle.style_menu_button(_menu_music_button, 16, 0, CONTROL_HEIGHT)
	_menu_music_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_music_button.pressed.connect(func() -> void: set_menu_music_enabled(_menu_music_off))
	column.add_child(_menu_music_button)
	_menu_music_button.visible = not radio_mode
	_refresh_menu_music_button()

	return column


## An arrow button for one grid row. Width and height are parameters so a caller can match the
## grid's columns; every footer control passes ARROW_WIDTH x CONTROL_HEIGHT.
func _make_small_button(text: String, width: int, height: int = CONTROL_HEIGHT) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	MenuStyle.style_menu_button(btn, 18 if height >= 40 else 15, width, height)
	# Touch floors both dimensions (a 36x32 stepper arrow is unusable under a finger); the
	# stacked-pair layout concern above is a desktop-density concern, so desktop keeps the
	# authored size.
	btn.custom_minimum_size = Vector2(UITouch.min_target(float(width)), UITouch.button_height(height))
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
	label.add_theme_font_size_override("font_size", UITouch.font_px(15))
	label.add_theme_color_override("font_color", Color(0.62, 0.62, 0.7))
	return label


## One clip row. The tooltip carries the id and the source path, so the browser doubles as the answer
## to "which file is this?" when a placeholder needs replacing (see docs/systems/audio.md).
func _make_entry_button(entry: Dictionary) -> Button:
	var btn: Button = Button.new()
	btn.text = String(entry["title"])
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
	if radio_mode:
		AudioMgr.play_music(id, AMBIENT_FADE)
		return
	var is_music: bool = String(entry["kind"]) == "music"
	var stream: AudioStream
	if entry.has("elements_clip"):
		var provider := _private_elements_provider()
		stream = provider.jukebox_stream(str(entry.elements_clip)) if provider != null else null
	else:
		stream = AudioMgr.get_music_stream(id) if is_music else AudioMgr.get_sound_stream(id)
	if stream == null:
		push_warning("JukeboxPanel: '%s' has no loadable stream" % id)
		return

	# Two music tracks at once is never right: hand the ambient loop off while auditioning, and
	# remember it so _hand_back() can put it back. Auditioning an EFFECT hands it straight back —
	# the ambient loop is not in the way of a one-shot, and the alternative is a screen that stays
	# silent after a music audition until the player thinks to press STOP. (Both branches are no-ops
	# when the MENU MUSIC toggle is off: there is no loop left to displace or to hand back.)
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
	AudioMgr.play_stream(_player)
	_playing_id = id
	_refresh_entry_highlight()
	_refresh_now_playing()


## Stops the audition and restores the ambient loop it displaced.
func stop_playback() -> void:
	if radio_mode:
		AudioMgr.stop_music(AMBIENT_FADE)
		return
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
	if compact_radio:
		_now_playing.text = "%s · %s · %s" % [AudioMgr.music_title(_playing_id), AudioMgr.music_artist(_playing_id), AudioMgr.music_album(_playing_id)]
		_now_playing.tooltip_text = _now_playing.text
		_transport_play.text = "▶" if AudioMgr.music_paused else "Ⅱ"
		return
	var suffix: String = "  (looping)" if String(entry.get("kind", "")) == "music" else ""
	# "▶" rather than a music note: the project font has no ♪ glyph and renders it as tofu, while the
	# triangle is the same one the visualiser selector's arrows already draw from.
	_now_playing.text = "▶  %s%s" % [String(entry.get("title", _playing_id)), suffix]
	_now_playing.add_theme_color_override("font_color", _primary)

func _on_radio_music_changed(track_id: StringName) -> void:
	if not radio_mode:
		return
	_playing_id = track_id
	_refresh_entry_highlight()
	_refresh_now_playing()


## Puts back the ambient track this tab stopped, if it stopped one. A deliberate silence outranks it:
## the track id is kept so the MENU MUSIC toggle can still put it back later.
func _restore_ambient() -> void:
	if not _suppressed_ambient:
		return
	_suppressed_ambient = false
	if _menu_music_off:
		return
	if _restore_track != &"":
		AudioMgr.play_music(_restore_track, AMBIENT_FADE)
	_restore_track = &""


## The MENU MUSIC toggle: silences the game's ambient loop so the jukebox is the only thing making a
## noise, and puts it back on the way out. Turning it back ON while a music clip is auditioning does
## NOT restart the loop — that would be the two-tracks-at-once the audition path exists to avoid; it
## hands the restore back to the audition, which performs it when it stops.
func set_menu_music_enabled(enabled: bool) -> void:
	if enabled != _menu_music_off:
		return
	_menu_music_off = not enabled
	if _menu_music_off:
		if AudioMgr.current_music() != &"":
			_restore_track = AudioMgr.current_music()
			AudioMgr.stop_music(AMBIENT_FADE)
		# Whatever the audition was holding is now held by the toggle instead.
		_suppressed_ambient = false
	elif _restore_track != &"":
		if _is_auditioning_music():
			_suppressed_ambient = true
		else:
			AudioMgr.play_music(_restore_track, AMBIENT_FADE)
			_restore_track = &""
	_refresh_menu_music_button()


func _is_auditioning_music() -> bool:
	if _playing_id == &"":
		return false
	return String(_find_entry(_playing_id).get("kind", "")) == "music"


func _refresh_menu_music_button() -> void:
	if _menu_music_button == null:
		return
	_menu_music_button.text = "MENU MUSIC: OFF" if _menu_music_off else "MENU MUSIC: ON"
	var colour: Color = Color(0.72, 0.72, 0.78) if _menu_music_off else MenuStyle.COIN_GOLD
	_menu_music_button.add_theme_color_override("font_color", colour)
	_menu_music_button.add_theme_color_override("font_pressed_color", colour)
	_menu_music_button.add_theme_color_override("font_hover_color", colour.lightened(0.2))


# ---------------------------------------------------------------------------
# Visualiser selection
# ---------------------------------------------------------------------------

func _step_visualizer(delta: int) -> void:
	var count: int = visualizers().size()
	if count <= 1:
		return
	_set_visualizer(posmod(_visualizer_index + delta, count))
	_save_prefs()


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
	_stage.add_child(_visualizer)
	_visualizer_index = index
	if _visualizer_label != null:
		_visualizer_label.text = String(entry["name"])
	# A freshly built visualiser starts on the base class's gold; hand it the live palette before its
	# first frame so swapping visualisation mid-cycle doesn't flash the default.
	_apply_palette()


# ---------------------------------------------------------------------------
# Palettes
# ---------------------------------------------------------------------------

## Every palette the player can pick: Default (this screen's gold) followed by one per guild of every
## season the profile has UNLOCKED, in season order. Season gating goes through StatsMgr like every
## other menu's, so the selector can never advertise a season the player has not reached.
##
## A guild's palette is its card FILL colour as the primary and its ACCENT colour as the secondary,
## each pushed to a fixed brightness — see _lit()/_dimmed() for why the authored values cannot be
## used raw. Called again on every take-over, because a season can be unlocked while this panel is
## alive (the dev console does exactly that); the current selection is kept by id across the rebuild.
func _build_palettes() -> void:
	var previous: StringName = _palettes[_palette_index]["id"] if _palette_index < _palettes.size() else &"default"
	_palettes.clear()
	_palettes.append({
		"id": &"default", "name": "Default Gold",
		"primary": MenuStyle.COIN_GOLD, "secondary": STAGE_BORDER,
	})
	# Rainbow is the one palette that is not a fixed pair: its colours are rewritten every frame by
	# _advance_rainbow(). It sits with Default rather than with the guilds because it belongs to no
	# season and is always available.
	_palettes.append({
		"id": &"rainbow", "name": "Rainbow", "rainbow": true,
		"primary": Color.from_hsv(0.0, RAINBOW_SATURATION, 1.0, 1.0),
		"secondary": Color.from_hsv(RAINBOW_SPREAD, RAINBOW_SATURATION, RAINBOW_SECONDARY_VALUE,
			RAINBOW_SECONDARY_ALPHA),
	})
	for season: int in _unlocked_seasons():
		for guild: int in Constants.GUILD_SEASON_MAP:
			if Constants.GUILD_SEASON_MAP[guild] != season:
				continue
			var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, MenuStyle.COIN_GOLD)
			var accent: Color = Constants.GUILD_ALT_COLORS.get(guild, fill)
			_palettes.append({
				"id": StringName("guild_%d" % guild),
				"name": String(Constants.GUILD_DISPLAY_NAMES.get(guild, "Guild %d" % guild)),
				"primary": _lit(fill),
				# An accent with no colour left in it (Redfang's black, Black Banner's bone white)
				# says nothing once dimmed — that guild's fill carries the identity instead.
				"secondary": _dimmed(accent if accent.s >= PALETTE_MIN_SATURATION else fill),
			})

	# Keep the player on the palette they picked. If it is gone — a profile switch can take a season
	# back — fall to Default and snap, since there is nothing left to fade from.
	for i: int in _palettes.size():
		if _palettes[i]["id"] == previous:
			_palette_index = i
			_refresh_palette_label()
			return
	_select_palette(0, false)


## The seasons whose guilds may appear, newest gate first: StatsMgr owns the per-profile unlock, and
## it is reached through the tree rather than by its global identifier (see PlayerProfileController —
## the ProfileMgr autoload cluster's cyclic dependency makes the compile-time identifier unreliable).
## A missing manager falls back to S25, which every profile has.
func _unlocked_seasons() -> Array:
	var stats: Node = get_node_or_null("/root/StatsMgr")
	if stats == null:
		return [Constants.Season.S25]
	return stats.get_unlocked_seasons()


## An authored guild colour brightened to draw the trace/bar tops with. Brightness is the card's
## business and legibility is ours: several fills are near-black by design (Shadow Legion, Black
## Banner, MercNet), which is right on a card face and invisible on a near-black stage.
func _lit(colour: Color) -> Color:
	var out: Color = colour
	out.v = maxf(colour.v, PALETTE_PRIMARY_VALUE)
	out.a = 1.0
	return out


## The dim end of the gradient. Value is SET rather than floored — a bright authored accent has to
## come down exactly as far as a black one has to come up, or the "dim" colour outshines the primary.
func _dimmed(colour: Color) -> Color:
	var out: Color = colour
	out.v = PALETTE_SECONDARY_VALUE
	out.a = PALETTE_SECONDARY_ALPHA
	return out


## Stepped BY HAND, which is the only palette change that is remembered — the cycle calls
## _select_palette directly, and saving on every rotation would mean the tab reopens on wherever the
## rotation happened to be when the player walked away rather than on the palette they chose.
func _step_palette(delta: int) -> void:
	if _palettes.size() <= 1:
		return
	_select_palette(posmod(_palette_index + delta, _palettes.size()))
	_save_prefs()


## Moves to the palette at `index`, crossfading from whatever is on screen (or snapping, when the
## panel is being built or the player has set FADE to zero). Restarts the cycle's hold either way, so
## picking a palette by hand gives it a full turn before the rotation moves on.
func _select_palette(index: int, animate: bool = true) -> void:
	if index < 0 or index >= _palettes.size():
		return
	_palette_index = index
	_hold_elapsed = 0.0
	_fade_from_primary = _primary
	_fade_from_secondary = _secondary
	if animate and _fade_seconds > 0.0:
		_fade_elapsed = 0.0
	else:
		_fade_elapsed = -1.0
		_primary = _palettes[index]["primary"]
		_secondary = _palettes[index]["secondary"]
		_apply_palette()
	_refresh_palette_label()


## Drives the crossfade and the cycle timer. The hold only starts counting once a transition has
## landed, so HOLD means "how long this palette is up", not "how long until the next one starts".
func _advance_palette(delta: float) -> void:
	if _palettes.is_empty():
		return
	_advance_rainbow(delta)
	if _fade_elapsed >= 0.0:
		_fade_elapsed += delta
		var t: float = 1.0 if _fade_seconds <= 0.0 else clampf(_fade_elapsed / _fade_seconds, 0.0, 1.0)
		# Ease in and out: a linear colour ramp reads as a hard start and a hard stop.
		var eased: float = t * t * (3.0 - 2.0 * t)
		_primary = _fade_from_primary.lerp(_palettes[_palette_index]["primary"], eased)
		_secondary = _fade_from_secondary.lerp(_palettes[_palette_index]["secondary"], eased)
		_apply_palette()
		if t >= 1.0:
			_fade_elapsed = -1.0
			_hold_elapsed = 0.0
		return
	if not _cycle_enabled or _palettes.size() <= 1:
		return
	_hold_elapsed += delta
	if _hold_elapsed >= _hold_seconds:
		_select_palette(posmod(_palette_index + 1, _palettes.size()))


## Walks the Rainbow palette's hue and writes the result back into its entry. Written into the entry
## rather than straight onto the live colours because the entry is what everything else reads: a
## crossfade INTO rainbow lerps towards it every frame and so follows the hue as it moves, and a
## crossfade OUT of it starts from wherever the hue had got to. Only when rainbow is the settled
## palette are the live colours taken from it directly.
func _advance_rainbow(delta: float) -> void:
	var index: int = _rainbow_index()
	if index < 0:
		return
	_rainbow_phase = fposmod(_rainbow_phase + delta / RAINBOW_PERIOD, 1.0)
	var entry: Dictionary = _palettes[index]
	entry["primary"] = Color.from_hsv(_rainbow_phase, RAINBOW_SATURATION, 1.0, 1.0)
	entry["secondary"] = Color.from_hsv(fposmod(_rainbow_phase - RAINBOW_SPREAD, 1.0),
		RAINBOW_SATURATION, RAINBOW_SECONDARY_VALUE, RAINBOW_SECONDARY_ALPHA)
	if index == _palette_index and _fade_elapsed < 0.0:
		_primary = entry["primary"]
		_secondary = entry["secondary"]
		_apply_palette()


## Position of the Rainbow palette in the list, or -1 if it is not there (a custom list, or one
## built before this palette existed).
func _rainbow_index() -> int:
	for i: int in _palettes.size():
		if bool(_palettes[i].get("rainbow", false)):
			return i
	return -1


## Pushes the live colours at everything that wears them: the visualiser, the stage frame, and the
## now-playing line. Called every frame of a transition, so it must stay allocation-free — the
## stylebox is mutated in place rather than rebuilt.
func _apply_palette() -> void:
	if _visualizer != null:
		_visualizer.accent = _primary
		_visualizer.accent_dim = _secondary
		# Only while Rainbow is the SETTLED palette. Mid-crossfade the two colours belong to
		# different palettes and are not an arc of anything, so the ramp goes back to a plain mix.
		_visualizer.palette_wheel = _fade_elapsed < 0.0 and _palette_index == _rainbow_index()
	if _stage_style != null:
		_stage_style.border_color = _secondary
	if _now_playing != null and _playing_id != &"":
		_now_playing.add_theme_color_override("font_color", _primary)


func _refresh_palette_label() -> void:
	if _palette_label == null:
		return
	_palette_label.text = String(_palettes[_palette_index]["name"]) if _palette_index < _palettes.size() else ""


## Folds the control block under the stage away (or back), the same fold its chevron drives. Public
## so a host — or a future full-screen hotkey — can hand the visualiser the tab without reaching
## into the wrapper.
func set_controls_collapsed(value: bool) -> void:
	if _controls_wrap != null:
		_controls_wrap.set_collapsed(value)


## True while the control block is folded away.
func are_controls_collapsed() -> bool:
	return _controls_wrap != null and _controls_wrap.is_collapsed()


## Starts or stops the rotation. Enabling it gives the current palette a full hold before the first
## handover rather than jumping immediately — the toggle is not a "next" button.
func set_cycle_enabled(enabled: bool) -> void:
	if enabled == _cycle_enabled:
		return
	_cycle_enabled = enabled
	_hold_elapsed = 0.0
	_refresh_cycle_button()
	_save_prefs()


func set_hold_seconds(seconds: float) -> void:
	_hold_seconds = clampf(snappedf(seconds, HOLD_STEP), HOLD_MIN, HOLD_MAX)
	_refresh_duration_labels()
	_save_prefs()


func set_fade_seconds(seconds: float) -> void:
	_fade_seconds = clampf(snappedf(seconds, FADE_STEP), FADE_MIN, FADE_MAX)
	_refresh_duration_labels()
	_save_prefs()


func _refresh_cycle_button() -> void:
	if _cycle_button == null:
		return
	_cycle_button.text = "CYCLE: ON" if _cycle_enabled else "CYCLE: OFF"
	var colour: Color = MenuStyle.COIN_GOLD if _cycle_enabled else TAB_IDLE_COLOR
	_cycle_button.add_theme_color_override("font_color", colour)
	_cycle_button.add_theme_color_override("font_pressed_color", colour)
	_cycle_button.add_theme_color_override("font_hover_color", colour.lightened(0.2))


func _refresh_duration_labels() -> void:
	if _hold_label != null:
		_hold_label.text = "%ds" % int(round(_hold_seconds))
	if _fade_label != null:
		# Zero is a legal setting and "0.0s" reads like a broken control, so it says what it does.
		_fade_label.text = "Instant" if _fade_seconds <= 0.0 else "%.1fs" % _fade_seconds


# ---------------------------------------------------------------------------
# Preferences — visualiser, palette and cycle settings in the Icons plugin save payload
# ---------------------------------------------------------------------------

## Restores what the player last had up. Both selections are stored and matched by ID rather than by
## index, because the lists they index into are not stable: a mod can register a visualiser, and the
## palette list grows and shrinks with the profile's season unlocks. An id that no longer resolves
## leaves the built-in default in place instead of landing on whatever now occupies that slot.
func _restore_prefs() -> void:
	var store: Node = _prefs_store()
	if store != null:
		var prefs: Dictionary = store.get_jukebox_prefs()
		if not prefs.is_empty():
			set_hold_seconds(float(prefs.get("hold", HOLD_DEFAULT)))
			set_fade_seconds(float(prefs.get("fade", FADE_DEFAULT)))
			set_cycle_enabled(bool(prefs.get("cycle", false)))
			_select_by_id(StringName(str(prefs.get("visualizer", ""))),
				StringName(str(prefs.get("palette", ""))))
	# Only from here on does a change write back — the restore itself must not, and neither must
	# anything the constructor did on the way to this point.
	_prefs_ready = true


## Applies a saved visualiser and palette id, ignoring either if it no longer exists.
func _select_by_id(visualizer_id: StringName, palette_id: StringName) -> void:
	var list: Array[Dictionary] = visualizers()
	for i: int in list.size():
		if list[i]["id"] == visualizer_id:
			_set_visualizer(i)
			break
	for i: int in _palettes.size():
		if _palettes[i]["id"] == palette_id:
			_select_palette(i, false)
			break


## Writes the current settings back to the Icons plugin save payload. This does NOT touch the disk: the
## manager's payload is collected by the plugin save pipeline whenever the game saves, so keeping it
## current costs one dictionary write per button press.
func _save_prefs() -> void:
	if not _prefs_ready:
		return
	var store: Node = _prefs_store()
	if store == null:
		return
	var list: Array[Dictionary] = visualizers()
	var visualizer_id: String = str(list[_visualizer_index]["id"]) if _visualizer_index < list.size() else ""
	var palette_id: String = str(_palettes[_palette_index]["id"]) if _palette_index < _palettes.size() else ""
	store.set_jukebox_prefs({
		"visualizer": visualizer_id,
		"palette": palette_id,
		"cycle": _cycle_enabled,
		"hold": _hold_seconds,
		"fade": _fade_seconds,
	})


## IconsSaveManager, reached through the tree so the panel still builds (unsaved) without it — the
## Jukebox is also instantiated by tools/verify_audio.gd and by mods.
func _prefs_store() -> Node:
	return get_node_or_null("/root/IconsSaveManager")


# ---------------------------------------------------------------------------
# Analysis — installed on the Master bus only while this tab is on screen
# ---------------------------------------------------------------------------

func _on_visibility_changed() -> void:
	if visible:
		_take_over()
	else:
		_hand_back()


## Entering the tab: note what the ambient loop is (so an audition can hand it back), refresh the
## palettes against the profile's season unlocks, install the analysis effects, and start feeding the
## visualiser.
func _take_over() -> void:
	_build_entries()
	_rebuild_list()
	if not radio_mode:
		_restore_track = AudioMgr.current_music()
	else:
		_playing_id = AudioMgr.current_music()
	_build_palettes()
	_install_effects()
	set_process(true)


## Leaving the tab (or being freed): stop the audition, restore the ambient loop, and take the
## analysis effects back off the Master bus. Leaving them installed would tax every screen in the
## game for a tab nobody is looking at. The MENU MUSIC silence is released here too — it is scoped to
## the jukebox, and a player who leaves must not find the rest of the game mute.
func _hand_back() -> void:
	set_process(false)
	if _player != null and not radio_mode:
		_player.stop()
	if not radio_mode:
		_playing_id = &""
	if _menu_music_off and not radio_mode:
		_menu_music_off = false
		_suppressed_ambient = true
		_refresh_menu_music_button()
	if not radio_mode:
		_restore_ambient()
	_remove_effects()
	_samples = PackedFloat32Array()
	_stereo = PackedVector2Array()
	_prev_bands = PackedFloat32Array()
	_flux_history = PackedFloat32Array()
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


func _process(delta: float) -> void:
	# Palettes advance whatever the audio is doing (and whether or not a visualiser built), so the
	# cycle keeps time across a silence rather than freezing mid-transition.
	_advance_palette(delta)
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
		_prev_bands = flat
		_visualizer.stereo = PackedVector2Array()
		_visualizer.flux = 0.0
		_visualizer.beat = false
		_visualizer.push_analysis(flat, PackedFloat32Array(), 0.0)
		return
	var bands: PackedFloat32Array = _read_bands()
	var peak: float = 0.0
	for value: float in bands:
		peak = maxf(peak, value)
	# The extra feeds are set as fields rather than passed as arguments: push_analysis() is the mod
	# seam, and adding parameters to it would break every visualiser written against the old one.
	_visualizer.stereo = _stereo
	_detect_onset(bands, delta)
	_visualizer.push_analysis(bands, _samples, peak)


## Drains the capture buffer into the rolling windows, oldest samples falling off the front. The
## stereo pairs are kept alongside the downmix rather than instead of it: almost every visualiser
## wants one mono trace, and the two that want the stereo image cannot reconstruct it from a sum.
func _pull_samples() -> void:
	if _capture == null:
		return
	var available: int = _capture.get_frames_available()
	if available <= 0:
		return
	var frames: PackedVector2Array = _capture.get_buffer(available)
	for frame: Vector2 in frames:
		_samples.append((frame.x + frame.y) * 0.5)
		_stereo.append(frame)
	if _samples.size() > SAMPLE_WINDOW:
		_samples = _samples.slice(_samples.size() - SAMPLE_WINDOW)
		_stereo = _stereo.slice(_stereo.size() - SAMPLE_WINDOW)


## Spectral flux onset detection, written onto the visualiser as `flux` (0..1) and `beat`.
##
## Flux is the mean RISE in band energy since the last frame — a struck note shows up in it, a
## sustained one does not, which is the difference between "loud" (already available as `peak`) and
## "a hit just landed". A beat is a frame whose flux stands out against the running mean of the last
## FLUX_WINDOW frames; the threshold has to be relative like that, because a fixed one is deaf on a
## quiet track and fires every frame on a loud one. `flux` is normalised against the same mean, so a
## visualiser gets a usable 0..1 on any material rather than a number it has to calibrate itself.
func _detect_onset(bands: PackedFloat32Array, delta: float) -> void:
	var count: int = bands.size()
	var rise: float = 0.0
	for i: int in count:
		var previous: float = _prev_bands[i] if i < _prev_bands.size() else 0.0
		rise += maxf(0.0, bands[i] - previous)
	rise = rise / float(maxi(count, 1))
	_prev_bands = bands

	var mean: float = 0.0
	for value: float in _flux_history:
		mean += value
	mean = mean / float(maxi(_flux_history.size(), 1))

	_beat_lockout = maxf(_beat_lockout - delta, 0.0)
	var is_beat: bool = (
		_flux_history.size() >= FLUX_WINDOW
		and rise > mean * BEAT_THRESHOLD
		and rise > BEAT_FLOOR
		and _beat_lockout <= 0.0
	)
	if is_beat:
		_beat_lockout = BEAT_LOCKOUT

	# Appended AFTER the comparison, so a frame is never measured against itself.
	_flux_history.append(rise)
	if _flux_history.size() > FLUX_WINDOW:
		_flux_history = _flux_history.slice(_flux_history.size() - FLUX_WINDOW)

	_visualizer.flux = clampf(rise / maxf(mean * BEAT_THRESHOLD, BEAT_FLOOR), 0.0, 1.0)
	_visualizer.beat = is_beat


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

func _step_track(direction: int) -> void:
	var ids := AudioMgr.music_ids(true)
	if ids.is_empty(): return
	var index := ids.find(AudioMgr.current_music())
	AudioMgr.play_music(ids[posmod(index+direction,ids.size())])
func _toggle_music() -> void:
	if AudioMgr.current_music()==&"": _step_track(1)
	else: AudioMgr.set_music_paused(not AudioMgr.music_paused)
