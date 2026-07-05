## PalmMeshBuilder — builds the procedural island palm (a curved trunk + a constant-size frond
## head) and "dresses" an instantiated palm scene with it. Mirrors RockMeshBuilder /
## AquaticMeshBuilder: every spawn seam (WorldBuilder._spawn_vegetation, ChunkManager scatter,
## build-mode placement / thumbnails) calls dress(); it is a no-op unless the catalogue entry
## carries the "palm_mesh" flag, so it is safe to call indiscriminately.
##
## The palm is split into two independently-transformed parts so the canopy can stay a fixed
## size while the trunk lengthens with age (the thing a uniform root scale could never do):
##   • Trunk — one of a tiny pool of cached CURVED, UNIT-HEIGHT ArrayMesh variants. The curve
##     uses lean(t) = lean_amp * sin(PI*t)^2, whose derivative PI*sin(2*PI*t) is zero at BOTH
##     t=0 and t=1, so the base and the top tangents are vertical and lean(1)=0 returns the tip
##     to the trunk axis — the head always sits upright, centred above the base. Per-instance
##     HEIGHT is realised by setting only Trunk.scale.y, so the whole map shares ~3 trunk
##     meshes (the RockMeshBuilder economy — no unique ArrayMesh per palm).
##   • Head — one of a couple of cached frond-fan ArrayMesh variants modelled at final size. The
##     head node is repositioned to the trunk tip; its own scale stays 1.0 except a sapling
##     shrink for the first growth units. It never inherits trunk height.
##   • Coconuts (the Berries overlay) ride just under the canopy, repositioned with the head.
##
## apply_growth() is ABSOLUTE (it sets scale/positions from the unit count, never multiplies),
## so a missed growth event or a re-anchor can never compound drift. Trunk + coconut use the
## shared toon shader; the two-sided fronds use a vertex-coloured StandardMaterial3D like the
## aquatic blades (the toon shader culls back faces, which a flat drooping frond can't afford).
class_name PalmMeshBuilder
extends RefCounted

## Registry-entry flag marking an asset as a dressable palm ("palm_mesh": true), and the
## instance meta stamped at spawn so VegetationGrowth can branch to apply_growth() without a
## registry walk (mirrors VEG_LAYER_META).
const PALM_MESH_FLAG: StringName = &"palm_mesh"
const PALM_MESH_META: StringName = &"is_palm"
## The chosen curve/head variant, stamped on the instance so a later apply_growth reuses it.
const PALM_VARIANT_META: StringName = &"palm_variant"

const TRUNK_VARIANT_COUNT: int = 5
const HEAD_VARIANT_COUNT: int = 6
const PALM_SEED_BASE: int = 707_000

## Trunk geometry (modelled at unit height 1.0; scale.y stretches it to the real height, scale.x/z thickens).
const TRUNK_SIDES: int = 8            # radial segments (≤ 10 budget)
const TRUNK_BANDS: int = 9            # height bands → a smoother lower-third curve
const TRUNK_BOTTOM_R: float = 0.22
const TRUNK_TOP_R: float = 0.13

## Height mapping: unit 1 ≈ SAPLING_FRAC of full, unit GROWTH_UNITS_MAX = full. A max-level palm now
## towers ~6× higher than before (BASE_TRUNK_HEIGHT 6.5 → 39); the lowered SAPLING_FRAC keeps young
## palms small so the per-level range (sapling → giant) is wide and varied.
const BASE_TRUNK_HEIGHT: float = 39.0
const SAPLING_FRAC: float = 0.15

## Per-level scaling: growth units 1..SCALE_PIVOT scale BOTH trunk thickness + head up; past the pivot the
## trunk only grows TALLER (trunk_height_for keeps ramping; thickness + head flat-line). The trunk reaches
## ~4× its modelled thickness by the pivot (up to twice as thick at max as the previous tuning).
const SCALE_PIVOT_UNIT: int = 4
const TRUNK_RADIUS_SAPLING: float = 0.8   # x/z scale at unit 1
const TRUNK_RADIUS_MAX: float = 4.0       # x/z scale at + past the pivot (≈ 2× thicker than before)
const HEAD_SCALE_SAPLING: float = 0.45

