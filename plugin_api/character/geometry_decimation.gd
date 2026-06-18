## GeometryDecimation — the OPTIONAL, BUILD-STEP geometry-decimation hook.
##
## For the rare context that needs a genuinely chunky SILHOUETTE (not just the retro render path), this is
## where a baked, lower-triangle body is produced. It is a BUILD step, run ONCE, AFTER morph resolution
## (so the decimated mesh reflects the final sculpted shape) — never per frame, never on a live morph
## target. Live morph-target decimation is explicitly OUT of scope: morphs animate vertex positions, and
## decimating per frame would thrash topology and break the blendshape index contract.
##
## Phase 0 ships this as a documented SEAM with a no-op default. A real implementation plugs a decimator in
## via register_decimator() — a Callable(mesh: ArrayMesh, ratio: float) -> ArrayMesh — at tooling/build time
## only. The runtime never calls decimate(); it exists so the pipeline has one obvious place for it later.
class_name GeometryDecimation

## Injected build-time decimator. Empty by default (no-op). NOT wired in any shipping runtime path.
static var _decimator: Callable = Callable()


## Registers a build-time decimator. Call this ONLY from an editor/CLI build tool, never from gameplay.
static func register_decimator(c: Callable) -> void:
	_decimator = c


## True when a decimator has been registered (so a build tool can branch).
static func has_decimator() -> bool:
	return _decimator.is_valid()


## Returns a decimated copy of `mesh` at `ratio` (0..1 of original triangles) — AFTER morphs are baked in.
## With no registered decimator this returns the mesh UNCHANGED (the safe default), so calling it never
## degrades anything; it simply does nothing until a tool provides the implementation. `ratio` is clamped
## to a sane floor so a build script can't accidentally request 0 triangles.
static func decimate_baked(mesh: ArrayMesh, ratio: float) -> ArrayMesh:
	if mesh == null:
		return null
	if not _decimator.is_valid():
		push_warning("GeometryDecimation: no decimator registered; returning mesh unchanged (build-step hook is a stub in Phase 0).")
		return mesh
	var r: float = clampf(ratio, 0.05, 1.0)
	var result: Variant = _decimator.call(mesh, r)
	return result if result is ArrayMesh else mesh
