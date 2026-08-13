## shot_jukebox.gd — renders every Jukebox visualiser against real audio, writes a PNG of each, and
## reports what each one costs per frame. The companion to tools/verify_audio.gd: that one asserts a
## visualiser does not break, this one shows what it LOOKS like, which is the half no assertion can
## cover.
##
##     godot --script tools/shot_jukebox.gd            # needs a display; writes to OUT_DIR
##
## Two deliberate choices:
##   • It plays a real track through the panel and lets the panel's own analysis drive the display,
##     rather than pushing a synthetic feed. A smooth test curve makes every spectrum visualiser look
##     good; real music is lumpy, and that is what the contrast and smoothing constants have to be
##     tuned against.
##   • The frame rate is pinned to 60 with vsync off. Vsync would clamp the cost column to a flat
##     16.7 ms, while leaving the rate uncapped makes the per-frame delta tiny and every motion trail
##     sub-pixel — neither shows what a player would see.
##
## Run it after adding a visualiser, and before/after changing warp_field.gdshader — the shader is
## the only one whose cost scales with the size of the stage rather than with what it draws.
extends SceneTree

## Where the PNGs land. A scratch directory, not the project: these are diagnostics, not assets.
const OUT_DIR: String = "/tmp/claude-1001/-home-mara-git-FestQuest2027/7e8ccf89-9ffd-4ad4-b2ad-5c71e24a8197/scratchpad"

## Close to the real stage at 1920×1080, so the cost column means something.
const SIZE: Vector2i = Vector2i(1600, 860)

## Frames played before the capture, so the animated visualisers have developed and the spectrogram
## has filled, and frames timed after it for the cost column.
const WARMUP: int = 100
const TIMED: int = 120

## The track auditioned. Any id from AudioMgr.MUSIC.
const TRACK: StringName = &"battle"

var _frame: int = 0
var _started: bool = false
var _panel: Control = null
var _viewport: SubViewport = null


func _process(_delta: float) -> bool:
	_frame += 1
	if not _started and _frame >= 3:
		_started = true
		_setup()
		# _run is a coroutine that quits when it is done; quitting here would kill it mid-await.
		_run()
	return false


func _setup() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60

	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)

	# The stage is transparent, so without a backing colour the captures come out over whatever the
	# viewport happens to clear to rather than over the screen the panel really sits on.
	var backing: ColorRect = ColorRect.new()
	backing.color = Color(0.06, 0.06, 0.09)
	backing.size = Vector2(SIZE)
	_viewport.add_child(backing)

	var panel_script: GDScript = load("res://icons_tcg/ui/jukebox_panel.gd")
	_panel = panel_script.new() as Control
	_panel.size = Vector2(SIZE) - Vector2(48, 48)
	_panel.position = Vector2(24, 24)
	_viewport.add_child(_panel)


func _run() -> void:
	var list: Array = (_panel.get_script() as GDScript).visualizers()
	_panel.play_entry(TRACK)
	print("visualiser                cost (ms/frame)")
	for index: int in list.size():
		var entry: Dictionary = list[index]
		_panel._set_visualizer(index)
		# Alternated, so the captures also show that the palette reaches every visualiser.
		_panel._select_palette([0, 1, 5][index % 3], false)

		for _i: int in WARMUP:
			await process_frame
		var started: int = Time.get_ticks_usec()
		for _i: int in TIMED:
			await process_frame
		var per_frame: float = float(Time.get_ticks_usec() - started) / float(TIMED) / 1000.0

		await RenderingServer.frame_post_draw
		var image: Image = _viewport.get_texture().get_image()
		image.save_png("%s/vis_%02d_%s.png" % [OUT_DIR, index, entry["id"]])
		print("%-24s  %6.2f" % [entry["name"], per_frame])
	quit(0)
