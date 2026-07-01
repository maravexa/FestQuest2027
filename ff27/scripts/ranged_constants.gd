## RangedConstants — every tunable number for the Phase 2 ranged-combat system in ONE discoverable place
## (ranged spec §9 seeds): reload times, launcher power multipliers, misfire, arrow recovery, splash, burn,
## plus the per-family ARCHETYPES table (load capacity, accepted ammo families, base reload/power, misfire,
## special behaviour flags). These are STARTING values — tuning handles, not laws. Consumed by
## OverworldRanged / the ranged projectile (Phase 2 P2-D/E). Mirrors the melee tuning block in
## overworld_melee.gd and the matrix block in target_dummy.gd.
class_name RangedConstants

## Master gate for the Phase 2 ranged system (instance state, firing, special behaviours). OFF → ranged
## weapons stack like normal gear and behave as inert melee clubs (the §2/§6 fallback), world otherwise
## unchanged. Inert until ranged content (components/ammo) exists regardless. Mirrors the per-file combat
## gates (WEAPON_MATRIX, WEAPON_DAMAGE_PACKET, …).
const RANGED_ENABLED: bool = true

# ── Reload (seconds, baseline before the component reload_mod nudge) ─────────────────────────────────
# Firearm reloads are DOUBLED from the first tuning pass (the powder-and-ball ritual is meant to be a real
# window of vulnerability); the bow draw is unchanged.
const RELOAD_BOW_DRAW: float = 0.6
const RELOAD_PISTOL: float = 4.0            # was 2.0
const RELOAD_DOUBLE_BARREL: float = 7.2     # was 3.6
const RELOAD_MUSKET: float = 6.0            # was 3.0
const RELOAD_SPY_MUSKET: float = 6.4        # was 3.2
## The blunderbuss loads ONE shell per reload (single_load), so this is the time to ram home a single
## pellet — press R up to BLUNDERBUSS_MAX_LOAD times to fill the barrel (1 second each).
const RELOAD_BLUNDERBUSS: float = 1.0
const RELOAD_HAND_CANNON: float = 12.0      # was 6.0
## Time to swap a fresh rum bottle into the flamespitter (the bottle's rum UNITS then dictate the burn
## time — RUM_SECONDS_PER_UNIT each; a full 5-unit bottle sprays for 5s). Not "per unit".
const RELOAD_FLAMESPITTER: float = 2.5

# ── Launcher raw-power multipliers (× ammo base_magnitude) ───────────────────────────────────────────
const POWER_BOW: float = 1.0
const POWER_PISTOL: float = 1.6
const POWER_MUSKET: float = 2.2
const POWER_SPY_MUSKET: float = 2.4
const POWER_BLUNDERBUSS: float = 2.0        # split across pellets
const POWER_HAND_CANNON: float = 4.0
const POWER_FLAMESPITTER: float = 1.0       # DoT-based (see burn)

# ── Misfire (firearms only; weather/powder modifiable later — hook the constant, don't build weather) ─
const MISFIRE_FIREARM: float = 0.08
const MISFIRE_BOW: float = 0.0

# ── Arrow recovery (bows only — no consumable bleed) ────────────────────────────────────────────────
const ARROW_RECOVER_ON_HIT: float = 0.5
const ARROW_RECOVER_ON_MISS: float = 0.7

# ── Blunderbuss (overload / windage knob) ───────────────────────────────────────────────────────────
## Max shells the barrel holds. Loaded ONE at a time (single_load) — press R up to this many times.
const BLUNDERBUSS_MAX_LOAD: int = 8
## The FULL-load spread (all BLUNDERBUSS_MAX_LOAD shells). The cone scales DOWN with the number of shells
## actually loaded (fewer pellets → tighter spray): spread = BLUNDERBUSS_SPREAD_DEG × pellets / max_load,
## floored at BLUNDERBUSS_SPREAD_MIN_DEG so a single pellet still has a hint of windage.
const BLUNDERBUSS_SPREAD_DEG: float = 35.0  # wide cone at a full 8-shell load
const BLUNDERBUSS_SPREAD_MIN_DEG: float = 3.0
const BLUNDERBUSS_RANGE: float = 8.0        # short
## Junk-loaded improvised pellet: low fixed magnitude + a blunt-heavy profile (windage scrap).
const JUNK_PELLET_MAGNITUDE: int = 6
const JUNK_PELLET_PROFILE: Dictionary = {"slash": 10, "pierce": 30, "chop": 10, "blunt": 50}

