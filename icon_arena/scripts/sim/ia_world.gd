## IAWorld — the Icon Arena 3D match field (land-only): flat ground, box cover, the player pawn, a
## couple of dummy pawns, the active game mode, and the data-only command-post / flag markers.
##
## Built entirely in code from an IAMapDef (the editor isn't available to author a .tscn): one ground
## plane, one StaticBody3D box per obstacle, and pawns spawned from Icon cards via IconUnitProfile. The
## world owns the IAGameMode and routes kills into it. Bootstrap geometry is tiny (well under the
## Compatibility-renderer budget), so there is no streaming / culling pass here.
class_name IAWorld
extends Node3D

## A roomy floor light so the flat-shaded models read without authored lighting.
const GROUND_Y: float = 0.0
## Seconds a downed pawn waits before respawning at its spawn point (keeps the shooting loop testable).
const RESPAWN_DELAY: float = 3.0

signal match_ended(won: bool)
signal shot_started(weapon: IAWeapon, origin: Vector3, direction: Vector3)
signal hit_resolved(position: Vector3, weapon: IAWeapon, damaged: bool)
signal pawn_spawned(card: CardDefinition)
signal pawn_killed(victim: IAPawn)
signal pickup_collected(pickup: IAPickup, pawn: IAPawn)
var _ended: bool = false
var _respawns: Dictionary = {}

var map: IAMapDef = null
var mode: IAGameMode = null

## The local human player's pawn.
var player_pawn: IAPawn = null
## The non-player dummy pawns.
var dummies: Array[IAPawn] = []


## Build the arena from a map + a roster of Icon cards + a game mode. `player_card` is the card the
## human deploys; `dummy_cards` seed the dummy pawns (cycled if fewer than the spawn count).
func build(map_def: IAMapDef, player_card: CardDefinition, dummy_cards: Array, game_mode: IAGameMode) -> void:
	map = map_def
	mode = game_mode

	_build_environment()
	_build_ground()
	_build_obstacles()
	_spawn_player(player_card)
	_spawn_dummies(dummy_cards)
	_spawn_starting_pickups(player_card, dummy_cards)

	if mode != null:
		mode.setup(self, map)


# ---------------------------------------------------------------------------
# Environment
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	# A single directional sun. Basic shadows are ON here — an explicit opt-in for the arena (the global
	# default stays off per the scene budget). A single orthogonal cascade over a short distance keeps
	# the cost trivial for this small land-only arena while grounding the operatives with a cast shadow.
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(40.0), 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL  # cheapest single-split cascade
	sun.directional_shadow_max_distance = 55.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	add_child(sun)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.12, 0.16)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.45, 0.47, 0.52)
	e.ambient_light_energy = 1.0
	env.environment = e
	add_child(env)


func _build_ground() -> void:
	var size: Vector2 = map.ground_size if map != null else Vector2(60.0, 60.0)
	var plane := PlaneMesh.new()
	plane.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = map.ground_color if map != null else Color(0.30, 0.34, 0.28)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	mi.position = Vector3(0.0, GROUND_Y, 0.0)
	add_child(mi)

	# A static floor body so pawns stand on the ground.
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, 0.4, size.y)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, GROUND_Y - 0.2, 0.0)  # top face flush with y=0
	body.add_child(col)
	add_child(body)


func _build_obstacles() -> void:
	if map == null:
		return
	for spec: Dictionary in map.obstacles:
		var pos: Vector3 = spec.get("pos", Vector3.ZERO)
		var box_size: Vector3 = spec.get("size", Vector3(2.0, 2.0, 2.0))
		_build_cover_box(pos, box_size)


## One box-cover StaticBody3D (a visible BoxMesh + a matching collider). Box meshes need no explicit
## tessellation (they are 12 triangles), so this stays within the per-prop budget.
func _build_cover_box(pos: Vector3, box_size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos

	var mesh := BoxMesh.new()
	mesh.size = box_size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.40, 0.42, 0.46)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	# Cover casts a shadow too (basic shadows are enabled for the arena); a 12-tri box is cheap to cast.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body.add_child(mi)

	var shape := BoxShape3D.new()
	shape.size = box_size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)

	add_child(body)


