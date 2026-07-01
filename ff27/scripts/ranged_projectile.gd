class_name RangedProjectile
extends Area3D

## A fired ranged round (ball / arrow / cannonball). It flies straight and, on impact, resolves a
## DamagePacket (+ riders) through the EXISTING Damageable matrix — ranged is a packet SOURCE, not a new
## damage model (ranged spec §2). Unlike SpellProjectile (a flat int through the legacy apply_damage seam),
## this calls apply_damage_packet, supports the explode rider (an area resolve in a blast radius), and
## refunds recoverable arrows on resolve. Built in code by OverworldRanged.setup-style spawn.

const SPEED_DEFAULT: float = 28.0    # m/s (firmer than the 18 m/s spell bolt)
const LIFETIME: float = 4.0          # despawn (counts as a terrain "miss") after this many seconds
## Solid world + dedicated damageable physics layers (must match TargetDummy / SpellProjectile).
const HIT_MASK: int = (1 << 0) | (1 << 2)
const DAMAGEABLE_MASK: int = 1 << 2

var _vel: Vector3 = Vector3.ZERO
## Downward acceleration (m/s²) applied in flight — firearms pass RangedConstants.PROJECTILE_GRAVITY so
## the round arcs and drops over distance; 0 (the default) flies dead straight (bows / spell-style rounds).
var _gravity: float = 0.0
var _life: float = LIFETIME
var _source: Node = null
# Packet portions (already launcher × ammo, split by the ammo profile) + carried riders / stagger.
var _slash: float = 0.0
var _pierce: float = 0.0
var _chop: float = 0.0
var _blunt: float = 0.0
var _stagger: float = 0.0
var _riders: Array[Dictionary] = []
# Splash (from the explode rider): 0 radius = a single-target round.
var _splash_radius: float = 0.0
var _splash_falloff: float = 0.3
# Arrow recovery: the inventory ammo id to refund + the hit / terrain-miss chances (0 = firearms, no recovery).
var _recover_ammo_id: StringName = &""
var _recover_hit: float = 0.0
var _recover_miss: float = 0.0
var _resolved: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## Arms the round at `origin` heading `dir`, carrying `packet` (portions + riders + stagger). `recover_*`
## drive arrow recovery (leave default for firearms). The packet's hit_dir is recomputed per impact.
func setup(origin: Vector3, dir: Vector3, speed: float, packet: DamagePacket, source: Node,
		recover_ammo_id: StringName = &"", recover_hit: float = 0.0, recover_miss: float = 0.0,
		grav: float = 0.0) -> void:
	global_position = origin
	_vel = dir.normalized() * maxf(speed, 1.0)
	_gravity = maxf(grav, 0.0)
	_source = source
	_slash = packet.slash
	_pierce = packet.pierce
	_chop = packet.chop
	_blunt = packet.blunt
	_stagger = packet.stagger_power
	_riders = packet.riders
	for r: Dictionary in _riders:
		if r.get(&"kind", &"") == &"explode":
			_splash_radius = float(r.get(&"radius", 0.0))
			_splash_falloff = float(r.get(&"edge_falloff", 0.3))
	_recover_ammo_id = recover_ammo_id
	_recover_hit = recover_hit
	_recover_miss = recover_miss
	_rng.randomize()

	add_child(_build_mesh())
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.12
	shape.shape = sphere
	add_child(shape)

	collision_layer = 0
	collision_mask = HIT_MASK
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)


## A small low-poly metal bead — placeholder visuals only (real art is out of scope, §10).
func _build_mesh() -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.08
	sphere.height = 0.16
	sphere.radial_segments = 8   # budget: a tiny round, keep it cheap
	sphere.rings = 4
	mi.mesh = sphere
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.22, 0.2)
	mat.metallic = 0.6
	mat.roughness = 0.4
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _physics_process(delta: float) -> void:
	# Bullet drop: firearms accelerate downward each step so the round follows a gravity arc (bows/spells
	# pass gravity 0 and stay straight). Applied before the sweep so the tested segment matches the arc.
	if _gravity > 0.0:
		_vel += Vector3.DOWN * _gravity * delta
	# Sweep the segment we're about to cross so a fast round resolves the FIRST solid/damageable along it
	# (the bare Area3D body_entered tunnels through the thin terrain heightmap + slim trunks at this
	# speed). A round that reaches bare ground now impacts there instead of passing through.
	var next: Vector3 = global_position + _vel * delta
	var hit: Dictionary = SpellProjectile.sweep_segment(get_world_3d().direct_space_state,
			global_position, next, collision_mask, _exclude_rid())
	if not hit.is_empty():
		global_position = hit.get("position", next)
		_resolve_hit(hit.get("collider") as Node3D)
		return
	global_position = next
	_life -= delta
	if _life <= 0.0:
		_resolve_recovery(false)   # timed out in the air → a terrain "miss"
		queue_free()


