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
const MUZZLE_FORWARD: float = 0.45  # how far ahead of the hand the muzzle sits
const MUZZLE_HEIGHT: float = 1.1    # fallback muzzle height above the feet when no hand bone is found

var _body: CharacterBody3D = null
var _model: Node3D = null
var _camera: Camera3D = null
var _animator: HumanoidAnimator = null
var _hand: Node3D = null
var _hand_searched: bool = false
var _cooldown: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(body: CharacterBody3D, model: Node3D) -> void:
	_body = body
	_model = model
	_rng.randomize()


func set_camera(camera: Camera3D) -> void:
	_camera = camera


func set_animator(animator: HumanoidAnimator) -> void:
	_animator = animator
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


## Left button pressed: fire one chambered round (guns don't charge). A no-op when empty / reloading / on
## cooldown — PlayerController only routes here when the weapon has ammo.
func on_press() -> void:
	_fire()


## Reserved (bows could draw-on-hold in a later pass); firing is instant on press for now.
func on_release() -> void:
	pass


func cancel() -> void:
	pass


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
	if RangedStateStore.loaded_count(iid) >= int(arch.get("capacity", 1)):
		return
	if _pick_ammo(arch) == &"":
		return   # nothing to load
	RangedStateStore.begin_reload(iid, _reload_seconds(bp, arch))
	if _animator != null:
		_animator.request_action(HumanoidClipMap.ATTACK)   # placeholder reload gesture


## Per-frame: tick the fire cooldown and, when a reload timer completes, chamber ammo from inventory.
func tick(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta
	if not RangedConstants.RANGED_ENABLED:
		return
	var iid: StringName = _equipped_instance()
	if iid == &"":
		return
	if RangedStateStore.tick_reload(iid, delta):
		var bp: WeaponBlueprint = _equipped_blueprint()
		if bp != null:
			_chamber_from_inventory(iid, bp, RangedConstants.archetype(bp.weapon_type))
		RangedStateStore.clear_reload(iid)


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
	# Misfire (firearms only): flash in the pan — the chambered round is consumed, no shot (decision #6).
	var misfire: float = float(arch.get("misfire", 0.0))
	if misfire > 0.0 and _rng.randf() < misfire:
		RangedStateStore.pop_round(iid)
		_cooldown = FIRE_COOLDOWN
		push_warning("[RANGED] misfire (%.0f%%) — round wasted" % [misfire * 100.0])
		return
	var ammo_id: StringName = RangedStateStore.pop_round(iid)
	var ammo: AmmoDefinition = AmmoRegistry.get_ammo(ammo_id)
	if ammo == null:
		return
	# Powder sink (decision #2 = Credits). Best-effort: the round is already chambered, so a dry purse
	# still fires (the economic pressure is on acquiring ammo + this per-shot tax, not a hard block).
	if ammo.credit_cost > 0:
		CurrencyMgr.spend_credits(ammo.credit_cost)
	var origin: Vector3 = _muzzle_origin()
	_spawn_shot(bp, arch, ammo, origin, _aim_direction(origin))
	_cooldown = FIRE_COOLDOWN
	if _animator != null:
		_animator.request_action(HumanoidClipMap.ATTACK)


## Builds the launcher × ammo DamagePacket and launches a RangedProjectile toward `dir`.
func _spawn_shot(bp: WeaponBlueprint, arch: Dictionary, ammo: AmmoDefinition, origin: Vector3, dir: Vector3) -> void:
	var world: Node = _body.get_parent() if _body != null else null
	if world == null:
		return
	var mag: float = float(ammo.base_magnitude) * float(arch.get("power", 1.0))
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
	proj.setup(origin, dir, RangedProjectile.SPEED_DEFAULT, packet, _body,
		(ritem if recover else &""),
		(RangedConstants.ARROW_RECOVER_ON_HIT if recover else 0.0),
		(RangedConstants.ARROW_RECOVER_ON_MISS if recover else 0.0))


# ── Reload ───────────────────────────────────────────────────────────────────────────────────────

## Reload time = the archetype baseline nudged by the launcher's summed reload_mod (light/short = faster).
func _reload_seconds(bp: WeaponBlueprint, arch: Dictionary) -> float:
	var base: float = float(arch.get("reload", 2.0))
	var rmod: int = int(bp.get_stats().get("reload_mod", 0))
	return maxf(0.1, base + float(rmod) * RangedConstants.RELOAD_PER_MOD)


## Fills the chamber up to capacity from inventory with the picked ammo, consuming the items.
func _chamber_from_inventory(iid: StringName, _bp: WeaponBlueprint, arch: Dictionary) -> void:
	if arch.is_empty():
		return
	var room: int = int(arch.get("capacity", 1)) - RangedStateStore.loaded_count(iid)
	if room <= 0:
		return
	var ammo_id: StringName = _pick_ammo(arch)
	if ammo_id == &"":
		return
	var owned: int = InventoryManager.get_quantity(String(ammo_id))
	var to_load: int = mini(room, owned)
	if to_load <= 0:
		return
	InventoryManager.remove_item(String(ammo_id), to_load)
	RangedStateStore.add_round(iid, ammo_id, to_load)
	push_warning("[RANGED] reloaded %d x %s (cap %d)" % [to_load, str(ammo_id), int(arch.get("capacity", 1))])


## The inventory item id to load: the first owned ammo whose family the launcher accepts, skipping
## rifling-fouling rounds (rusty) on a rifled barrel. &"" when none owned.
func _pick_ammo(arch: Dictionary) -> StringName:
	var accepted: Array = arch.get("accepted_ammo", [])
	var rifled: bool = arch.get("special", []).has(&"rifled")
	for a: AmmoDefinition in AmmoRegistry.for_families(accepted):
		if rifled and a.fouls_rifling:
			continue
		var item_id: StringName = _ammo_item_id(a)
		if InventoryManager.get_quantity(String(item_id)) > 0:
			return item_id
	return &""


func _ammo_item_id(a: AmmoDefinition) -> StringName:
	return a.item_id if a.item_id != &"" else a.id


# ── Equipped-weapon resolution ───────────────────────────────────────────────────────────────────

## The equipped weapon's instance id IF it is a ranged instance, else &"".
func _equipped_instance() -> StringName:
	var id: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED)
	if id == "":
		id = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON)
	if id == "":
		return &""
	var sid: StringName = StringName(id)
	return sid if RangedStateStore.is_instance(sid) else &""


func _equipped_blueprint() -> WeaponBlueprint:
	return WeaponBlueprintRegistry.get_blueprint(_equipped_instance())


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
		_hand = _model.find_child("RightHand", true, false) as Node3D
