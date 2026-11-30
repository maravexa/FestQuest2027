class_name OverworldRanged
extends Node3D

## Overworld ranged combat — active when a ranged weapon (firearm / bow, a BlacksmithDatabase ranged family)
## is equipped. Mirrors the melee / magic controllers' lifecycle (setup + tick + on_press, driven by
## PlayerController), but FIRES a RangedProjectile built from the launcher (per-family archetype power) ×
## the loaded AmmoDefinition (4-type profile + riders), resolved by the EXISTING Damageable matrix — ranged
## is a packet SOURCE (ranged spec §2). Left-click fires one chambered round; the reload action refills from
## inventory over the archetype's reload time. Firearms misfire (flash in the pan, round wasted — decision #6)
## and spend the ammo's credit_cost (powder sink, decision #2 = Credits); bows never misfire and recover
## arrows. An EMPTY weapon never reaches here — PlayerController routes the click to the melee club (§2/§6).
##
## All behaviour is gated by RangedConstants.RANGED_ENABLED and only engages for a ranged-family weapon, so
## it is inert until ranged content (components / ammo) exists.

const FIRE_COOLDOWN: float = 0.18   # min seconds between shots (lets the double-barrel double-tap)
## How long after a shot / reload gesture the upper-body aim HOLD is suppressed so the GUN_SHOOT /
## GUN_RELOAD one-shot reads on the arms (see is_showing_action / PlayerController._update_stance).
const FIRE_SHOW_TIME: float = 0.35
const RELOAD_SHOW_TIME: float = 0.8
const MUZZLE_FORWARD: float = 0.45  # how far ahead of the hand the muzzle sits
const MUZZLE_HEIGHT: float = 1.1    # fallback muzzle height above the feet when no hand bone is found
const FlameBeam3D = preload("res://shared/vfx/flame_beam_3d.gd")
const FLAME_BEAM_PRESET = preload("res://shared/data/particles/iconic_elements_flame_beam.tres")

var _body: CharacterBody3D = null
var _model: Node3D = null
var _camera: Camera3D = null
var _animator: HumanoidAnimator = null
var _hand: Node3D = null
var _hand_searched: bool = false
var _cooldown: float = 0.0
## True while the fire button is held — drives the flamespitter's sustained cone (other weapons fire once
## per press and ignore this).
var _firing_held: bool = false
## Counts down while a fire / reload gesture should be showing on the arms (the aim hold is dropped so
## the one-shot reads); see is_showing_action().
var _action_timer: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Set true when a firearm "dry fires" (clicked empty, or a misfire flash-in-the-pan) so the HUD can pulse
## the red-X on the crosshair. Consumed (cleared) by consume_dry_fire() when the HUD reads it.
var _dry_fire_pending: bool = false
## Guards _adopt_equipped_blueprint_ranged against the re-entrant loadout_changed its own equip() emits.
var _adopting: bool = false
## Widowmaker hand-cannon FUSE: left-click arms it, then it counts down (a red, reversed progress donut on
## the crosshair) and only fires when it reaches 0. `_fuse_remaining` > 0 while ticking; `_fuse_total` is the
## armed duration (for the donut). The chambered round is spent when the fuse goes off, not when armed.
var _fuse_remaining: float = 0.0
var _fuse_total: float = 0.0
## Flamespitter fuel clock: rum burns one unit per RangedConstants.RUM_SECONDS_PER_UNIT of spray. Spray
## time accumulates here and pops one loaded unit each time it crosses that threshold (so a 5-unit bottle
## sprays for 5 seconds). Reset when a fresh bottle is chambered / the trigger is cancelled.
var _rum_fuel_accum: float = 0.0
var _flame_beam: FlameBeam3D
## Which hand this ranged module drives (see set_hand). The RIGHT hand resolves TWO_HANDED then WEAPON;
## the LEFT hand (dual-wield) resolves OFFHAND. Fires from / adopts into that hand's slot.
var _hand_name: StringName = &"RightHand"
var _slots: Array[int] = [EquipmentData.Slot.TWO_HANDED, EquipmentData.Slot.WEAPON]


func setup(body: CharacterBody3D, model: Node3D) -> void:
	_body = body
	_model = model
	_rng.randomize()
	# Heal any equipped ranged BLUEPRINT (type) id into a proper per-INSTANCE id (see
	# _adopt_equipped_blueprint_ranged): the starter-gear grant and legacy saves hand out bare blueprint
	# ids, which _equipped_instance() can't recognise — so ammo, reload and the aim pose would all be dead.
	# Re-check on every loadout change so equipping such a weapon converts it on the spot.
	if not EquipmentMgr.loadout_changed.is_connected(_on_loadout_changed):
		EquipmentMgr.loadout_changed.connect(_on_loadout_changed)
	_adopt_equipped_blueprint_ranged()


func set_camera(camera: Camera3D) -> void:
	_camera = camera


func set_animator(animator: HumanoidAnimator) -> void:
	_animator = animator
	_hand = null
	_hand_searched = false


## Binds this module to a hand: the attachment point it fires from and the ordered slot list it resolves
## the equipped ranged weapon from (right = [TWO_HANDED, WEAPON]; left = [OFFHAND]).
func set_hand(hand_name: StringName, slots: Array[int]) -> void:
	_hand_name = hand_name
	_slots = slots
	_hand = null
	_hand_searched = false


