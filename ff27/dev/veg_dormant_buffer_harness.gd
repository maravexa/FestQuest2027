## Dormant-buffer dev harness — THROWAWAY, dev-only (Phase 2 + Phase 4a, inert). Loads the Phase-1
## example species (TREE/SHRUB/CLUMP), bakes each into a single mesh (VegetationMeshBaker), and scatters
## thousands of dormant instances across a region SPANNING MANY SPATIAL CELLS into a
## VegetationMultiMeshPool. Nothing in the live pipeline references this.
##
## ## How to run
##   1. Open ff27/dev/veg_dormant_buffer_harness.tscn in the Godot 4.6 editor (Compatibility renderer).
##   2. Run the current scene (F6).
##
## ## Controls / what to confirm (the developer, by eye)
##   * Move the observer: W/A/S/D pan, Q/E down/up. Fly toward/away from the field and confirm DISTANT
##     cell-buckets STOP RENDERING (visibility_range + per-cell custom_aabb). The readout shows
##     "Buckets/Instances: total vs visible" — visible should drop as you fly away (Phase-4a payoff).
##   * Tint channel: 1 / 2 / 3 = A STD_VERTEX / B SHADER_COLOR / C SHADER_CUSTOM (live). The block whose
##     instances render as DISTINCT colours is a PASS under GL-Compat (the in-context smoke test).
##   * Cell size: C cycles 64 / 96 / 192 m and re-buckets — watch the bucket count and cull granularity
##     trade off (smaller = tighter cull, more buckets).
##   * Swap-remove stress: Space toggles a churn loop (random remove + re-append); confirm no flicker /
##     ghosts / stuck instances; the status line runs verify_integrity() each tick.
##   * Promotion (Phase 4c): P toggles promotion — near dormant instances become live Harvestable* nodes
##     (from active_scene), far ones demote back. VISUAL confirmation is DEFERRED this sprint (editor
##     unavailable); the headless veg_promotion_test.gd carries correctness. Mutually exclusive with the
##     swap-remove stress (which bypasses the manager).
extends Node3D

const PER_SPECIES: int = 800
const REGION: float = 600.0          # scatter over x∈[0,REGION], z∈[-REGION,0] (many cells wide)
const CELL_SIZES: Array[float] = [64.0, 96.0, 192.0]
const CAM_SPEED: float = 70.0
const STRESS_INTERVAL: float = 0.12
const STRESS_CHURN: int = 24

const SPECIES_PATHS: Array[String] = [
	"res://ff27/data/vegetation/grass_tuft_meadow.tres",  # CLUMP
	"res://ff27/data/vegetation/bush_redberry.tres",      # SHRUB
	"res://ff27/data/vegetation/tree_oak.tres",           # TREE
]

var _pool: VegetationMultiMeshPool
var _channel: int = VegetationTintChannel.DEFAULT_CHANNEL
var _cell_idx: int = 1                # default index → 96.0
var _scatter: Array = []             # [{species, position, tint}]
var _handles: Array[int] = []
var _stress: bool = false
var _accum: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _status: String = "integrity OK"
var _decomp: String = ""
var _cam: Camera3D
var _read_label: Label
# Phase 4c — promotion lifecycle (deferred-visual this sprint; the headless logic test carries correctness).
var _mgr: VegetationPromotionManager
var _adapter: VegetationSpeciesAdapter
var _profile: VegetationProfile
var _promote: bool = false


func _ready() -> void:
	_rng.seed = 20270626
	_adapter = VegetationSpeciesAdapter.new()
	_profile = load("res://ff27/data/vegetation/vegetation_profile_quality.tres") as VegetationProfile
	if _profile == null:
		_profile = VegetationProfile.new()
	_build_scatter_spec()
	_rebuild_pool()
	_add_camera()
	_add_light()
	_add_ui()


func _process(delta: float) -> void:
	_move_camera(delta)
	if _stress and not _scatter.is_empty():
		_accum += delta
		if _accum >= STRESS_INTERVAL:
			_accum = 0.0
			_stress_tick()
	if _promote and _mgr != null:
		_mgr.update_active_set(_cam.global_position)  # near instances become live Harvestable* nodes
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
		KEY_C:
			_cell_idx = (_cell_idx + 1) % CELL_SIZES.size()
			_rebuild_pool()
		KEY_SPACE:
			_stress = not _stress
			if _stress:
				_promote = false
		KEY_P:
			_promote = not _promote
			if _promote:
				_stress = false


# ── setup ──────────────────────────────────────────────────────────────────────

func _build_scatter_spec() -> void:
	_scatter.clear()
	_decomp = ""
	for band: int in range(SPECIES_PATHS.size()):
		var species: VegetationSpecies = load(SPECIES_PATHS[band]) as VegetationSpecies
		if species == null:
			push_warning("Harness: could not load '%s'" % SPECIES_PATHS[band])
			continue
		var d: Dictionary = VegetationMeshBaker.inspect(species)
		_decomp += "  %s: %d MeshInstance3D / %d surface(s)%s\n" % [
			String(species.id), int(d.mesh_instances), int(d.surfaces),
			"  → merged" if bool(d.needs_merge) else "  → direct"]
		for i: int in range(PER_SPECIES):
			var pos: Vector3 = Vector3(_rng.randf_range(0.0, REGION), 0.0, _rng.randf_range(-REGION, 0.0))
			_scatter.append({"species": species, "position": pos, "tint": _tint_for(species, i)})


