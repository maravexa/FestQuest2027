class_name SpellProjectile
extends Area3D

## A glowing purple sphere fired by the Mage Staff (see OverworldMagic). It flies straight forward,
## damages the first damageable it touches (via the shared `apply_damage` seam), and despawns on any
## solid hit or after a short lifetime. Bigger (more-charged) shots carry more damage.
##
## Built entirely in code — the spawner calls `setup()` right after adding it to the world. The same
## `build_glow_sphere()` helper renders the charge orb in OverworldMagic, so the orb and the shot it
## becomes look identical.

const SPEED: float = 18.0           # travel speed (m/s)
const LIFETIME: float = 4.0         # despawn after this many seconds if it hits nothing
## The signature spell colour.
const PURPLE: Color = Color(0.62, 0.24, 1.0)

var _vel: Vector3 = Vector3.ZERO
var _damage: int = 0
var _caster: Node = null
var _life: float = LIFETIME


## Builds a glowing, unshaded purple sphere of the given diameter (the base mesh is a unit sphere, so
## the node scale IS the diameter). Shared by the projectile and the charge orb.
static func build_glow_sphere(diameter: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 12   # budget: a focal effect, but kept modest
	sphere.rings = 6
	mi.mesh = sphere
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = PURPLE
	mat.emission_enabled = true
	mat.emission = PURPLE
	mat.emission_energy_multiplier = 2.2
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * maxf(diameter, 0.01)
	return mi


## Arms the projectile at `origin`, heading along `dir`, sized to `diameter`, dealing `damage`. The
## `caster` is ignored on contact so the shot never hits the player who fired it.
func setup(origin: Vector3, dir: Vector3, diameter: float, damage: int, caster: Node) -> void:
	global_position = origin
	_vel = dir.normalized() * SPEED
	_damage = damage
	_caster = caster

	add_child(build_glow_sphere(diameter))

	# A short-range point light so the bolt visibly glows on the toon-shaded world.
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = PURPLE
	light.light_energy = 1.6
	light.omni_range = maxf(diameter * 4.0, 2.0)
	light.shadow_enabled = false
	add_child(light)

	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = maxf(diameter * 0.5, 0.05)
	shape.shape = sphere
	add_child(shape)

	# Detect the world/solids layer (terrain + the dummy body) and the dedicated damageable layer.
	collision_layer = 0
	collision_mask = (1 << 0) | (1 << 2)
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	global_position += _vel * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()


func _on_body_entered(body: Node3D) -> void:
	if body == _caster:
		return   # never hit the caster
	if body.has_method("apply_damage"):
		body.apply_damage(_damage, _caster)
	elif WorldHarvest.is_harvestable(body):
		WorldHarvest.chop(body, _damage, _caster)   # chop a scattered tree/palm/bush/rock
	# Burst of purple sparks at the impact point — on ANY solid contact (a damageable actor OR terrain).
	# Parented to the world (not this node) so it outlives the projectile, which despawns now.
	spawn_hit_sparks(get_parent(), global_position)
	queue_free()


## Spawns a short one-shot burst of glowing purple sparks at `pos` under `world`, self-freeing once the
## burst finishes. CPUParticles3D (not GPU) for the Compatibility / integrated-GPU budget.
static func spawn_hit_sparks(world: Node, pos: Vector3) -> void:
	if world == null:
		return
	var p: CPUParticles3D = CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 16
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0.0, -9.8, 0.0)
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.12
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.12, 0.12)
	p.mesh = quad
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = PURPLE
	mat.emission_enabled = true
	mat.emission = PURPLE
	mat.emission_energy_multiplier = 2.2
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	p.material_override = mat
	world.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