## Ranged never roots the body (you can move while shooting / reloading) — exposed for symmetry.
func is_busy() -> bool:
	return false


## True while the equipped weapon is mid-reload (PlayerController dims the crosshair / shows a bar later).
func is_reloading() -> bool:
	var iid: StringName = _equipped_instance()
	return iid != &"" and RangedStateStore.is_reloading(iid)


## True when the equipped ranged weapon has at least one chambered round (drives the fire-vs-club routing).
func has_loaded() -> bool:
	var iid: StringName = _equipped_instance()
	return iid != &"" and RangedStateStore.loaded_count(iid) > 0


## Reload progress 0..1 (0 = just started, 1 = complete) for the equipped weapon, or 0 when not reloading.
## Feeds the crosshair's reload donut.
func reload_progress() -> float:
	var iid: StringName = _equipped_instance()
	if iid == &"" or not RangedStateStore.is_reloading(iid):
		return 0.0
	var bp: WeaponBlueprint = _equipped_blueprint()
	if bp == null:
		return 0.0
	var total: float = _reload_seconds(bp, RangedConstants.archetype(bp.weapon_type))
	if total <= 0.0:
		return 1.0
	var remaining: float = float(RangedStateStore.state_for(iid).get("reload_remaining", 0.0))
	return clampf(1.0 - remaining / total, 0.0, 1.0)


## Returns true ONCE after a dry fire / misfire (then clears the flag) — polled by the HUD to pulse the
## crosshair's red-X.
func consume_dry_fire() -> bool:
	if not _dry_fire_pending:
		return false
	_dry_fire_pending = false
	return true


## Left button pressed: fire one chambered round (guns don't charge). PlayerController routes every
## ranged click here (never to the melee club), so an EMPTY weapon starts a reload instead of firing —
## a firearm never falls back to a melee swing.
func on_press() -> void:
	var iid: StringName = _equipped_instance()
	if not has_loaded():
		# Dry fire: an empty firearm clicked — flag it for the crosshair's red-X, then auto-reload.
		var ebp: WeaponBlueprint = _equipped_blueprint()
		if ebp != null and _is_firearm(ebp):
			_dry_fire_pending = true
		if not is_reloading():
			start_reload()   # click an empty gun → reload (never a melee swing)
		return
	# Loaded, but the pan flashed on the last shot (a misfire): the ball is still chambered — re-prime the
	# powder (a reload that consumes NO new ammo) rather than firing. See the misfire branch in _fire().
	if iid != &"" and not RangedStateStore.is_primed(iid):
		_dry_fire_pending = true
		if not is_reloading():
			start_reload()
		return
	# Widowmaker: arm the fuse (a 2s red reversed-donut countdown) instead of firing now. A second click
	# while it burns is ignored — the shot goes off on its own when the fuse reaches 0 (see tick()).
	if _is_fuse_weapon():
		if _fuse_remaining <= 0.0:
			_arm_fuse()
		return
	if _is_cone_weapon():
		_firing_held = true   # flamespitter: sustain the cone while held (tick re-fires on the interval)
	_fire()


## Releasing stops the flamespitter's sustained cone; other weapons already fired once on press.
func on_release() -> void:
	_firing_held = false
	_stop_flame_beam()


func cancel() -> void:
	_firing_held = false
	_fuse_remaining = 0.0
	_rum_fuel_accum = 0.0
	_stop_flame_beam()


## The reload action (R): start refilling the equipped weapon from inventory over its reload time. No-op
## when already full, already reloading, or no accepted ammo is owned.
func start_reload() -> void:
	if not RangedConstants.RANGED_ENABLED:
		return
	var iid: StringName = _equipped_instance()
	if iid == &"" or RangedStateStore.is_reloading(iid):
		return
	var bp: WeaponBlueprint = _equipped_blueprint()
	if bp == null:
		return
	var arch: Dictionary = RangedConstants.archetype(bp.weapon_type)
	if arch.is_empty():
		return
	# A re-prime (loaded but not primed — the pan flashed) reloads the powder only: it's allowed even when
	# the barrel is "full" and consumes NO inventory ammo. A normal reload no-ops when full / out of ammo.
	var reprime: bool = RangedStateStore.loaded_count(iid) > 0 and not RangedStateStore.is_primed(iid)
	if not reprime:
		if RangedStateStore.loaded_count(iid) >= int(arch.get("capacity", 1)):
			return
		if _pick_ammo(arch) == &"":
			return   # nothing to load
	RangedStateStore.begin_reload(iid, _reload_seconds(bp, arch))
	_action_timer = RELOAD_SHOW_TIME
	if _animator != null:
		# lock_time 0 → the reload gesture blends in but movement can override it (you can walk while
		# reloading; the RangedStateStore timer, not the clip, decides when the round is chambered).
		_animator.request_action(_reload_anim_state(bp), 0.0)


