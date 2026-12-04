## VideoSettings — central registry and persistence for the overworld's video / graphics
## options, edited from the pause menu's Video panel (OverworldVideoPanel).
##
## Mirrors KeybindManager's shape: a single source of truth, seeded from DEFAULTS, overlaid with
## per-user overrides loaded from disk, persisted on every change. Registered as an autoload so
## the values exist before any overworld scene reads them. Settings are stored globally (a device
## preference), not per profile — graphics options survive profile switches and a fresh first-run.
##
## Persisted to:  user://settings/video.json  → { "<key>": <value>, ... }
##
## Consumers (SkyClouds, WeatherSystem, DayNightCycle, ChunkManager) connect to `changed` and pull
## the current value through the typed getters; nothing else writes these settings directly. The
## window/resolution settings are applied straight to the DisplayServer here, since they have no
## per-scene consumer.
extends Node

## Emitted whenever a setting changes. An empty key (&"") means "all settings changed"
## (e.g. Reset to Defaults), so a listener can re-pull everything.
signal changed(key: StringName)

const SETTINGS_DIR: String = "user://settings/"
const SETTINGS_FILE: String = "user://settings/video.json"

## UI scale steps. Index 0 is Auto (resolved from the device — see auto_ui_scale); the rest are
## explicit multipliers applied to the window's `content_scale_factor`, which multiplies the whole
## canvas_items canvas. A HIGHER factor means BIGGER UI and correspondingly FEWER logical pixels to
## lay out in, which is the trade the player is making: a phone wants chunkier controls even at the
## cost of fitting less on screen, a large desktop monitor can want the opposite.
##
## This spans the range the game actually ships to: a 6" Android phone at the low end (where the
## 1080-tall reference canvas maps to a hand-sized screen) through to a 4K desktop panel.
const UI_SCALE_LABELS: Array[String] = ["Auto", "75%", "90%", "100%", "115%", "130%", "150%", "175%", "200%"]
const UI_SCALE_FACTORS: Array[float] = [0.0, 0.75, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]

## Windowed-mode resolution presets (cycled by the "Resolution" row; ignored while fullscreen).
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]

## Render distance is the chunk-ring radius the infinite map streams around the player. Higher =
## see further (and stream more chunks). The object cull distance scales off it (see cull_range).
const RENDER_DISTANCE_MIN: int = 1
const RENDER_DISTANCE_MAX: int = 5

## Chunk preload radius: how many chunk rings are built synchronously before the player's first
## frame (and, more usefully here, an optimisation-testing knob for how aggressively chunks are
## prebuilt ahead). 0 = only the player's own chunk.
const PRELOAD_MIN: int = 0
const PRELOAD_MAX: int = 4

## Shadow-quality steps for the sun DirectionalLight3D (index into these labels).
const SHADOW_LABELS: Array[String] = ["Off", "Low", "High"]

## Terrain mesh density tiers (index into these labels). Trades ground-mesh vertex count against
## the integrated-GPU triangle budget — each terrain system (finite overworld map, infinite chunk
## streamer, Empire Icon battlefield) maps this index to its own vertex spacing. Balanced is the
## shipped default; Conservative is the low-end fallback, High the smoothest.
const TERRAIN_DENSITY_LABELS: Array[String] = ["Conservative", "Balanced", "High"]

## Pavement lighting range and optional Rochester-only post effects.
const ROCHESTER_RENDER_LABELS: Array[String] = ["Performance", "Balanced", "High"]

## Ocean water quality tiers (index into these labels). Low = the tuned 1-draw-call plane + cheap shader
## FX only (foam churn, depth murk, sun sparkle). Mid adds a planar reflection + finer ripple detail.
## High adds a denser plane + foam-spray particles. Consumed by OceanRenderer / the ocean shader.
const WATER_QUALITY_LABELS: Array[String] = ["Low", "Mid", "High"]

## Tree-felling physics fidelity (index into these labels). Low = a felled palm trunk visually
## straightens into a perfect cylinder and falls with ONE straight capsule collider
## (Valheim-style, the cheapest). High = the trunk keeps its curve and the falling proxy carries a
## chain of capsules sampled along it, so the bend shapes how it tumbles and settles. Consumed by
## FallingTrunk / WorldHarvest.
const FELLING_LABELS: Array[String] = ["Low", "High"]

