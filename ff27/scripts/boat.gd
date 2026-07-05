## Boat — a rideable water-borne mount, the seafaring counterpart of Horse. Its hull is one of the
## three Empire Icon ship GLBs (Light Boat / Transport Ship / War Ship), fitted by ModelMeshBuilder
## and floating at the water line. Walk up from a dock (or swim up) and press the interact key (E) to
## board; press E again to disembark back into the water.
##
## PHYSICS (the RigidBody upgrade): the boat is a real RigidBody3D so hulls no longer clip through one
## another and can RAM. Buoyancy + orientation are scripted in _integrate_forces (the hull is held at the
## live water line, pitched/rolled onto the swell, and yawed to its heading), while the HORIZONTAL motion is
## dynamic — the driver steers by feeding a desired velocity (set_drive) that the body servos toward, and
## the engine solver resolves hull-to-hull collisions. A hard collision knocks both hulls apart (momentum)
## and, if this boat is ridden, jolts the driver for impact damage. Only a handful of boats exist at once,
## so the physics cost is well worth the fluid feel.
##
## The driver's body is force-seated at the helm each frame by the PlayerController (rider follows the boat,
## which is now the movement authority); a moored boat just floats in place with desired velocity zero.
class_name Boat
extends RigidBody3D

## Defaults (a light boat) used when configure() isn't called before the node enters the tree.
const DEFAULT_MODEL: String = "res://empire_icon/assets/Light Boat.glb"
const DEFAULT_LENGTH: float = 6.0

## Physics layer 4 (bit 3): the ship-vs-ship collision layer, kept separate from the world (layer 1) so
## hulls collide with each other for no-clip + ramming, but terrain avoidance stays the scripted depth check
## (boats never physically hit the seabed). The hull ALSO sits on layer 1 so the player body bumps / stands
## on it.
const SHIP_BIT: int = 3
## The shared DAMAGEABLE physics layer (bit index 2 = physics layer 3), the one every damage source scans
## (melee shape-cast, spell/ranged projectile masks, the flamespitter cone). The hull ALSO sits here so
## attacks land on the ship's HP — see TargetDummy.DAMAGEABLE_LAYER / OverworldMelee.DAMAGEABLE_MASK.
const DAMAGEABLE_BIT: int = 2
## Minimum water depth the boat needs to float over — it can't sail (or be rammed) onto shallows / the beach.
const MIN_DEPTH: float = 1.2

## Hull HP scales with length (bigger ships take more punishment); floored so even a dinghy has a hull bar.
const HP_PER_LENGTH: float = 18.0
const MIN_HP: int = 80
## Sinking (0 HP): the hull keeps its collisions but loses buoyancy and slides straight down at this speed,
## listing to starboard as it goes, then despawns once fully below the seabed (SINK_DESPAWN_MARGIN under it).
const SINK_SPEED: float = 0.7
const SINK_LIST_DEG: float = 22.0
const SINK_DESPAWN_MARGIN: float = 4.0
## Absolute fail-safe floor: despawn if the wreck ever sinks past this Y even with no terrain to measure.
const SINK_ABS_FLOOR: float = -60.0

## How fast the horizontal velocity servos toward the driver's desired velocity each physics tick (0..1). A
## collision spikes the velocity; the low blend keeps most of that spike for a frame, so a ram reads as a
## real knock before the servo eases back.
const DRIVE_RESPONSE: float = 0.2
## Clamp on the per-tick buoyancy correction speed so a boat spawned off the water line eases down, never snaps.
const MAX_BUOYANCY_SPEED: float = 8.0

## Ramming: a hull-to-hull contact closing faster than this (m/s) counts as a ram.
const RAM_MIN_SPEED: float = 6.0
## Impact damage per m/s of closing speed above the threshold, capped, dealt to the RIDER of a rammed boat.
const RAM_DAMAGE_PER_SPEED: float = 2.0
const RAM_MAX_DAMAGE: int = 40
## Seconds between counted rams, so one collision doesn't tick damage every physics frame.
const RAM_COOLDOWN: float = 0.6

## How far forward (as a fraction of the hull length) the rider is seated AFT of the hull centre, so the
## driver stands behind the ship's wheel rather than amidships.
const HELM_FRACTION: float = 0.15