## Per-frame: tick the fire cooldown and, when a reload timer completes, chamber ammo from inventory.
func tick(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta
	if _action_timer > 0.0:
		_action_timer -= delta
	if not RangedConstants.RANGED_ENABLED:
		return
	# Widowmaker fuse: burn down an armed fuse and fire the shot when it reaches 0. Cancelled if the round
	# is somehow gone (unequipped / emptied) so it can't fire a weapon you're no longer holding.
	if _fuse_remaining > 0.0:
		if not has_loaded():
			_fuse_remaining = 0.0
		else:
			_fuse_remaining -= delta
			if _fuse_remaining <= 0.0:
				_fuse_remaining = 0.0
				_fire()
	var iid: StringName = _equipped_instance()
	if iid == &"":
		_stop_flame_beam()
		return
	if RangedStateStore.tick_reload(iid, delta):
		var bp: WeaponBlueprint = _equipped_blueprint()
		if bp != null:
			# Every reload re-primes the powder. Chamber a fresh round only when this wasn't a pure re-prime
			# (a flashed-pan reload keeps the retained ball and just re-primes it — no inventory ammo spent).
			if RangedStateStore.is_primed(iid) or RangedStateStore.loaded_count(iid) <= 0:
				_chamber_from_inventory(iid, bp, RangedConstants.archetype(bp.weapon_type))
			RangedStateStore.set_primed(iid, true)
		RangedStateStore.clear_reload(iid)
	# Cheat: nomags — keep the chamber topped up (for free) so the weapon never needs reloading.
	if CheatState.no_mags:
		_nomags_topup(iid)
	# Flamespitter: keep emitting the cone while the trigger is held and rum remains.
	var pulse := false
	if _firing_held and _cooldown <= 0.0 and _is_cone_weapon() and RangedStateStore.loaded_count(iid) > 0:
		_fire()
		pulse = true
	if is_instance_valid(_flame_beam):
		if RangedStateStore.loaded_count(iid) <= 0 or RangedStateStore.is_reloading(iid):
			_stop_flame_beam()
		elif not pulse:
			# Follow the crosshair between burn pulses; reuse the pulse's aim when it just fired.
			var origin := _muzzle_origin()
			_flame_beam.aim(origin, _cone_axis(origin))


# ── Firing ───────────────────────────────────────────────────────────────────────────────────────

func _fire() -> void:
	if not RangedConstants.RANGED_ENABLED or _cooldown > 0.0:
		return
	var iid: StringName = _equipped_instance()
	if iid == &"" or RangedStateStore.is_reloading(iid) or RangedStateStore.loaded_count(iid) <= 0:
		return
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(iid)
	if bp == null:
		return
	var arch: Dictionary = RangedConstants.archetype(bp.weapon_type)
	if arch.is_empty():
		return
	var special: Array = arch.get("special", [])
	# Flamespitter (no projectile) and blunderbuss (scatter) take dedicated firing paths.
	if special.has(&"no_projectile"):
		_fire_cone(iid, bp, arch)
		return
	if special.has(&"scatter"):
		_fire_scatter(iid, bp, arch)
		return
	# Misfire (firearms only): flash in the pan — the powder flashes but the ball STAYS chambered (no ammo
	# lost). The round is de-primed; a reload just re-primes the powder before it can fire again.
	var misfire: float = float(arch.get("misfire", 0.0))
	if misfire > 0.0 and _rng.randf() < misfire:
		RangedStateStore.set_primed(iid, false)
		_cooldown = FIRE_COOLDOWN
		_dry_fire_pending = true   # flash-in-the-pan: the gun didn't go off → crosshair red-X
		push_warning("[RANGED] misfire (%.0f%%) — powder flashed, round retained" % [misfire * 100.0])
		return
	var ammo_id: StringName = RangedStateStore.pop_round(iid)
	var ammo: AmmoDefinition = AmmoRegistry.get_ammo(ammo_id)
	if ammo == null:
		return
	# Powder sink (decision #2 = Credits). Best-effort: the round is already chambered, so a dry purse
	# still fires (the economic pressure is on acquiring ammo + this per-shot tax, not a hard block).
	# Skipped under ineedammo — infinite ammo shouldn't bleed credits.
	if ammo.credit_cost > 0 and not CheatState.ammo_free():
		CurrencyMgr.spend_credits(ammo.credit_cost, "Ammunition", "ff27")
	var origin: Vector3 = _muzzle_origin()
	_spawn_shot(bp, arch, ammo, origin, _aim_direction(origin))
	_cooldown = FIRE_COOLDOWN
	_action_timer = FIRE_SHOW_TIME
	if _animator != null:
		_animator.request_action(_fire_anim_state(bp), 0.0)


## Builds the launcher × ammo DamagePacket and launches a RangedProjectile toward `dir`.
func _spawn_shot(bp: WeaponBlueprint, arch: Dictionary, ammo: AmmoDefinition, origin: Vector3, dir: Vector3, power_scale: float = 1.0) -> void:
	var world: Node = _body.get_parent() if _body != null else null
	if world == null:
		return
	var mag: float = float(ammo.base_magnitude) * float(arch.get("power", 1.0)) * power_scale
	var packet: DamagePacket = DamagePacket.new()
	packet.slash = mag * float(ammo.slash_pct) / 100.0
	packet.pierce = mag * float(ammo.pierce_pct) / 100.0
	packet.chop = mag * float(ammo.chop_pct) / 100.0
	packet.blunt = mag * float(ammo.blunt_pct) / 100.0
	packet.stagger_power = float(bp.get_stats().get("weight", 0))
	packet.riders = ammo.build_riders()
	push_warning("[RANGED] fire %s ammo=%s mag=%.1f s/p/c/b=%.1f/%.1f/%.1f/%.1f riders=%d" \
		% [str(bp.weapon_type), str(ammo.id), mag, packet.slash, packet.pierce, packet.chop, packet.blunt, packet.riders.size()])
	var proj: RangedProjectile = RangedProjectile.new()
	world.add_child(proj)
	var recover: bool = arch.get("special", []).has(&"recover_arrows")
	var ritem: StringName = _ammo_item_id(ammo)
	# Firearms fly a gravity arc (bullet drop over distance) and travel FASTER (doubled) than a drawn bow;
	# bows stay straight (gravity 0) at the base speed.
	var firearm: bool = _is_firearm(bp)
	var gravity: float = RangedConstants.PROJECTILE_GRAVITY if firearm else 0.0
	var speed: float = RangedProjectile.SPEED_DEFAULT * (RangedConstants.FIREARM_SPEED_MULT if firearm else 1.0)
	proj.setup(origin, dir, speed, packet, _body,
		(ritem if recover else &""),
		(RangedConstants.ARROW_RECOVER_ON_HIT if recover else 0.0),
		(RangedConstants.ARROW_RECOVER_ON_MISS if recover else 0.0),
		gravity)


# ── Special firing paths (blunderbuss scatter, flamespitter cone) ──────────────────────────────────

## Blunderbuss: one trigger pull fires EVERY chambered shell at once (exactly as many pellets as were
## loaded) as a random spread whose cone WIDENS with the shell count (fewer shells → tighter + weaker).
## Per-pellet power = archetype power / capacity, so a full 8-load ≈ full power and a half-load ≈ half. A
## misfire fizzles the whole charge.
func _fire_scatter(iid: StringName, bp: WeaponBlueprint, arch: Dictionary) -> void:
	var misfire: float = float(arch.get("misfire", 0.0))
	if misfire > 0.0 and _rng.randf() < misfire:
		RangedStateStore.clear_loaded(iid)
		_cooldown = FIRE_COOLDOWN
		push_warning("[RANGED] blunderbuss misfire — charge wasted")
		return
	var capacity: int = maxi(1, int(arch.get("capacity", 1)))
	var loaded: int = RangedStateStore.loaded_count(iid)
	if loaded <= 0:
		return
	var origin: Vector3 = _muzzle_origin()
	var base_dir: Vector3 = _aim_direction(origin)
	# The cone scales with the number of shells loaded: fewer pellets → tighter spray (each extra shell adds
	# windage), floored so even a single pellet has a hint of spread. A full 8-shell load = the max cone.
	var spread_deg: float = maxf(RangedConstants.BLUNDERBUSS_SPREAD_MIN_DEG,
			RangedConstants.BLUNDERBUSS_SPREAD_DEG * float(loaded) / float(capacity))
	var spread: float = deg_to_rad(spread_deg)
	var pellets: int = 0
	while RangedStateStore.loaded_count(iid) > 0:
		var ammo_id: StringName = RangedStateStore.pop_round(iid)
		var ammo: AmmoDefinition = _resolve_ammo_or_junk(ammo_id)
		if ammo == null:
			continue
		if ammo.credit_cost > 0 and not CheatState.ammo_free():
			CurrencyMgr.spend_credits(ammo.credit_cost, "Ammunition", "ff27")
		_spawn_shot(bp, arch, ammo, origin, _spread_dir(base_dir, spread), 1.0 / float(capacity))
		pellets += 1
	_cooldown = FIRE_COOLDOWN
	push_warning("[RANGED] blunderbuss scatter — %d pellets" % pellets)


## Flamespitter: apply a burn rider to every target in a short forward cone — NO projectile (ranged spec
## §6). Rum is a FUEL that burns over time (one unit per RUM_SECONDS_PER_UNIT), so a chambered round is NOT
## popped per tick; instead spray time accumulates and consumes a unit each time it crosses the threshold
## (a full 5-unit bottle = a 5-second spray). tick() re-fires this while the trigger is held and rum remains.
func _fire_cone(iid: StringName, bp: WeaponBlueprint, _arch: Dictionary) -> void:
	# Peek (don't pop) the chambered rum for its burn magnitude — the unit is only spent by the fuel clock.
	var ammo: AmmoDefinition = AmmoRegistry.get_ammo(RangedStateStore.peek_round(iid))
	var burn: float = ammo.burn_per_tick if ammo != null and ammo.burn_per_tick > 0.0 \
		else RangedConstants.BURN_PER_TICK_DEFAULT
	if is_instance_valid(_body) and _body.is_inside_tree():
		var origin := _muzzle_origin()
		var axis := _cone_axis(origin)
		_apply_cone_burn(burn, origin, axis)
		_show_flame_beam(origin, axis)
	_cooldown = RangedConstants.FLAMESPITTER_TICK_INTERVAL
	# Burn fuel by elapsed spray time: pop one rum unit per RUM_SECONDS_PER_UNIT (spending its credit tax).
	_rum_fuel_accum += RangedConstants.FLAMESPITTER_TICK_INTERVAL
	while _rum_fuel_accum >= RangedConstants.RUM_SECONDS_PER_UNIT and RangedStateStore.loaded_count(iid) > 0:
		RangedStateStore.pop_round(iid)
		_rum_fuel_accum -= RangedConstants.RUM_SECONDS_PER_UNIT
		if ammo != null and ammo.credit_cost > 0 and not CheatState.ammo_free():
			CurrencyMgr.spend_credits(ammo.credit_cost, "Ammunition", "ff27")
	_action_timer = FIRE_SHOW_TIME
	if _animator != null:
		_animator.request_action(_fire_anim_state(bp), 0.0)


## Both the presentation and the burn query use the same flat muzzle direction.
func _cone_axis(origin: Vector3) -> Vector3:
	var axis: Vector3 = _aim_direction(origin)
	axis.y = 0.0
	if axis.length() < 0.001:
		axis = Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	return axis.normalized()


func _show_flame_beam(origin: Vector3, axis: Vector3) -> void:
	if not is_instance_valid(_flame_beam):
		_flame_beam = FlameBeam3D.new()
		_flame_beam.name = "FlameBeam"
		_flame_beam.top_level = true
		add_child(_flame_beam)
		_flame_beam.start(FLAME_BEAM_PRESET, RangedConstants.FLAMESPITTER_CONE_RANGE,
			RangedConstants.FLAMESPITTER_CONE_DEG * 0.5, ElementPalette.for_element(Constants.ElementType.FIRE).core_color())
		# Existing CC0 Fire Staff one-shot only on ignition, never once per damage tick.
		AudioMgr.play_sfx(&"attack_fire")
	_flame_beam.aim(origin, axis)


func _stop_flame_beam() -> void:
	if not is_instance_valid(_flame_beam):
		return
	_flame_beam.stop()
	_flame_beam = null


## Applies a burn-only DamagePacket (zero physical portions) to every damageable in the flamespitter cone.
func _apply_cone_burn(burn_per_tick: float, origin: Vector3, axis: Vector3) -> void:
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space == null:
		return
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = RangedConstants.FLAMESPITTER_CONE_RANGE
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.transform = Transform3D(Basis(), origin)
	params.collision_mask = 1 << 2   # DAMAGEABLE physics layer
	params.collide_with_bodies = true
	var half_cone: float = deg_to_rad(RangedConstants.FLAMESPITTER_CONE_DEG * 0.5)
	for hit: Dictionary in space.intersect_shape(params, 16):
		var col: Object = hit.get("collider")
		if col == null or not is_instance_valid(col) or col == _body:
			continue
		if not col.has_method("apply_damage_packet"):
			continue
		var to_target: Vector3 = (col as Node3D).global_position - origin
		to_target.y = 0.0
		if to_target.length() < 0.001 or to_target.normalized().angle_to(axis) > half_cone:
			continue
		var p: DamagePacket = DamagePacket.new()
		p.source = _body
		p.hit_dir = to_target.normalized()
		p.riders = [{&"kind": &"burn", &"per_tick": burn_per_tick}]
		col.apply_damage_packet(p, _body)


## Resolves a chambered round id to its AmmoDefinition, synthesising a generic JUNK pellet for a junk item
## (the blunderbuss can chamber arbitrary inventory items — ranged spec §6).
func _resolve_ammo_or_junk(ammo_id: StringName) -> AmmoDefinition:
	var a: AmmoDefinition = AmmoRegistry.get_ammo(ammo_id)
	if a != null:
		return a
	var junk: AmmoDefinition = AmmoDefinition.new()
	junk.id = ammo_id
	junk.item_id = ammo_id
	junk.base_magnitude = RangedConstants.JUNK_PELLET_MAGNITUDE
	junk.slash_pct = int(RangedConstants.JUNK_PELLET_PROFILE.get("slash", 0))
	junk.pierce_pct = int(RangedConstants.JUNK_PELLET_PROFILE.get("pierce", 0))
	junk.chop_pct = int(RangedConstants.JUNK_PELLET_PROFILE.get("chop", 0))
	junk.blunt_pct = int(RangedConstants.JUNK_PELLET_PROFILE.get("blunt", 0))
	return junk


## A random direction within `spread` radians of `base_dir` (a small cone) for scatter pellets.
func _spread_dir(base_dir: Vector3, spread: float) -> Vector3:
	if spread <= 0.0:
		return base_dir
	var yaw: float = _rng.randf_range(-spread, spread)
	var pitch: float = _rng.randf_range(-spread, spread) * 0.5
	var d: Vector3 = base_dir.rotated(Vector3.UP, yaw)
	var right: Vector3 = d.cross(Vector3.UP)
	if right.length() > 0.001:
		d = d.rotated(right.normalized(), pitch)
	return d.normalized()


## True when the equipped weapon is a no-projectile cone weapon (flamespitter).
func _is_cone_weapon() -> bool:
	var bp: WeaponBlueprint = _equipped_blueprint()
	if bp == null:
		return false
	return RangedConstants.archetype(bp.weapon_type).get("special", []).has(&"no_projectile")


## True when the equipped weapon fires on a timed fuse (the Widowmaker hand cannon).
func _is_fuse_weapon() -> bool:
	var bp: WeaponBlueprint = _equipped_blueprint()
	if bp == null:
		return false
	return RangedConstants.archetype(bp.weapon_type).get("special", []).has(&"fuse")


## Arms the fuse: it counts down WIDOWMAKER_FUSE_TIME (a red, reversed donut) and fires when it hits 0.
func _arm_fuse() -> void:
	_fuse_total = RangedConstants.WIDOWMAKER_FUSE_TIME
	_fuse_remaining = _fuse_total
	_action_timer = FIRE_SHOW_TIME


## True while a fuse is burning down (drives the crosshair's red reversed-donut). HUD polls this.
func is_fusing() -> bool:
	return _fuse_remaining > 0.0


## Fuse progress 1→0 as it burns down (reversed: starts full, empties). 0 when no fuse is armed.
func fuse_progress() -> float:
	if _fuse_total <= 0.0 or _fuse_remaining <= 0.0:
		return 0.0
	return clampf(_fuse_remaining / _fuse_total, 0.0, 1.0)


## True when `bp` is a firearm (any ranged family except the bow) — firearms use the pistol animation
## clips (aim / shoot / reload) and get bullet-drop; the bow keeps the generic draw/release gesture.
func _is_firearm(bp: WeaponBlueprint) -> bool:
	return bp != null and bp.weapon_type != &"bow" and RangedConstants.is_ranged_family(bp.weapon_type)


## The firing one-shot animation state: GUN_SHOOT for firearms, the generic ATTACK (bow release) otherwise.
func _fire_anim_state(bp: WeaponBlueprint) -> StringName:
	return HumanoidClipMap.GUN_SHOOT if _is_firearm(bp) else HumanoidClipMap.ATTACK


## The reload animation state: GUN_RELOAD for firearms, the generic ATTACK (bow nock) otherwise.
func _reload_anim_state(bp: WeaponBlueprint) -> StringName:
	return HumanoidClipMap.GUN_RELOAD if _is_firearm(bp) else HumanoidClipMap.ATTACK


## The held-aim pose state the upper-body stance hangs while a firearm is equipped and not firing
## (AIM_GUN = Idle_Gun_Pointing). &"" for the bow (no held aim pose — it uses the draw gesture on fire).
func aim_hold_state() -> StringName:
	return HumanoidClipMap.AIM_GUN if _is_firearm(_equipped_blueprint()) else &""


## True when a firearm (not a bow) is the equipped ranged weapon — the PlayerController stance keys off
## this to hold the gun-point pose while walking + fire the bullet-drop projectile path.
func firearm_equipped() -> bool:
	return _is_firearm(_equipped_blueprint())


## True for a short window after a shot / reload — the PlayerController drops the held gun-aim pose while
## this is set so the GUN_SHOOT / GUN_RELOAD one-shot plays on the arms instead of being overridden.
func is_showing_action() -> bool:
	return _action_timer > 0.0


# ── Reload ───────────────────────────────────────────────────────────────────────────────────────

## Cheat: nomags — instantly refills the chamber to capacity (for free, via ammo_free) whenever it dips
## below, so a ranged weapon is always loaded and never has to reload. Primes the round too. A no-op while
## a reload is already running or the barrel is full. The loop covers single_load (blunderbuss) which
## chambers one shell per call; it stops the moment a chamber makes no progress (nothing left to load).
func _nomags_topup(iid: StringName) -> void:
	if iid == &"":
		return
	var bp: WeaponBlueprint = _equipped_blueprint()
	if bp == null:
		return
	var arch: Dictionary = RangedConstants.archetype(bp.weapon_type)
	if arch.is_empty() or RangedStateStore.is_reloading(iid):
		return
	var capacity: int = int(arch.get("capacity", 1))
	while RangedStateStore.loaded_count(iid) < capacity:
		var before: int = RangedStateStore.loaded_count(iid)
		_chamber_from_inventory(iid, bp, arch)
		if RangedStateStore.loaded_count(iid) <= before:
			break   # nothing could be chambered (shouldn't happen under ammo_free) — avoid an infinite loop
	RangedStateStore.set_primed(iid, true)


## Reload time = the archetype baseline nudged by the launcher's summed reload_mod (light/short = faster).
## Cheat: gunslinger — reloads finish instantly (0s timer, chambered on the next tick).
func _reload_seconds(bp: WeaponBlueprint, arch: Dictionary) -> float:
	if CheatState.instant_reload:
		return 0.0
	var base: float = float(arch.get("reload", 2.0))
	var rmod: int = int(bp.get_stats().get("reload_mod", 0))
	return maxf(0.1, base + float(rmod) * RangedConstants.RELOAD_PER_MOD)


## Fills the chamber from inventory with the picked ammo, consuming the items. The flamespitter takes the
## fuel-bottle path (a whole bottle → its rum units); single_load weapons (the blunderbuss) chamber ONE
## round per reload; everything else tops up to capacity.
func _chamber_from_inventory(iid: StringName, _bp: WeaponBlueprint, arch: Dictionary) -> void:
	if arch.is_empty():
		return
	var special: Array = arch.get("special", [])
	if special.has(&"fuel_bottle"):
		_chamber_fuel_bottle(iid, arch)
		return
	var room: int = int(arch.get("capacity", 1)) - RangedStateStore.loaded_count(iid)
	if room <= 0:
		return
	if special.has(&"single_load"):
		room = 1   # one shell rammed home per reload (press R repeatedly to fill the barrel)
	var ammo_id: StringName = _pick_ammo(arch)
	if ammo_id == &"":
		return
	# Cheat: ineedammo — treat the reserve as unlimited and consume nothing.
	var infinite: bool = CheatState.ammo_free()
	var owned: int = InventoryManager.get_quantity(String(ammo_id))
	var to_load: int = room if infinite else mini(room, owned)
	if to_load <= 0:
		return
	if not infinite:
		InventoryManager.remove_item(String(ammo_id), to_load)
	RangedStateStore.add_round(iid, ammo_id, to_load)
	push_warning("[RANGED] reloaded %d x %s (cap %d)" % [to_load, str(ammo_id), int(arch.get("capacity", 1))])


## Flamespitter fuel: consume ONE rum bottle from inventory and load its rum UNITS into the tank (capped at
## capacity). The chambered round is the canonical `rum_bottle` ammo so _fire_cone resolves the burn value.
func _chamber_fuel_bottle(iid: StringName, arch: Dictionary) -> void:
	var item_id: StringName = _pick_rum_bottle()
	if item_id == &"":
		return
	var units: int = RangedConstants.rum_units(item_id)
	if units <= 0:
		return   # an empty bottle carries no fuel — leave it in the bag
	var room: int = int(arch.get("capacity", 1)) - RangedStateStore.loaded_count(iid)
	var to_load: int = mini(units, room)
	if to_load <= 0:
		return
	if not CheatState.ammo_free():   # ineedammo: don't spend the bottle
		InventoryManager.remove_item(String(item_id), 1)
	RangedStateStore.add_round(iid, &"rum_bottle", to_load)
	_rum_fuel_accum = 0.0   # a fresh tank starts its fuel clock clean
	push_warning("[RANGED] flamespitter fuelled: %d units from %s" % [to_load, str(item_id)])


## The inventory item id to load. Honours the equipped ammo pouch first — whatever AMMO item is equipped
## in EquipmentData.Slot.AMMO is what a ranged weapon draws, provided the launcher accepts its family, it
## is owned, and (on a rifled barrel) it doesn't foul the rifling. Falls back to the first owned accepted
## round when no pouch is equipped (or the pouch holds an incompatible / spent type). &"" when none owned.
func _pick_ammo(arch: Dictionary) -> StringName:
	# Flamespitter: draw from the rum-bottle pool (fill-level item ids), fullest non-empty first.
	if arch.get("special", []).has(&"fuel_bottle"):
		return _pick_rum_bottle()
	var accepted: Array = arch.get("accepted_ammo", [])
	var rifled: bool = arch.get("special", []).has(&"rifled")
	var selected: StringName = _selected_ammo()
	var fallback: StringName = &""
	# Cheat: ineedammo — accept any compatible round even with none owned (nothing is consumed on reload).
	var infinite: bool = CheatState.ammo_free()
	for a: AmmoDefinition in AmmoRegistry.for_families(accepted):
		if rifled and a.fouls_rifling:
			continue
		var item_id: StringName = _ammo_item_id(a)
		if not infinite and InventoryManager.get_quantity(String(item_id)) <= 0:
			continue
		if item_id == selected:
			return item_id            # the equipped pouch wins when it's compatible + owned
		if fallback == &"":
			fallback = item_id        # first owned accepted round (used when no pouch is equipped)
	if fallback != &"":
		return fallback
	# Blunderbuss overload: with no proper ammo, chamber a junk MATERIAL item as an improvised pellet.
	if arch.get("special", []).has(&"junk_load"):
		return _pick_junk()
	return &""


## The AMMO item id equipped in the invisible ammo pouch (EquipmentData.Slot.AMMO), or &"" when none.
func _selected_ammo() -> StringName:
	var id: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.AMMO)
	return StringName(id) if id != "" else &""


