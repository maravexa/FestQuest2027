## Dormant-buffer dev harness — THROWAWAY, dev-only (Phase 2, inert). Loads the Phase-1 example
## species (TREE/SHRUB/CLUMP), bakes each into a single mesh (VegetationMeshBaker), and scatters a
## few hundred dormant instances of each into a VegetationMultiMeshPool with per-instance transform
## jitter + tint. Nothing in the live pipeline references this.
##
## ## How to run
##   1. Open ff27/dev/veg_dormant_buffer_harness.tscn in the Godot 4.6 editor (Compatibility renderer).
##   2. Run the current scene (F6).
##
## ## What to confirm (the developer, by eye)
##   * Tint channel: press 1 / 2 / 3 to switch A=STD_VERTEX, B=SHADER_COLOR, C=SHADER_CUSTOM live.
##     The block whose instances render as DISTINCT colours is a PASS for that channel under GL-Compat
##     (this is the in-context smoke test). All-one-colour / white / black = FAIL for that channel.
##   * Draw-call win: the readout shows "Instances: N / Buckets(draw calls): K" — thousands of plants
##     in a handful of draw calls is the dormant-tier win.
##   * Swap-remove integrity: press Space to toggle the stress loop (randomly removes + re-appends
##     instances every tick). Watch for flicker / ghosts / stuck instances — there should be none.
##     The status line also runs pool.verify_integrity() each tick and prints OK / FAIL.
extends Node3D

const PER_SPECIES: int = 350
const BAND_SPACING: float = 42.0
const BAND_HALF: float = 11.0
const STRESS_INTERVAL: float = 0.12
const STRESS_CHURN: int = 24

const SPECIES_PATHS: Array[String] = [
	"res://ff27/data/vegetation/grass_tuft_meadow.tres",  # CLUMP
	"res://ff27/data/vegetation/bush_redberry.tres",      # SHRUB
	"res://ff27/data/vegetation/tree_oak.tres",           # TREE
]

var _pool: VegetationMultiMeshPool
var _channel: int = VegetationTintChannel.DEFAULT_CHANNEL
# Persistent scatter spec so a channel switch re-appends identical instances.
var _scatter: Array = []           # [{species, position, tint}]
var _handles: Array[int] = []
var _stress: bool = false
var _accum: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _status: String = "integrity OK"
var _decomp: String = ""
var _info_label: Label
var _read_label: Label


func _ready() -> void:
	_rng.seed = 20270626
	_build_scatter_spec()
	_rebuild_pool()
	_add_camera()
	_add_light()
	_add_ui()


func _process(delta: float) -> void:
	if _stress and not _scatter.is_empty():
		_accum += delta
		if _accum >= STRESS_INTERVAL:
			_accum = 0.0
			_stress_tick()
	_update_readout()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match (event as InputEventKey).keycode:
		KEY_1:
			_set_channel(VegetationTintChannel.Channel.STD_VERTEX)
		KEY_2:
			_set_channel(VegetationTintChannel.Channel.SHADER_COLOR)
		KEY_3:
			_set_channel(VegetationTintChannel.Channel.SHADER_CUSTOM)
		KEY_SPACE:
			_stress = not _stress


# ── setup ──────────────────────────────────────────────────────────────────────

func _build_scatter_spec() -> void:
	_scatter.clear()
	for band: int in range(SPECIES_PATHS.size()):
		var species: VegetationSpecies = load(SPECIES_PATHS[band]) as VegetationSpecies
		if species == null:
			push_warning("Harness: could not load '%s'" % SPECIES_PATHS[band])
			continue
		var d: Dictionary = VegetationMeshBaker.inspect(species)
		_decomp += "  %s: %d MeshInstance3D / %d surface(s)%s\n" % [
			String(species.id), int(d.mesh_instances), int(d.surfaces),
			"  → merged" if bool(d.needs_merge) else "  → direct"]
		var cx: float = float(band) * BAND_SPACING
		for i: int in range(PER_SPECIES):
			var pos: Vector3 = Vector3(
				cx + _rng.randf_range(-BAND_HALF, BAND_HALF),
				0.0,
				_rng.randf_range(-BAND_HALF, BAND_HALF))
			_scatter.append({"species": species, "position": pos, "tint": _tint_for(species, i)})