## Worker Threads tiers: how many background JobSystem STREAMING workers run (chunk streaming,
## terrain cooks, thumbnail/art decodes). Index 0 = Auto (scale with the CPU, capped — see
## worker_threads()); the explicit tiers are the player's floor-to-ceiling choice, 4 being the
## 4-core-minimum baseline and 32 headroom for big rigs and pathological streaming bursts.
const WORKER_LABELS: Array[String] = ["Auto", "4 (Low)", "8 (Medium)", "16 (High)", "32 (Ultra)"]
const WORKER_COUNTS: Array[int] = [0, 4, 8, 16, 32]  # 0 = the Auto sentinel

## Master quality-preset tiers. Index into these labels; -1 (past the end) is the "Custom" state the
## panel shows when the individual knobs no longer match any preset exactly (see current_preset).
const QUALITY_PRESET_LABELS: Array[String] = ["Low", "Medium", "High"]

## The master Low / Medium / High presets: a snapshot of every effect knob per tier (index 0 = Low,
## 1 = Medium, 2 = High). apply_preset() writes each key through set_value(); current_preset() reports
## which of these the live settings match exactly (or -1 = "Custom"). Additive-only: a preset drives
## the same per-effect keys the individual rows already edit — it never introduces new behaviour.
const PRESETS: Array[Dictionary] = [
	{  # 0 = Low
		&"water_quality": 0,
		&"rochester_rendering": 0,
		&"clouds": true,
		&"volumetric_clouds": false,
		&"weather": false,
		&"volumetric_fog": true,
		&"shadow_quality": 0,
		&"object_shadows": false,
		&"terrain_density": 0,
		&"glow": false,
		&"felling_fidelity": 0,
		&"worker_threads": 1,  # 4 workers — the 4-core-minimum floor
	},
	{  # 1 = Medium
		&"water_quality": 1,
		&"rochester_rendering": 1,
		&"clouds": true,
		&"volumetric_clouds": false,
		&"weather": true,
		&"volumetric_fog": true,
		&"shadow_quality": 0,
		&"object_shadows": false,
		&"terrain_density": 1,
		&"glow": true,
		&"felling_fidelity": 1,
		&"worker_threads": 2,  # 8 workers
	},
	{  # 2 = High
		&"water_quality": 2,
		&"rochester_rendering": 2,
		&"clouds": true,
		&"volumetric_clouds": true,
		&"weather": true,
		&"volumetric_fog": true,
		&"shadow_quality": 1,
		&"object_shadows": true,
		&"terrain_density": 2,
		&"glow": true,
		&"felling_fidelity": 1,
		&"worker_threads": 3,  # 16 workers
	},
]

## The settings and their shipped defaults. Defaults match the pre-existing behaviour, so a
## first run with no saved file behaves exactly as before (clouds + weather on, shadows off,
## render distance 2). Preload defaults to 2 so the whole initial render ring (terrain AND its
## scatter) is built synchronously at spawn — the player no longer watches the immediate chunks
## stream in (and pop their props) while first exploring.
const DEFAULTS: Dictionary = {
	"resolution_index": 2,   # 1920×1080
	"fullscreen": false,
	"ui_scale": 0,           # Auto — resolved per device (see auto_ui_scale)
	"render_distance": 2,
	"preload_radius": 2,
	"clouds": true,
	"volumetric_clouds": false,   # opt-in (high-perf): realistic layered sky clouds vs low-poly puffs
	"weather": true,
	"volumetric_fog": false,      # opt-in (high-perf): horizon haze blurring the sea into the sky
	"shadow_quality": 0,     # Off
	"object_shadows": false,
	"terrain_density": 1,    # Balanced
	"water_quality": 1,      # Mid
	"rochester_rendering": 1, # scoped Rochester post and lighting tier
	"glow": true,            # bloom/glow pass (Low preset drops it for the cheapest fill-rate)
	"felling_fidelity": 1,   # High — keep the curved trunks (the shipped look), better colliders
	"worker_threads": 0,     # Auto — scale the JobSystem pool with the CPU
}

## The ordered key list the Video panel renders (so the UI order is defined here, once).
const ORDER: Array[StringName] = [
	&"resolution_index", &"fullscreen", &"ui_scale", &"render_distance", &"preload_radius",
	&"worker_threads",
	&"clouds", &"volumetric_clouds", &"weather", &"volumetric_fog",
	&"shadow_quality", &"object_shadows", &"terrain_density", &"water_quality", &"rochester_rendering",
	&"glow", &"felling_fidelity",
]

