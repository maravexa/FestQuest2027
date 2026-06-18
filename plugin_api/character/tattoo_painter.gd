## TattooPainter — the interactive brush painter (character Phase 4): raycast camera → skin mesh, resolve the
## UV at the hit, and append a brush stroke to a TattooDesign (the canonical stroke list). Fulfils the
## ITattooPainter contract (matches its API; extends Node so it can live in the paint scene). bake() delegates
## to TattooBaker.
##
## Solves the three known hard parts of texture-space painting:
##   • UV seam bleed — handed off to TattooBaker, which DILATES strokes past island edges so seams show no gap.
##   • Occlusion    — resolve_uv keeps the NEAREST ray hit, so a click can't paint through to the far side.
##   • Symmetry     — an optional mirror across the UV axis (u=0.5 by default) appends a mirrored twin stroke.
##
## Painting is done in the NEUTRAL pose (morphs at neutral): the rest mesh then matches what's on screen, so
## the CPU ray-triangle test against the mesh's rest UVs is correct. The resulting UV strokes ride every later
## morph/pose for free (the payoff of texture-space over decals). It paints BOTH body_v1 and face_v1 into one
## shared UV atlas, so strokes cross the neck seam continuously.
class_name TattooPainter
extends Node

## The UV axis a symmetry mirror reflects across. AXIS_U mirrors left↔right (u → 1-u); AXIS_V top↔bottom.
enum SymmetryAxis { OFF, AXIS_U, AXIS_V }

var _design: TattooDesign = null
var _model_root: Node3D = null
var _camera: Camera3D = null

# Current brush settings.
var brush: StringName = TattooDesign.BRUSH_PEN
var color: Color = Color.BLACK
var size: float = 0.02
var layer: int = 0
var blend_mode: int = TattooDesign.BlendMode.NORMAL
var symmetry: int = SymmetryAxis.OFF

# Open-stroke state (drag painting) + undo bookkeeping.
var _open_path: PackedVector2Array = PackedVector2Array()
var _last_added: int = 0  # how many strokes the last commit appended (1, or 2 with symmetry), for undo


## Binds a paint session to `design` on `model_root` viewed through `camera`. The caller should put the
## character in its neutral pose first so the rest mesh matches the screen.
func begin_paint(design: TattooDesign, model_root: Node3D, camera: Camera3D = null) -> void:
	_design = design
	_model_root = model_root
	_camera = camera
	_open_path = PackedVector2Array()


## Resolves the UV under a screen position (via the bound camera) and stamps a single dab there. Convenience
## for click-painting; returns true when it hit skin. Drag painting uses begin_stroke/extend_stroke/end_stroke.
func dab_at_screen(screen_pos: Vector2) -> bool:
	var hit: Dictionary = resolve_uv_screen(screen_pos)
	if not hit.get("hit", false):
		return false
	_commit_stroke(PackedVector2Array([hit["uv"]]))
	return true


## Begins an open (dragged) stroke.
func begin_stroke() -> void:
	_open_path = PackedVector2Array()


## Adds the UV under `screen_pos` to the open stroke (no commit yet). Returns true when it hit skin.
func extend_stroke(screen_pos: Vector2) -> bool:
	var hit: Dictionary = resolve_uv_screen(screen_pos)
	if not hit.get("hit", false):
		return false
	_open_path.append(hit["uv"])
	return true


## Commits the open stroke to the design (with its symmetric twin when enabled). No-op for an empty path.
func end_stroke() -> void:
	if not _open_path.is_empty():
		_commit_stroke(_open_path)
	_open_path = PackedVector2Array()


## The in-progress (open) stroke(s) as bake-ready stroke dicts — the current drag plus its symmetric twin
## when symmetry is on — WITHOUT committing them. For the live paint preview. Empty when nothing is open.
func open_stroke_dicts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _open_path.is_empty():
		return out
	out.append(_stroke_dict(_open_path))
	if symmetry != SymmetryAxis.OFF:
		out.append(_stroke_dict(_mirror(_open_path, symmetry)))
	return out


## Pops the most recent commit (1 stroke, or 2 with symmetry) off the design — the undo op.
func undo() -> void:
	if _design == null:
		return
	for _i: int in range(_last_added):
		if not _design.strokes.is_empty():
			_design.strokes.remove_at(_design.strokes.size() - 1)
	_last_added = 0


## Bakes the bound design (ITattooPainter contract); delegates to TattooBaker.
func bake(design: TattooDesign = null, resolution: int = TattooBaker.NATIVE_RESOLUTION) -> Texture2D:
	return TattooBaker.bake(design if design != null else _design, resolution)