# ---------------------------------------------------------------------------
# Pawns
# ---------------------------------------------------------------------------

func _spawn_player(card: CardDefinition) -> void:
	player_pawn = _spawn_pawn(card, map.player_spawn() if map != null else Vector3.ZERO, true)


func _spawn_dummies(dummy_cards: Array) -> void:
	if map == null:
		return
	var spawns: Array[Vector3] = map.dummy_spawns()
	if spawns.is_empty(): spawns = [Vector3(5, 0, 5), Vector3(-5, 0, -5)]
	for i: int in spawns.size():
		var card: CardDefinition = null
		if not dummy_cards.is_empty():
			card = dummy_cards[i % dummy_cards.size()]
		var p: IAPawn = _spawn_pawn(card, spawns[i], false)
		if p != null:
			dummies.append(p)


func _spawn_pawn(card: CardDefinition, pos: Vector3, is_player: bool) -> IAPawn:
	var p := IAPawn.new()
	p.is_player = is_player
	add_child(p)
	p.setup(card)
	var spawn: Vector3 = Vector3(pos.x, GROUND_Y, pos.z)
	p.global_position = spawn
	p.spawn_point = spawn
	# Every operative starts "as itself": its two ability-weapons are derived from its own card.
	p.equip_from_card(card)
	pawn_spawned.emit(card)
	# The world resolves every pawn's shots into a tracer + damage trace (the shooter is bound in).
	p.fired.connect(_on_pawn_fired.bind(p))
	p.shot_started.connect(func(weapon: IAWeapon) -> void: shot_started.emit(weapon, p.global_position + Vector3(0, 1.5, 0), p.aim_direction()))
	return p


## Every live pawn (player first, then dummies) — read by the match controller's TAB scoreboard.
func all_pawns() -> Array[IAPawn]:
	var out: Array[IAPawn] = []
	if player_pawn != null:
		out.append(player_pawn)
	for d: IAPawn in dummies:
		if d != null:
			out.append(d)
	return out


# ---------------------------------------------------------------------------
# Mode events
# ---------------------------------------------------------------------------

## Route a kill into the active mode (so deathmatch tallies it).
func report_kill(killer, victim) -> void:
	if mode != null:
		mode.on_kill(killer, victim)


# ---------------------------------------------------------------------------
# Hitscan (tracer + damage trace)
# ---------------------------------------------------------------------------

## A pawn fired: raycast the shot, draw the red laser tracer, and — if it struck another pawn — mark
## the hit with a red sphere, apply the weapon's damage, and on a kill score it + schedule a respawn.
func _on_pawn_fired(origin: Vector3, dir: Vector3, weapon: IAWeapon, shooter: IAPawn) -> void:
	if _ended or (mode != null and mode.is_over()): return
	var range_m: float = weapon.range if weapon != null else 60.0
	var damage: int = weapon.damage if weapon != null else 1
	var endpoint: Vector3 = origin + dir.normalized() * range_m
	# The shot's element (from the ability-weapon itself) drives the tracer/impact palette, so a
	# picked-up weapon keeps its source card's element — PHYSICAL when none.
	var element: int = weapon.element if weapon != null else Constants.ElementType.PHYSICAL

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if get_world_3d() != null else null
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(origin, endpoint)
		q.collide_with_areas = false
		if shooter != null and is_instance_valid(shooter):
			q.exclude = [shooter.get_rid()]   # never shoot yourself at point-blank
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			endpoint = hit.get("position", endpoint)
			# Palette impact burst wherever the hitscan lands (a pawn or a wall).

			var collider: Object = hit.get("collider", null)
			if collider is IAPawn and collider != shooter:
				var victim: IAPawn = collider as IAPawn
				hit_resolved.emit(endpoint, weapon, victim.is_alive())
				if victim.take_damage(damage):
					_on_pawn_killed(shooter, victim)
			else:
				hit_resolved.emit(endpoint, weapon, false)

	# Element-coloured beam streak along the shot (the hitscan look).
	IADebugFx.spawn_tracer(self, origin, endpoint, ElementPalette.for_element(element).core_color())


