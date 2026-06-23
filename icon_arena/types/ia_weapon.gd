## IAWeapon — a single Icon Arena firearm definition + its live ammo state.
##
## Bootstrap weapon model for the third-person shooter: a clip (the loaded rounds) backed by a reserve
## pool, a fire rate, a per-shot damage / range, and an optional zoom (aim-down-sights) FOV. Both the
## authored stats AND the runtime clip count live on the same Resource so a pawn can hold a couple of
## these directly; a deeper game would split the live state out, but the bootstrap keeps it together so
## a weapon instance is fully self-describing.
##
## Reloading deliberately DISCARDS whatever is left in the clip (an arcade reload, not round-conserving)
## and tops the clip back up from the reserve — see reload().
class_name IAWeapon
extends Resource

@export_group("Identity")
## Stable id for the weapon (save / library key). StringName for fast comparison.
@export var weapon_id: StringName = &""
@export var display_name: String = "Weapon"

@export_group("Ammo")
## Rounds a full clip holds.
@export var clip_size: int = 12
## Spare rounds held outside the clip (drawn on reload).
@export var reserve: int = 48

@export_group("Ballistics")
## Shots per second (gates fire()).
@export var fire_rate: float = 4.0
## Damage dealt per placeholder hitscan shot.
@export var damage: int = 10
## Maximum hitscan range in world units.
@export var range: float = 60.0

@export_group("Handling")
## Aim-down-sights field of view in degrees. 0 = this weapon cannot zoom (e.g. the pistol).
@export var zoom_fov: float = 0.0
## When true two of this weapon may be equipped at once (dual-wield); zoom is suppressed while dual-wielding.
@export var dual_wieldable: bool = false

## Live rounds currently in the clip. Initialised to clip_size the first time the weapon is readied.
var current_clip: int = -1


## Make a deep, independent copy of this weapon (its own live clip state) so two pawns — or two
## dual-wielded copies — never share an ammo counter. Resets the live clip to a full magazine.
func make_instance() -> IAWeapon:
	var w: IAWeapon = duplicate(true) as IAWeapon
	w.current_clip = w.clip_size
	return w


## Ensure the live clip is initialised (a freshly loaded library weapon starts at -1 = "not readied").
func ensure_loaded() -> void:
	if current_clip < 0:
		current_clip = clip_size


## True while there is at least one round in the clip to fire.
func can_fire() -> bool:
	ensure_loaded()
	return current_clip > 0


## Consume one round for a shot. Returns true if a round was actually spent.
func consume_round() -> bool:
	ensure_loaded()
	if current_clip <= 0:
		return false
	current_clip -= 1
	return true


## True when this weapon supports aim-down-sights zoom (a non-zero zoom FOV).
func can_zoom() -> bool:
	return zoom_fov > 0.0


## Reload: DISCARD whatever is left in the clip, then refill from the reserve up to a full clip
## (min(clip_size, reserve)), decrementing the reserve by what was loaded. The discarded rounds are
## gone — an arcade reload. A no-op (returns false) when the reserve is empty or the clip is already
## full from a fresh, untouched magazine.
func reload() -> bool:
	ensure_loaded()
	if reserve <= 0:
		return false
	# Discard the partial clip — the remaining rounds are thrown away — then top up from the reserve.
	current_clip = 0
	var load_amount: int = mini(clip_size, reserve)
	if load_amount <= 0:
		return false
	current_clip = load_amount
	reserve -= load_amount
	return true


## A compact "clip / reserve" ammo readout string for the HUD.
func ammo_text() -> String:
	ensure_loaded()
	return "%d / %d" % [current_clip, reserve]