## Trunk curve: an EXTREME bend over the lower third (t ∈ [0, BEND_FRACTION]) that then straightens to
## vertical for the upper two-thirds (smoothstep flat-tops at BEND_FRACTION, so the tangent is vertical
## above it). The tip ends OFF-AXIS by the bend — apply_growth seats the head at the stored per-variant tip.
const BEND_FRACTION: float = 0.34
const BEND_MIN: float = 0.45
const BEND_MAX: float = 0.8

## Frond head geometry — each frond is a multi-segment drooping blade (the reusable "single frond unit"),
## and the head is a fan of a RANDOM number of them with slight per-frond scale + angle variation (dynamic,
## fuller, bigger leaves than the old 4-tri strips). Modelled at final real-world size.
const FROND_COUNT_MIN: int = 9
const FROND_COUNT_MAX: int = 14
const FROND_SEGS: int = 6              # segments per frond → 2*segs tris (smooth droop)
const FROND_LENGTH: float = 5.7        # reach — 3× longer leaves (was 1.9)
const FROND_W_ROOT: float = 0.88       # 4× wider base (was 0.22)
const FROND_W_TIP: float = 0.12        # 4× wider tip (was 0.03)
const FROND_RISE: float = 1.5          # mid-frond arch height (scaled ×3 with length to keep the arc)
const FROND_DROOP: float = -2.25       # tip droop below the crown (scaled ×3 with length)
const FROND_ANGLE_JITTER: float = 0.18
const FROND_SCALE_MIN: float = 0.85
const FROND_SCALE_MAX: float = 1.2

## Coconut cluster (constant-size spheres riding just under the canopy). Offsets are spread wide
## enough that the 2×-diameter nuts (r 0.28) don't interpenetrate.
const COCONUT_DROP: float = 0.45      # below the trunk tip
const COCONUT_OFFSETS: Array[Vector3] = [
	Vector3(0.42, 0.0, 0.24), Vector3(-0.33, -0.08, 0.27), Vector3(0.08, -0.03, -0.45),
]

## Felling: the head/coconuts stay world-upright (fronds flat) while the trunk tips, and a flat
## collider is dropped under the fallen crown so the player bumps it instead of the leaves clipping
## through the ground. The collider is a short, wide CylinderShape3D (a "puck") matching the crown
## footprint, named so it's only ever added once.
const FALLEN_HEAD_COLLIDER: StringName = &"FallenHeadCollision"
const CROWN_COLLISION_RADIUS: float = 2.5   # widened for the 3× longer fronds
const CROWN_COLLISION_HEIGHT: float = 0.6

## Colours.
const TRUNK_COLOR: Color = Color(0.55, 0.42, 0.25)
const FROND_COLOR: Color = Color(0.24, 0.52, 0.22)
const COCONUT_COLOR: Color = Color(0.42, 0.3, 0.18)

## Caches (static so the whole map shares one bounded pool, like RockMeshBuilder).
static var _trunk_cache: Dictionary = {}      # variant -> ArrayMesh
static var _trunk_tip: Dictionary = {}         # variant -> Vector3 (unit-space tip offset of the curved trunk)
static var _trunk_bend: Dictionary = {}        # variant -> float (lower-third lean amount; drives felled-log roll)
static var _head_cache: Dictionary = {}        # variant -> ArrayMesh
static var _coconut_mesh: SphereMesh = null
static var _trunk_material: ShaderMaterial = null
static var _frond_material: StandardMaterial3D = null
static var _coconut_material: ShaderMaterial = null