## Human label shown for each row.
const LABELS: Dictionary = {
	&"resolution_index": "Resolution",
	&"fullscreen": "Fullscreen",
	&"ui_scale": "UI Scale",
	&"render_distance": "Render Distance",
	&"preload_radius": "Chunk Preload",
	&"clouds": "Clouds",
	&"volumetric_clouds": "Volumetric Clouds",
	&"weather": "Weather",
	&"volumetric_fog": "Volumetric Fog",
	&"shadow_quality": "Shadow Quality",
	&"object_shadows": "Object Shadows",
	&"terrain_density": "Terrain Density",
	&"water_quality": "Water Quality",
	&"rochester_rendering": "Rochester Rendering",
	&"glow": "Glow / Bloom",
	&"felling_fidelity": "Tree Felling Physics",
	&"worker_threads": "Worker Threads",
}

## Profiler groups whose meshes object-shadow toggling walks over (the streamed/scattered content).
## Reuses ProfilerGroups' constants so a rename can't silently orphan the walk.
const SHADOW_GROUPS: Array[StringName] = [
	ProfilerGroups.VEGETATION, ProfilerGroups.PROPS, ProfilerGroups.BUILDINGS,
	ProfilerGroups.NPCS, ProfilerGroups.TERRAIN,
]

## The GeometryInstance3D shadow walker, loaded by PATH at run time rather than named as a class.
## See _shadow_applier() for why the indirection exists.
const SHADOW_APPLIER_PATH: String = "res://ff27/scripts/shadow_caster_applier.gd"

## key -> current value. The live source of truth, persisted on change.
var _values: Dictionary = {}

## Memoised ShadowCasterApplier script; null until the first overworld shadow refresh asks for it.
var _shadow_applier_script: GDScript = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed_defaults()
	_load_overrides()
	# Window/resolution and UI scale are the settings with no per-scene consumer, so they are
	# applied straight away. UI scale waits a frame: the root Window has to exist before its
	# content_scale_factor can be written.
	_apply_window()
	apply_ui_scale.call_deferred()


# ---------------------------------------------------------------------------
# Startup
# ---------------------------------------------------------------------------

func _seed_defaults() -> void:
	for key: StringName in DEFAULTS:
		_values[key] = DEFAULTS[key]


func _load_overrides() -> void:
	if not FileAccess.file_exists(SETTINGS_FILE):
		return
	var file: FileAccess = FileAccess.open(SETTINGS_FILE, FileAccess.READ)
	if file == null:
		push_warning("VideoSettings: cannot read '%s'" % SETTINGS_FILE)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed as Dictionary
	for key: Variant in data:
		var k: StringName = StringName(str(key))
		if _values.has(k):
			# Coerce to the default's type so a hand-edited / JSON-roundtripped file (booleans
			# survive, but ints arrive as floats) lands back on the right type.
			_values[k] = _coerce(k, data[key])


## Coerces a loaded value to the type of its default (bools stay bools, numbers become ints).
func _coerce(key: StringName, value: Variant) -> Variant:
	var default: Variant = DEFAULTS[key]
	if default is bool:
		return bool(value)
	if default is int:
		return int(value)
	return value


# ---------------------------------------------------------------------------
# Public read API
# ---------------------------------------------------------------------------

func get_value(key: StringName) -> Variant:
	return _values.get(key, DEFAULTS.get(key))

func is_clouds_enabled() -> bool:
	return bool(get_value(&"clouds"))

## Volumetric (realistic layered) clouds — opt-in for high-performance systems. Only meaningful when
## clouds are enabled: it swaps the low-poly SkyClouds puffs for the sky shader's fbm cloud layers.
func is_volumetric_clouds_enabled() -> bool:
	return bool(get_value(&"volumetric_clouds"))

## Volumetric fog (horizon haze) — opt-in for high-performance systems. Boosts the depth fog and adds
## a sky-shader horizon band so the sea and sky blur together at the ocean horizon.
func is_volumetric_fog_enabled() -> bool:
	return bool(get_value(&"volumetric_fog"))

func is_weather_enabled() -> bool:
	return bool(get_value(&"weather"))

func render_distance() -> int:
	return clampi(int(get_value(&"render_distance")), RENDER_DISTANCE_MIN, RENDER_DISTANCE_MAX)

func preload_radius() -> int:
	return clampi(int(get_value(&"preload_radius")), PRELOAD_MIN, PRELOAD_MAX)

