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
signal shot_resolved(origin: Vector3, endpoint: Vector3, weapon: IAWeapon)
signal shot_started(weapon: IAWeapon, origin: Vector3, direction: Vector3)
signal hit_resolved(position: Vector3, weapon: IAWeapon, damaged: bool)
signal pawn_spawned(card: CardDefinition)
signal pawn_killed(victim: IAPawn)
signal pickup_collected(pickup: IAPickup, pawn: IAPawn)
signal pawn_respawned(pawn: IAPawn)
var _ended: bool = false
var _respawns: Dictionary = {}
var _melee_contacts: Dictionary = {}
var _black_sun

var lighting = preload("res://shared/3d/day_night_lighting.gd").new()
var time_of_day := 0.35
var sky_seconds := 0.0
const CYCLE_DURATION := 600.0
const WALL_THICKNESS := 1.0
const WALL_CLEARANCE := 0.3
var wall_height := 0.0
var _coliseum: Node3D
var _navigation: RefCounted
var _floor_material: StandardMaterial3D
var _wall_material: StandardMaterial3D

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
	_build_materials()
	_build_ground()
	_build_obstacles()
	_build_perimeter()
	_build_navigation()
	_spawn_player(player_card)
	_spawn_dummies(dummy_cards)
	_spawn_starting_pickups(player_card, dummy_cards)
	_black_sun = preload("res://icon_arena/scripts/render/ia_black_sun.gd").new()
	_black_sun.prepare(self)
	_finish_material_warmup.call_deferred()
	MiniGameSettings.video_changed.connect(_visual_setting_changed)
	_update_lighting()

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
	e.background_mode = Environment.BG_SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_sky_contribution = 0.0
	e.sky = Sky.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://icon_arena/scripts/render/ia_sky.gdshader")
	e.sky.sky_material = sky_material
	# Colour ambient + explicit process mode keep radiance work bounded; no TIME in this sky.
	e.sky.radiance_size = Sky.RADIANCE_SIZE_32
	e.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.environment = e
	add_child(env)
	# A small combat space needs readable silhouettes throughout the night. This local profile
	# leaves the overworld's darker exploration curve intact.
	lighting.profile.phases[0]["ambient_color"] = Color(0.6, 0.65, 0.8)
	lighting.profile.phases[0]["ambient_energy"] = 1.0
	lighting.profile.phases[0]["exposure"] = 0.8
	lighting.profile.orbit_offset = PI * 0.5 # sunrise .25, noon .5, sunset .75
	for phase: Dictionary in lighting.profile.phases:
		phase["ambient_energy"] = maxf(float(phase["ambient_energy"]),0.6)
	lighting.bind(sun, env)
	_update_lighting()

func _update_lighting() -> void:
	lighting.update_sun(time_of_day)
	lighting.update_environment(time_of_day, {
		"clouds": MiniGameSettings.video_enabled(&"arena",&"sky_clouds"),
		"cloud_clock": floorf(sky_seconds * 5.0) / 5.0,
		"sky_fog_affect": 0.12,
		"fog": MiniGameSettings.video_enabled(&"arena", &"fog"),
		"glow": RenderingServer.get_current_rendering_method() != "gl_compatibility" and MiniGameSettings.video_enabled(&"arena", &"glow"),
	})
	# The sky stores astronomical sun/moon directions before the single light switches to
	# the visible moon at night. This illuminates the floor from above in both phases.
	if lighting.sun_light.global_transform.basis.z.y < 0.0:
		lighting.sun_light.rotation.x += PI

	if _black_sun != null: _black_sun.apply_lighting(self)

func _finish_material_warmup() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _black_sun != null: _black_sun.set_strength(_black_sun.strength)

func _visual_setting_changed(game: StringName, key: StringName) -> void:
	if game == &"arena" and key in [&"black_sun", &"sky_clouds", &""]:
		if _black_sun != null: _black_sun.set_strength(float(MiniGameSettings.video_index(&"arena",&"black_sun"))*0.5)
		_update_lighting()

func _build_materials() -> void:
	# Only the starter map opts into these assets; custom maps retain their authored flat colours.
	if map == null or map.id != IAMapLibrary.PROVING_GROUND_ID: return
	_floor_material = _surface("hangar_concrete_floor")
	_wall_material = _surface("plastered_wall")

