## ProjectileFx3D — shared 3D projectile VFX builders (cosmetic only).
##
## The 3D layers already own their hit resolution and, where a shot physically travels, their own
## damage-carrying projectile (overworld SpellProjectile, Empire Icon EIProjectile). This class is the
## shared VISUAL toolkit those and the melee layers draw from, so every glowing core and elemental
## spray looks the same:
##   • build_core_mesh(element, shape, size) — the tinted glow-sphere / streak core a travelling
##     projectile parents as its body (used by SpellProjectile; available to EIProjectile).
##   • spawn_cone(world, from, to, element) — a short palette spray from a caster (flames / frost
##     breath / a Brawl special cast), self-freeing.
## Impacts go through ImpactBurst; the 2D translation lives on AttackArrowsOverlay.
##
## Budget: SphereMesh at 12/6 (BALL) / 8/4 (BOLT streak), meshes + materials pooled, shadows off, a
## visibility_range so distant fx cull. CPUParticles3D (not GPU) for the Compatibility renderer.
class_name ProjectileFx3D
extends RefCounted

const CONE_LIFETIME: float = 0.4
const _CULL_RANGE: float = 70.0

static var _sphere_mesh: SphereMesh = null   # BALL core (unit sphere; node scale = diameter)
static var _bolt_mesh: SphereMesh = null     # BOLT core (unit sphere; stretched via node scale)
static var _core_mats: Dictionary = {}       # color rgba32 int → StandardMaterial3D

## Builds a tinted, unshaded, emissive core MeshInstance3D for an (element, shape, size) — a glow
## sphere for BALL, a stretched sphere streak for BOLT (long axis = local +Z). Pooled meshes +
## materials, shadows off, culled at range. Shared by the overworld SpellProjectile so every glowing
## projectile core looks the same. `size` is the core diameter (world units). The caller adds it to a
## travelling projectile node and (for BOLT) orients that node along the flight direction.
static func build_core_mesh(element: int, shape: int, size: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = _CULL_RANGE
	var sz: float = maxf(size, 0.05)
	if shape == ProjectileShape.Kind.BOLT:
		mi.mesh = _bolt_mesh_shared()
		mi.scale = Vector3(0.32, 0.32, 1.0) * sz * 2.0
	else:  # BALL and any core-bearing default
		mi.mesh = _sphere_mesh_shared()
		mi.scale = Vector3.ONE * sz
	mi.material_override = _core_material(ElementPalette.for_element(element).core_color(), ElementPalette.for_element(element).glow_energy)
	return mi

## A short cone spray from `from` toward `to` (flames / frost breath / a Brawl special cast), tinted by
## the element palette and self-freeing. `size` scales the spray (0.5 = nominal); `density` multiplies
## the particle count (an authored cosmetic multiplier).
static func spawn_cone(world: Node, from: Vector3, to: Vector3, element: int, size: float = 0.6, density: float = 1.0, game: StringName = &"") -> void:
	if world == null or not ParticleQuality.can_spawn(game):
		return
	var pal: ElementPalette = ElementPalette.for_element(element)
	var dir: Vector3 = to - from
	dir = dir.normalized() if dir.length() > 0.001 else Vector3.FORWARD
	var p: CPUParticles3D = CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	var authored := maxi(int(round(float(pal.amount) * 1.5 * maxf(density, 0.1))), 6)
	p.amount = authored if game == &"" else ParticleQuality.scaled_amount(authored, game)
	p.lifetime = CONE_LIFETIME
	p.explosiveness = 0.6
	p.direction = dir
	p.spread = 28.0
	p.gravity = dir * 2.0
	var s: float = maxf(size, 0.1) / 0.5
	p.initial_velocity_min = 3.0 * s
	p.initial_velocity_max = 7.0 * s
	p.scale_amount_min = 0.06 * s
	p.scale_amount_max = 0.16 * s
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.14, 0.14) * maxf(s, 0.4)
	p.mesh = quad
	p.material_override = ImpactBurst.burst_material(element)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = _CULL_RANGE
	world.add_child(p)
	ParticleQuality.track(p, game, authored)
	p.global_position = from
	p.finished.connect(p.queue_free)

# ---------------------------------------------------------------------------
# Pooled geometry / materials
# ---------------------------------------------------------------------------

static func _sphere_mesh_shared() -> SphereMesh:
	if _sphere_mesh == null:
		var s: SphereMesh = SphereMesh.new()
		s.radius = 0.5
		s.height = 1.0
		s.radial_segments = 12
		s.rings = 6
		_sphere_mesh = s
	return _sphere_mesh

static func _bolt_mesh_shared() -> SphereMesh:
	if _bolt_mesh == null:
		var s: SphereMesh = SphereMesh.new()
		s.radius = 0.5
		s.height = 1.0
		s.radial_segments = 8
		s.rings = 4
		_bolt_mesh = s
	return _bolt_mesh

## Pooled unshaded emissive core material, keyed by colour (like EIProjectile._mats) so building a
## core allocates no RenderingServer resources beyond the first of each colour.
static func _core_material(col: Color, glow: float) -> StandardMaterial3D:
	var key: int = col.to_rgba32()
	var mat: StandardMaterial3D = _core_mats.get(key, null)
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = glow
		_core_mats[key] = mat
	return mat