## Human-readable name, shown on the board prompt.
var display_name: String = "Boat"
## Rider's feet height above the water line while aboard (where they sit on the deck).
var deck_height: float = 0.8
## How far the hull sits below the water line, so it reads as floating in the water, not on it.
var draft: float = 0.3

var _model_path: String = DEFAULT_MODEL
var _length: float = DEFAULT_LENGTH
## When set, the hull is built from a procedural ShipBlueprint (hull GLB + rigging) via ShipAssembler
## instead of the single-GLB path — set by configure_blueprint().
var _blueprint_id: StringName = &""

var _ridden: bool = false
var _player: Node3D = null
var _prompt: Label3D = null

## The driver's desired horizontal world velocity (zero when moored) and steering yaw, fed by set_drive().
var _drive_vel: Vector3 = Vector3.ZERO
var _yaw: float = 0.0
## Idle-rock clock, desynced per boat so moored hulls don't rock in lockstep.
var _clock: float = 0.0
## Smoothed hull "up" (surface normal), eased toward the sampled normal so pitch/roll has inertia.
var _ride_up: Vector3 = Vector3.UP
## Ram debounce.
var _ram_cd: float = 0.0

## Hull HP (set from the length in _ready). At 0 the boat sinks (see _begin_sink / _sunk).
var _max_hp: int = MIN_HP
var _hp: int = MIN_HP
## True once the hull is destroyed: buoyancy is off and the wreck slides down through the seabed to despawn.
var _sunk: bool = false
## Growing list (roll) applied while sinking, for a listing-wreck read.
var _sink_list: float = 0.0
## Floating hull-HP readout, flashed above the boat when it takes damage (+ its fade tween, killed + remade
## on each hit so rapid fire doesn't let an old fade hide a freshly-refreshed readout).
var _hp_label: Label3D = null
var _hp_tween: Tween = null


## Picks which ship this boat is. MUST be called before the node enters the tree. Safe to skip — the
## defaults build a light boat.
func configure(model_path: String, length: float, deck_h: float, draft_depth: float, boat_name: String) -> void:
	_model_path = model_path
	_length = length
	deck_height = deck_h
	draft = draft_depth
	display_name = boat_name


## Picks a procedurally-built ship from a ShipBlueprint (hull archetype + rigging). Reads the hull
## archetype's length / deck / draft (×`scale_mult` for the island's 5× ships). MUST be called before the
## node enters the tree. Falls back to a light boat when the blueprint / hull can't resolve.
func configure_blueprint(blueprint_id: StringName, scale_mult: float = 1.0) -> void:
	var bp: ShipBlueprint = ShipRegistry.get_blueprint(blueprint_id)
	if bp == null:
		return
	var hull: ShipHull = ShipRegistry.get_hull(bp.hull_id)
	if hull == null:
		return
	_blueprint_id = blueprint_id
	_model_path = hull.model_path
	_length = hull.hull_length * scale_mult
	deck_height = hull.deck_height * scale_mult
	draft = hull.draft * scale_mult
	display_name = bp.display_name if bp.display_name != "" else hull.display_name


func _ready() -> void:
	add_to_group(ProfilerGroups.NPCS)
	add_to_group("boat")
	# Physics body setup: buoyancy is scripted (no gravity), orientation is driven directly each frame
	# (angular locked so a ram can't set it spinning), horizontal motion is dynamic for collisions/ramming.
	gravity_scale = 0.0
	mass = maxf(_length * 12.0, 1.0)      # bigger ships ram harder
	can_sleep = false                      # keep water-following + steering alive
	contact_monitor = true
	max_contacts_reported = 8
	# world (player bumps/stands) + ship layer + DAMAGEABLE (so attacks land on the hull's HP).
	collision_layer = (1 << 0) | (1 << SHIP_BIT) | (1 << DAMAGEABLE_BIT)
	collision_mask = (1 << SHIP_BIT)                # collide only with other ships (terrain stays scripted)
	# Desync the idle rock between moored boats.
	_clock = float(get_instance_id() % 1000) * 0.01
	_yaw = rotation.y

	# Hull HP scales with length; a bigger ship soaks up far more fire before it goes under.
	_max_hp = maxi(MIN_HP, int(round(_length * HP_PER_LENGTH)))
	_hp = _max_hp

	_setup_model()
	_build_hull_collision()
	_build_prompt()
	_build_interaction_area()
	_build_hp_label()


