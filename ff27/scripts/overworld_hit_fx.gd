## OverworldHitFx — hit-feedback visuals for overworld melee (and a hitbox debug viz).
##
## Two cues, keyed on whether the struck thing has a health bar (i.e. is damageable):
##   • RED translucent sphere where a swing connects with a health-bar target (enemy / dummy / tree / rock)
##     — also the "confirm the weapon hitbox landed" marker.
##   • GOLD spark burst where a swing strikes non-damageable world geometry (ground / decorative props).
##
## Plus an optional faint per-frame marker that traces the weapon's live hitbox volume during a swing
## (OverworldMelee.HITBOX_DEBUG_DRAW), so the hitboxes are visible even when they miss.
##
## All visuals are unshaded + shadowless + self-freeing, sized for the Compatibility / integrated-GPU
## budget (low-poly sphere, CPUParticles3D not GPU). Pure static, no scene dependencies.
class_name OverworldHitFx

## Solid-ish red for a confirmed hit on a health-bar target.
const HIT_RED: Color = Color(1.0, 0.13, 0.13, 0.55)
## Very faint red for the per-frame hitbox-volume trace.
const HITBOX_FAINT: Color = Color(1.0, 0.15, 0.15, 0.16)
## Warm gold for a strike on non-damageable world geometry.
const SPARK_GOLD: Color = Color(1.0, 0.82, 0.28)

const MARKER_LIFE: float = 0.35


## A translucent unshaded sphere of `radius` at world `pos`, fading + shrinking out over `life` then
## self-freeing. Used for the confirmed-hit marker (red) and the faint hitbox-volume trace.
static func spawn_marker(world: Node, pos: Vector3, color: Color = HIT_RED,
		radius: float = 0.12, life: float = MARKER_LIFE) -> void:
	if world == null or not is_instance_valid(world):
		return
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8   # CLAUDE.md primitive budget (small decoration).
	mesh.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = pos
	var tw: Tween = mi.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, life)
	tw.parallel().tween_property(mi, "scale", Vector3(0.4, 0.4, 0.4), life)
	tw.tween_callback(mi.queue_free)


## A short one-shot burst of glowing sparks at world `pos` (default gold), self-freeing once it finishes.
## CPUParticles3D (not GPU) for the Compatibility / integrated-GPU budget — mirrors SpellProjectile's burst.
static func spawn_sparks(world: Node, pos: Vector3, color: Color = SPARK_GOLD) -> void:
	if world == null or not is_instance_valid(world):
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 14
	p.lifetime = 0.40
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0.0, -9.8, 0.0)
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.11
	var quad := QuadMesh.new()
	quad.size = Vector2(0.11, 0.11)
	p.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.2
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	p.material_override = mat
	world.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