func _rebuild_pool() -> void:
	if _pool != null and is_instance_valid(_pool):
		_pool.queue_free()
	_pool = VegetationMultiMeshPool.new(VegetationTintChannel.new(_channel))
	_pool.name = "DormantPool"
	add_child(_pool)
	# Re-seed so jitter is identical across channel switches.
	var jitter_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	jitter_rng.seed = 424242
	_handles.clear()
	for entry: Dictionary in _scatter:
		var h: int = _pool.append(entry.species, entry.position, entry.tint, jitter_rng)
		if h > 0:
			_handles.append(h)


func _set_channel(ch: int) -> void:
	if ch == _channel:
		return
	_channel = ch
	_rebuild_pool()


# ── stress (swap-remove churn) ──────────────────────────────────────────────────

func _stress_tick() -> void:
	var churn: int = mini(STRESS_CHURN, _handles.size())
	# Remove `churn` random live handles...
	for _k: int in range(churn):
		if _handles.is_empty():
			break
		var pick: int = _rng.randi_range(0, _handles.size() - 1)
		var h: int = _handles[pick]
		_handles.remove_at(pick)
		_pool.remove(h)
	# ...then re-append the same number from random scatter entries, keeping the count stable.
	for _k: int in range(churn):
		if _scatter.is_empty():
			break
		var e: Dictionary = _scatter[_rng.randi_range(0, _scatter.size() - 1)]
		var nh: int = _pool.append(e.species, e.position, e.tint, _rng)
		if nh > 0:
			_handles.append(nh)
	_status = "integrity OK" if _pool.verify_integrity() else "integrity FAIL — see errors"


# ── tint ────────────────────────────────────────────────────────────────────────

## A distinct, repeatable tint per instance: palette colour when the species has one (+ HSV jitter),
## otherwise a hue ramp so distinctness is visible during the colour test.
func _tint_for(species: VegetationSpecies, i: int) -> Color:
	var base: Color
	if not species.tint_palette.is_empty():
		base = species.tint_palette[i % species.tint_palette.size()]
	else:
		base = Color.from_hsv(fposmod(float(i) * 0.13, 1.0), 0.7, 0.85)
	var hj: Vector3 = species.hsv_jitter
	if hj == Vector3.ZERO:
		return base
	var h: float = fposmod(base.h + _rng.randf_range(-hj.x, hj.x), 1.0)
	var s: float = clampf(base.s + _rng.randf_range(-hj.y, hj.y), 0.0, 1.0)
	var v: float = clampf(base.v + _rng.randf_range(-hj.z, hj.z), 0.0, 1.0)
	return Color.from_hsv(h, s, v)


# ── scene furniture + UI ────────────────────────────────────────────────────────

func _add_camera() -> void:
	var center_x: float = float(SPECIES_PATHS.size() - 1) * BAND_SPACING * 0.5
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(center_x, 26.0, 64.0)
	add_child(cam)
	cam.look_at(Vector3(center_x, 2.0, 0.0), Vector3.UP)


func _add_light() -> void:
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	add_child(light)


func _add_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_info_label = Label.new()
	_info_label.position = Vector2(16.0, 12.0)
	_info_label.text = "[1]=A STD_VERTEX   [2]=B SHADER_COLOR   [3]=C SHADER_CUSTOM   [Space]=toggle swap-remove stress\nPASS for a channel = instances render as DISTINCT colours.   FAIL = all one colour / white / black."
	layer.add_child(_info_label)
	_read_label = Label.new()
	_read_label.position = Vector2(16.0, 64.0)
	layer.add_child(_read_label)
	var decomp_label: Label = Label.new()
	decomp_label.position = Vector2(16.0, 112.0)
	decomp_label.text = "GLB → single mesh (baker):\n" + _decomp
	layer.add_child(decomp_label)


func _update_readout() -> void:
	if _read_label == null or _pool == null:
		return
	_read_label.text = "Channel: %s\nInstances: %d  /  Buckets (draw calls): %d   |   Stress: %s   |   %s" % [
		_pool.tint_channel.channel_name(),
		_pool.live_count(), _pool.bucket_count(),
		"ON" if _stress else "off", _status]