## The fullest owned NON-empty rum bottle inventory item id (for the flamespitter), or &"" when none owned.
## Empty bottles (0 units) are ignored — they carry no fuel.
func _pick_rum_bottle() -> StringName:
	if CheatState.ammo_free():
		return &"rum_bottle"   # ineedammo: an endless full bottle
	for units: int in range(RangedConstants.RUM_UNITS_FULL, 0, -1):
		var item_id: StringName = RangedConstants.rum_item_for_units(units)
		if InventoryManager.get_quantity(String(item_id)) > 0:
			return item_id
	return &""


## The first owned MATERIAL-category inventory item id (for blunderbuss junk-loading), or &"" when none.
func _pick_junk() -> StringName:
	for entry: Dictionary in InventoryManager.get_all_items():
		if int(entry.get("category", -1)) == ItemDatabase.Category.MATERIAL and int(entry.get("quantity", 0)) > 0:
			return StringName(str(entry.get("id", "")))
	return &""


func _ammo_item_id(a: AmmoDefinition) -> StringName:
	return a.item_id if a.item_id != &"" else a.id


# ── Equipped-weapon resolution ───────────────────────────────────────────────────────────────────

func _on_loadout_changed() -> void:
	# Swapping weapons cancels any in-flight fuse / fuel clock so a shot can't go off on the wrong gun.
	_fuse_remaining = 0.0
	_rum_fuel_accum = 0.0
	_stop_flame_beam()
	_adopt_equipped_blueprint_ranged()