# ── Construction ───────────────────────────────────────────────────────────────────

func _setup_model() -> void:
	# Procedural ship (hull archetype + rigging) when a blueprint was configured; else the single GLB.
	if _blueprint_id != &"":
		var bp: ShipBlueprint = ShipRegistry.get_blueprint(_blueprint_id)
		if bp != null:
			var ship: Node3D = ShipAssembler.assemble(bp, _length)
			if ship != null:
				ship.name = "Hull"
				add_child(ship)
				return
	var hull: Node3D = ModelMeshBuilder.build_fitted(_model_path, 0.0, _length, 1.0)
	if hull == null:
		_build_fallback()
		return
	hull.name = "Hull"
	add_child(hull)


## A low-poly fallback hull when the GLB can't load (empire_icon/assets stripped) — a tapered box so the
## boat is still rideable.
func _build_fallback() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.32, 0.2)
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var hull: MeshInstance3D = MeshInstance3D.new()
	hull.name = "Hull"
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(_length * 0.4, _length * 0.18, _length)
	hull.mesh = mesh
	hull.material_override = mat
	hull.position.y = _length * 0.09
	add_child(hull)


## The boat's physics collider: a box filling the hull's above-water volume. It's the RigidBody's own shape,
## so it collides with other hulls (ship layer) and, being on the world layer, the player bumps it / stands
## on its top (the deck line) after disembarking.
func _build_hull_collision() -> void:
	var shape := CollisionShape3D.new()
	shape.name = "HullShape"
	var box := BoxShape3D.new()
	var deck_top: float = draft + deck_height   # boat-local deck height above the keel origin
	box.size = Vector3(maxf(_length * 0.34, 1.0), maxf(deck_top, 0.6), maxf(_length * 0.85, 1.0))
	shape.shape = box
	shape.position = Vector3(0.0, deck_top * 0.5, 0.0)
	add_child(shape)


func _build_prompt() -> void:
	_prompt = Label3D.new()
	_prompt.name = "PromptLabel"
	_prompt.text = "[E] Board %s" % display_name
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.font_size = 20
	_prompt.outline_size = 8
	_prompt.modulate = Color(0.6, 0.9, 1.0)
	_prompt.position = Vector3(0.0, deck_height + 1.8, 0.0)
	_prompt.visible = false
	add_child(_prompt)


func _build_interaction_area() -> void:
	var area: Area3D = Area3D.new()
	area.name = "InteractionArea"
	area.collision_layer = 0
	area.collision_mask = 1   # detect the player (CharacterBody3D on layer 1)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	# Generous, so the player can board from the adjacent dock as well as from the water.
	sphere.radius = maxf(5.0, _length * 0.45)
	shape.shape = sphere
	shape.position = Vector3(0.0, deck_height, 0.0)
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_body_entered)
	area.body_exited.connect(_on_body_exited)


## The floating hull-HP readout (hidden until the boat is first damaged).
func _build_hp_label() -> void:
	_hp_label = Label3D.new()
	_hp_label.name = "HullHPLabel"
	_hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hp_label.no_depth_test = true
	_hp_label.font_size = 20
	_hp_label.outline_size = 8
	_hp_label.modulate = Color(1.0, 0.75, 0.4)
	_hp_label.position = Vector3(0.0, deck_height + 2.6, 0.0)
	_hp_label.visible = false
	add_child(_hp_label)


# ── Damage + sinking ─────────────────────────────────────────────────────────────────

## Damageable seam (packet path): any DamagePacket source — projectile, magic, melee, flamespitter cone —
## chips the hull's HP. Physical portions plus any burn rider (a flaming hull) both count as hull damage;
## a ship has no flesh/armor/shield matrix, so we take the raw magnitude.
func apply_damage_packet(packet: DamagePacket, source: Node = null) -> void:
	var amount: float = packet.total()
	for r: Dictionary in packet.riders:
		if r.get(&"kind", &"") == &"burn":
			amount += float(r.get(&"per_tick", 0.0))
	_take_hull_damage(int(round(amount)), source)