## Dresses one instantiated palm scene from its catalogue `entry`: assigns the curved trunk mesh
## to the "Trunk" MeshInstance3D, the frond mesh to "Head", and the shared coconut mesh/material
## to every child of "Berries". A no-op without the palm_mesh flag, and idempotent (a Trunk
## already carrying an ArrayMesh is left alone), so spawners can call this on every asset.
##
## `seed_value` lets the scatter pass the spawn-position hash BEFORE the instance is anchored (its
## position is still zero then); a negative seed falls back to the live position (build-mode /
## thumbnail callers dress after placement). Does NOT size the trunk — call apply_growth() after.
static func dress(inst: Node3D, entry: Dictionary, seed_value: int = -1) -> void:
	if inst == null or not bool(entry.get(PALM_MESH_FLAG, false)):
		return
	var trunk: MeshInstance3D = inst.get_node_or_null("Trunk") as MeshInstance3D
	if trunk == null or trunk.mesh is ArrayMesh:
		return
	var s: int = seed_value if seed_value >= 0 else pos_seed(inst.position)
	var trunk_v: int = posmod(s, TRUNK_VARIANT_COUNT)
	var head_v: int = posmod(s + 1, HEAD_VARIANT_COUNT)
	inst.set_meta(PALM_VARIANT_META, trunk_v)
	# Builder owns the trunk transform from here (the .tscn placeholder pre-tilts it); reset to
	# identity so apply_growth's scale.y is the only thing stretching it.
	trunk.transform = Transform3D.IDENTITY
	trunk.mesh = trunk_mesh(trunk_v)
	trunk.material_override = _trunk_mat()
	var head: MeshInstance3D = inst.get_node_or_null("Head") as MeshInstance3D
	if head != null:
		head.rotation = Vector3.ZERO
		head.mesh = head_mesh(head_v)
		head.material_override = _frond_mat()
		# Palm fronds cast a shadow: the keep_shadow meta exempts the Head from VideoSettings' object-shadow
		# OFF walk, so it casts whenever the sun's Shadow Quality is enabled (bounded to palm heads — the
		# global sun shadow stays off by default for the integrated-GPU budget; enable it to see it).
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		head.set_meta(&"keep_shadow", true)
	var berries: Node = inst.get_node_or_null("Berries")
	if berries != null:
		for child: Node in berries.get_children():
			var nut: MeshInstance3D = child as MeshInstance3D
			if nut == null:
				continue
			nut.mesh = _coconut()
			nut.material_override = _coconut_mat()


## Sizes a dressed palm to `units` whole growth units: stretches the trunk (Trunk.scale.y),
## seats the head at the trunk tip with its sapling-stage scale, and clusters the coconuts just
## under the canopy. Absolute (set, not multiply) so it is safe to call every growth event.
static func apply_growth(inst: Node3D, units: int) -> void:
	if inst == null:
		return
	var h: float = trunk_height_for(units)
	var head_scale: float = head_scale_for(units)
	var r: float = trunk_radius_for(units)
	var trunk: MeshInstance3D = inst.get_node_or_null("Trunk") as MeshInstance3D
	if trunk != null:
		# x/z thicken with growth up to the pivot (then hold); y stretches to the real height.
		trunk.scale = Vector3(r, h, r)
	# The lower-third bend leaves the tip OFF-AXIS — seat the canopy at the stored per-variant tip offset,
	# scaled by the same (r, h, r) as the trunk so it tracks the actual top-centre.
	var key: int = posmod(int(inst.get_meta(PALM_VARIANT_META, 0)), TRUNK_VARIANT_COUNT)
	if not _trunk_tip.has(key):
		trunk_mesh(key)   # ensure the variant (and its tip offset) is built
	var tip_unit: Vector3 = _trunk_tip.get(key, Vector3.UP)
	var tip: Vector3 = Vector3(tip_unit.x * r, tip_unit.y * h, tip_unit.z * r)
	var head: MeshInstance3D = inst.get_node_or_null("Head") as MeshInstance3D
	if head != null:
		head.position = tip
		head.scale = Vector3.ONE * head_scale
	var berries: Node3D = inst.get_node_or_null("Berries") as Node3D
	if berries != null:
		berries.position = tip - Vector3.UP * (COCONUT_DROP * head_scale)
		berries.scale = Vector3.ONE * head_scale
		var i: int = 0
		for child: Node in berries.get_children():
			var nut: Node3D = child as Node3D
			if nut == null:
				continue
			# Local to Berries (already at the canopy); keep the authored cluster jitter.
			nut.position = COCONUT_OFFSETS[i % COCONUT_OFFSETS.size()]
			i += 1