func shadow_quality() -> int:
	return clampi(int(get_value(&"shadow_quality")), 0, SHADOW_LABELS.size() - 1)

func object_shadows_enabled() -> bool:
	return bool(get_value(&"object_shadows"))

## Whether the glow / bloom post pass runs. Off on the Low preset so the cheapest tier drops the
## bloom fill-rate cost entirely (consumed by DayNightCycle when it applies the environment).
func glow_enabled() -> bool:
	return bool(get_value(&"glow"))

## Terrain density tier (0 = Conservative, 1 = Balanced, 2 = High). Consumed by the three terrain
## systems to pick their vertex spacing at (re)generation time.
func terrain_density() -> int:
	return clampi(int(get_value(&"terrain_density")), 0, TERRAIN_DENSITY_LABELS.size() - 1)

## Ocean water quality tier (0 = Low, 1 = Mid, 2 = High). Consumed by OceanRenderer (plane density,
## reflection, foam particles) and the ocean shader (which FX branches are live).
func water_quality() -> int:
	return clampi(int(get_value(&"water_quality")), 0, WATER_QUALITY_LABELS.size() - 1)

func rochester_rendering() -> int:
	return clampi(int(get_value(&"rochester_rendering")),0,ROCHESTER_RENDER_LABELS.size()-1)

## Tree-felling physics fidelity tier (0 = Low, 1 = High). See FELLING_LABELS.
func felling_fidelity() -> int:
	return clampi(int(get_value(&"felling_fidelity")), 0, FELLING_LABELS.size() - 1)

## True on the High felling tier: curved trunks fall with a curve-following capsule chain instead
## of straightening onto a single capsule.
func felling_high() -> bool:
	return felling_fidelity() >= 1

## The requested background (JobSystem STREAMING) worker count. Auto scales with the CPU —
## cores minus two (one for the main thread, one for the reserved minigame worker), clamped
## to [4, 16]: past ~16 the main-thread finalize (node creation from results) becomes the
## bottleneck, so Auto stops there and 32 stays an explicit opt-in. Explicit tiers return
## their count as chosen; the 4-thread floor holds even below 4 cores (JobSystem warns and
## runs oversubscribed on degraded hardware — the jobs are short and mostly I/O-interleaved).
func worker_threads() -> int:
	var idx: int = clampi(int(get_value(&"worker_threads")), 0, WORKER_COUNTS.size() - 1)
	if idx == 0:
		return clampi(OS.get_processor_count() - 2, 4, 16)
	return clampi(WORKER_COUNTS[idx], 4, 32)

## Object cull distance for streamed scatter, derived from render distance. At the default render
## distance (2) this lands near 210 units — the reach the day fog density is tuned against
## (WorldBuilder.VEG_VISIBILITY_RANGE / DayNightCycle), so the cull pop hides in the haze — and it
## always sits comfortably inside the loaded chunk ring. Higher render distances extend the reach
## (the player's opt-in for seeing further) and the ring grows with it.
func cull_range() -> float:
	return 90.0 + float(render_distance()) * 60.0


# ---------------------------------------------------------------------------
# Public write API (Video panel)
# ---------------------------------------------------------------------------

## Sets `key` to `value`, persists, applies the window settings if relevant, and signals. No-op for
## an unmanaged key or a value that doesn't change anything.
func set_value(key: StringName, value: Variant) -> void:
	if not _values.has(key):
		return
	value = _coerce(key, value)
	if _values[key] == value:
		return
	_values[key] = value
	_save()
	if key == &"resolution_index" or key == &"fullscreen":
		_apply_window()
	elif key == &"ui_scale":
		apply_ui_scale()
	changed.emit(key)


