## IAWeaponLibrary — the code-default Icon Arena weapons (pistol / rifle / sniper) + a mod hook.
##
## Bootstrap source of truth for the shooter's guns: built in code (self-contained, hand-verifiable
## without the editor), mirroring how IAMapLibrary and the other layers ship code defaults. Each getter
## returns a FRESH IAWeapon instance (its own live clip state) so callers never share an ammo counter.
##
## The three guns span the zoom design: the pistol cannot zoom (zoom_fov 0) and is dual-wieldable; the
## rifle has a moderate aim-down-sights FOV; the sniper has a tight, high-magnification FOV.
class_name IAWeaponLibrary
extends RefCounted

const PISTOL_ID: StringName = &"ia_w_pistol"
const RIFLE_ID: StringName = &"ia_w_rifle"
const SNIPER_ID: StringName = &"ia_w_sniper"

## Mod-contributed weapons, keyed by weapon_id (registered via register_mod_weapon). Bootstrap stub.
static var _mod_weapons: Dictionary = {}


## Every built-in weapon id, in display order (the menu / loadout pickers iterate this).
static func weapon_ids() -> Array[StringName]:
	return [PISTOL_ID, RIFLE_ID, SNIPER_ID]


## A fresh instance of the weapon with this id (a full-clip copy), or null for an unknown id. Built-in
## ids resolve to the code defaults below; otherwise a registered mod weapon (if any) is cloned.
static func make(weapon_id: StringName) -> IAWeapon:
	match weapon_id:
		PISTOL_ID:
			return _pistol()
		RIFLE_ID:
			return _rifle()
		SNIPER_ID:
			return _sniper()
		_:
			if _mod_weapons.has(weapon_id):
				return (_mod_weapons[weapon_id] as IAWeapon).make_instance()
	return null


## The default loadout for a fresh pawn: active = rifle, holstered = pistol. Returns two fresh
## instances (the pawn parents the second to its back attachment).
static func default_loadout() -> Array[IAWeapon]:
	return [_rifle(), _pistol()]


# ---------------------------------------------------------------------------
# Code-default weapons
# ---------------------------------------------------------------------------

## Sidearm: fast, low damage, no zoom, dual-wieldable.
static func _pistol() -> IAWeapon:
	var w := IAWeapon.new()
	w.weapon_id = PISTOL_ID
	w.display_name = "Sidearm"
	w.clip_size = 12
	w.reserve = 60
	w.fire_rate = 6.0
	w.damage = 8
	w.range = 40.0
	w.zoom_fov = 0.0
	w.dual_wieldable = true
	return w.make_instance()


## Workhorse: balanced rate / damage / range with a moderate aim-down-sights zoom.
static func _rifle() -> IAWeapon:
	var w := IAWeapon.new()
	w.weapon_id = RIFLE_ID
	w.display_name = "Service Rifle"
	w.clip_size = 30
	w.reserve = 120
	w.fire_rate = 9.0
	w.damage = 12
	w.range = 80.0
	w.zoom_fov = 55.0
	w.dual_wieldable = false
	return w.make_instance()


## Marksman: slow, high damage, long range, tight high-magnification zoom.
static func _sniper() -> IAWeapon:
	var w := IAWeapon.new()
	w.weapon_id = SNIPER_ID
	w.display_name = "Marksman Rifle"
	w.clip_size = 5
	w.reserve = 25
	w.fire_rate = 1.2
	w.damage = 55
	w.range = 200.0
	w.zoom_fov = 25.0
	w.dual_wieldable = false
	return w.make_instance()


# ---------------------------------------------------------------------------
# Mod hook (bootstrap stub)
# ---------------------------------------------------------------------------

## Registers (or replaces) a mod-contributed weapon template. A fresh instance is handed out by make()
## for its id. Bootstrap stub — the full mod pipeline (ModLoader-driven) lands later.
static func register_mod_weapon(weapon: IAWeapon) -> void:
	if weapon == null or weapon.weapon_id == &"":
		return
	_mod_weapons[weapon.weapon_id] = weapon
