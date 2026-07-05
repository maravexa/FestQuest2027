## FrondFanBuilder — the single procedural frond source shared by palm crowns and ground fern
## bushes. Extracts ONE canonical frond (27 verts / 32 tris) from the Fern.glb art asset at
## runtime and fans N rotated / scaled / pitched copies of it around Y — so "a fern bush" and
## "a palm head" are the same object at different counts and scales (leaf count and leaf scale
## are the parameters).
##
## Why extraction instead of using the GLB directly: the GLB's material ships single-sided (no
## glTF doubleSided flag), so its leaves backface-cull to invisible from below — unusable under
## a palm crown the player walks beneath. The fan rebuilds the same geometry with our own
## material: culling DISABLED (readable from below) and ALPHA SCISSOR instead of the GLB's
## alpha blend (no transparent-queue sorting cost on the Compatibility renderer). The leaf
## texture and the baked vertex-colour shading gradient are kept, so the look matches the fern.
##
## Mirrors the RockMeshBuilder / PalmMeshBuilder economy: pure static, one cached canonical
## frond, one shared material; callers cache the fan meshes they build (bounded variant pools).
class_name FrondFanBuilder
extends RefCounted

const FERN_GLB_PATH: String = "res://ff27/assets/terrain/Fern.glb"
const FERN_TEXTURE_PATH: String = "res://ff27/assets/terrain/Fern_Leaves.png"

## Registry-entry flag marking an asset as a dressable ground fern ("fern_mesh": true), plus the
## optional per-entry tuning fields (all default to the standard small ground bush).
const FERN_MESH_FLAG: StringName = &"fern_mesh"
const COUNT_MIN_FIELD: StringName = &"fern_count_min"
const COUNT_MAX_FIELD: StringName = &"fern_count_max"
const REACH_FIELD: StringName = &"fern_reach"
const SCALE_MIN_FIELD: StringName = &"fern_scale_min"
const SCALE_MAX_FIELD: StringName = &"fern_scale_max"
## Pitch bounds in degrees; POSITIVE pitch droops a frond's tip downward, negative raises it.
const PITCH_MIN_FIELD: StringName = &"fern_pitch_min"
const PITCH_MAX_FIELD: StringName = &"fern_pitch_max"

## Name given to the fan MeshInstance3D child so dress() is idempotent and other code can find it.
const FAN_NODE: StringName = &"FernFan"

## Ground-bush defaults: 5–9 fronds at ~1.1 m reach (≈ the footprint the old GLB fit produced),
## with a wide raised-to-drooped pitch spread recreating the authored fern's inner/outer rings.
const DEFAULT_COUNT_MIN: int = 5
const DEFAULT_COUNT_MAX: int = 9
const DEFAULT_REACH: float = 1.1
const DEFAULT_SCALE_MIN: float = 0.7
const DEFAULT_SCALE_MAX: float = 1.3
const DEFAULT_PITCH_MIN: float = -32.0
const DEFAULT_PITCH_MAX: float = 8.0
## Per-instance whole-bush size jitter applied by dress() ("randomly scaled fern bushes").
const BUSH_REACH_JITTER_MIN: float = 0.8
const BUSH_REACH_JITTER_MAX: float = 1.25
## Random yaw wobble (radians) added to each frond's even fan angle.
const YAW_JITTER: float = 0.18

## The canonical frond, normalised: root at the origin, tip at +Z, horizontal reach 1.0.
## Keys: "pos"/"nrm" (PackedVector3Array), "uv" (PackedVector2Array), "col" (PackedColorArray,
## may be empty), "idx" (PackedInt32Array). "failed": true caches an unloadable asset so it is
## not re-probed every spawn (ModelMeshBuilder's philosophy).
static var _frond: Dictionary = {}
static var _material: StandardMaterial3D = null


## Dresses one instantiated ground-fern scene from its catalogue `entry`: hides the placeholder
## primitive meshes and adds a seeded frond-fan MeshInstance3D (under the "Blossom" harvest
## container when the scene has one, so harvest visibility toggles still read). A no-op without
## the fern_mesh flag, and idempotent, so spawners can call this on every asset. `seed_value`
## mirrors PalmMeshBuilder.dress: pass the spawn-position hash before anchoring, or negative to
## fall back to the live position.
static func dress(inst: Node3D, entry: Dictionary, seed_value: int = -1) -> void:
	if inst == null or not bool(entry.get(FERN_MESH_FLAG, false)):
		return
	if inst.find_child(String(FAN_NODE), true, false) != null:
		return
	var s: int = seed_value if seed_value >= 0 else pos_seed(inst.position)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = s * 2654435761 + 17
	var count: int = rng.randi_range(int(entry.get(COUNT_MIN_FIELD, DEFAULT_COUNT_MIN)),
			int(entry.get(COUNT_MAX_FIELD, DEFAULT_COUNT_MAX)))
	var reach: float = float(entry.get(REACH_FIELD, DEFAULT_REACH)) \
			* rng.randf_range(BUSH_REACH_JITTER_MIN, BUSH_REACH_JITTER_MAX)
	var mesh: ArrayMesh = build_fan(count, reach,
			float(entry.get(SCALE_MIN_FIELD, DEFAULT_SCALE_MIN)),
			float(entry.get(SCALE_MAX_FIELD, DEFAULT_SCALE_MAX)),
			float(entry.get(PITCH_MIN_FIELD, DEFAULT_PITCH_MIN)),
			float(entry.get(PITCH_MAX_FIELD, DEFAULT_PITCH_MAX)), rng.randi())
	if mesh == null:
		return   # extraction failed — the placeholder primitives stay visible
	_hide_placeholders(inst)
	var fan: MeshInstance3D = MeshInstance3D.new()
	fan.name = String(FAN_NODE)
	fan.mesh = mesh
	fan.material_override = frond_material()
	fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var container: Node = inst.get_node_or_null("Blossom")
	if container != null:
		container.add_child(fan)
	else:
		inst.add_child(fan)


