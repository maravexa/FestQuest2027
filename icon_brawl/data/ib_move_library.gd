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


## Every move keyed by kind (KIND_WEAK / KIND_STRONG / KIND_SPECIAL → IBAttackDef).
static func moves() -> Dictionary:
	if not _built:
		_build()
	return _cache


## The move for `kind`, or the weak poke as a safe fallback for an unknown kind (never null).
static func get_move(kind: int) -> IBAttackDef:
	var table: Dictionary = moves()
	return table.get(kind, table[KIND_WEAK])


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