# ── UV resolve (raycast) ────────────────────────────────────────────────────────────────────────────

## Resolves the UV under a screen position using the bound camera (projects a ray, picks the nearest skin
## hit). Returns { hit, uv, position, distance } — hit=false when the ray misses skin.
func resolve_uv_screen(screen_pos: Vector2) -> Dictionary:
	if _camera == null or _model_root == null:
		return {"hit": false}
	var origin: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	return resolve_uv(_model_root, origin, dir)


## Casts a ray (world space) against every UV-bearing mesh under `model_root` and returns the NEAREST hit's
## UV (so the far side is occluded). Static + pure (no camera), so it is unit-testable headless. Returns
## { hit, uv, position, distance }. Works on the REST mesh — paint in the neutral pose.
static func resolve_uv(model_root: Node3D, origin: Vector3, dir: Vector3) -> Dictionary:
	var best_t: float = INF
	var best_uv: Vector2 = Vector2.ZERO
	var best_pos: Vector3 = Vector3.ZERO
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xform: Transform3D = mi.global_transform
		for s: int in range(mi.mesh.get_surface_count()):
			if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
			var uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
			var idx: Variant = arrays[Mesh.ARRAY_INDEX]
			if not (verts is PackedVector3Array) or not (uvs is PackedVector2Array) or not (idx is PackedInt32Array):
				continue
			var v: PackedVector3Array = verts
			var uv: PackedVector2Array = uvs
			var ix: PackedInt32Array = idx
			var i: int = 0
			while i + 2 < ix.size():
				var a: Vector3 = xform * v[ix[i]]
				var b: Vector3 = xform * v[ix[i + 1]]
				var c: Vector3 = xform * v[ix[i + 2]]
				var hit: Dictionary = _ray_tri(origin, dir, a, b, c)
				if hit.get("hit", false) and float(hit["t"]) < best_t:
					best_t = hit["t"]
					var w: Vector3 = hit["bary"]
					best_uv = uv[ix[i]] * w.x + uv[ix[i + 1]] * w.y + uv[ix[i + 2]] * w.z
					best_pos = origin + dir * best_t
				i += 3
	if best_t == INF:
		return {"hit": false}
	return {"hit": true, "uv": best_uv, "position": best_pos, "distance": best_t}


## Möller–Trumbore ray/triangle intersection. Returns { hit, t, bary } where bary = (w0,w1,w2) barycentric
## weights for (a,b,c). Front- and back-facing both hit (you can paint either side of a thin surface; the
## nearest-hit rule in resolve_uv handles occlusion).
static func _ray_tri(o: Vector3, d: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Dictionary:
	var e1: Vector3 = b - a
	var e2: Vector3 = c - a
	var p: Vector3 = d.cross(e2)
	var det: float = e1.dot(p)
	if absf(det) < 1e-9:
		return {"hit": false}
	var inv: float = 1.0 / det
	var tvec: Vector3 = o - a
	var u: float = tvec.dot(p) * inv
	if u < 0.0 or u > 1.0:
		return {"hit": false}
	var q: Vector3 = tvec.cross(e1)
	var vv: float = d.dot(q) * inv
	if vv < 0.0 or u + vv > 1.0:
		return {"hit": false}
	var t: float = e2.dot(q) * inv
	if t <= 0.0:
		return {"hit": false}
	return {"hit": true, "t": t, "bary": Vector3(1.0 - u - vv, u, vv)}


# ── Internal ────────────────────────────────────────────────────────────────────────────────────────

## A bake-ready stroke dict for `path` using the current brush settings (matches TattooDesign's stroke shape).
func _stroke_dict(path: PackedVector2Array) -> Dictionary:
	return {"brush": brush, "uv_path": path, "size": size, "color": color, "layer": layer, "blend_mode": blend_mode}


## Commits a stroke (and its symmetric twin) to the design with the current brush settings, recording how
## many strokes were appended for undo.
func _commit_stroke(path: PackedVector2Array) -> void:
	if _design == null or path.is_empty():
		return
	_design.add_stroke(brush, path, size, color, layer, blend_mode)
	_last_added = 1
	if symmetry != SymmetryAxis.OFF:
		_design.add_stroke(brush, _mirror(path, symmetry), size, color, layer, blend_mode)
		_last_added = 2


## Mirrors a UV path across the symmetry axis (u→1-u or v→1-v).
static func _mirror(path: PackedVector2Array, axis: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in path:
		out.append(Vector2(1.0 - p.x, p.y) if axis == SymmetryAxis.AXIS_U else Vector2(p.x, 1.0 - p.y))
	return out