## Builds a fan of `count` canonical fronds around Y: each frond scaled to `reach` metres of
## horizontal length (× a per-frond scale_min..scale_max jitter) and pitched by a random
## pitch_min..pitch_max degrees (positive = tip droops below the root). Returns null only when
## the fern asset could not be extracted.
static func build_fan(count: int, reach: float, scale_min: float, scale_max: float,
		pitch_min_deg: float, pitch_max_deg: float, seed_value: int) -> ArrayMesh:
	if not _ensure_frond():
		return null
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var src_pos: PackedVector3Array = _frond["pos"]
	var src_nrm: PackedVector3Array = _frond["nrm"]
	var src_uv: PackedVector2Array = _frond["uv"]
	var src_col: PackedColorArray = _frond["col"]
	var src_idx: PackedInt32Array = _frond["idx"]
	var pos: PackedVector3Array = PackedVector3Array()
	var nrm: PackedVector3Array = PackedVector3Array()
	var uv: PackedVector2Array = PackedVector2Array()
	var col: PackedColorArray = PackedColorArray()
	var idx: PackedInt32Array = PackedInt32Array()
	var n: int = maxi(count, 1)
	var yaw0: float = rng.randf() * TAU
	for i in range(n):
		var yaw: float = yaw0 + TAU * float(i) / float(n) + rng.randf_range(-YAW_JITTER, YAW_JITTER)
		var s: float = reach * rng.randf_range(scale_min, scale_max)
		var pitch: float = deg_to_rad(rng.randf_range(pitch_min_deg, pitch_max_deg))
		# Right-hand rotation about +X by a positive angle carries the +Z tip downward (droop).
		var basis: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
		var base: int = pos.size()
		for v in range(src_pos.size()):
			pos.append(basis * (src_pos[v] * s))
			nrm.append((basis * src_nrm[v]).normalized())
		uv.append_array(src_uv)
		col.append_array(src_col)
		for t in range(src_idx.size()):
			idx.append(base + src_idx[t])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	if col.size() == pos.size():
		arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The shared frond material (built once): the fern leaf texture × the baked vertex-colour
## gradient, alpha-scissored, and rendered from BOTH faces — the fix for the GLB's single-sided
## leaves vanishing when viewed from below.
static func frond_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_material.alpha_scissor_threshold = 0.5
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.9
		if ResourceLoader.exists(FERN_TEXTURE_PATH):
			_material.albedo_texture = load(FERN_TEXTURE_PATH) as Texture2D
		else:
			push_warning("FrondFanBuilder: leaf texture missing at " + FERN_TEXTURE_PATH)
			_material.albedo_color = Color(0.24, 0.52, 0.22)
	return _material


## Stable per-position variant seed (matches PalmMeshBuilder.pos_seed's hashing trick).
static func pos_seed(pos: Vector3) -> int:
	return absi(int(round(pos.x * 31.0 + pos.z * 17.0)))


# ── canonical frond extraction ────────────────────────────────────────────────

