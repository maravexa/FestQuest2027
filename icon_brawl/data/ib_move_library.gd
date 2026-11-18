## IBMoveLibrary — the Icon Brawl move table (frame data per attack kind).
##
## Mirrors IBStageLibrary's "code default" pattern: a static, assetless catalogue so the bootstrap runs
## with no authored .tres. It hands every fighter the same three IBAttackDefs (weak / strong / special),
## keyed by IBFighter.AttackKind. The defs are read-only at runtime, so a single shared instance per kind
## is safe to hand to every fighter (no per-fighter copy needed).
##
## The three kinds form the offence triangle the rework is built around:
##   WEAK    — a fast, low-commitment poke (short startup + short recovery). Safe-ish on whiff but weak.
##   STRONG  — a telegraphed heavy (long startup, long recovery). Big reward, hard punish if it whiffs.
##   SPECIAL — an elemental mid (the card special's element is applied by the fighter at hit time).
##
## Static-only (no autoload): callers use IBMoveLibrary.get_move(kind) / moves(). Promotable to a
## "code default + saved .tres" scan later (like IBStageLibrary) if per-card move tuning is wanted.
class_name IBMoveLibrary
extends RefCounted

## AttackKind ints (mirror IBFighter.AttackKind — kept local so this needn't import the fighter).
const KIND_WEAK: int = 0
const KIND_STRONG: int = 1
const KIND_SPECIAL: int = 2

## Session cache of the resolved move table, built lazily on first access.
static var _cache: Dictionary = {}
static var _built: bool = false
static var _dash_attack: IBAttackDef
static var _card_moves: Dictionary = {}
static var _move_owners: Dictionary = {}


## Every move keyed by kind (KIND_WEAK / KIND_STRONG / KIND_SPECIAL → IBAttackDef).
static func moves() -> Dictionary:
	if not _built:
		_build()
	return _cache


## The move for `kind`, or the weak poke as a safe fallback for an unknown kind (never null).
static func get_move(kind: int, card_id: StringName = &"") -> IBAttackDef:
	var table: Dictionary = moves()
	var custom: Dictionary = _card_moves.get(card_id, {})
	return custom.get(kind, table.get(kind, table[KIND_WEAK]))

static func get_dash_attack() -> IBAttackDef:
	if _dash_attack == null:
		_dash_attack = _make(&"ib_dash_attack", KIND_WEAK, 0.12, 0.10, 0.27, 0.90, 0.86, 1, 1.55, 0.92)
		_dash_attack.dash_speed = 8.5
	return _dash_attack


static func has_card_move(card_id: StringName, kind: int) -> bool:
	return _card_moves.get(card_id, {}).has(kind)


## Trusted provider seam: a validated, detached move replaces one card slot for future fighters.
static func register_card_move(card_id: StringName, move: IBAttackDef, mod_id: StringName = &"") -> bool:
	if card_id == &"" or not validation_errors(move).is_empty(): return false
	if not _card_moves.has(card_id): _card_moves[card_id] = {}
	_card_moves[card_id][move.kind] = move.duplicate(true)
	_move_owners[str(card_id) + ":" + str(move.kind)] = mod_id
	return true

static func unregister_card_moves(card_id: StringName) -> void:
	_card_moves.erase(card_id)
	for kind: int in 3: _move_owners.erase(str(card_id) + ":" + str(kind))

static func validation_errors(move: IBAttackDef) -> Array[String]:
	var errors: Array[String] = []
	if move == null: return ["Missing move"]
	if move.id == &"": errors.append("Move id is required")
	if move.kind < KIND_WEAK or move.kind > KIND_SPECIAL: errors.append("Unknown attack kind")
	for field: String in ["startup", "active", "recovery", "damage_mult", "knockback_scale", "charge_bonus", "reach", "radius"]:
		var value: float = move.get(field)
		if not is_finite(value) or value < 0.0 or value > 10.0: errors.append("Invalid " + field)
	if move.active <= 0.0 or move.radius <= 0.0: errors.append("Active duration and radius must be positive")
	if move.priority < 0 or move.priority > 10: errors.append("Invalid priority")
	if move.delivery not in [&"strike", &"projectile", &"spin"]: errors.append("Unknown delivery")
	if move.hit_count < 1 or move.hit_count > 4: errors.append("Invalid pulse count")
	if not is_finite(move.dash_speed) or move.dash_speed < 0 or move.dash_speed > 12: errors.append("Invalid dash speed")
	if not is_finite(move.recovery_boost) or move.recovery_boost < 0 or move.recovery_boost > 24: errors.append("Invalid recovery boost")
	return errors


## Build the code-default move table once. The frame windows are tuned for ~60 fps feel; the damage
## multipliers + hitbox geometry reproduce the old per-kind constants so the strikes land as before, now
## fronted by startup and tailed by a punishable recovery.
static func _build() -> void:
	_built = true
	# The strong hook is a chargeable smash (hold K to wind up for up to +100% strength).
	_cache = {
		KIND_WEAK: _make(&"ib_weak_jab", KIND_WEAK, 0.05, 0.06, 0.12, 0.6, 1.0, 1, 1.3, 1.0),
		KIND_STRONG: _make(&"ib_strong_hook", KIND_STRONG, 0.12, 0.14, 0.45, 2.0, 1.0, 3, 1.4, 1.05, true, 1.0),
		KIND_SPECIAL: _make(&"ib_special_cast", KIND_SPECIAL, 0.14, 0.10, 0.30, 1.8, 1.0, 2, 1.3, 1.1),
	}


## Construct one IBAttackDef (kept terse — the field meanings live on IBAttackDef).
static func _make(id: StringName, kind: int, startup: float, active: float, recovery: float, \
		damage_mult: float, knockback_scale: float, priority: int, reach: float, radius: float, \
		chargeable: bool = false, charge_bonus: float = 0.0) -> IBAttackDef:
	var m := IBAttackDef.new()
	m.id = id
	m.kind = kind
	m.startup = startup
	m.active = active
	m.recovery = recovery
	m.damage_mult = damage_mult
	m.knockback_scale = knockback_scale
	m.priority = priority
	m.reach = reach
	m.radius = radius
	m.chargeable = chargeable
	m.charge_bonus = charge_bonus
	return m


static func unregister_mod(mod_id: StringName) -> void:
	for card_id: Variant in _card_moves.keys():
		for kind: Variant in _card_moves[card_id].keys():
			var key: String = str(card_id) + ":" + str(kind)
			if _move_owners.get(key, &"") == mod_id:
				_card_moves[card_id].erase(kind)
				_move_owners.erase(key)
		if _card_moves[card_id].is_empty(): _card_moves.erase(card_id)


static func has_custom_moves() -> bool:
	return not _card_moves.is_empty()