## If the equipped weapon is a ranged BLUEPRINT (type) id rather than a minted per-INSTANCE id, mint a
## fresh instance for it and swap it into the slot + inventory so its ammo / reload / aim pose all resolve.
## Ranged weapons must be per-instance (their loaded ammo lives on the instance — RangedStateStore); a bare
## blueprint-id firearm (from the starter-gear grant, which add_item()s EquipmentData.all_ids() blueprint
## ids, or a legacy save) is NOT an instance, so _equipped_instance() returns &"" and the weapon can never
## load ammo, reload, or hold the AIM_GUN pose. This heals it the moment such a weapon is equipped.
func _adopt_equipped_blueprint_ranged() -> void:
	if _adopting or not RangedConstants.RANGED_ENABLED:
		return
	for slot: int in _slots:
		var id: String = EquipmentMgr.equipped_in_slot(slot)
		if id == "":
			continue
		var sid: StringName = StringName(id)
		if RangedStateStore.is_instance(sid):
			continue   # already a proper per-instance weapon
		var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(sid)
		if bp == null or not RangedConstants.is_ranged_family(bp.weapon_type):
			continue
		# A bare ranged blueprint id is equipped — mint an instance (aliased to the same blueprint) and
		# swap it into the inventory + the SAME slot (an off-hand pistol must re-adopt into OFFHAND, not its
		# intrinsic WEAPON). The equip below re-emits loadout_changed; _adopting guards the re-entrant pass.
		_adopting = true
		var iid: StringName = RangedStateStore.create_instance(bp.id)
		InventoryManager.remove_item(id, 1)
		InventoryManager.add_item(String(iid), 1)
		if slot == EquipmentData.Slot.OFFHAND:
			EquipmentMgr.equip_to_hand(String(iid), slot)
		else:
			EquipmentMgr.equip(String(iid))
		_adopting = false
		return