func _surface(asset: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	var folder := "res://icon_arena/assets/materials/" + asset
	material.albedo_texture = load(folder + "_diff_1k.jpg")
	material.normal_enabled = true
	material.normal_texture = load(folder + "_nor_gl_1k.jpg")
	material.normal_scale = 0.45
	material.roughness_texture = load(folder + "_rough_1k.jpg")
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * 0.5 # source scan spans 2 m
	return material

## Conservative envelope includes every cover top, even those currently too high to reach.
## Include one tick of launch travel above continuous rise to bound the discrete motor arc.
func required_wall_height() -> float:
	var motor := CharacterMotor.new()
	var jump_rise := motor.jump_velocity * motor.jump_velocity / (2.0 * motor.gravity) + motor.jump_velocity / Engine.physics_ticks_per_second
	var launch := GROUND_Y
	if map != null:
		for obstacle: Dictionary in map.obstacles:
			launch = maxf(launch, (obstacle.pos as Vector3).y + (obstacle.size as Vector3).y * 0.5)
	return launch + jump_rise + WALL_CLEARANCE

func _build_perimeter() -> void:
	if map == null or map.id != IAMapLibrary.PROVING_GROUND_ID: return
	_coliseum = preload("res://icon_arena/scripts/render/ia_coliseum.gd").new()
	_coliseum.name = "Coliseum"
	add_child(_coliseum)
	# The high outer wall also clears a forced launch from the inaccessible box roof.
	wall_height = maxf(22.0, ceilf(required_wall_height()*3.0))
	_coliseum.build(minf(map.ground_size.x,map.ground_size.y)*0.5,wall_height,_wall_material,_floor_material,required_wall_height())
	wall_height = _coliseum.wall_top

func _build_navigation() -> void:
	if _coliseum == null: return
	_navigation = preload("res://icon_arena/scripts/sim/ia_ground_navigation.gd").new()
	_navigation.build(map,_coliseum.apothem,_coliseum.navigation_blockers)


func _build_ground() -> void:
	if map != null and map.id == IAMapLibrary.PROVING_GROUND_ID: return # Coliseum owns the octagonal floor.
	var size: Vector2 = map.ground_size if map != null else Vector2(60.0, 60.0)
	var plane := PlaneMesh.new()
	plane.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = map.ground_color if map != null else Color(0.30, 0.34, 0.28)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = _floor_material if _floor_material != null else mat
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
func _build_cover_box(pos: Vector3, box_size: Vector3, perimeter := false) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.name = "Perimeter" if perimeter else "Cover"
	body.set_meta("perimeter", perimeter)

	var mesh := BoxMesh.new()
	mesh.size = box_size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.40, 0.42, 0.46)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = _wall_material if _wall_material != null else mat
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
	var spawns: Array[Vector3] = IAMapLibrary.opponent_spawns(map)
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
	_face_spawn_inward(p)
	# Every operative starts "as itself": its two ability-weapons are derived from its own card.
	p.equip_from_card(card)
	pawn_spawned.emit(card)
	# The world resolves every pawn's shots into a tracer + damage trace (the shooter is bound in).
	p.fired.connect(_on_pawn_fired.bind(p))
	p.melee_sampled.connect(_on_pawn_melee.bind(p))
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

## A pawn fired: raycast the shot, present the elemental flight, and — if it struck another pawn — mark
## the hit, apply the weapon's damage, and on a kill score it + schedule a respawn.
func _on_pawn_fired(origin: Vector3, dir: Vector3, weapon: IAWeapon, shooter: IAPawn) -> void:
	if _ended or (mode != null and mode.is_over()): return
	if weapon != null and weapon.ammo_type == Constants.AttackType.MELEE: return
	var range_m: float = weapon.range if weapon != null else 60.0
	var damage: int = weapon.damage if weapon != null else 1
	var endpoint: Vector3 = origin + dir.normalized() * range_m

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

	# Presentation consumes the resolved endpoint without changing damage timing.
	shot_resolved.emit(origin, endpoint, weapon)


## Swept short blade volume: three overlapping capsules span each elapsed active arc,
## including initial overlap and a tick that crosses the entire window. Occlusion is authoritative.
## Bounded to 3*16 broad-phase results per active physics tick, once per victim per swing.
func _on_pawn_melee(weapon: IAWeapon, from_phase: float, to_phase: float, swing_id: int, shooter: IAPawn) -> void:
	if _ended or not shooter.is_alive() or (mode != null and mode.is_over()): return
	var record: Dictionary = _melee_contacts.get(shooter, {})
	if record.get("swing", -1) != swing_id:
		record = {"swing": swing_id, "victims": {}}
		_melee_contacts[shooter] = record
	if not record.victims.is_empty(): return # Preserve one damaging victim per original single-pellet strike.
	var origin := shooter.global_position + Vector3.UP * 1.25
	var space := get_world_3d().direct_space_state
	var radius := minf(0.22,weapon.range*0.2)
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = maxf(radius*2.0,weapon.range)
	for sample: int in 3:
		var phase := lerpf(from_phase,to_phase,float(sample)/2.0)
		var angle := lerpf(-0.21,0.21,inverse_lerp(IAPawn.MELEE_START,IAPawn.MELEE_END,phase))
		var direction := shooter.aim_direction().rotated(Vector3.UP,angle).normalized()
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape
		query.transform = Transform3D(Basis(Quaternion(Vector3.UP,direction)),origin+direction*weapon.range*0.5)
		query.exclude = [shooter.get_rid()]
		query.collide_with_areas = false
		for result: Dictionary in space.intersect_shape(query,16):
			var victim := result.collider as IAPawn
			if victim == null or not victim.is_alive() or record.victims.has(victim): continue
			var target := victim.global_position+Vector3.UP*1.0
			if origin.distance_to(target)-0.4 > weapon.range: continue
			var ray := PhysicsRayQueryParameters3D.create(origin,target)
			ray.exclude = [shooter.get_rid()]
			ray.collide_with_areas = false
			var hit := space.intersect_ray(ray)
			if not hit.is_empty() and hit.collider != victim: continue
			record.victims[victim] = true
			hit_resolved.emit(target,weapon,true)
			if victim.take_damage(weapon.damage): _on_pawn_killed(shooter,victim)
			shot_resolved.emit(origin,target,weapon)
			return
	shot_resolved.emit(origin,origin+shooter.aim_direction()*weapon.range,weapon)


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