## Damageable seam (legacy int path): flat-damage sources (spell projectile) chip the hull too.
func apply_damage(amount: int, source: Node = null) -> void:
	_take_hull_damage(amount, source)


## Applies `amount` hull damage, flashes the HP readout, and starts the boat sinking at 0 HP. No-op once
## already sunk (a wreck can't be re-killed) or for a non-positive amount.
func _take_hull_damage(amount: int, _source: Node = null) -> void:
	if _sunk or amount <= 0:
		return
	_hp = maxi(0, _hp - amount)
	CharacterProgression.add_xp(CharacterProgression.XP_CREATURE_HIT)   # damaging a ship feeds the level track
	_flash_hp()
	if _hp <= 0:
		CharacterProgression.add_xp(CharacterProgression.XP_CREATURE_KILL)   # sinking a ship: a kill bonus
		_begin_sink()


## Shows / refreshes the hull-HP readout above the boat, then fades it out.
func _flash_hp() -> void:
	if _hp_label == null:
		return
	_hp_label.text = "Hull %d/%d" % [_hp, _max_hp]
	_hp_label.visible = true
	_hp_label.modulate.a = 1.0
	if _hp_tween != null and _hp_tween.is_valid():
		_hp_tween.kill()
	_hp_tween = create_tween()
	_hp_tween.tween_interval(2.0)
	_hp_tween.tween_property(_hp_label, "modulate:a", 0.0, 1.0)
	_hp_tween.tween_callback(func() -> void:
		if _hp_label != null:
			_hp_label.visible = false)


## The hull is destroyed: eject any rider, drop the board prompt + HP readout, and flip to the sinking
## state. Collisions stay ON (you can still stand on / bump the wreck as it goes down) — only buoyancy is
## lost, handled in _integrate_forces. A parting impact burst marks the kill.
func _begin_sink() -> void:
	if _sunk:
		return
	_sunk = true
	_hp = 0
	_drive_vel = Vector3.ZERO
	_yaw = rotation.y   # freeze the heading the wreck lists / sinks under
	# Boot the driver so they're not force-seated to a sinking helm (they drop into the water and swim).
	if _ridden and _player != null and is_instance_valid(_player) and _player.has_method("force_dismount_boat"):
		_player.force_dismount_boat()
	_ridden = false
	if _prompt != null:
		_prompt.visible = false
	if _hp_label != null:
		_hp_label.visible = false
	# It can no longer be boarded or shot at — drop off the DAMAGEABLE layer (keep world + ship collisions).
	collision_layer = (1 << 0) | (1 << SHIP_BIT)
	ImpactBurst.spawn(get_parent(), global_position + Vector3(0.0, deck_height, 0.0), Constants.ElementType.PHYSICAL)


# ── Physics: buoyancy, steering, ramming ─────────────────────────────────────────────

## Drives the hull every physics tick: hold it at the water line (buoyancy), face + tilt it onto the swell
## (orientation set directly, angular locked), servo its horizontal velocity toward the driver's desired
## velocity, keep it off shallows, and count rams. Runs for moored boats too (desired velocity zero).
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_clock += state.step
	if _ram_cd > 0.0:
		_ram_cd = maxf(0.0, _ram_cd - state.step)

	# A destroyed hull founders: no buoyancy, slide straight down through the seabed, then despawn.
	if _sunk:
		_sink(state)
		return

	var yaw: float = _yaw if _ridden else rotation.y
	var origin: Vector3 = state.transform.origin
	var ride: Dictionary = _ride_surface(origin.x, origin.z, yaw)

	var t: Transform3D = state.transform
	var vy: float = 0.0
	if ride.is_empty():
		# The hull edge overhangs dry ground: keep the current height, just face the heading.
		t.basis = Basis(Vector3.UP, yaw)
	else:
		var surf: float = float(ride["surf"])
		t.basis = ride["basis"]
		if not _ridden:
			# A subtle idle roll so a moored boat reads as alive.
			t.basis = t.basis * Basis(Vector3.FORWARD, sin(_clock * 0.7) * 0.03)
		var target_y: float = surf - draft
		vy = clampf((target_y - origin.y) / maxf(state.step, 0.0001), -MAX_BUOYANCY_SPEED, MAX_BUOYANCY_SPEED)
	state.transform = t

	# Horizontal servo toward the desired steering velocity.
	var cur: Vector3 = state.linear_velocity
	var target_h: Vector3 = Vector3(_drive_vel.x, 0.0, _drive_vel.z)
	var new_h: Vector3 = Vector3(cur.x, 0.0, cur.z).lerp(target_h, DRIVE_RESPONSE)
	var vx: float = new_h.x
	var vz: float = new_h.z

	# Stay off the beach: cancel any horizontal velocity that would push into un-navigable water.
	var nx: float = origin.x + vx * state.step
	var nz: float = origin.z + vz * state.step
	if not _navigable_here(nx, nz):
		if not _navigable_here(nx, origin.z):
			vx = 0.0
		if not _navigable_here(origin.x, nz):
			vz = 0.0

	state.linear_velocity = Vector3(vx, vy, vz)
	# Orientation is set directly (above); keep the solver from accumulating any spin from collisions.
	state.angular_velocity = Vector3.ZERO
	_check_ram(state)