## Advances `key` to its next option (wrapping), the one interaction the Video panel rows offer.
func cycle(key: StringName) -> void:
	match key:
		&"resolution_index":
			set_value(key, (int(get_value(key)) + 1) % RESOLUTIONS.size())
		&"render_distance":
			set_value(key, _wrap_step(int(get_value(key)), RENDER_DISTANCE_MIN, RENDER_DISTANCE_MAX))
		&"preload_radius":
			set_value(key, _wrap_step(int(get_value(key)), PRELOAD_MIN, PRELOAD_MAX))
		&"shadow_quality":
			set_value(key, (int(get_value(key)) + 1) % SHADOW_LABELS.size())
		&"terrain_density":
			set_value(key, (int(get_value(key)) + 1) % TERRAIN_DENSITY_LABELS.size())
		&"water_quality":
			set_value(key, (int(get_value(key)) + 1) % WATER_QUALITY_LABELS.size())
		&"rochester_rendering":
			set_value(key,(rochester_rendering()+1)%ROCHESTER_RENDER_LABELS.size())
		&"felling_fidelity":
			set_value(key, (int(get_value(key)) + 1) % FELLING_LABELS.size())
		&"worker_threads":
			set_value(key, (int(get_value(key)) + 1) % WORKER_LABELS.size())
		&"ui_scale":
			set_value(key, (int(get_value(key)) + 1) % UI_SCALE_LABELS.size())
		&"fullscreen", &"clouds", &"volumetric_clouds", &"weather", &"volumetric_fog", &"object_shadows", &"glow":
			set_value(key, not bool(get_value(key)))


## Steps `v` up by one, wrapping back to `lo` after `hi`.
func _wrap_step(v: int, lo: int, hi: int) -> int:
	return lo if v >= hi else v + 1


## Restores every setting to its shipped default. Persists, re-applies the window, and signals once
## with an empty key so a listening panel rebuilds every row in one pass.
func reset_all() -> void:
	_seed_defaults()
	_save()
	_apply_window()
	changed.emit(&"")


## Applies a master quality preset (0 = Low, 1 = Medium, 2 = High), writing every effect knob it
## covers through set_value(). Each set_value() persists and emits `changed(key)` for the keys that
## actually move, so listeners (DayNightCycle, the Video panel rows) update exactly as if the player
## had cycled each row by hand. Out-of-range levels are ignored.
func apply_preset(level: int) -> void:
	if level < 0 or level >= PRESETS.size():
		return
	var preset: Dictionary = PRESETS[level]
	for key: StringName in preset:
		set_value(key, preset[key])


## Reports which master preset the live settings match exactly (0 = Low, 1 = Medium, 2 = High), or
## -1 = "Custom" when at least one covered knob diverges from every preset. This is how the panel's
## quality selector shows "Custom" the moment a power user tweaks an individual row.
func current_preset() -> int:
	for level: int in range(PRESETS.size()):
		var preset: Dictionary = PRESETS[level]
		var matches: bool = true
		for key: StringName in preset:
			if _values.get(key) != preset[key]:
				matches = false
				break
		if matches:
			return level
	return -1


# ---------------------------------------------------------------------------
# Display helpers (Video panel labels)
# ---------------------------------------------------------------------------

func label_for(key: StringName) -> String:
	return str(LABELS.get(key, str(key)))

## The current value rendered for the panel's row button.
func display_value(key: StringName) -> String:
	match key:
		&"resolution_index":
			var r: Vector2i = RESOLUTIONS[clampi(int(get_value(key)), 0, RESOLUTIONS.size() - 1)]
			return "%d × %d" % [r.x, r.y]
		&"render_distance":
			return "%d chunks" % render_distance()
		&"preload_radius":
			return "%d rings" % preload_radius()
		&"shadow_quality":
			return SHADOW_LABELS[shadow_quality()]
		&"terrain_density":
			return TERRAIN_DENSITY_LABELS[terrain_density()]
		&"water_quality":
			return WATER_QUALITY_LABELS[water_quality()]
		&"rochester_rendering":
			return ROCHESTER_RENDER_LABELS[rochester_rendering()]
		&"felling_fidelity":
			return FELLING_LABELS[felling_fidelity()]
		&"worker_threads":
			var idx: int = clampi(int(get_value(key)), 0, WORKER_LABELS.size() - 1)
			if idx == 0:
				return "Auto (%d)" % worker_threads()
			return WORKER_LABELS[idx]
		&"ui_scale":
			var ui_idx: int = clampi(int(get_value(key)), 0, UI_SCALE_LABELS.size() - 1)
			if ui_idx == 0:
				return "Auto (%d%%)" % roundi(auto_ui_scale() * 100.0)
			return UI_SCALE_LABELS[ui_idx]
		&"fullscreen", &"clouds", &"volumetric_clouds", &"weather", &"volumetric_fog", &"object_shadows", &"glow":
			return "On" if bool(get_value(key)) else "Off"
	return str(get_value(key))


# ---------------------------------------------------------------------------
# UI scale
# ---------------------------------------------------------------------------