## Tally a kill on the killer / death on the victim, route it into the mode, drop the victim's
## abilities + ammo as pickup orbs, and respawn the victim.
func _on_pawn_killed(killer: IAPawn, victim: IAPawn) -> void:
	if killer != null and is_instance_valid(killer):
		killer.kills += 1
	if victim != null and is_instance_valid(victim):
		victim.deaths += 1
		pawn_killed.emit(victim)
		_drop_death_pickups(victim)
	report_kill(killer, victim)
	_schedule_respawn(victim)


## On death an operative drops its abilities as orbs a survivor can grab: a RED attack orb, a BLUE
## defense orb, and an AMMO orb for whichever weapon was active. Orbs float, then despawn after 30 s.
func _drop_death_pickups(victim: IAPawn) -> void:
	var base: Vector3 = Vector3(victim.global_position.x, GROUND_Y, victim.global_position.z)
	if victim.attack_weapon != null:
		_add_pickup(IAPickup.make_ability(IAPickup.Kind.ATTACK, victim.attack_weapon.make_instance()), base + Vector3(-0.9, 0.0, 0.0))
	if victim.defense_weapon != null:
		_add_pickup(IAPickup.make_ability(IAPickup.Kind.DEFENSE, victim.defense_weapon.make_instance()), base + Vector3(0.9, 0.0, 0.0))
	var active: IAWeapon = victim.active_weapon
	if active != null:
		var atype: int = active.ammo_type
		_add_pickup(IAPickup.make_ammo(atype, IAWeapon.pickup_ammo(atype)), base + Vector3(0.0, 0.0, 0.9))


## Parent a pickup orb into the world at `pos`.
func _add_pickup(pickup: IAPickup, pos: Vector3) -> void:
	if pickup == null:
		return
	pickup.position = pos
	pickup.picked_up.connect(func(orb: IAPickup, pawn: IAPawn) -> void: pickup_collected.emit(orb, pawn))
	add_child(pickup)


func _spawn_starting_pickups(player_card: CardDefinition, cards: Array) -> void:
	if map == null: return
	var source := player_card
	for card: CardDefinition in cards:
		if card != null and card.attack_ability != null and card.attack_ability.attack_type == Constants.AttackType.RANGED:
			source = card
			break
	for pos: Vector3 in map.weapon_pickups:
		_add_pickup(IAPickup.make_ability(IAPickup.Kind.ATTACK, IAWeapon.from_card_ability(source, false)), pos)

func _schedule_respawn(victim: IAPawn) -> void:
	if victim != null: _respawns[victim] = RESPAWN_DELAY

func _physics_process(delta: float) -> void:
	if _ended: return
	if mode != null:
		mode.tick(delta)
		if mode.is_over():
			_ended = true
			_respawns.clear()
			match_ended.emit(mode.result())
			return
	for pawn: Variant in _respawns.keys():
		if not is_instance_valid(pawn):
			_respawns.erase(pawn)
			continue
		_respawns[pawn] -= delta
		if _respawns[pawn] <= 0.0:
			pawn.respawn()
			pawn_spawned.emit(pawn.definition)
			_respawns.erase(pawn)
	for d: IAPawn in dummies:
		if d == null or not d.is_alive(): continue
		var target: IAPawn = _nearest_foe(d)
		if target == null:
			d.idle_tick(delta)
			continue
		var direction: Vector3 = target.global_position - d.global_position
		var planar := Vector3(direction.x, 0.0, direction.z)
		if planar.length_squared() > 0.01:
			d.set_aim_yaw(atan2(-planar.x, -planar.z))
			d.set_aim_dir(direction.normalized())
		var reach: float = d.active_weapon.range if d.active_weapon != null else 5.0
		d.step_locomotion(planar.normalized() if planar.length() > minf(reach * 0.5, 8.0) else Vector3.ZERO, false, false, false, delta)
		if d.active_ammo() <= 0: d.swap_weapon()
		if planar.length() <= reach: d.fire()

func _nearest_foe(shooter: IAPawn) -> IAPawn:
	var nearest: IAPawn = null
	var distance: float = INF
	for pawn: IAPawn in all_pawns():
		if pawn == shooter or not pawn.is_alive(): continue
		var candidate: float = shooter.global_position.distance_squared_to(pawn.global_position)
		if candidate < distance:
			distance = candidate
			nearest = pawn
	return nearest