## body_entered backstop for a point-blank target the per-frame ray starts already inside.
func _on_body_entered(body: Node3D) -> void:
	if _resolved or body == _source:
		return
	_resolve_hit(body)


## Resolves the round on `body` (single-target or splash), bursts the impact sparks, refunds a recoverable
## arrow, and despawns. A ground hit (no damage seam, no splash) still sparks + despawns. Guarded so the
## ray + body_entered can't double-resolve.
func _resolve_hit(body: Node3D) -> void:
	if _resolved:
		return
	_resolved = true
	if _splash_radius > 0.0:
		_resolve_splash()
	elif body != null and body != _source:
		_resolve_single(body)
	# Palette-tinted impact burst (parented to the world so it outlives this node). A physical round
	# reads as a neutral dust puff.
	ImpactBurst.spawn(get_parent(), global_position, Constants.ElementType.PHYSICAL)
	_resolve_recovery(true)
	queue_free()


## The firer's physics body RID, so the motion sweep never stops on the shooter.
func _exclude_rid() -> RID:
	return (_source as CollisionObject3D).get_rid() if _source is CollisionObject3D else RID()


## Single-target resolve: packet through the matrix (enemies), else the legacy int seam (harvestables).
func _resolve_single(body: Node3D) -> void:
	if body.has_method("apply_damage_packet"):
		body.apply_damage_packet(_make_packet(body.global_position), _source)
	elif body.has_method("apply_damage"):
		body.apply_damage(int(round(_make_packet(body.global_position).total())), _source)
	elif WorldHarvest.is_harvestable(body):
		WorldHarvest.chop(body, int(round(_make_packet(body.global_position).total())), _source)


## Explode rider: apply a distance-scaled packet to every damageable within the blast radius.
func _resolve_splash() -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = _splash_radius
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.transform = Transform3D(Basis(), global_position)
	params.collision_mask = DAMAGEABLE_MASK
	params.collide_with_bodies = true
	for hit: Dictionary in space.intersect_shape(params, 16):
		var col: Object = hit.get("collider")
		if col == null or not is_instance_valid(col):
			continue
		var cn: Node3D = col as Node3D
		var d: float = global_position.distance_to(cn.global_position)
		var t: float = clampf(d / maxf(_splash_radius, 0.001), 0.0, 1.0)
		var falloff: float = lerpf(1.0, _splash_falloff, t)
		if col.has_method("apply_damage_packet"):
			col.apply_damage_packet(_make_packet(cn.global_position, falloff), _source)
		elif col.has_method("apply_damage"):
			col.apply_damage(int(round(_make_packet(cn.global_position, falloff).total())), _source)


## A fresh DamagePacket for one target (portions × `scale`), with hit_dir = this round → the target.
func _make_packet(target_pos: Vector3, portion_scale: float = 1.0) -> DamagePacket:
	var p: DamagePacket = DamagePacket.new()
	p.slash = _slash * portion_scale
	p.pierce = _pierce * portion_scale
	p.chop = _chop * portion_scale
	p.blunt = _blunt * portion_scale
	p.stagger_power = _stagger
	p.source = _source
	p.riders = _riders
	var to_target: Vector3 = target_pos - global_position
	to_target.y = 0.0
	p.hit_dir = to_target.normalized() if to_target.length() > 0.001 else _vel.normalized()
	return p


## Refunds a recoverable arrow into the inventory with the hit / miss probability (no-op for firearms).
func _resolve_recovery(hit: bool) -> void:
	if _recover_ammo_id == &"":
		return
	var chance: float = _recover_hit if hit else _recover_miss
	if chance > 0.0 and _rng.randf() < chance:
		InventoryManager.add_item(String(_recover_ammo_id), 1)