## The equipped weapon's instance id IF it is a ranged instance, else &"".
func _equipped_instance() -> StringName:
	var id: String = ""
	for slot: int in _slots:
		id = EquipmentMgr.equipped_in_slot(slot)
		if id != "":
			break
	if id == "":
		return &""
	var sid: StringName = StringName(id)
	return sid if RangedStateStore.is_instance(sid) else &""


func _equipped_blueprint() -> WeaponBlueprint:
	return WeaponBlueprintRegistry.get_blueprint(_equipped_instance())


## A snapshot of the equipped ranged weapon's ammo state for the HUD weapon bar: { loaded, capacity,
## reserve, reloading, ammo_name }. `reserve` is the inventory stack of the round the weapon would next
## chamber (the equipped pouch's round when compatible, else the first accepted owned round). Empty {}
## when no ranged weapon is equipped.
func hud_ammo() -> Dictionary:
	var iid: StringName = _equipped_instance()
	if iid == &"":
		return {}
	var bp: WeaponBlueprint = _equipped_blueprint()
	var arch: Dictionary = RangedConstants.archetype(bp.weapon_type) if bp != null else {}
	var pick: StringName = _pick_ammo(arch)
	var reserve: int = InventoryManager.get_quantity(String(pick)) if pick != &"" else 0
	var ammo_name: String = ""
	if pick != &"":
		var a: AmmoDefinition = AmmoRegistry.get_ammo(pick)
		if a != null and a.display_name != "":
			ammo_name = a.display_name
		else:
			# No AmmoDefinition (e.g. a rum-bottle fill variant / junk) — use the inventory item's name.
			var item: Dictionary = ItemDatabase.get_item(String(pick))
			ammo_name = String(item.get("name", pick)) if not item.is_empty() else String(pick)
	return {
		"loaded": RangedStateStore.loaded_count(iid),
		"capacity": int(arch.get("capacity", 1)),
		"reserve": reserve,
		"reloading": RangedStateStore.is_reloading(iid),
		"ammo_name": ammo_name,
	}