## Adds 0–3 EXTRA trunks (a "split palm") as child bodies of `inst`, sharing the cached trunk/head meshes
## (no new ArrayMesh, no extra scatter row → no extra CHUNK_CAP cost). Each extra is offset + rotated at the
## base and a little shorter; ~55% of palms stay single. Call AFTER dress()+apply_growth() and BEFORE the
## spawner's anchor + distance-cull walk so the whole clump seats + culls as one.
##
## Each split is its OWN harvestable StaticBody3D — a trunk-sized collider on the world + damageable
## physics layers plus the harvest metas — so a sword/spell/E-harvest hits the exact trunk it struck and
## WorldHarvest fells that ONE trunk independently (its own HP bar, its own topple). The metas are copied
## from the parent palm so WorldHarvest treats the split exactly like a standalone palm. When the PRIMARY
## (root) trunk is felled, WorldHarvest detaches these splits first so they stay standing (see _topple).
static func add_extra_trunks(inst: Node3D, units: int, seed_value: int) -> void:
	if inst == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = absi(seed_value) * 2654435761 + 999
	if rng.randf() <= 0.55:
		return   # a plain single-trunk palm
	var n: int = rng.randi_range(1, 3)
	var h: float = trunk_height_for(units)
	var r: float = trunk_radius_for(units)
	var head_scale: float = head_scale_for(units)
	# Harvest metas copied onto each split so it is an independent choppable palm.
	var growth_mult: float = float(inst.get_meta(SceneAssetRegistry.GROWTH_MULT_META, 1.0))
	var veg_asset: StringName = inst.get_meta(SceneAssetRegistry.VEG_ASSET_META, &"")
	for k in range(n):
		var tv: int = rng.randi() % TRUNK_VARIANT_COUNT
		var hv: int = rng.randi() % HEAD_VARIANT_COUNT
		var ang: float = rng.randf() * TAU
		var off: float = rng.randf_range(0.25, 0.7) * r
		var hk: float = h * rng.randf_range(0.7, 1.0)
		var grp: StaticBody3D = StaticBody3D.new()
		grp.name = "Split%d" % (k + 2)
		grp.position = Vector3(cos(ang) * off, 0.0, sin(ang) * off)
		grp.rotation = Vector3(rng.randf_range(-0.18, 0.18), rng.randf() * TAU, rng.randf_range(-0.18, 0.18))
		# Solid world layer (the player bumps the extra trunk) + the damageable layer (attacks chop it).
		grp.collision_layer = 0
		grp.set_collision_layer_value(1, true)
		grp.set_collision_layer_value(WorldHarvest.DAMAGEABLE_LAYER, true)
		grp.collision_mask = 0
		# Its own harvest state, keyed like a standalone palm so WorldHarvest fells it independently.
		grp.set_meta(PALM_MESH_META, true)
		grp.set_meta(SceneAssetRegistry.HARVEST_KIND_META, SceneAssetRegistry.HARVEST_WOOD)
		grp.set_meta(SceneAssetRegistry.GROWTH_MULT_META, growth_mult)
		if veg_asset != &"":
			grp.set_meta(SceneAssetRegistry.VEG_ASSET_META, veg_asset)
		inst.add_child(grp)
		# A trunk-sized vertical collider (child of the tilted group, so it leans with the trunk).
		var col: CollisionShape3D = CollisionShape3D.new()
		var cyl: CylinderShape3D = CylinderShape3D.new()
		cyl.radius = maxf(TRUNK_BOTTOM_R * r * 0.6, 0.2)
		cyl.height = hk
		col.shape = cyl
		col.position = Vector3(0.0, hk * 0.5, 0.0)
		grp.add_child(col)
		var tr: MeshInstance3D = MeshInstance3D.new()
		tr.name = "Trunk"
		tr.mesh = trunk_mesh(tv)   # builds the variant → populates _trunk_tip[tv]
		tr.material_override = _trunk_mat()
		tr.scale = Vector3(r, hk, r)
		tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		grp.add_child(tr)
		var tip_unit: Vector3 = _trunk_tip.get(posmod(tv, TRUNK_VARIANT_COUNT), Vector3.UP)
		var hd: MeshInstance3D = MeshInstance3D.new()
		hd.name = "Head"
		hd.mesh = head_mesh(hv)
		hd.material_override = _frond_mat()
		hd.position = Vector3(tip_unit.x * r, tip_unit.y * hk, tip_unit.z * r)
		hd.scale = Vector3.ONE * head_scale
		hd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		hd.set_meta(&"keep_shadow", true)
		grp.add_child(hd)


