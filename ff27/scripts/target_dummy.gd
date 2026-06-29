class_name TargetDummy
extends CharacterBody3D

## A simple practice target for the overworld melee combat: a plain white capsule with 20 HP and a
## floating health bar. It implements the overworld "damageable" seam — any attacker that finds it via
## a physics query and calls `apply_damage(amount, source)` chips its health. At 0 HP it tips over and
## despawns.
##
## Collision: it sits on the solid body layer (so the player bumps into it) AND a dedicated DAMAGEABLE
## layer that melee hit-scans mask against, and it collides with the world (layer 1) so gravity rests
## it on the terrain. See OverworldMelee.DAMAGEABLE_MASK — the two must agree.

## Physics layer (1-based, as the set_collision_*_value API expects) marking a body as damageable by
## melee. OverworldMelee.DAMAGEABLE_MASK is the matching bitmask (1 << (DAMAGEABLE_LAYER - 1)).
const DAMAGEABLE_LAYER: int = 3
## Starting / maximum health.
const MAX_HP: int = 20
## Fall acceleration while not yet resting on the ground (mirrors the player's take-off gravity).
const GRAVITY: float = 18.0
## Capsule dimensions — origin sits at the FEET, so spawners can drop it straight onto the terrain.
const BODY_RADIUS: float = 0.4
const BODY_HEIGHT: float = 1.8

## Emitted once when the dummy's health hits zero (before its corpse tween + despawn), so a spawner
## can schedule a respawn at the same spot.
signal died

var _hp: int = MAX_HP
var _dead: bool = false
var _mesh: MeshInstance3D = null
var _mat: StandardMaterial3D = null
var _bar: WorldHealthBar = null

# --- Damageable defensive block (COMBAT_DAMAGE_MATRIX.md §2) -------------------------------------------
# All fields default to a FLESH-ONLY target: no shield, no armor, no stagger threshold consumed yet, so
# existing dummies are unchanged. The layered resolver (shield → armor → flesh, bleed, stagger) and the
# regen timers arrive in Phase 1I; this phase only declares the block and sums portions to flesh.
var shield_integrity: float = 0.0
var shield_max: float = 0.0
var shield_arc_deg: float = 120.0   # front-arc width a shield would cover (dormant: shield_max == 0)
var shield_facing: Vector3 = Vector3.FORWARD
var armor_value: float = 0.0
var armor_integrity: float = 0.0
var armor_max: float = 0.0
var poise: float = 0.0
var poise_max: float = 0.0
var bleed_stacks: int = 0
# Regen timers — declared for 1I, unused this phase.
var _shield_regen_timer: float = 0.0
var _poise_regen_timer: float = 0.0


func _ready() -> void:
	# Solid on the world body layer (player bumps it) + tagged damageable; collides with the world so
	# gravity settles it onto the terrain.
	collision_layer = 0
	collision_mask = 0
	set_collision_layer_value(1, true)
	set_collision_layer_value(DAMAGEABLE_LAYER, true)
	set_collision_mask_value(1, true)
	_build_body()
	_build_bar()


func _build_body() -> void:
	var cap_shape: CapsuleShape3D = CapsuleShape3D.new()
	cap_shape.radius = BODY_RADIUS
	cap_shape.height = BODY_HEIGHT
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = cap_shape
	shape.position.y = BODY_HEIGHT * 0.5
	add_child(shape)

	_mesh = MeshInstance3D.new()
	var cap_mesh: CapsuleMesh = CapsuleMesh.new()
	cap_mesh.radius = BODY_RADIUS
	cap_mesh.height = BODY_HEIGHT
	cap_mesh.radial_segments = 10   # budget: keep the practice prop cheap
	cap_mesh.rings = 4
	_mesh.mesh = cap_mesh
	_mesh.position.y = BODY_HEIGHT * 0.5
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.95, 0.95, 0.95)
	_mat.roughness = 1.0
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)


func _build_bar() -> void:
	_bar = WorldHealthBar.new()
	_bar.position.y = BODY_HEIGHT + 0.4   # float just above the head
	add_child(_bar)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	# Settle onto the ground; the dummy never walks, so horizontal velocity stays zero.
	velocity.x = 0.0
	velocity.z = 0.0
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()


## The overworld damageable seam. Subtracts `amount`, updates the bar, flashes red, and dies at 0.
## `source` is the attacker (unused for now; here so future knockback / aggro can read it).
func apply_damage(amount: int, _source: Node = null) -> void:
	if _dead or amount <= 0:
		return
	_hp = maxi(_hp - amount, 0)
	if _bar != null:
		_bar.set_fraction(float(_hp) / float(MAX_HP))
	_flash()
	if _hp <= 0:
		_die()


## The packet damage seam (Phase 1H). NAIVE resolution only: flesh damage = the sum of the four physical
## portions, with no shield/armor layers and no per-type multipliers — so a hit deals exactly the same
## total as the pre-1H int path (the caller splits combat_damage across the profile, total() re-sums it).
## Delegates to apply_damage() so HP/bar/flash/death stay byte-for-byte identical. Returns the §8 result
## shape (only flesh_dmg populated this phase). The layered pipeline + bleed/stagger land in 1I.
func apply_damage_packet(packet: DamagePacket, source: Node = null) -> Dictionary:
	var flesh_dmg: int = int(round(packet.total()))
	apply_damage(flesh_dmg, source)
	return {"flesh_dmg": flesh_dmg, "shield_broke": false, "staggered": false}


## A brief red hit-flash for feedback.
func _flash() -> void:
	if _mat == null:
		return
	_mat.albedo_color = Color(1.0, 0.35, 0.35)
	var tw: Tween = create_tween()
	tw.tween_property(_mat, "albedo_color", Color(0.95, 0.95, 0.95), 0.18)


## Tip over, sink, and despawn. Collision is cleared first so a corpse mid-fall blocks nothing and
## can't be hit again.
func _die() -> void:
	_dead = true
	collision_layer = 0
	collision_mask = 0
	if _bar != null:
		_bar.visible = false
	died.emit()
	var tw: Tween = create_tween()
	tw.tween_property(_mesh, "rotation:z", PI * 0.5, 0.45)
	tw.parallel().tween_property(self, "position:y", position.y - 0.4, 0.45)
	tw.tween_callback(queue_free)