## The scale actually in force: the chosen step, or auto_ui_scale() when the setting is Auto.
func ui_scale() -> float:
	var idx: int = clampi(int(get_value(&"ui_scale")), 0, UI_SCALE_FACTORS.size() - 1)
	if idx == 0:
		return auto_ui_scale()
	return UI_SCALE_FACTORS[idx]

## What Auto resolves to on this device.
##
## A desktop needs no correction: the canvas_items stretch is `keep_height` against a 1080-tall
## reference, so a 1440p or 4K monitor already renders the UI at the same PROPORTION of the screen
## it does at 1080p — only sharper. A phone is the case that breaks, because the same proportion of
## a 6" screen is physically tiny, so Auto scales up with the panel's density.
func auto_ui_scale() -> float:
	if not DisplayServer.is_touchscreen_available():
		return 1.0
	var dpi: float = float(DisplayServer.screen_get_dpi())
	if dpi >= 380.0:
		return 1.5
	if dpi >= 240.0:
		return 1.3
	return 1.15

## Pushes the resolved scale onto the root window. `content_scale_factor` multiplies the whole
## canvas, so this is the one write that resizes every control and every glyph at once.
## Guarded for headless (no window) and for being called before the tree exists.
func apply_ui_scale() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var win: Window = get_window()
	if win == null:
		return
	win.content_scale_factor = ui_scale()


# ---------------------------------------------------------------------------
# Apply (window / object shadows)
# ---------------------------------------------------------------------------

## Applies the window mode + resolution to the DisplayServer. Fullscreen ignores the resolution
## preset (the desktop resolution is used); windowed sets the chosen preset and recentres. Guarded
## so it is a harmless no-op on a headless / server display driver.
func _apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if bool(get_value(&"fullscreen")):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var res: Vector2i = RESOLUTIONS[clampi(int(get_value(&"resolution_index")), 0, RESOLUTIONS.size() - 1)]
	DisplayServer.window_set_size(res)
	# Recentre on the current screen.
	var screen: int = DisplayServer.window_get_current_screen()
	var screen_pos: Vector2i = DisplayServer.screen_get_position(screen)
	var screen_size: Vector2i = DisplayServer.screen_get_size(screen)
	DisplayServer.window_set_position(screen_pos + (screen_size - res) / 2)


## Walks the live scene tree and sets cast_shadow on every scattered/streamed mesh to match the
## Object Shadows setting. Called by DayNightCycle when the setting (or shadow quality) changes —
## a rare, manual toggle, so the one-off walk over the content groups is acceptable. Newly streamed
## content reads object_shadows_enabled() at spawn (ChunkManager / WorldBuilder), so this only has
## to fix up what already exists.
func apply_object_shadows_to_tree(tree: SceneTree) -> void:
	var applier: GDScript = _shadow_applier()
	if applier == null:
		return
	applier.apply_to_tree(tree, SHADOW_GROUPS, object_shadows_enabled())


## Applies the current Object Shadows setting to a single freshly-spawned subtree. The spawners
## (ChunkManager / WorldBuilder) call this at spawn so streamed content matches the setting at birth
## without waiting for the next tree-wide refresh.
func apply_object_shadows_to(node: Node) -> void:
	var applier: GDScript = _shadow_applier()
	if applier == null:
		return
	applier.apply_to(node, object_shadows_enabled())


## The GeometryInstance3D walker, resolved at RUN time and memoised.
##
## VideoSettings is an autoload, so it is parsed at boot in every build — including the Icons TCG
## standalone, which runs on a `disable_3d=yes` engine template where naming GeometryInstance3D is a
## compile error (see BuildProfile.has_3d). A `preload()` or a bare `ShadowCasterApplier` reference
## here would be resolved at PARSE time and take the whole boot down, so the path is a string and the
## load is deferred to the first call — which, in a build with no 3D, never comes: the only callers
## are DayNightCycle, WorldBuilder and ChunkManager, all overworld-only.
func _shadow_applier() -> GDScript:
	if not BuildProfile.has_3d():
		return null
	if _shadow_applier_script == null:
		_shadow_applier_script = load(SHADOW_APPLIER_PATH) as GDScript
	return _shadow_applier_script


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

func _save() -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS_DIR)
	var file: FileAccess = FileAccess.open(SETTINGS_FILE, FileAccess.WRITE)
	if file == null:
		push_warning("VideoSettings: cannot write '%s'" % SETTINGS_FILE)
		return
	file.store_string(JSON.stringify(_values, "\t"))
	file.close()