## Lazily extracts + normalises the canonical frond from Fern.glb. Returns false (once warned,
## cached) when the asset is missing or malformed.
static func _ensure_frond() -> bool:
	if _frond.has("pos"):
		return true
	if bool(_frond.get("failed", false)):
		return false
	_frond["failed"] = true
	if not ResourceLoader.exists(FERN_GLB_PATH):
		push_warning("FrondFanBuilder: fern asset missing at " + FERN_GLB_PATH)
		return false
	var packed: PackedScene = load(FERN_GLB_PATH) as PackedScene
	if packed == null:
		push_warning("FrondFanBuilder: could not load " + FERN_GLB_PATH)
		return false
	var probe: Node3D = packed.instantiate() as Node3D
	if probe == null:
		push_warning("FrondFanBuilder: " + FERN_GLB_PATH + " did not instance a Node3D")
		return false
	var mi: MeshInstance3D = _find_mesh(probe)
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		probe.free()
		push_warning("FrondFanBuilder: no mesh surface found in " + FERN_GLB_PATH)
		return false
	var arrays: Array = mi.mesh.surface_get_arrays(0)
	probe.free()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null \
			else PackedVector3Array()
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null \
			else PackedVector2Array()
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null \
			else PackedColorArray()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null \
			else PackedInt32Array()
	if verts.is_empty():
		push_warning("FrondFanBuilder: empty vertex array in " + FERN_GLB_PATH)
		return false
	if indices.is_empty():
		for v in range(verts.size()):
			indices.append(v)
	# The fern is 9 disconnected fronds radiating from the origin; union-find the vertex islands
	# and keep the one with the longest horizontal reach (the flat outer-ring frond — the best
	# arch/droop profile for a palm).
	var parent: Array[int] = []
	parent.resize(verts.size())
	for v in range(verts.size()):
		parent[v] = v
	for t in range(0, indices.size() - 2, 3):
		var ra: int = _uf_find(parent, indices[t])
		var rb: int = _uf_find(parent, indices[t + 1])
		parent[rb] = ra
		var rc: int = _uf_find(parent, indices[t + 2])
		parent[rc] = _uf_find(parent, indices[t])
	var reach_by_root: Dictionary = {}
	for v in range(verts.size()):
		var r: int = _uf_find(parent, v)
		var d: float = Vector2(verts[v].x, verts[v].z).length()
		if d > float(reach_by_root.get(r, -1.0)):
			reach_by_root[r] = d
	var best_root: int = -1
	var best_reach: float = -1.0
	for r: int in reach_by_root:
		if float(reach_by_root[r]) > best_reach:
			best_reach = float(reach_by_root[r])
			best_root = r
	# Extract + reindex the chosen frond's triangles.
	var remap: Dictionary = {}
	var fpos: PackedVector3Array = PackedVector3Array()
	var fnrm: PackedVector3Array = PackedVector3Array()
	var fuv: PackedVector2Array = PackedVector2Array()
	var fcol: PackedColorArray = PackedColorArray()
	var fidx: PackedInt32Array = PackedInt32Array()
	for t in range(0, indices.size() - 2, 3):
		if _uf_find(parent, indices[t]) != best_root:
			continue
		for k in range(3):
			var ov: int = indices[t + k]
			if not remap.has(ov):
				remap[ov] = fpos.size()
				fpos.append(verts[ov])
				fnrm.append(norms[ov] if ov < norms.size() else Vector3.UP)
				fuv.append(uvs[ov] if ov < uvs.size() else Vector2.ZERO)
				if not cols.is_empty():
					fcol.append(cols[ov])
			fidx.append(int(remap[ov]))
	if fpos.size() < 3 or fidx.size() < 3:
		push_warning("FrondFanBuilder: could not isolate a frond island in " + FERN_GLB_PATH)
		return false
	# Normalise: root (vertex nearest the plant centre) to the origin, tip aimed at +Z,
	# horizontal reach scaled to 1.0 — build_fan's `reach` is then in world units.
	var root_i: int = 0
	var tip_i: int = 0
	var dmin: float = INF
	var dmax: float = -INF
	for v in range(fpos.size()):
		var d: float = Vector2(fpos[v].x, fpos[v].z).length()
		if d < dmin:
			dmin = d
			root_i = v
		if d > dmax:
			dmax = d
			tip_i = v
	var root: Vector3 = fpos[root_i]
	var dir2: Vector2 = Vector2(fpos[tip_i].x - root.x, fpos[tip_i].z - root.z)
	var unyaw: Basis = Basis(Vector3.UP, -atan2(dir2.x, dir2.y))
	var norm_reach: float = maxf(dir2.length(), 0.001)
	for v in range(fpos.size()):
		fpos[v] = unyaw * (fpos[v] - root) / norm_reach
		fnrm[v] = (unyaw * fnrm[v]).normalized()
	_frond["pos"] = fpos
	_frond["nrm"] = fnrm
	_frond["uv"] = fuv
	_frond["col"] = fcol
	_frond["idx"] = fidx
	_frond.erase("failed")
	return true


## Union-find lookup with path compression (Array[int] is by-reference, so compression sticks).
static func _uf_find(parent: Array[int], x: int) -> int:
	var v: int = x
	while parent[v] != v:
		parent[v] = parent[parent[v]]
		v = parent[v]
	return v


## First MeshInstance3D at or below `node` (the fern GLB has exactly one).
static func _find_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for c: Node in node.get_children():
		var found: MeshInstance3D = _find_mesh(c)
		if found != null:
			return found
	return null


## Hides every placeholder MeshInstance3D under `inst` (the fan replaces the whole visual).
static func _hide_placeholders(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).visible = false
	for c: Node in node.get_children():
		_hide_placeholders(c)