## On death an operative drops its abilities as orbs a survivor can grab: an elemental attack orb, an elemental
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
		_add_pickup(IAPickup.make_ammo(atype, IAWeapon.pickup_ammo(atype), active.element), base + Vector3(0.0, 0.0, 0.9))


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
	sky_seconds += delta
	time_of_day = fposmod(time_of_day + delta / CYCLE_DURATION, 1.0)
	_update_lighting()
	for pawn: IAPawn in all_pawns():
		# Physics walls are primary. Recover unexpected states in/on the stands too,
		# rather than allowing play anywhere inside the much wider outer shell.
		var escaped: bool = _coliseum != null and (not _coliseum.inside(pawn.position,_coliseum.apothem+0.05) or pawn.position.y >= _coliseum.retaining_height-0.1)
		if _coliseum != null and pawn.is_alive() and (escaped or pawn.position.y < -5):
			pawn.position = _safe_respawn(pawn) if _coliseum != null else pawn.spawn_point
			pawn.velocity = Vector3.ZERO
			_face_spawn_inward(pawn)
			pawn_respawned.emit(pawn)
	if mode != null:
		mode.tick(delta)
		if mode.is_over():
			_ended = true
			_respawns.clear()
			for pawn: IAPawn in all_pawns(): pawn.cancel_attack()
			_melee_contacts.clear()
			match_ended.emit(mode.result())
			return
	for pawn: Variant in _respawns.keys():
		if not is_instance_valid(pawn):
			_respawns.erase(pawn)
			continue
		_respawns[pawn] -= delta
		if _respawns[pawn] <= 0.0:
			if _coliseum != null:
				pawn.spawn_point = _safe_respawn(pawn)
			pawn.respawn()
			_face_spawn_inward(pawn)
			if _navigation != null: _navigation.forget(pawn)
			pawn_respawned.emit(pawn)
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
		var clear_shot := _has_clear_shot(d,target) if _navigation != null else true
		var move := planar.length() > minf(reach*0.5,8.0) or not clear_shot
		var desired := Vector3.ZERO
		if move: desired = _navigation.direction_for(d,target.position,delta) if _navigation != null else planar.normalized()
		d.step_locomotion(desired,false,false,false,delta)
		if d.active_ammo() <= 0: d.swap_weapon()
		if planar.length() <= reach and clear_shot: d.fire()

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


func _face_spawn_inward(pawn: IAPawn) -> void:
	if _coliseum == null: return
	var inward := -Vector3(pawn.position.x,0,pawn.position.z).normalized()
	pawn.rotation.y = atan2(-inward.x,-inward.z)
	pawn.set_aim_yaw(pawn.rotation.y)
	pawn.set_aim_dir(inward)

func _has_clear_shot(shooter: IAPawn, target: IAPawn) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(shooter.position+Vector3.UP*1.5,target.position+Vector3.UP*1.5)
	ray.collide_with_areas = false
	ray.exclude = [shooter.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.get("collider") == target

func _spawn_clear(point: Vector3, pawn: IAPawn) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.55
	shape.height = 1.9
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY,point+Vector3.UP*1.0)
	query.collide_with_areas = false
	query.collision_mask = 1
	query.exclude = [pawn.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func _safe_respawn(pawn: IAPawn) -> Vector3:
	if map == null or map.spawns.is_empty(): return pawn.spawn_point
	var best := pawn.spawn_point
	var best_score := -INF
	var first := (map.spawns.find(pawn.spawn_point)+1)%map.spawns.size()
	for offset: int in map.spawns.size():
		var point: Vector3 = map.spawns[(first+offset)%map.spawns.size()]
		if not _spawn_clear(point,pawn): continue
		var closest := 1000.0
		for foe: IAPawn in all_pawns():
			if foe == pawn or not foe.is_alive(): continue
			closest = minf(closest,point.distance_to(foe.position))
		if closest > best_score:
			best_score = closest
			best = point
	return best