## Founders a destroyed hull: eases into a starboard list, slides straight down at SINK_SPEED (buoyancy
## off), and despawns once the whole hull has passed below the seabed. Collisions stay live the whole way
## down, so the wreck still bumps other hulls and can be stood on until it's gone.
func _sink(state: PhysicsDirectBodyState3D) -> void:
	var origin: Vector3 = state.transform.origin
	_sink_list = move_toward(_sink_list, deg_to_rad(SINK_LIST_DEG), state.step * 0.4)
	var t: Transform3D = state.transform
	t.basis = Basis(Vector3.UP, _yaw) * Basis(Vector3.FORWARD, _sink_list)
	state.transform = t
	state.linear_velocity = Vector3(0.0, -SINK_SPEED, 0.0)
	state.angular_velocity = Vector3.ZERO
	# Once the hull top is fully below the seabed (or the wreck passes the absolute floor), it's gone.
	var hull_top: float = origin.y + draft + deck_height
	if hull_top < _seabed_at(origin.x, origin.z) - SINK_DESPAWN_MARGIN or origin.y < SINK_ABS_FLOOR:
		call_deferred("queue_free")


## The seabed / ground-plane height under (x, z), or the absolute floor when there's no terrain to sample.
func _seabed_at(x: float, z: float) -> float:
	if MapContext.instance != null and MapContext.instance.terrain != null:
		return MapContext.instance.terrain.get_height_at(x, z)
	return SINK_ABS_FLOOR


## Counts a ram: a hull-to-hull contact closing above RAM_MIN_SPEED spawns an impact burst and, if THIS boat
## is ridden, jolts the driver for closing-speed-scaled damage. The knock-apart itself is the solver's doing.
func _check_ram(state: PhysicsDirectBodyState3D) -> void:
	if _ram_cd > 0.0:
		return
	for i: int in range(state.get_contact_count()):
		var other: Object = state.get_contact_collider_object(i)
		if not (other is Boat) or other == self:
			continue
		var rel: float = (state.linear_velocity - (other as Boat).linear_velocity).length()
		if rel < RAM_MIN_SPEED:
			continue
		_ram_cd = RAM_COOLDOWN
		ImpactBurst.spawn(get_parent(), state.get_contact_collider_position(i), Constants.ElementType.PHYSICAL)
		if _ridden:
			var dmg: int = clampi(int((rel - RAM_MIN_SPEED) * RAM_DAMAGE_PER_SPEED), 1, RAM_MAX_DAMAGE)
			PlayerVitals.damage(dmg)
		return


## True when (x, z) has at least MIN_DEPTH of open water (the STILL line, so a passing wave trough can't
## falsely beach the boat). No terrain query ⇒ assume navigable (flat festival maps).
func _navigable_here(x: float, z: float) -> bool:
	var surf: float = WaterSurface.base_level_at(x, z)
	if not WaterSurface.has_water(surf):
		return false
	if MapContext.instance == null or MapContext.instance.terrain == null:
		return true
	return surf - MapContext.instance.terrain.get_height_at(x, z) >= MIN_DEPTH


# ── Proximity / board handshake ──────────────────────────────────────────────────────
#
# Like the Horse, the PlayerController owns the actual board/disembark on the interact key. The boat just
# registers as the player's nearby mount and manages its own prompt + drive state.