# ── Splash (cannonball / exploding arrow) ───────────────────────────────────────────────────────────
const CANNONBALL_SPLASH_RADIUS: float = 3.0
const SPLASH_EDGE_FALLOFF: float = 0.3      # damage scale at the blast rim
const EXPLODING_ARROW_SPLASH_RADIUS: float = 1.5

# ── Burn rider (flamespitter + fire ammo). Interval/duration/cap live on the defender (TargetDummy.BURN_*).
const BURN_PER_TICK_DEFAULT: float = 3.0
const FLAMESPITTER_CONE_RANGE: float = 6.0
const FLAMESPITTER_CONE_DEG: float = 40.0
const FLAMESPITTER_TICK_INTERVAL: float = 0.25   # cone re-applies burn this often while held

# ── Rum bottles (flamespitter fuel) ─────────────────────────────────────────────────────────────────
## A full rum bottle holds this many UNITS of rum; the flamespitter burns one unit per RUM_SECONDS_PER_UNIT
## of spray, so a full bottle = RUM_UNITS_FULL seconds of flame before it needs a fresh bottle.
const RUM_UNITS_FULL: int = 5
const RUM_SECONDS_PER_UNIT: float = 1.0
## Rum-bottle inventory item ids by fill level (index = units of rum, 0 = empty). The canonical `rum_bottle`
## id is the FULL 5-unit bottle (what the gunsmith sells); partial + empty bottles turn up in loot. All are
## Category.AMMO in ItemDatabase; the flamespitter fuel path reads a bottle's units via rum_units().
const RUM_BOTTLE_ITEMS: Array[StringName] = [
	&"rum_bottle_empty", &"rum_bottle_1", &"rum_bottle_2", &"rum_bottle_3", &"rum_bottle_4", &"rum_bottle",
]

# ── Widowmaker hand-cannon fuse (special = "fuse") ───────────────────────────────────────────────────
## Left-click ARMS the fuse; it counts down this many seconds (a red, reversed progress donut on the
## crosshair) and only then does the cannon fire. Arming is free — the round is spent when it goes off.
const WIDOWMAKER_FUSE_TIME: float = 2.0

# ── Stat → effect conversion (component range_bonus / reload_mod consumed via get_stats) ─────────────
const RANGE_PER_STAT: float = 0.5           # metres of effective range per range_bonus point
const RELOAD_PER_MOD: float = 0.05          # seconds of reload added per reload_mod point
const ACCURACY_PER_STAT: float = 0.01       # aim-cone tightening per accuracy point (consumed in P2-D)

# ── Bullet drop (firearms fire a gravity-affected arc, not a straight line) ──────────────────────────
## Downward acceleration (m/s²) applied to a firearm's round in flight, so the shot arcs and drops over
## distance (aim through the crosshair lands true up close and low far away). Gentler than real gravity
## (9.8) so the drop reads without making mid-range shots unusable; tune here. Bows/spells stay straight
## (gravity 0) unless a launcher opts in. HALVED (was 9.0) so firearm rounds fly flatter with far less drop.
const PROJECTILE_GRAVITY: float = 4.5
## Firearm rounds fly at this multiple of the base projectile speed (doubled — a bullet is much faster than
## an arrow/bolt). Bows/other launchers keep ×1.0. Applied in OverworldRanged._spawn_shot.
const FIREARM_SPEED_MULT: float = 2.0

# ── Empty-gun melee club fallback (§2/§6) ───────────────────────────────────────────────────────────
const EMPTY_CLUB_DAMAGE: int = 4            # low blunt pistol-whip / musket-as-club
const EMPTY_CLUB_PROFILE: Dictionary = {"slash": 0, "pierce": 0, "chop": 0, "blunt": 100}