# ── felling (the head rotates independently of the toppling trunk) ────────────

## Keeps the head + coconut cluster at their STANDING world orientation (fronds horizontal) while
## the trunk tips over, by countering the root's current rotation in the children's local frames.
## Called each frame of WorldHarvest's topple tween so the leaves lay flat instead of swinging down
## into the ground with the trunk. `root_start_q` is the root's upright orientation at fell start.
static func orient_head_flat(inst: Node3D, root_start_q: Quaternion) -> void:
	if inst == null:
		return
	# head_world = root_now * head_local; setting head_local = root_now⁻¹ * root_start pins
	# head_world to root_start (the upright pose) regardless of how far the trunk has tipped.
	var counter: Quaternion = inst.quaternion.inverse() * root_start_q
	var head: Node3D = inst.get_node_or_null("Head") as Node3D
	if head != null:
		head.quaternion = counter
	var berries: Node3D = inst.get_node_or_null("Berries") as Node3D
	if berries != null:
		berries.quaternion = counter


## Drops a flat collider under the fallen crown so the player collides with the downed head instead
## of walking through the leaves. A world-space upright puck at the head's footprint, independent of
## the tipped trunk's rotation. Idempotent (added once). Call on topple landing.
static func add_fallen_head_collision(inst: Node3D) -> void:
	if inst == null or inst.has_node(NodePath(String(FALLEN_HEAD_COLLIDER))):
		return
	var head: Node3D = inst.get_node_or_null("Head") as Node3D
	if head == null:
		return
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.name = FALLEN_HEAD_COLLIDER
	var cyl: CylinderShape3D = CylinderShape3D.new()
	var head_scale: float = maxf(head.scale.y, 0.05)
	cyl.radius = CROWN_COLLISION_RADIUS * head_scale
	cyl.height = CROWN_COLLISION_HEIGHT
	shape.shape = cyl
	inst.add_child(shape)
	# Upright basis → the cylinder's axis is world-up, so it's a flat disc resting on the terrain at
	# the crown's XZ, seated on the stump's ground level (inst origin Y) regardless of the root's tip.
	var crown: Vector3 = head.global_position
	var ground_y: float = inst.global_position.y + CROWN_COLLISION_HEIGHT * 0.5
	shape.global_transform = Transform3D(Basis(), Vector3(crown.x, ground_y, crown.z))


## Stable per-position variant seed (matches RockMeshBuilder.dress's hashing trick).
static func pos_seed(pos: Vector3) -> int:
	return absi(int(round(pos.x * 31.0 + pos.z * 17.0)))