func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	_player = body
	if body.has_method("set_nearby_boat"):
		body.set_nearby_boat(self, true)
	if not _ridden:
		_prompt.visible = true


func _on_body_exited(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if body.has_method("set_nearby_boat"):
		body.set_nearby_boat(self, false)
	if body == _player:
		_player = null
	_prompt.visible = false


## Called by the PlayerController when the player boards: the boat becomes driver-steered.
func on_mounted(rider: Node3D) -> void:
	_ridden = true
	_player = rider
	_prompt.visible = false
	_drive_vel = Vector3.ZERO


## Called by the PlayerController when the rider disembarks: the boat floats in place until re-boarded (the
## player is left standing on the hull's deck collider).
func on_dismounted() -> void:
	_ridden = false
	_drive_vel = Vector3.ZERO
	if _player != null and is_instance_valid(_player):
		_prompt.visible = true


## Fed each frame by the PlayerController while ridden: the driver's desired horizontal world velocity and
## steering yaw. _integrate_forces servos the hull toward it and faces `yaw`.
func set_drive(desired_velocity: Vector3, yaw: float) -> void:
	_drive_vel = Vector3(desired_velocity.x, 0.0, desired_velocity.z)
	_yaw = yaw


## Where the PlayerController seats the rider's feet: on the deck, aft of centre (behind the wheel), facing
## `yaw`. The caller lifts by the body's foot offset.
func rider_seat_position(yaw: float) -> Vector3:
	var fwd: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))   # the hull's modelled bow (+Z) under this yaw
	return global_position + Vector3.UP * deck_height - fwd * (_length * HELM_FRACTION)


# ── Wave-surface sampling (shared by buoyancy + orientation) ──────────────────────────

## Samples the wave surface around the hull (centre + fore/aft + port/starboard) and returns {surf: centre
## surface Y, basis: a pitched/rolled orientation Basis with bow = +Z facing `yaw`}. Returns {} on dry ground.
func _ride_surface(cx: float, cz: float, yaw: float) -> Dictionary:
	var surf: float = WaterSurface.level_at(cx, cz)
	if not WaterSurface.has_water(surf):
		return {}
	var fwd: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
	var rgt: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))
	var hl: float = _length * 0.5
	var hw: float = maxf(1.0, _length * 0.22)
	var hf: float = _sample_surface(cx + fwd.x * hl, cz + fwd.z * hl, surf)
	var ha: float = _sample_surface(cx - fwd.x * hl, cz - fwd.z * hl, surf)
	var hr: float = _sample_surface(cx + rgt.x * hw, cz + rgt.z * hw, surf)
	var hp: float = _sample_surface(cx - rgt.x * hw, cz - rgt.z * hw, surf)
	# Two surface tangents (along the hull, across the hull); their cross is the surface normal.
	var len_vec: Vector3 = fwd * (2.0 * hl) + Vector3(0.0, hf - ha, 0.0)
	var wid_vec: Vector3 = rgt * (2.0 * hw) + Vector3(0.0, hr - hp, 0.0)
	var up: Vector3 = len_vec.cross(wid_vec)
	if up.length() < 0.001:
		up = Vector3.UP
	up = up.normalized()
	if up.y < 0.0:
		up = -up
	# Ease toward the sampled normal so the tilt has inertia (no snap/jitter on the big slow swells, and
	# a sprinting hull crossing crests quickly doesn't pitch/roll frantically — see BOAT_SPRINT_MULT).
	_ride_up = _ride_up.lerp(up, 0.12).normalized()
	up = _ride_up
	# Orthonormal basis with bow = +Z facing `yaw`, tilted onto the surface normal.
	var x_axis: Vector3 = up.cross(fwd).normalized()
	var z_axis: Vector3 = x_axis.cross(up).normalized()
	return {"surf": surf, "basis": Basis(x_axis, up, z_axis)}


## The displaced water surface at (x, z), falling back to `default` where there is no water (the hull edge
## overhangs the shore) so the tilt eases out instead of snapping.
func _sample_surface(x: float, z: float, default: float) -> float:
	var s: float = WaterSurface.level_at(x, z)
	return s if WaterSurface.has_water(s) else default