func _rebuild_pool() -> void:
	if _pool != null and is_instance_valid(_pool):
		_pool.queue_free()
	if _mgr != null and is_instance_valid(_mgr):
		_mgr.queue_free()
	_pool = VegetationMultiMeshPool.new(VegetationTintChannel.new(_channel), CELL_SIZES[_cell_idx])
	_pool.name = "DormantPool"
	add_child(_pool)
	_mgr = VegetationPromotionManager.new()
	_mgr.name = "PromoMgr"
	add_child(_mgr)
	_mgr.configure(_pool, _adapter, _profile)
	var cs: float = CELL_SIZES[_cell_idx]
	var jitter_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	jitter_rng.seed = 424242
	_handles.clear()
	for entry: Dictionary in _scatter:
		var pos: Vector3 = entry.position
		var h: int = _pool.append(entry.species, pos, entry.tint, jitter_rng)
		if h > 0:
			_handles.append(h)
			# Register so the manager can promote near instances. units=2 → growth_mult 1.0, so the pool's
			# base_scale append already matches the dormant size; no re-size needed.
			var sp: VegetationSpecies = entry.species
			var cell: Vector2i = Vector2i(floori(pos.x / cs), floori(pos.z / cs))
			_mgr.register_dormant(h, _mgr.make_meta(sp.id, sp.layer, 2, cell))


func _set_channel(ch: int) -> void:
	if ch == _channel:
		return
	_channel = ch
	_rebuild_pool()


# ── observer movement ───────────────────────────────────────────────────────────

func _move_camera(delta: float) -> void:
	if _cam == null:
		return
	var v: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		v.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		v.z += 1.0
	if Input.is_key_pressed(KEY_A):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		v.x += 1.0
	if Input.is_key_pressed(KEY_E):
		v.y += 1.0
	if Input.is_key_pressed(KEY_Q):
		v.y -= 1.0
	if v != Vector3.ZERO:
		_cam.position += v.normalized() * CAM_SPEED * delta


# ── stress (swap-remove churn) ──────────────────────────────────────────────────

func _stress_tick() -> void:
	var churn: int = mini(STRESS_CHURN, _handles.size())
	for _k: int in range(churn):
		if _handles.is_empty():
			break
		var pick: int = _rng.randi_range(0, _handles.size() - 1)
		_pool.remove(_handles[pick])
		_handles.remove_at(pick)
	for _k: int in range(churn):
		if _scatter.is_empty():
			break
		var e: Dictionary = _scatter[_rng.randi_range(0, _scatter.size() - 1)]
		var nh: int = _pool.append(e.species, e.position, e.tint, _rng)
		if nh > 0:
			_handles.append(nh)
	_status = "integrity OK" if _pool.verify_integrity() else "integrity FAIL — see errors"


# ── tint ────────────────────────────────────────────────────────────────────────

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
	_cam = Camera3D.new()
	_cam.position = Vector3(REGION * 0.5, 35.0, 80.0)  # south of the field, looking in
	_cam.rotation_degrees = Vector3(-32.0, 0.0, 0.0)
	_cam.far = 2000.0
	add_child(_cam)


func _add_light() -> void:
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	add_child(light)


func _add_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var info: Label = Label.new()
	info.position = Vector2(16.0, 12.0)
	info.text = "Move: W/A/S/D + Q/E   |   [1/2/3]=tint A/B/C   [C]=cycle cell size   [Space]=swap-remove stress   |   [P]=promotion (near→live nodes; visual DEFERRED this sprint)"
	layer.add_child(info)
	_read_label = Label.new()
	_read_label.position = Vector2(16.0, 40.0)
	layer.add_child(_read_label)
	var decomp_label: Label = Label.new()
	decomp_label.position = Vector2(16.0, 108.0)
	decomp_label.text = "GLB → single mesh (baker):\n" + _decomp
	layer.add_child(decomp_label)


func _update_readout() -> void:
	if _read_label == null or _pool == null:
		return
	var vis: Dictionary = _pool.count_visible(_cam.global_position)
	var p: Vector3 = _cam.global_position
	var promo: String = ("promoted %d / dormant %d" % [_mgr.promoted.size(), _mgr.instance_meta.size()]) if _mgr != null else "n/a"
	_read_label.text = "Channel: %s\nCell size: %d m   |   Cam: (%d, %d, %d)\nBuckets: %d total / %d visible (draw-call sources)\nInstances: %d total / %d visible   |   Stress: %s   |   %s\nPromotion: %s   |   %s" % [
		_pool.tint_channel.channel_name(),
		int(CELL_SIZES[_cell_idx]), int(p.x), int(p.y), int(p.z),
		_pool.bucket_count(), int(vis.buckets),
		_pool.live_count(), int(vis.instances),
		"ON" if _stress else "off", _status,
		"ON" if _promote else "off", promo]