## Real trunk height for a whole-unit age: SAPLING_FRAC of full at unit 1 → full at the max unit.
static func trunk_height_for(units: int) -> float:
	var u: int = clampi(units, SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	var span: int = maxi(SceneAssetRegistry.GROWTH_UNITS_MAX - SceneAssetRegistry.GROWTH_UNITS_MIN, 1)
	var t: float = float(u - SceneAssetRegistry.GROWTH_UNITS_MIN) / float(span)
	return BASE_TRUNK_HEIGHT * lerpf(SAPLING_FRAC, 1.0, t)


## Head scale by age: ramps from a sapling crown up to full size at the SCALE_PIVOT, then holds (past the
## pivot the trunk grows taller but the canopy stays full-size).
static func head_scale_for(units: int) -> float:
	var u: int = clampi(units, SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	if u >= SCALE_PIVOT_UNIT:
		return 1.0
	var span: int = maxi(SCALE_PIVOT_UNIT - SceneAssetRegistry.GROWTH_UNITS_MIN, 1)
	var t: float = float(u - SceneAssetRegistry.GROWTH_UNITS_MIN) / float(span)
	return lerpf(HEAD_SCALE_SAPLING, 1.0, t)


## Trunk thickness (x/z scale) by age: ramps from a thin sapling up to ~2× by the SCALE_PIVOT, then holds —
## past the pivot the trunk gets taller (trunk_height_for) but not thicker.
static func trunk_radius_for(units: int) -> float:
	var u: int = clampi(units, SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
	if u >= SCALE_PIVOT_UNIT:
		return TRUNK_RADIUS_MAX
	var span: int = maxi(SCALE_PIVOT_UNIT - SceneAssetRegistry.GROWTH_UNITS_MIN, 1)
	var t: float = float(u - SceneAssetRegistry.GROWTH_UNITS_MIN) / float(span)
	return lerpf(TRUNK_RADIUS_SAPLING, TRUNK_RADIUS_MAX, t)


## The cached curved-trunk ArrayMesh for `variant`.
static func trunk_mesh(variant: int) -> ArrayMesh:
	var key: int = posmod(variant, TRUNK_VARIANT_COUNT)
	if not _trunk_cache.has(key):
		_trunk_cache[key] = _build_trunk(key)
	return _trunk_cache[key]


## The cached frond-head ArrayMesh for `variant`.
static func head_mesh(variant: int) -> ArrayMesh:
	var key: int = posmod(variant, HEAD_VARIANT_COUNT)
	if not _head_cache.has(key):
		_head_cache[key] = _build_head(key)
	return _head_cache[key]


## The lower-third lean amount (BEND_MIN..BEND_MAX) of a trunk variant — ensures the variant is built so
## the stashed bend exists. Used by WorldHarvest to damp a curved felled trunk's roll.
static func bend_for(variant: int) -> float:
	var key: int = posmod(variant, TRUNK_VARIANT_COUNT)
	if not _trunk_bend.has(key):
		trunk_mesh(key)   # builds the variant → populates _trunk_bend[key]
	return float(_trunk_bend.get(key, BEND_MIN))


## The shared palm-trunk toon material (built once) — reused for felled-log segment meshes.
static func trunk_material() -> ShaderMaterial:
	return _trunk_mat()


# ── trunk geometry ───────────────────────────────────────────────────────────

## One curved unit-height trunk: a swept ring along a sin^2 lean whose top tangent is vertical.
static func _build_trunk(variant: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = PALM_SEED_BASE + variant
	var dir_ang: float = rng.randf() * TAU
	var dir: Vector3 = Vector3(cos(dir_ang), 0.0, sin(dir_ang))
	var bend: float = rng.randf_range(BEND_MIN, BEND_MAX)
	# Stash the off-axis tip (unit space) so apply_growth can seat the head at the real top-centre, and the
	# bend amount so a felled trunk's segments know how curved this palm was (curved ⇒ barely rolls).
	_trunk_tip[posmod(variant, TRUNK_VARIANT_COUNT)] = Vector3(bend * dir.x, 1.0, bend * dir.z)
	_trunk_bend[posmod(variant, TRUNK_VARIANT_COUNT)] = bend
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Precompute the ring levels (positions + smooth radial normals).
	var rings: Array = []          # Array of PackedVector3Array (positions)
	for i in range(TRUNK_BANDS + 1):
		var t: float = float(i) / float(TRUNK_BANDS)
		# Extreme bend over the lower third, then vertical (smoothstep flat-tops at BEND_FRACTION).
		var lean: float = bend * smoothstep(0.0, BEND_FRACTION, t)
		var center: Vector3 = Vector3(lean * dir.x, t, lean * dir.z)
		var radius: float = lerpf(TRUNK_BOTTOM_R, TRUNK_TOP_R, t)
		var ring: PackedVector3Array = PackedVector3Array()
		for sdx in range(TRUNK_SIDES):
			var a: float = TAU * float(sdx) / float(TRUNK_SIDES)
			ring.append(center + Vector3(cos(a) * radius, 0.0, sin(a) * radius))
		rings.append(ring)
	# Side wall: one quad band per (ring i → i+1) × side.
	for i in range(TRUNK_BANDS):
		var lower: PackedVector3Array = rings[i]
		var upper: PackedVector3Array = rings[i + 1]
		for sdx in range(TRUNK_SIDES):
			var n0: int = sdx
			var n1: int = (sdx + 1) % TRUNK_SIDES
			var a0: float = TAU * float(n0) / float(TRUNK_SIDES)
			var a1: float = TAU * float(n1) / float(TRUNK_SIDES)
			var rn0: Vector3 = Vector3(cos(a0), 0.0, sin(a0))   # smooth radial normals
			var rn1: Vector3 = Vector3(cos(a1), 0.0, sin(a1))
			_emit_tri(st, lower[n0], lower[n1], upper[n1], rn0, rn1, rn1)
			_emit_tri(st, lower[n0], upper[n1], upper[n0], rn0, rn1, rn0)
	# Top cap fan (the head covers it, but a far/low angle would see the hole otherwise).
	var top: PackedVector3Array = rings[TRUNK_BANDS]
	var top_center: Vector3 = Vector3(bend * dir.x, 1.0, bend * dir.z)   # off-axis top (the held bend)
	for sdx in range(TRUNK_SIDES):
		var n1b: int = (sdx + 1) % TRUNK_SIDES
		_emit_tri(st, top_center, top[sdx], top[n1b], Vector3.UP, Vector3.UP, Vector3.UP)
	return st.commit()


## Emits one triangle, fixing the winding so the front face reads from OUTSIDE (Godot renders
## the clockwise-wound side as front — i.e. the winding's geometric normal must point inward),
## while keeping the supplied SMOOTH normals for lighting. `outward` is the triangle's outward
## reference (the average of its vertex normals).
static func _emit_tri(st: SurfaceTool, pa: Vector3, pb: Vector3, pc: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	var outward: Vector3 = (na + nb + nc).normalized()
	var gn: Vector3 = (pb - pa).cross(pc - pa)
	if gn.dot(outward) > 0.0:
		# Geometric normal points outward → flip winding (swap b and c, and their normals).
		var tp: Vector3 = pb
		pb = pc
		pc = tp
		var tn: Vector3 = nb
		nb = nc
		nc = tn
	st.set_normal(na)
	st.add_vertex(pa)
	st.set_normal(nb)
	st.add_vertex(pb)
	st.set_normal(nc)
	st.add_vertex(pc)


# ── head geometry ────────────────────────────────────────────────────────────

## A radial fan of drooping frond blades (vertex-coloured green, two-sided material). Each frond
## is two tapered quad segments: root → mid (rising) → tip (drooping below the crown).
static func _build_head(variant: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = PALM_SEED_BASE + 5000 + variant
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count: int = rng.randi_range(FROND_COUNT_MIN, FROND_COUNT_MAX)
	var offset: float = rng.randf() * TAU
	for i in range(count):
		var ang: float = offset + TAU * float(i) / float(count) + rng.randf_range(-FROND_ANGLE_JITTER, FROND_ANGLE_JITTER)
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		var perp: Vector3 = Vector3(-sin(ang), 0.0, cos(ang))
		var fscale: float = rng.randf_range(FROND_SCALE_MIN, FROND_SCALE_MAX)
		var droop: float = FROND_DROOP * rng.randf_range(0.8, 1.2)
		_build_frond(st, dir, perp, FROND_LENGTH * fscale, FROND_W_ROOT * fscale, FROND_W_TIP * fscale,
			FROND_RISE * fscale, droop * fscale, FROND_SEGS)
	return st.commit()


## One drooping multi-segment palm frond (the reusable "single frond unit"): a tapered blade swept along an
## arch-then-droop centreline, `segs` segments (2*segs tris). The two-sided material renders both faces.
static func _build_frond(st: SurfaceTool, dir: Vector3, perp: Vector3, length: float, w_root: float,
		w_tip: float, rise: float, droop: float, segs: int) -> void:
	var prev_l: Vector3 = perp * w_root
	var prev_r: Vector3 = perp * -w_root
	for k in range(1, segs + 1):
		var t: float = float(k) / float(segs)
		var up: float = rise * sin(t * PI) * 0.5 + droop * t   # arches up mid-frond, droops at the tip
		var center: Vector3 = dir * (length * t) + Vector3.UP * up
		var w: float = lerpf(w_root, w_tip, t)
		var cl: Vector3 = center + perp * w
		var cr: Vector3 = center - perp * w
		_add_blade(st, prev_l, prev_r, cr, cl)
		prev_l = cl
		prev_r = cr


## A tapered blade quad (b0,b1 at the base, t1,t0 at the tip), two triangles, green vertex
## colour, normal up. The two-sided material renders it from both faces.
static func _add_blade(st: SurfaceTool, b0: Vector3, b1: Vector3, t1: Vector3, t0: Vector3) -> void:
	for v: Vector3 in [b0, b1, t1, b0, t1, t0]:
		st.set_color(FROND_COLOR)
		st.set_normal(Vector3.UP)
		st.add_vertex(v)


# ── shared meshes / materials (built once, reused map-wide) ───────────────────

static func _coconut() -> SphereMesh:
	if _coconut_mesh == null:
		_coconut_mesh = SphereMesh.new()
		_coconut_mesh.radial_segments = 8
		_coconut_mesh.rings = 4
		_coconut_mesh.radius = 0.28
		_coconut_mesh.height = 0.56
	return _coconut_mesh


static func _trunk_mat() -> ShaderMaterial:
	if _trunk_material == null:
		_trunk_material = _toon_material(TRUNK_COLOR)
	return _trunk_material


static func _coconut_mat() -> ShaderMaterial:
	if _coconut_material == null:
		_coconut_material = _toon_material(COCONUT_COLOR)
	return _coconut_material


## The two-sided, vertex-coloured frond material (built once). Two-sided so the flat drooping
## fronds read from above and below without doubling the geometry (the toon shader culls backs).
static func _frond_mat() -> StandardMaterial3D:
	if _frond_material == null:
		_frond_material = StandardMaterial3D.new()
		_frond_material.vertex_color_use_as_albedo = true
		_frond_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_frond_material.roughness = 0.9
	return _frond_material


## One shared toon ShaderMaterial in `color` (matches the trunk/coconut look across the map).
static func _toon_material(color: Color) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load("res://ff27/shaders/toon.gdshader")
	mat.set_shader_parameter("albedo_color", color)
	mat.set_shader_parameter("shadow_threshold", 0.4)
	mat.set_shader_parameter("shadow_softness", 0.02)
	mat.set_shader_parameter("shadow_color", Color(0.6, 0.5, 0.7, 1.0))
	mat.set_shader_parameter("rim_power", 3.0)
	mat.set_shader_parameter("rim_intensity", 0.3)
	mat.set_shader_parameter("rim_color", Color(1.0, 1.0, 1.0, 1.0))
	mat.set_shader_parameter("use_vertex_color", false)
	return mat