# ── Aim + muzzle (mirrors OverworldMagic) ────────────────────────────────────────────────────────

## The muzzle spawn point: the weapon hand (RightHand) nudged forward, else a point ahead at hand height.
func _muzzle_origin() -> Vector3:
	var fwd: Vector3 = Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	_ensure_hand()
	if _hand != null and is_instance_valid(_hand):
		return _hand.global_position + fwd * MUZZLE_FORWARD
	return _body.global_position + fwd * (MUZZLE_FORWARD + 0.15) + Vector3(0.0, MUZZLE_HEIGHT, 0.0)


## Fire toward the point under the crosshair (camera ray), like the spell aim. Falls back to the body's
## flat heading with no camera. Excludes the player's own body from the aim ray.
func _aim_direction(origin: Vector3) -> Vector3:
	if _camera == null:
		return Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	var vp: Viewport = _camera.get_viewport()
	var center: Vector2 = vp.get_visible_rect().size * 0.5
	var ray_from: Vector3 = _camera.project_ray_origin(center)
	var ray_dir: Vector3 = _camera.project_ray_normal(center)
	var target: Vector3 = ray_from + ray_dir * 1000.0
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space != null:
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, target, (1 << 0) | (1 << 2))
		q.exclude = [_body.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			target = hit["position"]
	var dir: Vector3 = target - origin
	if dir.length_squared() < 0.0001:
		return Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	return dir.normalized()


func _ensure_hand() -> void:
	if _hand_searched:
		return
	_hand_searched = true
	if _model != null:
		_hand = _model.find_child(String(_hand_name), true, false) as Node3D