# ── Per-family ARCHETYPES — capacity, accepted ammo families, base reload/power, misfire, range, specials ─
## Each ranged WEAPON_TEMPLATES family (BlacksmithDatabase) maps to one archetype. `special` flags drive
## the §6 must-behaviours: volley, partial_fire, junk_load, scatter, splash, rifled, cone, no_projectile,
## recover_arrows, no_misfire. `accuracy_penalty` (optional) reduces aim (double-barrel).
const ARCHETYPES: Dictionary = {
	&"pistol": {
		"capacity": 1, "reload": RELOAD_PISTOL, "power": POWER_PISTOL, "misfire": MISFIRE_FIREARM,
		"accepted_ammo": [&"ball"], "range": 18.0, "special": [],
	},
	&"double_barrel": {
		"capacity": 2, "reload": RELOAD_DOUBLE_BARREL, "power": POWER_PISTOL, "misfire": MISFIRE_FIREARM,
		"accepted_ammo": [&"ball"], "range": 16.0, "accuracy_penalty": 0.15, "special": [&"volley"],
	},
	&"musket": {
		"capacity": 1, "reload": RELOAD_MUSKET, "power": POWER_MUSKET, "misfire": MISFIRE_FIREARM,
		"accepted_ammo": [&"ball"], "range": 30.0, "special": [],
	},
	&"blunderbuss": {
		"capacity": BLUNDERBUSS_MAX_LOAD, "reload": RELOAD_BLUNDERBUSS, "power": POWER_BLUNDERBUSS,
		"misfire": MISFIRE_FIREARM, "accepted_ammo": [&"ball", &"junk"], "range": BLUNDERBUSS_RANGE,
		"special": [&"partial_fire", &"junk_load", &"scatter", &"single_load"],
	},
	&"hand_cannon": {
		"capacity": 1, "reload": RELOAD_HAND_CANNON, "power": POWER_HAND_CANNON, "misfire": MISFIRE_FIREARM,
		"accepted_ammo": [&"cannonball"], "range": 22.0, "special": [&"splash", &"fuse"],
	},
	&"spy_musket": {
		"capacity": 1, "reload": RELOAD_SPY_MUSKET, "power": POWER_SPY_MUSKET, "misfire": MISFIRE_FIREARM,
		"accepted_ammo": [&"ball"], "range": 60.0, "special": [&"rifled"],   # rifled rejects fouls_rifling ammo
	},
	&"flamespitter": {
		# Capacity is measured in rum UNITS (not bottles) — a fresh bottle loads up to RUM_UNITS_FULL units,
		# each worth RUM_SECONDS_PER_UNIT of spray. fuel_bottle routes reload/chamber through the rum path.
		"capacity": RUM_UNITS_FULL, "reload": RELOAD_FLAMESPITTER, "power": POWER_FLAMESPITTER,
		"misfire": MISFIRE_FIREARM, "accepted_ammo": [&"rum"], "range": FLAMESPITTER_CONE_RANGE,
		"special": [&"cone", &"no_projectile", &"fuel_bottle"],
	},
	&"bow": {
		"capacity": 1, "reload": RELOAD_BOW_DRAW, "power": POWER_BOW, "misfire": MISFIRE_BOW,
		"accepted_ammo": [&"arrow"], "range": 35.0, "special": [&"recover_arrows", &"no_misfire"],
	},
}


## The archetype config for a ranged family, or {} when the family is not ranged.
static func archetype(family: StringName) -> Dictionary:
	return ARCHETYPES.get(family, {})


## True when `family` is a ranged weapon family (has an archetype) — the gate OverworldRanged keys off.
static func is_ranged_family(family: StringName) -> bool:
	return ARCHETYPES.has(family)


## True when `family` carries the given special-behaviour flag (volley / scatter / splash / …).
static func has_special(family: StringName, flag: StringName) -> bool:
	return archetype(family).get("special", []).has(flag)


## Units of rum in a bottle inventory item id (its index in RUM_BOTTLE_ITEMS), or 0 when it isn't a rum
## bottle / is empty. The canonical `rum_bottle` id is the full RUM_UNITS_FULL bottle.
static func rum_units(item_id: StringName) -> int:
	var idx: int = RUM_BOTTLE_ITEMS.find(item_id)
	return idx if idx > 0 else 0


## The rum-bottle inventory item id for a given fill (clamped 0..RUM_UNITS_FULL). Used by loot generation
## to drop bottles at a random fill (0 = empty).
static func rum_item_for_units(units: int) -> StringName:
	return RUM_BOTTLE_ITEMS[clampi(units, 0, RUM_UNITS_FULL)]
