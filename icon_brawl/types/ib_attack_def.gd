## IBAttackDef — frame data + hit properties for one Icon Brawl attack (weak / strong / special).
##
## This is the "move table" entry that turns the old instant-on-press hit into a real fighting-game move:
## a wind-up (STARTUP), a live-hitbox window (ACTIVE), and a punishable cool-down (RECOVERY). The fighter
## reads these to drive its attack state machine; the central IBCombatResolver reads the live hitbox only
## during the ACTIVE window. Pure data (no scene tree): authored in code by IBMoveLibrary (the bootstrap
## default) and trivially promotable to .tres later for modding, exactly like IBStageDef.
##
## The numbers are seconds (delta-time, not fixed frames). `damage_mult` / hitbox geometry mirror the old
## per-kind constants so the feel is preserved, while the frame windows are the new commitment layer.
class_name IBAttackDef
extends Resource

@export_group("Identity")
## Stable id (for editor / future .tres authoring).
@export var id: StringName = &""
## Which attack kind this defines. Matches IBFighter.AttackKind: 0 = WEAK, 1 = STRONG, 2 = SPECIAL.
@export var kind: int = 0

@export_group("Frame Windows (seconds)")
## Wind-up before the hitbox goes live. The fighter is committed (rooted, no shield) and — once Phase B
## lands — counter-hittable here. Short = a fast poke, long = a telegraphed heavy.
@export var startup: float = 0.05
## How long the hitbox is live. A hit only registers while an opponent overlaps it during this window
## (one connect per swing), so spacing and whiffs become real instead of a single instantaneous test.
@export var active: float = 0.06
## Cool-down after the active window — the punishable whiff / recovery lag. This is the gap an opponent
## blocks or whiff-punishes, the core fix for "spam goes unpunished".
@export var recovery: float = 0.12

@export_group("Hit Properties")
## Strength multiplier off the fighter's base attack stat (the card's attack).
@export var damage_mult: float = 1.0
## Extra scalar on the launch impulse (1.0 = the damage model's zone-scaled default). Lets a heavy launch
## harder than its raw damage would imply without touching the shared zone math.
@export var knockback_scale: float = 1.0
## Attack priority for clash resolution: a higher-priority hitbox beats a lower one when two overlap the
## same frame; equal priorities clash. Defined here in Phase A; consumed by the resolver in Phase B.
@export var priority: int = 1

@export_group("Charge (smash attacks)")
## When true this move is a chargeable "smash": holding its button winds it up before the swing.
@export var chargeable: bool = false
## Extra strength multiplier at FULL charge (0 = no benefit). Actual = 1 + charge[0..1] × charge_bonus.
@export var charge_bonus: float = 0.0

@export_group("Hitbox Geometry")
## Reach of the hitbox from the fighter's torso for a SIDE attack (up / down use a fixed vertical offset).
@export var reach: float = 1.3
## Radius of the hitbox sphere.
@export var radius: float = 1.0


## Total committed time of the move (startup + active + recovery) — the animator lock + the window during
## which the fighter cannot act.
func total_time() -> float:
	return startup + active + recovery

## Optional Brawl archetype fields; legacy providers retain strike defaults.
@export var delivery: StringName = &"strike"
@export var dash_speed: float = 0.0
@export var recovery_boost: float = 17.0
@export var hit_count: int = 1
@export var presentation: Dictionary = {}
## Trusted data from the built-in identity catalog. Custom presets retain the generic FSM.
var kit: Dictionary = {}
