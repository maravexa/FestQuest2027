## ImpactBurst — the shared, palette-driven impact spark burst.
##
## Generalises the old hardcoded-purple SpellProjectile.spawn_hit_sparks() into an element-aware
## one-shot: a short CPUParticles3D burst tinted by the element's ElementPalette, with a
## direction/gravity/velocity profile chosen from the palette's Motion hint. Used at every
## projectile impact across the layers (overworld spell/ranged, Empire Icon bolts, Icon Arena
## hitscan, Icon Brawl connects).
##
## CPUParticles3D (not GPU) for the Compatibility / integrated-GPU budget; shadows off; a modest
## visibility_range so distant bursts cull. Particle materials are pooled per element.
class_name ImpactBurst
extends RefCounted

const _CULL_RANGE: float = 55.0

static var _mats: Dictionary = {}  # element int → StandardMaterial3D (billboard particle material)

## Spawns a self-freeing impact burst at `pos` (global) under `world`, coloured for `element`.
## `scale` grows/shrinks the burst (velocity, particle size, mesh) for bigger hits; `density`
## (an authored cosmetic multiplier) multiplies the particle count.
static func spawn(world: Node, pos: Vector3, element: int, scale: float = 1.0, density: float = 1.0, game: StringName = &"") -> void:
	if world == null or not ParticleQuality.can_spawn(game):
		return
	var pal: ElementPalette = ElementPalette.for_element(element)
	var p: CPUParticles3D = CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	var authored := maxi(int(round(float(pal.amount) * maxf(density, 0.1))), 4)
	p.amount = authored if game == &"" else ParticleQuality.scaled_amount(authored, game)
	p.lifetime = pal.lifetime
	p.explosiveness = 1.0
	p.spread = pal.spread
	var prof: Dictionary = _motion_profile(pal.motion)
	p.direction = prof["dir"]
	p.gravity = prof["gravity"]
	p.initial_velocity_min = float(prof["vmin"]) * scale
	p.initial_velocity_max = float(prof["vmax"]) * scale
	p.scale_amount_min = 0.05 * scale
	p.scale_amount_max = 0.13 * scale
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.12, 0.12) * scale
	p.mesh = quad
	p.material_override = burst_material(element)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = _CULL_RANGE
	world.add_child(p)
	ParticleQuality.track(p, game, authored)
	p.global_position = pos
	p.finished.connect(p.queue_free)

## Direction / gravity / velocity profile for a palette Motion. Rising elements (fire, heal, poison
## smoke) drift up with light gravity; frost/blood settle slowly; storm/shred/physical burst hard
## and fall. Returns { dir: Vector3, gravity: Vector3, vmin: float, vmax: float }.
static func _motion_profile(motion: int) -> Dictionary:
	match motion:
		ElementPalette.Motion.RISE, ElementPalette.Motion.GLOW, ElementPalette.Motion.SMOKE:
			return {"dir": Vector3.UP, "gravity": Vector3(0.0, -1.5, 0.0), "vmin": 1.5, "vmax": 3.5}
		ElementPalette.Motion.DRIFT, ElementPalette.Motion.MIST:
			return {"dir": Vector3.UP, "gravity": Vector3(0.0, -3.0, 0.0), "vmin": 1.0, "vmax": 2.5}
		ElementPalette.Motion.SWIRL:
			return {"dir": Vector3.UP, "gravity": Vector3(0.0, -2.0, 0.0), "vmin": 2.0, "vmax": 4.5}
		ElementPalette.Motion.FLICKER, ElementPalette.Motion.SPARK:
			return {"dir": Vector3.UP, "gravity": Vector3(0.0, -9.8, 0.0), "vmin": 3.0, "vmax": 6.5}
		_:  # DUST and any default
			return {"dir": Vector3.UP, "gravity": Vector3(0.0, -9.8, 0.0), "vmin": 2.0, "vmax": 5.0}

## Pooled unshaded, emissive, billboard particle material for an element (the accent colour as the
## base tint so the burst is bright against the toon world). One per element; shared by ImpactBurst
## and ProjectileFx3D.spawn_cone.
static func burst_material(element: int) -> StandardMaterial3D:
	var mat: StandardMaterial3D = _mats.get(element, null)
	if mat == null:
		var pal: ElementPalette = ElementPalette.for_element(element)
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = pal.accent
		mat.emission_enabled = true
		mat.emission = pal.accent
		mat.emission_energy_multiplier = pal.glow_energy
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.billboard_keep_scale = true
		_mats[element] = mat
	return mat
