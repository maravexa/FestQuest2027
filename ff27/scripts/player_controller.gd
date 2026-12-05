## Player controller for the FF27 3D overworld.
## Third-person CharacterBody3D with camera-relative WASD movement,
## smooth character rotation, and hybrid camera (free orbit + auto-center).
## Architecture: CharacterBody3D never rotates — only PlayerModel rotates.
## CameraGimbal is a sibling of PlayerModel under the CharacterBody3D.
extends CharacterBody3D

# Movement. MOVE_SPEED was reduced 33% (7.0 → 4.69) to slow the whole overworld; run (× sprint) and the
# mounted speeds below all derive from it, so they slow by the same third. The animator scales the walk/run
# gait from the live planar speed, so the footwork stays in step automatically.
const MOVE_SPEED: float = 4.69
const SPRINT_MULTIPLIER: float = 5.0      # hold Shift to move at 5× speed
# The meter-scale Overworld has deliberate paces; keep the festival/VR arcade profile intact.
const OverworldFootGait := preload("res://ff27/scripts/overworld_foot_gait.gd")
const ROCHESTER_MAP_ID: StringName = &"fq_rochester"
const RochesterRagdoll := preload("res://ff27/scripts/rochester/rochester_humanoid_ragdoll.gd")
const ROCHESTER_FOOT_CONTACT_LAYER := 1 << 13
const OVERWORLD_SPRINT_FOV_THRESHOLD_MPS := 4.5

# Mounted (horse) movement: a horse moves at 2× the player's normal move speed, and 6× while
# sprinting (a fast gallop). The rider's model is lifted to sit on the horse's back, and the horse is
# seated on the ground under the rider each physics frame.
const MOUNT_WALK_MULT: float = 2.0
const MOUNT_SPRINT_MULT: float = 6.0
const MOUNT_MODEL_LIFT: float = 1.2       # how far the rider model rises onto the horse's back
const PLAYER_FOOT_OFFSET: float = 0.9     # capsule half-height: body centre → ground (feet)
## Jump feel: a snappy, low hop rather than a floaty arc. GRAVITY is the take-off / rise gravity;
## once falling, gravity is multiplied by FALL_GRAVITY_MULT so the descent is quicker and there is no
## "hang" at the apex (the classic platformer asymmetric-gravity trick). With these values the apex
## (v²/2·GRAVITY ≈ 1.44m) still clears most of the character's height, but the whole arc lasts ~0.7s
## instead of ~1.2s.
const GRAVITY: float = 18.0
const FALL_GRAVITY_MULT: float = 1.6
const JUMP_VELOCITY: float = 7.2

# Vital costs — sprinting and jumping spend stamina; casting spends magic. When a pool runs dry
# the action is gated: you drop from a sprint back to a walk, and a jump / cast simply won't fire
# (PlayerVitals.spend_* spends nothing and returns false when the pool is short).
const SPRINT_STAMINA_DRAIN: float = 22.0       # stamina/sec while sprinting on foot
const MOUNT_SPRINT_STAMINA_DRAIN: float = 20.0 # stamina/sec while the horse gallops (rider's pool)
const JUMP_STAMINA_COST: int = 15              # stamina per jump
## Eased per-second rate the shared upper-body stance overlay (shield block / spell charge) blends its
## influence in and out — see _update_stance / UpperBodyStance.
const STANCE_BLEND_SPEED: float = 8.0

# Overworld spells — a small utility-magic kit cast from the spells equipped into the hands (LEFT mouse
# = right-hand spell, RIGHT mouse = left-hand spell). Each spell's per-cast magic cost / duration /
# colour live in SpellData. The self-contained Magelight orb subsystem lives in PlayerMagicKit.

# Boating — a water-borne mount (see Boat). The boat owns the body in its own movement mode (like
# swim / fly): camera-relative sailing across the water surface at BOAT_SPEED (BOAT_SPRINT_MULT× while
# sprinting, stamina-gated). It can't beach itself — it needs BOAT_MIN_DEPTH of water under it, so it
# stops a little off the shore and the rider disembarks into the shallows. The rider sits on the
# boat's deck; the body is seated there directly (no separate model lift like the horse).
const BOAT_SPEED: float = 13.0
## Sprint speed multiplier. Kept moderate: a faster hull crosses the (world-space) wave field quicker and
## so meets crests at a higher rate — the "waves speed up when I sprint" feel — which is a traversal
## (Doppler) effect, NOT the wave clock (OceanState.time is pure wall-time). A gentler boost tames it.
const BOAT_SPRINT_MULT: float = 1.55
const BOAT_SPRINT_STAMINA_DRAIN: float = 16.0  # stamina/sec while sprint-sailing (rider's pool)
const BOAT_MIN_DEPTH: float = 1.2              # min water depth the boat needs to float over

# Crouch — half speed + the crouch animation. The model is NOT squashed/dropped (the rig has a real
# crouch clip), so no crouch_node is handed to the motor — see _setup_motor.
const CROUCH_SPEED_MULT: float = 0.5

# Dodge roll — a quick grounded evade in the input/facing direction. While rolling, horizontal
# movement is locked to the roll direction and the animator holds the roll clip. Costs stamina, so it
# can't be spammed when the pool is dry. Bound to the rebindable `dodge_roll` action (default C).
const ROLL_SPEED: float = 9.0             # horizontal speed during the roll (m/s)
const ROLL_DURATION: float = 0.6          # seconds the roll movement + clip lock lasts
const ROLL_STAMINA_COST: int = 18         # stamina per roll

# Character rotation
const ROTATION_SPEED: float = 10.0        # lerp factor for character turning

# Camera
const MOUSE_SENSITIVITY: float = 0.002    # radians per pixel
const CAMERA_DISTANCE: float = 8.0        # meters behind player
## Orbit-pivot height above the player's body centre. The body centre sits PLAYER_FOOT_OFFSET (0.9m)
## above the feet, so this lands roughly at the standing character's eyes — a shoulder-height
## third-person framing rather than looking down from above the head. Combined with the close zoom,
## rotating round to the front at full zoom gives a face close-up.
const CAMERA_HEIGHT: float = 0.7          # meters above player pivot (≈ eye level)
## Over-the-shoulder lateral offset: the camera sits this far to the player's RIGHT of the orbit line,
## so the character is framed off to one side instead of dead-centre.
const CAMERA_SHOULDER_OFFSET: float = 0.6
const CAMERA_PITCH_MIN: float = -60.0     # degrees (looking down limit)
const CAMERA_PITCH_MAX: float = 70.0      # degrees (looking up limit — enough to see sky/sun/moon at zenith)
const AUTO_CENTER_DELAY: float = 2.0              # seconds of steady movement before auto-center engages
const AUTO_CENTER_SPEED: float = 1.5               # lerp factor — intentionally slow
const DIRECTION_STABLE_THRESHOLD: float = 0.1       # radians/sec — heading must be this still
const MOUSE_ACTIVE_COOLDOWN: float = 0.3  # seconds before auto-center resumes
const CAMERA_START_PITCH: float = -25.0   # degrees, initial camera angle
# The zoom / collision / mode-distance tuning (CAMERA_DISTANCE_MIN/MAX, CAMERA_ZOOM_*, CAMERA_PITCH_SMOOTH,
# CAMERA_COLLISION_*, RANGED_AIM_DISTANCE, and the RTS_* / BIRDS_EYE_* view constants) now lives in
# PlayerCameraRig alongside the management logic that consumes it.
# Ranged zoom-aim (hold right mouse with a firearm/bow): the camera pull-in lives in the rig; this is the
# narrowed FOV so the crosshair frames a tighter, steadier aim. Eased in/out with the sprint-FOV lerp.
const CAMERA_FOV_AIM: float = 47.0           # narrowed FOV while zoom-aiming (≈ 0.72 × the resting 65°)
# Eased per-second rate the upper-body AIM pitch (spine bend toward the look direction) blends in/out.
const AIM_PITCH_BLEND_SPEED: float = 8.0
# Sprint FOV kick: the camera FOV eases up by this much while sprinting for a sense of speed.
const CAMERA_FOV_BASE: float = 65.0
const CAMERA_FOV_SPRINT: float = 74.0
const CAMERA_FOV_LERP: float = 6.0
# Landing recovery: a touchdown faster than this (downward, m/s) plays the LAND clip for a brief beat.
const LAND_HARD_VY: float = -7.0
const LAND_RECOVERY: float = 0.15
# Fall damage: a hard landing hurts, scaling with how far the impact speed exceeds a safe threshold — the
# excess speed SQUARED, which (since fall speed ∝ √height) is the classic damage-∝-fall-height curve.
# Landing INTO water takes none (the splash breaks the fall); landing on SAND/beach takes half (a soft
# cushion). Tuned so short hops/jumps are free, ~10 m stings, and ~40 m (a full-grown palm) is lethal.
const FALL_SAFE_VY: float = -14.0            # impacts slower (less negative) than this deal no damage
const FALL_DAMAGE_SCALE: float = 0.09        # dmg = SCALE × (excess downward speed)²
const FALL_SAND_MULT: float = 0.5            # beach / wet-sand landings are halved
# Lock-on (middle mouse): hold the camera + body facing on the nearest damageable so the player strafes
# around it. LOCK_ON_RANGE acquires/keeps a target; the camera eases to keep it framed.
const LOCK_ON_RANGE: float = 18.0
const LOCK_ON_LERP: float = 8.0
const DAMAGEABLE_MASK: int = 1 << 2   # physics layer 3 (matches OverworldMelee / TargetDummy)
## E-to-auto-harvest a FELLED tree: reach to find one and the per-swing cadence. The per-swing hit amount
## is OverworldMelee.wood_chop_amount() (the chop_power-scaled fast-attack value), so [E] matches swinging.
const HARVEST_REACH: float = 3.2
const AUTO_HARVEST_SWING: float = 0.55
# Mantle / vault: jump while pressed against a waist-to-chest-high ledge to climb up onto it. The body
# is lerped along a validated (clear) path, so it briefly bypasses move_and_slide.
const MANTLE_REACH: float = 0.9       # how far ahead a wall must be to mantle
const MANTLE_MIN_HEIGHT: float = 0.6  # ledge rise above the feet must be at least this
# …and at most this (taller = unclimbable). Set to the player's full standing height
# (PLAYER_FOOT_OFFSET 0.9 feet→centre + HEAD_TOP_OFFSET 1.0 centre→head = 1.9), so anything the
# player can see over — up to roughly eye/head level — can be hopped onto with a jump.
const MANTLE_MAX_HEIGHT: float = 1.9
const MANTLE_TIME: float = 0.35       # seconds to climb
const MANTLE_MASK: int = 1 << 0       # world/terrain layer
# Climbing (X near a palm trunk): the body parks on the trunk's curved centreline and moves
# kinematically (no move_and_slide) — W/S ascend/descend (slower than walking), A/D orbit around
# the trunk, X detaches (fall). Climbing past the top seats the player on the palm's crown
# platform; the crown discs are one-way, gated by _gate_crown_platforms (solid only from above).
const CLIMB_REACH: float = 2.2            # how close to a trunk X must find one
const CLIMB_SPEED: float = 2.2            # vertical climb speed, m/s (≈ half the walk speed)
const CLIMB_ORBIT_SPEED: float = 1.6      # orbit around the trunk, rad/s
const CLIMB_BODY_GAP: float = 0.55        # body centre clearance off the trunk surface
const CROWN_GATE_INTERVAL: float = 0.1    # seconds between crown-platform gating passes
const CROWN_GATE_RANGE: float = 10.0      # palms within this range get their discs gated
const CAMERA_KEY_ROTATE_SPEED: float = 2.0  # radians/sec — keyboard orbit (camera_rotate_left/right actions)

# The RTS / isometric and birds-eye full-map view constants (RTS_*, BIRDS_EYE_*) moved to
# PlayerCameraRig with the mode-switching + zoom logic that owns them.

# Physics
const FLOOR_MAX_ANGLE: float = 50.0       # degrees
const FLOOR_SNAP_LENGTH: float = 0.5

# Water — wading & swimming (see _evaluate_water / _process_swim)
## Feet must be at least this far below the surface before water affects movement at all
## (so brushing the very edge of a puddle doesn't slow you).
const WATER_ENTER_DEPTH: float = 0.35
## Total water-column depth (surface − ground) at which the player can no longer stand with
## their head above water and switches to swimming. Roughly the character's standing height.
const SWIM_STAND_DEPTH: float = 1.8
## Horizontal speed multiplier while wading through shallow water (slowed, still grounded).
const WADE_SPEED_MULT: float = 0.5
## Free-swim speed (slower than the MOVE_SPEED walk) and its sprint multiplier.
const SWIM_SPEED: float = 4.0
const SWIM_SPRINT_MULT: float = 1.7
## Upward speed from holding Jump while swimming (surface / climb-out boost).
const SWIM_ASCEND_SPEED: float = 3.5
## Buoyancy spring strength pulling an idle/level swimmer up to rest at the surface.
const SWIM_BUOYANCY: float = 3.0
## How far the body centre rests below the surface when floating idle — tuned so the head
## (≈1.0 above the body centre) sits just above the waterline, i.e. you breathe while afloat
## and only start drowning once you actively dive under.
const SWIM_FLOAT_DEPTH: float = 0.9
## Height of the top of the head above the body centre — the point that must clear the
## surface to be breathing.
const HEAD_TOP_OFFSET: float = 1.0
## Stamina drained per second while the head is underwater; once stamina is empty the same
## rate chips away at health (drowning).
const SWIM_DRAIN_PER_SEC: float = 12.0

## The camera view mode enum + management state now live in PlayerCameraRig (constructed in _ready);
## the controller reads the current mode through the rig (_camera_rig.is_orbit() / .is_birds_eye()).

## High-level movement state, classified each query from the mode flags below. Exposed (movement_state)
## so the HUD / debug / external systems can ask what the player is doing without reaching into private
## flags. NOTE: a full explicit state-machine REWRITE of _physics_process was intentionally deferred —
## the existing chain drives many working modes (swim/boat/horse/fly/build/stance/lock-on/mantle) that
## can't be regression-tested without the engine; this classifier is the safe consolidation for now.
enum MovementState { GROUNDED, AIRBORNE, SWIMMING, FLYING, BOATING, MOUNTED, ROLLING, MANTLING, CLIMBING, LOCKED_ON, STANCE, BUILD }

var _input_enabled: bool = true
var _rochester_knockdown := false
var _foot_gait := OverworldFootGait.new()
var _foot_sprinting := false
## Coconut-to-the-head stun: while > 0 the player is frozen (input + movement) and plays the hit-react.
var _stun_timer: float = 0.0
## E-to-auto-harvest a felled tree: the target being chopped + the per-swing cadence timer.
var _auto_harvest_target: Node3D = null
var _auto_harvest_timer: float = 0.0
## True from the moment health hits 0 until revive(): input is frozen and the death clip is held.
var _dead: bool = false
var _build_mode: bool = false             # true while the overworld build editor is engaged
var _nearby_horse: Node3D = null          # a mountable horse the player is standing next to
var _mounted_horse: Node3D = null         # the horse currently being ridden (null = on foot)
var _nearby_boat: Node3D = null           # a rideable boat the player is standing next to
var _mounted_boat: Node3D = null          # the boat currently being ridden (null = not boating)
var _boat_stamina_accum: float = 0.0      # fractional sprint-stamina carry while sailing
var _fly_mode: bool = false               # build-mode free-flight: gravity off, full 3D movement
var _in_water: bool = false               # feet are submerged (wading or swimming)
var _swimming: bool = false               # water too deep to stand — buoyant swim movement
var _was_swimming: bool = false           # tracks the swim→land transition to restore physics
var _water_surface_y: float = 0.0         # world Y of the water surface under the player
var _breath_accum: float = 0.0            # fractional underwater drain carried between frames
var _underwater: bool = false             # head is below the water surface (drives the screen tint)
var _underwater_depth: float = 0.0        # how far the head sits below the surface (0 = not under)

## Emitted when the head crosses the water surface — true (with the current submersion depth) on
## diving under, false on surfacing. A screen-tint consumer (OverworldHUD) reads underwater_depth()
## each frame for the fade intensity; this signal is the bounded enter/exit event.
signal underwater_changed(submerged: bool, depth: float)
# Shared locomotion core: the CharacterMotor owns walk / sprint / crouch / jump / dodge-roll / gravity
# and drives the animator — the SAME component the Icon Arena shooter pawn uses. The overworld feeds it
# a camera-relative move direction each frame and layers water / horse / fly / camera on top.
var _motor: CharacterMotor = null
# Animation rig — drives the GLB body's baked clips (idle/walk/run/roll/…) from movement state. Null
# for the procedural placeholder body (which renders unanimated). _ik is the optional IK rig (head
# look-at + foot placement), off by default.
var _animator: HumanoidAnimator = null
var _overworld_profile_animator: HumanoidAnimator = null
var _ik: HumanoidIK = null
# Shared upper-body stance overlay: holds the shield / spell pose on torso + arms while the legs keep
# locomoting (half speed) + foot IK plants them. Driven each frame in _update_stance; used by BOTH the
# shield block and the spell charge — "the same thing". Rebuilt with the model.
var _stance: UpperBodyStance = null
var _stance_clip: StringName = &""            # logical clip the stance currently holds (&"" = none)
var _stance_forced_foot_ik: bool = false      # true while the stance turned foot IK on (to restore after)
# Overworld melee combat: the attack FSM (punch when unarmed, sword swing when armed), driven each
# physics frame and fed left-mouse press/release for the fast (tap) / charged (hold) attacks.
var _melee: OverworldMelee = null
# Overworld magical combat: active while the Mage Staff is equipped. Left-mouse is routed here instead
# of the melee FSM — press charges a growing purple orb, release fires a spell projectile.
var _magic: OverworldMagic = null
# Overworld ranged combat: active while a firearm / bow is equipped. Left-click fires a chambered round;
# the reload action (R) refills from inventory; an empty ranged weapon falls through to the melee club.
var _ranged: OverworldRanged = null
# Per-hand combat: the LEFT mouse button drives the RIGHT hand, the RIGHT mouse button drives the LEFT hand,
# each resolving its own melee / ranged / spell / shield mode. The _melee/_magic/_ranged above are the RIGHT
# set; these mirror them for the LEFT (off) hand. _hand_right / _hand_left (HandCombat) wrap each set.
var _melee_l: OverworldMelee = null
var _magic_l: OverworldMagic = null
var _ranged_l: OverworldRanged = null
# Untyped (not `: HandCombat`) so the declaration doesn't forward-reference the inner class defined below.
var _hand_right = null
var _hand_left = null
# Block stance: holding right mouse raises a guard (shield-idle pose, half move speed). Damage
# mitigation is a stub for now — the overworld player has no incoming-damage pipeline yet.
var _blocking: bool = false
# Favorites quick-equip popup open state. While open the cursor is freed and the rest of player input is
# gated (set_input_enabled(false)); the OverworldHUD polls favorites_open() to show/hide the popup.
var _favorites_open: bool = false
# The favorites popup's active tab (FavoritesPopup.Tab). Reset to 0 (Favorites) each open; TAB cycles it.
# The OverworldHUD polls favorites_tab() to keep the popup's tab in sync.
var _favorites_tab: int = 0
# Lock-on: the damageable the camera + body are locked onto (null = free look). Set by middle-mouse.
var _lock_target: Node3D = null
# Mantle: while >0 the body is climbing a ledge along _mantle_from → _mantle_to (movement suspended).
var _mantle_timer: float = 0.0
var _mantle_from: Vector3 = Vector3.ZERO
var _mantle_to: Vector3 = Vector3.ZERO
# Climbing: the palm being climbed (null = not climbing), the trunk-curve param t (0 base → 1 tip)
# and the orbit angle around the trunk. _crown_stand_palm is the palm whose crown disc the player
# is currently standing on (found by the gating pass; X there drops back into a climb).
var _climbing: bool = false
var _climb_palm: Node3D = null
var _climb_t: float = 0.0
var _climb_yaw: float = 0.0
var _crown_gate_timer: float = 0.0
var _gated_crowns: Array[CollisionShape3D] = []
var _crown_stand_palm: Node3D = null
# Right-mouse edge tracking (press/release detection for the off-hand combat action + block/zoom poll).
var _rmb_prev: bool = false
# Ranged zoom-aim: holding right mouse with a ranged weapon pulls the camera in (over-the-shoulder) and
# narrows the FOV instead of raising a block. Set each frame from the RMB state in the movement drive.
var _aim_zoom_active: bool = false
# Camera MANAGEMENT (view mode, pitch/zoom targets, birds-eye span, save/load) lives in PlayerCameraRig,
# built in _ready over the scene's camera nodes. These members remain here because the auto-center /
# mouse-look they feed is woven into _physics_process / _input alongside movement facing.
var _camera_rig: PlayerCameraRig = null
var _mouse_cooldown: float = 0.0
var _steady_move_timer: float = 0.0
var _last_model_yaw: float = 0.0
var _auto_center_active: bool = false

# --- Overworld spell effects (cast from the equipped hand spells; see SpellData) ---
# The self-contained utility-magic kit owns ALL three overworld spell effects: the floating Magelight
# orb, the Heal-over-time (+ green body glow), and the Quickstride move-speed buff. The controller ticks
# it once each frame, applies the returned heal HP, and reads the speed buff back via speed_mult().
var _magic_kit := PlayerMagicKit.new()

@onready var player_model: Node3D = $PlayerModel
@onready var camera_gimbal: Node3D = $CameraGimbal
@onready var camera_arm: Node3D = $CameraGimbal/CameraArm
@onready var camera: Camera3D = $CameraGimbal/CameraArm/Camera3D
@onready var interaction_ray: RayCast3D = $InteractionRaycast


## One hand's combat: its own melee / magic / ranged FSM instances plus which slots + hand it reads. The
## controller drives the RIGHT hand from the left mouse button and the LEFT hand from the right mouse button,
## each resolving its own mode independently — so any one-handed combination (sword+spell, pistol+shield,
## dual pistols, …) works. Same-type dual wield (sword+sword) keeps independent state because the two sets
## are separate module instances.
class HandCombat extends RefCounted:
	const MODE_NONE: int = 0
	const MODE_MELEE: int = 1
	const MODE_RANGED: int = 2
	const MODE_SPELL: int = 3
	const MODE_SHIELD: int = 4

	var melee: OverworldMelee
	var magic: OverworldMagic
	var ranged: OverworldRanged
	var is_right: bool
	var spell_slot: int
	var weapon_slots: Array[int]

	func _init(p_melee: OverworldMelee, p_magic: OverworldMagic, p_ranged: OverworldRanged,
			p_is_right: bool, p_spell_slot: int, p_weapon_slots: Array[int]) -> void:
		melee = p_melee
		magic = p_magic
		ranged = p_ranged
		is_right = p_is_right
		spell_slot = p_spell_slot
		weapon_slots = p_weapon_slots

	## The item_id of this hand's held weapon (first non-empty of its slot list), or "" when none.
	func weapon_id() -> String:
		for slot: int in weapon_slots:
			var id: String = EquipmentMgr.equipped_in_slot(slot)
			if id != "":
				return id
		return ""

	## True when this hand holds a ranged-family weapon.
	func is_ranged() -> bool:
		if not RangedConstants.RANGED_ENABLED:
			return false
		var id: String = weapon_id()
		if id == "":
			return false
		var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(id))
		return bp != null and RangedConstants.is_ranged_family(bp.weapon_type)

	## True when this hand holds a spell (a hand spell, or — right hand only — the Mage Staff).
	func has_spell() -> bool:
		if SpellData.is_spell(EquipmentMgr.equipped_in_slot(spell_slot)):
			return true
		if is_right:
			for slot: int in weapon_slots:
				if EquipmentMgr.equipped_in_slot(slot) == OverworldMagic.STAFF_ITEM:
					return true
		return false

	## The spell id this hand casts: its hand spell, or &"" for the right hand's staff (built-in bolt).
	func spell_id() -> StringName:
		var s: String = EquipmentMgr.equipped_in_slot(spell_slot)
		return StringName(s) if SpellData.is_spell(s) else &""

	## True when the OFF hand holds a shield (an OFFHAND item that isn't a weapon). Left hand only.
	func has_shield() -> bool:
		if is_right:
			return false
		var id: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.OFFHAND)
		return id != "" and not EquipmentData.is_weapon(id)

	## This hand's resolved combat mode from what it currently holds.
	func resolve_mode() -> int:
		if is_ranged():
			return MODE_RANGED
		if has_spell():
			return MODE_SPELL
		if has_shield():
			return MODE_SHIELD
		if weapon_id() != "":
			return MODE_MELEE
		return MODE_MELEE if is_right else MODE_NONE   # right hand unarmed = fists; empty off-hand = nothing

	func on_press() -> void:
		match resolve_mode():
			MODE_RANGED:
				ranged.on_press()
			MODE_SPELL:
				magic.set_spell(spell_id())
				magic.on_press()
			MODE_MELEE:
				melee.on_press()

	func on_release() -> void:
		match resolve_mode():
			MODE_RANGED:
				ranged.on_release()
			MODE_SPELL:
				magic.on_release()
			MODE_MELEE:
				melee.on_release()

	func tick(delta: float, aim_pitch: float) -> void:
		melee.set_aim_pitch(aim_pitch)
		melee.tick(delta)
		magic.tick(delta)
		ranged.tick(delta)

	func is_attacking() -> bool:
		return melee.is_attacking()

	func is_charging() -> bool:
		return magic.is_charging()

	## True while this hand holds a ranged weapon that is mid-reload (gates sprint + halves move speed).
	func is_reloading() -> bool:
		return is_ranged() and ranged.is_reloading()

	## True when this hand holds a firearm and is not mid fire/reload gesture (drives the aim-hold pose).
	func firearm_aim_hold() -> bool:
		return is_ranged() and ranged.firearm_equipped() and not ranged.is_showing_action()

	func cancel() -> void:
		melee.cancel()
		magic.cancel()
		ranged.cancel()

	func set_animator(anim: HumanoidAnimator) -> void:
		melee.set_animator(anim)
		magic.set_animator(anim)
		ranged.set_animator(anim)

	## The AimCrosshair mode this hand would show (NONE when it holds nothing / a shield).
	func crosshair_mode() -> int:
		match resolve_mode():
			MODE_SPELL:
				return AimCrosshair.MODE_MAGIC
			MODE_RANGED:
				return AimCrosshair.MODE_RANGED
			MODE_MELEE:
				return AimCrosshair.MODE_COMBAT
		return AimCrosshair.MODE_NONE

	## Starts a reload if this hand holds a ranged weapon (no-op otherwise).
	func reload() -> void:
		if is_ranged():
			ranged.start_reload()


func _ready() -> void:
	add_to_group("player")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# Death: when the shared vitals pool hits 0, play the death animation + freeze input. The
	# OverworldController raises the "You Died" screen and drives the respawn, which calls revive().
	PlayerVitals.died.connect(_on_died)

	floor_snap_length = FLOOR_SNAP_LENGTH
	floor_max_angle = deg_to_rad(FLOOR_MAX_ANGLE)
	floor_block_on_wall = false

	# Position camera arm at eye level over the pivot, and the camera behind + offset to the right
	# (over-the-shoulder). The shoulder offset is on the camera's local X so it stays "to the right"
	# as the rig orbits; only the local Z (distance) is animated by the zoom lerp.
	camera_arm.position = Vector3(0.0, CAMERA_HEIGHT, 0.0)
	camera_arm.rotation.x = deg_to_rad(CAMERA_START_PITCH)
	camera.position = Vector3(CAMERA_SHOULDER_OFFSET, 0.0, CAMERA_DISTANCE)
	camera.fov = 65.0

	# Start camera roughly facing west (toward The Capitol from spawn Cell 6)
	camera_gimbal.rotation.y = PI / 2.0

	# Camera management rig: operates on the scene's camera nodes (which stay owned/parented here) and
	# owns the view-mode / pitch-zoom / birds-eye state. Built before any processing reads it.
	_camera_rig = PlayerCameraRig.new(camera_gimbal, camera_arm, camera, self)

	_build_player_model()
	_setup_motor()
	KeybindManager.binding_changed.connect(_on_gait_binding_changed)

	# Melee combat module: a child node owning the attack FSM + hit detection. Created after the body
	# is built so it can drive the freshly-made animator (refreshed on a character rebuild below).
	_melee = OverworldMelee.new()
	_melee.name = "OverworldMelee"
	add_child(_melee)
	_melee.setup(self, player_model)
	_melee.set_animator(_animator)

	# Magic combat module (Mage Staff). Same lifecycle as the melee module.
	_magic = OverworldMagic.new()
	_magic.name = "OverworldMagic"
	add_child(_magic)
	_magic.setup(self, player_model)
	_magic.set_camera(camera)   # so casts fly toward the crosshair (up at the sky, down at the floor)
	_magic.set_animator(_animator)
	# Unify hand spells with the staff: a cast buff routes back here to apply its effect (staff / projectile
	# spells fire inside OverworldMagic). So left-click drives ALL magic — staff or hand spell — the same way.
	_magic.spell_cast.connect(func(sid: StringName) -> void: _activate_spell(String(sid)))

	# Ranged combat module (firearms / bows). Same lifecycle as the melee / magic modules.
	_ranged = OverworldRanged.new()
	_ranged.name = "OverworldRanged"
	add_child(_ranged)
	_ranged.setup(self, player_model)
	_ranged.set_camera(camera)
	_ranged.set_animator(_animator)

	# Bind the RIGHT-hand set to the main-hand slots (two-hander then weapon) + the right-hand attachment.
	var right_slots: Array[int] = [EquipmentData.Slot.TWO_HANDED, EquipmentData.Slot.WEAPON]
	_melee.set_hand(&"RightHand", right_slots)
	_magic.set_hand(&"RightHand")
	_ranged.set_hand(&"RightHand", right_slots)

	# LEFT-hand (off-hand) set — mirrors the right set but reads the OFFHAND slot + the left-hand attachment,
	# so the right mouse button can independently swing / cast / block whatever the off hand holds.
	var left_slots: Array[int] = [EquipmentData.Slot.OFFHAND]
	_melee_l = OverworldMelee.new()
	_melee_l.name = "OverworldMeleeL"
	add_child(_melee_l)
	_melee_l.setup(self, player_model)
	_melee_l.set_animator(_animator)
	_melee_l.set_hand(&"LeftHand", left_slots)
	_magic_l = OverworldMagic.new()
	_magic_l.name = "OverworldMagicL"
	add_child(_magic_l)
	_magic_l.setup(self, player_model)
	_magic_l.set_camera(camera)
	_magic_l.set_animator(_animator)
	_magic_l.set_hand(&"LeftHand")
	_magic_l.spell_cast.connect(func(sid: StringName) -> void: _activate_spell(String(sid)))
	_ranged_l = OverworldRanged.new()
	_ranged_l.name = "OverworldRangedL"
	add_child(_ranged_l)
	# Bind the hand (slot list) BEFORE setup(): setup runs the initial blueprint-adoption, which must scan the
	# OFF-HAND slot — not the default main-hand slots — so it can't grab a right-hand weapon at init.
	_ranged_l.set_hand(&"LeftHand", left_slots)
	_ranged_l.setup(self, player_model)
	_ranged_l.set_camera(camera)
	_ranged_l.set_animator(_animator)

	_hand_right = HandCombat.new(_melee, _magic, _ranged, true, EquipmentData.Slot.SPELL_RIGHT, right_slots)
	_hand_left = HandCombat.new(_melee_l, _magic_l, _ranged_l, false, EquipmentData.Slot.SPELL_LEFT, left_slots)

	# Wearable equipment: skin the worn meshes from the current loadout and keep them in sync as
	# the player equips / unequips from the CyberGIRL inventory (EquipmentMgr.loadout_changed).
	EquipmentMgr.loadout_changed.connect(_refresh_equipment)
	_refresh_equipment()

	# Rebuild the body if the chosen character changes at runtime (e.g. a future in-world booth).
	# The normal flow picks the selection up here in _ready, since the Character Creator runs on the
	# main menu before this scene loads.
	PlayerCharacter.selection_changed.connect(_on_character_selection_changed)
	# Re-apply cosmetics (hair / brows / colours) live when they change for the active character —
	# no rebuild needed, apply_cosmetics resyncs the look on the existing body.
	PlayerCharacter.cosmetics_changed.connect(_on_cosmetics_changed)

func _build_player_model() -> void:
	# The body is the character chosen in the Character Creator (PlayerCharacter) — its GLB model
	# when present, else the shared procedural humanoid. Built by PlayerAvatar so the live player
	# and the CyberGIRL inventory 3D preview render the exact same character. The returned animator
	# drives the GLB body's baked clips each physics frame (see _drive_animator); it is null for the
	# procedural placeholder, which simply renders without animation.
	_animator = PlayerAvatar.build_player(player_model)
	# Optional inverse kinematics on the real rig. Wired and reusable, but left DISABLED by default
	# for the Compatibility / integrated-GPU budget (like sun shadows) — opt in via set_ik_enabled().
	_ik = null
	_stance = null
	if _animator != null and _animator.get_skeleton() != null:
		_ik = HumanoidIK.attach(_animator.get_skeleton())
		# Shared upper-body hold overlay (shield block + spell charge) — attached alongside the IK rig so
		# the legs keep their locomotion while the arms hold the pose. Reset its tracking on a rebuild.
		_stance = UpperBodyStance.attach(_animator.get_skeleton())
	_stance_clip = &""
	_stance_forced_foot_ik = false
	# Keep the motor driving the freshly-built animator (on a character rebuild the model node persists,
	# so only the animator changes). Null before _setup_motor runs the first time (handled there).
	if _motor != null:
		_motor.animator = _animator
	# Likewise keep BOTH hands' combat modules pointed at the new animator (null on the first build, before
	# they're created in _ready — they read _animator there).
	if _hand_right != null:
		_hand_right.set_animator(_animator)
	if _hand_left != null:
		_hand_left.set_animator(_animator)


## Build + configure the shared locomotion motor in MOVEMENT facing mode (the body never rotates — the
## motor turns PlayerModel toward the travel direction, and squashes the same model on crouch). The
## constant feel is mirrored from this controller's tuning constants (kept as the single source of
## truth); state-dependent knobs (mounted / wading speeds) are set per-frame in _configure_motor_for_context.
func _setup_motor() -> void:
	_motor = CharacterMotor.new()
	_motor.facing_mode = CharacterMotor.FacingMode.MOVEMENT
	_motor.move_speed = MOVE_SPEED
	_motor.sprint_multiplier = SPRINT_MULTIPLIER
	_motor.sprint_stamina_drain = SPRINT_STAMINA_DRAIN
	_motor.gravity = GRAVITY
	_motor.fall_gravity_mult = FALL_GRAVITY_MULT
	_motor.jump_velocity = JUMP_VELOCITY
	_motor.jump_stamina_cost = JUMP_STAMINA_COST
	_motor.crouch_speed_mult = CROUCH_SPEED_MULT
	_motor.roll_speed = ROLL_SPEED
	_motor.roll_duration = ROLL_DURATION
	_motor.roll_stamina_cost = ROLL_STAMINA_COST
	_motor.rotation_speed = ROTATION_SPEED
	_motor.floor_max_angle_deg = FLOOR_MAX_ANGLE
	_motor.floor_snap_length = FLOOR_SNAP_LENGTH
	# Sprinting / jumping / rolling spend the overworld's PlayerVitals stamina (the shooter, with no
	# vitals system, leaves these hooks at their unlimited defaults).
	_motor.get_stamina = func() -> int: return PlayerVitals.current_stamina
	_motor.spend_stamina = func(amount: int) -> bool: return PlayerVitals.spend_stamina(amount)
	# Facing node is the PlayerModel; the CharacterBody3D (self) is the physics body. No crouch node is
	# passed (null), so crouch no longer squashes/drops the model — the crouch ANIMATION carries it.
	_motor.setup(self, player_model, _animator, null)

## Rebuilds the player model when the chosen character changes (PlayerCharacter.selection_changed):
## clears the old body, builds the new one, and re-applies the worn equipment.
func _on_character_selection_changed(_id: StringName) -> void:
	# Free immediately (not queue_free) so the rebuilt body's child names don't collide with the
	# old, still-pending nodes — which would break the humanoid's attachment-point lookups.
	for child: Node in player_model.get_children():
		player_model.remove_child(child)
		child.free()
	_build_player_model()
	_refresh_equipment()

## Re-applies cosmetics to the live body when the active character's look changes (e.g. edited at a
## future in-world booth). Ignores changes to a character that isn't the one currently in the world.
func _on_cosmetics_changed(id: StringName) -> void:
	if id != PlayerCharacter.get_selected_id():
		return
	PlayerAvatar.apply_cosmetics(player_model, PlayerCharacter.get_cosmetics(id))

## Re-skins the worn equipment meshes on the player model to match the equipped loadout.
func _refresh_equipment() -> void:
	# A weapon swap changes which combat mode each button drives — drop any in-progress swing / charge on
	# BOTH hands so it can't carry across (e.g. a charging orb left hanging after un-equipping a hand spell).
	_cancel_attacks()
	PlayerAvatar.apply_loadout(player_model, EquipmentMgr.get_equipped(), EquipmentMgr.get_palettes())

func _unhandled_input(event: InputEvent) -> void:
	if _rochester_knockdown:
		return
	# V toggles the top-down isometric RTS camera. Handled before the build-mode guard
	# below so the editing view can be switched to isometric while building. Guarded by
	# _input_enabled so it stays inert while a menu (CyberGIRL) owns input.
	if _input_enabled and event.is_action_pressed("toggle_camera_mode"):
		_toggle_camera_mode()
		return

	# Build mode owns the mouse: the cursor is free for placement, so the normal free
	# mouse-look, click-recapture, and Esc-toggle are suppressed. Scroll-zoom is still
	# wanted while building, but it is driven by BuildModeController (which knows whether
	# the sculpt brush should claim the wheel) calling adjust_camera_zoom — not handled
	# here. Camera look-around (MIDDLE-mouse drag) and fly-mode toggle (Space) are still
	# offered so the player can survey and soar over the map while placing. WASD movement
	# (driven from _physics_process) keeps working so the player can reposition.
	if _build_mode:
		_handle_build_input(event)
		return

	# Recapture mouse on left-click when it has escaped (e.g. after alt-tab back in).
	# Guard: only when the menu is closed (_input_enabled) so clicking menu buttons
	# doesn't steal the cursor back into captured mode.
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and _input_enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	# Favorites quick-equip: Q toggles the left-side popup. Handled BEFORE the _input_enabled gate so the
	# same key closes it again while it holds the cursor (opening it disables the rest of player input).
	if event.is_action_pressed("toggle_favorites"):
		set_favorites_open(not _favorites_open)
		get_viewport().set_input_as_handled()
		return
	# While the popup is open, TAB cycles its quick-access tab (Favorites → Weapons → Gear → Consumables).
	# Handled before the _input_enabled gate too, since opening the popup disables the rest of player input.
	if _favorites_open and event.is_action_pressed("favorites_cycle_tab"):
		_favorites_tab = (_favorites_tab + 1) % FavoritesPopup.TAB_COUNT
		get_viewport().set_input_as_handled()
		return
	# While the popup is open, Esc closes it (instead of toggling mouse capture).
	if _favorites_open and event.is_action_pressed("ui_cancel"):
		set_favorites_open(false)
		get_viewport().set_input_as_handled()
		return

	if not _input_enabled:
		return
	if _stun_timer > 0.0:
		return

	if _overworld_gait_available():
		if event.is_action_pressed(&"sprint"):
			_foot_gait.begin(Time.get_ticks_msec())
		elif event.is_action_released(&"sprint"):
			_foot_gait.finish(Time.get_ticks_msec())
			_foot_sprinting = false

	# Cheat: godmode repurposes the jump key (space) as a FLY toggle — soar anywhere (R/F = up/down,
	# camera-relative WASD, see _process_fly). Entering flight swallows the same-frame jump.
	if CheatState.godmode and event.is_action_pressed("jump"):
		_toggle_fly_mode()
		get_viewport().set_input_as_handled()
		return

	# Lock-on toggle (middle mouse): grab/drop the nearest damageable so the camera + body track it.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE \
			and not _build_mode and _camera_rig.is_orbit():
		_toggle_lock_on()
		get_viewport().set_input_as_handled()
		return

	# Combat on the left mouse button. With the Mage Staff equipped it casts spells (press charges a
	# growing orb, release fires); otherwise it drives the melee FSM (tap = fast, hold = charged). The
	# press snaps the model to face the camera so the attack lands where the player is looking. Only on
	# foot — the recapture guard above already claimed a left-click when the cursor had escaped.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and not _build_mode and _can_attack():
		# Left mouse drives the RIGHT hand — it resolves its own mode (ranged / spell / melee) from what it
		# holds. (The LEFT hand is driven by the right mouse button in _physics_process.)
		if event.pressed:
			_face_camera_forward()
			_hand_right.on_press()
		else:
			_face_camera_forward()
			_hand_right.on_release()
		get_viewport().set_input_as_handled()
		return

	# Reload the equipped ranged weapon (R) — whichever hand holds one. Consumed so the press doesn't fall
	# through to other handlers.
	if event.is_action_pressed("reload"):
		if _can_attack():
			_hand_right.reload()
			_hand_left.reload()
		get_viewport().set_input_as_handled()
		return

	# Drop the equipped weapon (G) into the world as a pickup. A ranged weapon keeps its loaded ammo —
	# RangedStateStore is keyed by the instance id and untouched here — through the drop→pickup round-trip.
	if event.is_action_pressed("drop_weapon"):
		if _can_attack():
			_drop_equipped_weapon()
		get_viewport().set_input_as_handled()
		return

	# Mount / dismount on the interact key. Handled here (not on the horse) so a single key press
	# can't both mount and dismount, and so it's consumed before nearby Interactables also fire.
	if event.is_action_pressed("interact"):
		if _mounted_horse != null:
			_dismount()
			get_viewport().set_input_as_handled()
			return
		elif _mounted_boat != null:
			_dismount_boat()
			get_viewport().set_input_as_handled()
			return
		elif _nearby_horse != null:
			_mount(_nearby_horse)
			get_viewport().set_input_as_handled()
			return
		elif _nearby_boat != null:
			_mount_boat(_nearby_boat)
			get_viewport().set_input_as_handled()
			return
		# No mount nearby — a FELLED tree in reach toggles E-to-auto-harvest (stand + chop it down).
		var fell_target: Node3D = _find_felled_harvest_target()
		if fell_target != null:
			if _auto_harvest_target == fell_target:
				_stop_auto_harvest()
			else:
				_start_auto_harvest(fell_target)
			get_viewport().set_input_as_handled()
			return

	# Climb (X): while climbing, X detaches (fall). Standing on a palm's crown disc, X drops back
	# into a climb down through the fronds. Otherwise, a standing palm trunk in reach latches on at
	# the player's current height. Only on foot (no mount/boat/swim/fly, no vault or roll mid-way).
	if event.is_action_pressed("climb"):
		if _climbing:
			_exit_climb()
			get_viewport().set_input_as_handled()
			return
		if _mounted_horse == null and _mounted_boat == null and not _swimming and not _fly_mode \
				and _mantle_timer <= 0.0 and (_motor == null or not _motor.is_rolling()):
			if _crown_stand_palm != null and is_instance_valid(_crown_stand_palm):
				_enter_climb(_crown_stand_palm, 1.0)
				get_viewport().set_input_as_handled()
				return
			var palm: Node3D = _find_climbable_palm()
			if palm != null:
				_enter_climb(palm, _climb_t_for_height(palm))
				get_viewport().set_input_as_handled()
				return

	# Dual-wield spell casting with the mouse, only while actually playing (mouse captured): LEFT click
	# casts the RIGHT-hand spell (the primary, gaming convention) and RIGHT click casts the LEFT-hand spell
	# (the off-hand), so two spells dual-wield. A hand holding a weapon/shield (or empty) doesn't cast, so
	# the click falls through to the handlers below (the left-click recapture above already handled the
	# escaped-mouse case).
	# (Left-click hand-spell casting is now handled by the unified magic branch above — a hand spell routes
	# through OverworldMagic exactly like the staff. The old instant dual-wield mouse-cast block was removed.)

	# Wave emote: a cosmetic one-shot, played only when on foot. The animator's action lock lets the
	# wave finish before locomotion resumes (and a no-op when the body has no wave clip / no animator).
	if event.is_action_pressed("emote_wave"):
		if _animator != null and _mounted_horse == null:
			_animator.request_action(HumanoidClipMap.WAVE)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			adjust_camera_zoom(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			adjust_camera_zoom(1)

	# RTS and BIRDS_EYE hold a fixed overhead framing — mouse-look (yaw + pitch) is
	# suppressed. Scroll-zoom above still works: it pulls the RTS view in/out, and in
	# BIRDS_EYE it tightens/widens the orthographic span (see adjust_camera_zoom).
	if not _camera_rig.is_orbit():
		if event.is_action_pressed("ui_cancel"):
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if event is InputEventMouseMotion and event.relative.length() > 2.0:
		# Yaw: rotate gimbal left/right
		camera_gimbal.rotation.y -= event.relative.x * MOUSE_SENSITIVITY
		# Pitch: rotate arm up/down, clamped to prevent flipping or clipping terrain
		camera_arm.rotation.x -= event.relative.y * MOUSE_SENSITIVITY
		camera_arm.rotation.x = clampf(
			camera_arm.rotation.x,
			deg_to_rad(CAMERA_PITCH_MIN),
			deg_to_rad(CAMERA_PITCH_MAX)
		)
		# Keep the lerp target synced so a later mode switch animates from here.
		_camera_rig.set_target_pitch(camera_arm.rotation.x)
		_mouse_cooldown = MOUSE_ACTIVE_COOLDOWN

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _notification(what: int) -> void:
	# Release mouse when the window loses focus so the OS isn't fighting for it.
	# When the player clicks back in, the left-click handler in _unhandled_input
	# recaptures it (only if the menu is closed).
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_cancel_foot_gesture()


func _on_gait_binding_changed(action: StringName) -> void:
	if action == &"" or action == &"sprint":
		_cancel_foot_gesture()


func _cancel_foot_gesture() -> void:
	_foot_gait.cancel_press()
	_foot_sprinting = false


func _physics_process(delta: float) -> void:
	# Pooled NPC car sensors target this bit, not thousands of world colliders.
	var contact_layer := collision_layer|ROCHESTER_FOOT_CONTACT_LAYER if _rochester_foot_contact() \
			else collision_layer & ~ROCHESTER_FOOT_CONTACT_LAYER
	if contact_layer != collision_layer:
		collision_layer = contact_layer
	if _camera_rig.is_birds_eye():
		# The map-locked overhead view ignores the follow-cam rig and is driven straight
		# from the world geometry, so the player can keep walking/flying underneath it.
		_camera_rig.apply_birds_eye()
	else:
		# The follow-arm pitch lerp + spring-arm collision + zoom smoothing (runs even when input is
		# disabled so in-progress transitions — incl. the orbit ⇄ RTS switch — finish cleanly). The
		# aim-zoom flag holds LAST frame's value here (set later in the movement drive), matching the
		# former inline ordering.
		_camera_rig.update_arm(delta, _aim_zoom_active)

	if not _overworld_gait_available():
		_cancel_foot_gesture()
	if not is_input_enabled():
		return

	# Coconut stun: frozen in place for the duration, hit-react playing (no input, no movement).
	if _stun_timer > 0.0:
		_stun_timer -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_drive_animator(delta)
		return

	# Auto-harvesting a felled tree: rooted, looping the chop animation, one hit per swing.
	if _auto_harvest_target != null:
		_tick_auto_harvest(delta)
		return

	if _mouse_cooldown > 0.0:
		_mouse_cooldown -= delta

	# Default the incoming-damage scale to 1.0 each frame; the grounded path below re-applies the block
	# mitigation / roll-dodge factor. Reset here so a stale block scale can't leak into the swim/boat/fly
	# early-return paths (exactly where sharks / boat rams deal damage).
	PlayerVitals.set_incoming_scale(1.0)

	# Tick the active overworld spell effects (Magelight orb hover/expiry, Heal-over-time + glow,
	# Quickstride countdown) every frame, before the movement mode is resolved below.
	_update_spell_effects(delta)

	# Keyboard camera orbit — a rebindable alternative to mouse-look that works in both the
	# third-person and isometric views during normal play. The camera_rotate_left/right actions
	# ship UNBOUND (see KeybindManager) so they never collide with Interact / CyberGIRL tabs; the
	# player opts in from the pause menu's Controls panel. Build mode runs its own look
	# (MIDDLE-drag) and reserves keys for fly controls, so it's left out here.
	if not _build_mode:
		_apply_keyboard_camera_rotation(delta)

	# Crown one-way platforms: periodically gate nearby palm crown discs by the player's height
	# (solid only from above), and track the crown being stood on for the X drop-through.
	_crown_gate_timer -= delta
	if _crown_gate_timer <= 0.0:
		_gate_crown_platforms()

	# A mantle (ledge climb) owns the body for its short duration: lerp along the validated path and
	# skip all normal movement until it finishes.
	if _mantle_timer > 0.0:
		_advance_mantle(delta)
		_drive_animator(delta)
		return

	# Climbing a palm trunk owns the body: kinematic placement on the trunk's curved centreline
	# (see _process_climb). Entered/exited on X in _unhandled_input.
	if _climbing:
		_process_climb(delta)
		_drive_animator(delta)
		return

	# Build-mode free flight bypasses gravity and the grounded walk entirely.
	if _fly_mode:
		_cancel_attacks()
		_set_blocking(false)
		_process_fly(delta)
		_drive_animator(delta)
		return

	# Boating: a water-borne mount owns the body, like swim / fly — camera-relative sailing locked to
	# the water surface, the hull carried under the rider. Bypasses ground physics and swimming.
	if _mounted_boat != null:
		if is_instance_valid(_mounted_boat):
			_cancel_attacks()
			_set_blocking(false)
			_process_boat(delta)
			_drive_animator(delta)
			return
		# The boat was freed out from under us (e.g. map teardown) — drop the ride cleanly.
		_dismount_boat()

	# Water: decide whether the player is dry, wading (slowed walk) or swimming (buoyant
	# full-3D movement). Swimming is handled on its own path, like fly mode. Skipped while
	# mounted — the horse fords the water and the rider walks normally.
	_evaluate_water()
	if _swimming and _mounted_horse == null:
		_cancel_foot_gesture()
		if not _was_swimming:
			_was_swimming = true
			floor_snap_length = 0.0
		_cancel_attacks()
		_set_blocking(false)
		_process_swim(delta)
		_drive_animator(delta)
		return
	elif _was_swimming:
		# Just climbed out / shallowed up: restore ground physics and stop the drain.
		_was_swimming = false
		floor_snap_length = FLOOR_SNAP_LENGTH
		PlayerVitals.set_regen_suppressed(false)
		_breath_accum = 0.0
		_set_underwater(false, 0.0)

	# Dodge roll: start a quick grounded evade on the dodge key (on foot, costs stamina). The shared
	# motor owns the roll (and spends the stamina); _roll_direction() supplies the camera-relative heading.
	if not _motor.is_rolling() and Input.is_action_just_pressed("dodge_roll") \
			and is_on_floor() and _mounted_horse == null and not _swimming:
		_cancel_attacks()   # a roll cancels any in-progress swing / spell charge
		_motor.try_roll(_roll_direction())

	# Resolve the camera-relative move direction (the motor is camera-agnostic, so this stays here).
	var input_dir := _read_move_input()
	var move_dir := Vector3.ZERO
	if input_dir.length_squared() > 0.01:
		var forward := -camera_gimbal.global_basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var right := camera_gimbal.global_basis.x
		right.y = 0.0
		right = right.normalized()
		# input_dir.y = -1 for W (forward), +1 for S (backward)
		move_dir = (forward * (-input_dir.y) + right * input_dir.x).normalized()

	# Right mouse drives the LEFT hand — its own mode decides the action: an off-hand spell charges/fires, an
	# off-hand weapon swings/fires, a shield (or a two-handed melee weapon's parry) raises a block, and a solo
	# ranged main hand pulls the aim-zoom. A two-handed weapon (both hands) keeps the legacy block/zoom path.
	var rmb_down: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var rmb_just_pressed: bool = rmb_down and not _rmb_prev
	var rmb_just_released: bool = (not rmb_down) and _rmb_prev
	_rmb_prev = rmb_down
	var two_handed: bool = _two_handed_equipped()
	var left_mode: int = _hand_left.resolve_mode()
	# The off hand actively claims the right mouse button (its own combat action) only when it holds a
	# weapon or a spell and no two-hander occupies both hands.
	var left_driving: bool = not two_handed and (left_mode == HandCombat.MODE_SPELL \
		or left_mode == HandCombat.MODE_MELEE or left_mode == HandCombat.MODE_RANGED)
	if left_driving and _can_attack():
		if rmb_just_pressed:
			_face_camera_forward()
			_hand_left.on_press()
		elif rmb_just_released:
			_face_camera_forward()
			_hand_left.on_release()
		_set_blocking(false)
		_aim_zoom_active = false
	else:
		# Block (a shield in the off hand, or a two-handed melee weapon's parry). Otherwise, a solo ranged
		# main hand pulls the over-the-shoulder aim-zoom.
		_set_blocking(rmb_down and _can_block())
		_aim_zoom_active = rmb_down and not _blocking and _hand_right.is_ranged() \
			and _camera_rig.is_orbit() and not _build_mode \
			and _mounted_horse == null and _mounted_boat == null and not _swimming and not _fly_mode

	# Hand the frame to the shared motor: it applies crouch (squash + speed), sprint (stamina-gated),
	# crouch/wade/mount speed via the context knobs, gravity + jump, the roll, model rotation, and
	# move_and_slide. The overworld layers the horse-seat carry + auto-center camera on top below.
	_configure_motor_for_context()
	# Guarding AND spell-charging are the same stance: half move speed (you can still walk, at half pace,
	# while the upper-body overlay holds the shield / spell pose — see _update_stance). Reloading a firearm
	# is the same: you can still shuffle about while ramming a charge, but only at half pace (and no sprint).
	var charging: bool = _hand_right.is_charging() or _hand_left.is_charging()
	var reloading: bool = _hand_right.is_reloading() or _hand_left.is_reloading()
	if _blocking or charging or reloading:
		_motor.speed_mult *= 0.5
	var want_crouch := Input.is_action_pressed("crouch") and _mounted_horse == null
	var jump_pressed := Input.is_action_just_pressed("jump")
	# Mantle: a jump pressed into a climbable ledge vaults up onto it instead of a normal hop.
	if jump_pressed and _mounted_horse == null and is_on_floor() and _start_mantle_if_possible():
		_drive_animator(delta)
		return
	# A swing roots the player: zero the move input and suppress sprint/jump so the model doesn't slide
	# out from under the attack animation. Charging (before release) still allows movement (at half speed).
	var attacking: bool = _hand_right.is_attacking() or _hand_left.is_attacking()
	if attacking:
		move_dir = Vector3.ZERO
		jump_pressed = false
	# No sprinting or jumping while guarding or charging a spell.
	if _blocking or charging:
		jump_pressed = false
	# No sprinting while reloading a firearm (or guarding / charging) — the reload ties up the hands.
	var use_foot_gait := _overworld_gait_available()
	var sprint_down := Input.is_action_pressed(&"sprint")
	var want_sprint: bool = sprint_down and not attacking and not _blocking and not charging and not reloading
	if use_foot_gait:
		# If a release was consumed upstream, do not turn it into a tap later.
		if not sprint_down:
			_cancel_foot_gesture()
		want_sprint = want_sprint and _foot_gait.wants_sprint(Time.get_ticks_msec()) \
			and not want_crouch and PlayerVitals.current_stamina > 0 and not _motor.is_rolling()
		_foot_sprinting = want_sprint
	# Lock-on: while a target is held, face it (AIM mode) so WASD strafes around it; else free movement
	# facing. Validated here (clears when the target dies/leaves range).
	var locked: bool = _update_lock_target()
	if locked:
		var ld: Vector3 = _lock_target.global_position - global_position
		ld.y = 0.0
		if ld.length_squared() > 0.0001:
			_motor.facing_mode = CharacterMotor.FacingMode.AIM
			_motor.aim_yaw = atan2(ld.x, ld.z)
	else:
		_motor.facing_mode = CharacterMotor.FacingMode.MOVEMENT
	# Landing recovery: capture the pre-step fall speed + grounded state (move_and_slide zeroes velocity.y
	# on touchdown), so we can play the LAND clip when we've just hit the ground hard.
	var pre_fall_vy: float = velocity.y
	var pre_on_floor: bool = is_on_floor()
	_motor.step(move_dir, want_sprint, want_crouch, jump_pressed, delta)
	# Shove any felled-log rigid body we walked into (the motor just ran move_and_slide, so the slide
	# collisions are current) — a downed trunk slides when pushed instead of being an immovable wall.
	_push_felled_logs(move_dir)
	# Sprint FOV kick (orbit only), and the hard-landing recovery clip + fall damage.
	var sprint_camera := want_sprint and move_dir.length_squared() > 0.0 and is_on_floor()
	# Jogging while a short tap is unresolved, stamina exhaustion, and a wall should not widen FOV.
	if sprint_camera and use_foot_gait:
		var moved := get_real_velocity()
		sprint_camera = Vector2(moved.x, moved.z).length() >= OVERWORLD_SPRINT_FOV_THRESHOLD_MPS
	_update_sprint_fov(sprint_camera, delta)
	var landed: bool = is_on_floor() and not pre_on_floor
	if landed and pre_fall_vy < LAND_HARD_VY and _animator != null:
		_animator.request_action(HumanoidClipMap.LAND, LAND_RECOVERY)
	if landed:
		_apply_fall_damage(pre_fall_vy)

	# Skill damage-mitigation state (grounded path): a roll with the ROLL_IFRAMES perk fully dodges
	# incoming damage; otherwise a Might BLOCK_MITIGATION factor applies while guarding. PlayerVitals
	# multiplies this by the always-on DAMAGE_TAKEN armor mult.
	if _motor.is_rolling() and SkillEffects.has_flag(SkillEffectDef.Channel.ROLL_IFRAMES):
		PlayerVitals.set_incoming_scale(0.0)
	elif _blocking:
		PlayerVitals.set_incoming_scale(SkillEffects.get_mult(SkillEffectDef.Channel.BLOCK_MITIGATION))

	# A roll owns the body for its duration — skip the auto-center + horse carry (mirrors the old
	# early-return while the roll plays out).
	if _motor.is_rolling():
		_drive_animator(delta)
		return

	# --- Auto-center: only after sustained steady movement (reads the model yaw the motor just set) ---
	# Skipped in RTS mode, where the camera orientation is intentionally fixed. While locked on a target
	# the camera instead eases to keep that target framed (no auto-center).
	if locked:
		_frame_lock_camera(delta)
	elif move_dir.length_squared() > 0.0:
		if _camera_rig.is_orbit() and _mouse_cooldown <= 0.0:
			# Check if the player's heading has been stable (not turning)
			var yaw_rate: float = abs(angle_difference(player_model.rotation.y, _last_model_yaw)) / delta
			if yaw_rate < DIRECTION_STABLE_THRESHOLD:
				_steady_move_timer += delta
			else:
				_steady_move_timer = 0.0
			_last_model_yaw = player_model.rotation.y

			# Only engage auto-center after sustained steady walking
			if _steady_move_timer > AUTO_CENTER_DELAY:
				_auto_center_active = true
		else:
			_steady_move_timer = 0.0
			_auto_center_active = false
	else:
		_steady_move_timer = 0.0
		_auto_center_active = false

	# Apply auto-center rotation separately.
	# SPRINT-SPIN FIX: the camera gimbal looks down its −Z (Godot camera convention) while the model's
	# visual forward is its +Z (the motor faces it via atan2(move_dir.x, move_dir.z)). So "camera behind
	# the player, looking where the player faces" is gimbal.rotation.y == model.rotation.y + PI, NOT ==
	# model.rotation.y. Targeting the raw model yaw made the equilibrium a π-offset limit cycle: since
	# move_dir is derived from the gimbal, the camera and model chased each other around the circle once
	# auto-center engaged (after ~2s of holding a sprint) — the persistent "spinning while sprinting".
	if _auto_center_active:
		camera_gimbal.rotation.y = lerp_angle(
			camera_gimbal.rotation.y,
			player_model.rotation.y + PI,
			AUTO_CENTER_SPEED * delta
		)

	# Carry the ridden horse: seat it on the ground under the rider, facing the rider's heading.
	if _mounted_horse != null and is_instance_valid(_mounted_horse):
		var ground: Vector3 = global_position
		ground.y -= PLAYER_FOOT_OFFSET
		_mounted_horse.set_ridden_transform(ground, player_model.rotation.y)
	elif _mounted_horse != null:
		# The horse was freed out from under us (e.g. teardown) — drop the ride cleanly.
		_dismount()

	# Advance BOTH hands' combat modules on the grounded path (melee FSM + hit scans, magic charge/cooldown,
	# ranged cooldown/reload). Cheap no-ops when not engaged. The look pitch aims each hand's swing/shot.
	var pitch: float = _look_pitch()
	_hand_right.tick(delta, pitch)
	_hand_left.tick(delta, pitch)

	_drive_animator(delta)


## Sets the motor's per-frame, state-dependent tuning before stepping it: mounted (horse gallop speeds,
## crouch suppressed, sitting pose) or on foot (normal speeds, wading slowdown). Expresses the horse's
## "walk MOUNT_WALK_MULT× / gallop MOUNT_SPRINT_MULT×" as a higher base speed with the sprint multiplier
## scaled to land the gallop on MOUNT_SPRINT_MULT×. The constant feel was set once in _setup_motor.
func _configure_motor_for_context() -> void:
	if _mounted_horse != null:
		_motor.move_speed = MOVE_SPEED * MOUNT_WALK_MULT
		_motor.sprint_multiplier = MOUNT_SPRINT_MULT / MOUNT_WALK_MULT
		_motor.sprint_stamina_drain = MOUNT_SPRINT_STAMINA_DRAIN
		_motor.speed_mult = 1.0
		_motor.allow_crouch = false
		_motor.sitting = true
	else:
		if _overworld_gait_available():
			_motor.move_speed = _foot_gait.speed_mps()
			_motor.sprint_multiplier = OverworldFootGait.SPRINT_MPS / _motor.move_speed
		elif _is_rochester_world():
			# Preserve the prior ground pace in Rochester's sandbox/editor input context.
			_motor.move_speed = 1.35
			_motor.sprint_multiplier = 4.0 / 1.35
		else:
			_motor.move_speed = MOVE_SPEED
			_motor.sprint_multiplier = SPRINT_MULTIPLIER
		_motor.sprint_stamina_drain = SPRINT_STAMINA_DRAIN
		_motor.speed_mult = WADE_SPEED_MULT if _in_water else 1.0
		_motor.allow_crouch = true
		_motor.sitting = false
	# Quickstride (and any future movement buff) multiplies the resolved speed — applies mounted or on foot.
	_motor.speed_mult *= _magic_kit.speed_mult()
	# Vampirate skill perks (Wrath / Sloth): scale move speed, sprint power/drain, jump height and roll cost.
	# get_mult returns 1.0 when no perk feeds the channel, so this is a no-op until the player invests.
	_motor.speed_mult *= SkillEffects.get_mult(SkillEffectDef.Channel.MOVE_SPEED)
	_motor.sprint_multiplier *= SkillEffects.get_mult(SkillEffectDef.Channel.SPRINT_POWER)
	_motor.sprint_stamina_drain *= SkillEffects.get_mult(SkillEffectDef.Channel.SPRINT_STAMINA)
	_motor.jump_velocity = JUMP_VELOCITY * SkillEffects.get_mult(SkillEffectDef.Channel.JUMP_HEIGHT)
	_motor.roll_stamina_cost = int(round(ROLL_STAMINA_COST * SkillEffects.get_mult(SkillEffectDef.Channel.ROLL_COST)))
	# Cheat: godmode — double move speed + jump height on top of everything else.
	if CheatState.godmode:
		_motor.speed_mult *= 2.0
		_motor.jump_velocity *= 2.0

## Cycles the camera through the V-key view playlist (delegated to PlayerCameraRig): third-person
## ORBIT → top-down isometric RTS → full-map BIRDS_EYE → back to ORBIT. Entering RTS / BIRDS_EYE drops
## the pending auto-center (whose state stays here) so the view doesn't drift mid-switch — the rig
## returns the mode it just entered so this reset matches the former inline _enter_rts / _enter_birds_eye.
func _toggle_camera_mode() -> void:
	var entered: int = _camera_rig.toggle_mode()
	if entered != PlayerCameraRig.CameraMode.ORBIT:
		_auto_center_active = false
		_steady_move_timer = 0.0


## Eases the camera FOV toward the sprint kick while sprinting on foot (orbit view only), back to base
## otherwise — a subtle sense of speed.
func _update_sprint_fov(sprinting: bool, delta: float) -> void:
	if not _camera_rig.is_orbit():
		return
	# Ranged zoom-aim narrows the FOV and takes priority over the sprint kick; otherwise sprint widens it.
	var target_fov: float = CAMERA_FOV_AIM if _aim_zoom_active else (CAMERA_FOV_SPRINT if sprinting else CAMERA_FOV_BASE)
	camera.fov = lerpf(camera.fov, target_fov, CAMERA_FOV_LERP * delta)


# ── Lock-on ───────────────────────────────────────────────────────────────────

## Middle-mouse toggle: drop the current lock, or acquire the best nearby damageable.
func _toggle_lock_on() -> void:
	if _lock_target != null and is_instance_valid(_lock_target):
		_clear_lock_on()
		return
	var t: Node3D = _find_lock_target()
	if t != null:
		_lock_target = t
		_auto_center_active = false


## Drops the lock and restores free movement-facing.
func _clear_lock_on() -> void:
	_lock_target = null
	if _motor != null:
		_motor.facing_mode = CharacterMotor.FacingMode.MOVEMENT


## True while a valid, in-range target is held; clears (and returns false) when it dies or leaves range.
func _update_lock_target() -> bool:
	if _lock_target == null:
		return false
	if not is_instance_valid(_lock_target) \
			or global_position.distance_to(_lock_target.global_position) > LOCK_ON_RANGE * 1.4:
		_clear_lock_on()
		return false
	return true


## The best damageable to lock onto: within LOCK_ON_RANGE, scored by how far in front of the camera it
## is and how close. Returns null when nothing damageable is nearby.
func _find_lock_target() -> Node3D:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return null
	var sphere := SphereShape3D.new()
	sphere.radius = LOCK_ON_RANGE
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.transform = Transform3D(Basis(), global_position)
	params.collision_mask = DAMAGEABLE_MASK
	params.collide_with_bodies = true
	params.collide_with_areas = false
	var cam_fwd: Vector3 = -camera_gimbal.global_basis.z
	cam_fwd.y = 0.0
	cam_fwd = cam_fwd.normalized()
	var best: Node3D = null
	var best_score: float = -1.0e20
	for hit: Dictionary in space.intersect_shape(params, 32):
		var col: Object = hit.get("collider")
		if col == null or not (col is Node3D) or not col.has_method("apply_damage"):
			continue
		var to: Vector3 = (col as Node3D).global_position - global_position
		to.y = 0.0
		var dist: float = to.length()
		if dist < 0.5:
			continue
		# Prefer targets in front of the camera (dot) and closer (distance penalty).
		var score: float = cam_fwd.dot(to / dist) - dist / LOCK_ON_RANGE
		if score > best_score:
			best_score = score
			best = col as Node3D
	return best


# ── Coconut stun + felled-tree auto-harvest (3rd-pass) ──────────────────────────────────────────────

## Stuns the player for `duration`s (a coconut to the head): freezes input + movement and plays the
## hit-react clip. Public so PalmFallingCoconut can call it on a head impact.
func apply_stun(duration: float = 1.0) -> void:
	_stun_timer = maxf(_stun_timer, duration)
	_cancel_attacks()
	_set_blocking(false)
	_stop_auto_harvest()
	# A bonk mid-climb knocks the player off the trunk (the stun path runs gravity, so they fall).
	if _climbing:
		_exit_climb()
	if _animator != null:
		_animator.request_action(HumanoidClipMap.HIT, duration)


## Begins auto-harvesting `target` (a felled tree): the player roots in place and loops the chop swing.
func _start_auto_harvest(target: Node3D) -> void:
	_auto_harvest_target = target
	_auto_harvest_timer = 0.0   # first swing lands immediately


## Stops auto-harvesting and drops the chop loop.
func _stop_auto_harvest() -> void:
	_auto_harvest_target = null
	if _animator != null:
		_animator.clear_loop_action()


## Per-frame auto-harvest: roots the player, loops the chop animation, and applies one chop per swing to
## the felled tree until it's consumed. Exits if the target is gone / cleared or the player moves away.
func _tick_auto_harvest(delta: float) -> void:
	var t: Node3D = _auto_harvest_target
	if t == null or not is_instance_valid(t) or not WorldHarvest.is_harvestable(t) or _wants_to_move():
		_stop_auto_harvest()
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_drive_animator(delta)
		return
	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if _animator != null and not _animator.set_loop_action(HumanoidClipMap.CHOP):
		_animator.set_loop_action(HumanoidClipMap.ATTACK)   # fallback if the rig lacks the chop clip
	_auto_harvest_timer -= delta
	if _auto_harvest_timer <= 0.0:
		_auto_harvest_timer = AUTO_HARVEST_SWING
		# Chop for the SAME amount a fast attack would (chop_power-scaled by the equipped weapon), so [E]
		# auto-harvest and manual swinging deal identical wood damage per hit.
		WorldHarvest.chop(t, OverworldMelee.wood_chop_amount(), self)
		# Harvest completion: that swing may have consumed the log (it's now gone / non-harvestable).
		# Stop here so the chop loop is cleared THIS frame instead of looping on into the next.
		if not is_instance_valid(t) or not WorldHarvest.is_harvestable(t):
			_stop_auto_harvest()
			_drive_animator(delta)
			return
	_drive_animator(delta)


## True when the player is feeding any movement input (cancels auto-harvest by walking away). Reads the
## same WASD-or-arrow input as locomotion so the chop loop reliably drops the moment the player steps off.
func _wants_to_move() -> bool:
	return _read_move_input().length_squared() > 0.0


## The nearest FELLED harvestable within HARVEST_REACH (for the E-to-auto-harvest affordance), or null.
func _find_felled_harvest_target() -> Node3D:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return null
	var sphere := SphereShape3D.new()
	sphere.radius = HARVEST_REACH
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = sphere
	params.transform = Transform3D(Basis(), global_position)
	params.collision_mask = DAMAGEABLE_MASK
	params.collide_with_bodies = true
	params.collide_with_areas = false
	var best: Node3D = null
	var best_d: float = 1.0e20
	for hit: Dictionary in space.intersect_shape(params, 16):
		var col: Object = hit.get("collider")
		if col == null or not (col is Node3D):
			continue
		if not WorldHarvest.is_harvestable(col) or not WorldHarvest.is_felled_or_felling(col as Node3D):
			continue
		var d: float = global_position.distance_to((col as Node3D).global_position)
		if d < best_d:
			best_d = d
			best = col as Node3D
	return best


## Eases the camera to keep the locked target framed: the gimbal looks from the player toward the
## target. (+PI because the camera looks down its −Z — same convention as the auto-center fix.)
func _frame_lock_camera(delta: float) -> void:
	if not is_instance_valid(_lock_target):
		return
	var to: Vector3 = _lock_target.global_position - global_position
	to.y = 0.0
	if to.length_squared() < 0.0001:
		return
	var want: float = atan2(to.x, to.z) + PI
	camera_gimbal.rotation.y = lerp_angle(camera_gimbal.rotation.y, want, LOCK_ON_LERP * delta)
	_auto_center_active = false


# ── Mantle / vault ────────────────────────────────────────────────────────────

## If the player faces a waist-to-chest-high ledge with clear standing room on top, begins a mantle
## (sets _mantle_from/_mantle_to/_mantle_timer) and returns true. Three raycasts: a wall ahead, the
## ledge top above it (within the climb height band), and headroom to stand. Returns false otherwise.
func _start_mantle_if_possible() -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return false
	var fwd: Vector3 = Vector3(sin(player_model.rotation.y), 0.0, cos(player_model.rotation.y))
	var feet_y: float = global_position.y - PLAYER_FOOT_OFFSET
	# 1) A wall/obstacle ahead — probed near SHIN height so even a low (waist-high) ledge is caught.
	# (Chest height would miss anything shorter than the player's chest, i.e. most vaultable ledges.)
	var shin: Vector3 = Vector3(global_position.x, feet_y + 0.35, global_position.z)
	if space.intersect_ray(_ray(shin, shin + fwd * MANTLE_REACH)).is_empty():
		return false
	# 2) The ledge top ahead, found by casting straight down from above the lip through to the feet, so
	# the whole MANTLE_MIN..MAX climb band is covered.
	var probe: Vector3 = global_position + fwd * MANTLE_REACH + Vector3(0.0, MANTLE_MAX_HEIGHT + 0.3, 0.0)
	var ledge: Dictionary = space.intersect_ray(_ray(probe, Vector3(probe.x, feet_y - 0.1, probe.z)))
	if ledge.is_empty():
		return false
	var top: Vector3 = ledge["position"]
	var rise: float = top.y - feet_y
	if rise < MANTLE_MIN_HEIGHT or rise > MANTLE_MAX_HEIGHT:
		return false
	# 3) Headroom: a standing spot just past the lip must be clear.
	var stand: Vector3 = Vector3(top.x, top.y, top.z) + fwd * 0.3
	if not space.intersect_ray(_ray(stand + Vector3(0.0, 0.1, 0.0), stand + Vector3(0.0, 1.6, 0.0))).is_empty():
		return false
	_mantle_from = global_position
	_mantle_to = stand + Vector3(0.0, PLAYER_FOOT_OFFSET, 0.0)   # body centre rests a foot-offset above the surface
	_mantle_timer = MANTLE_TIME
	velocity = Vector3.ZERO
	if _animator != null:
		_animator.request_action(HumanoidClipMap.JUMP, MANTLE_TIME)   # no dedicated mantle clip — reuse JUMP
	return true


## Advances an in-progress mantle: eases the body along the validated up-and-over path, then settles.
func _advance_mantle(delta: float) -> void:
	_mantle_timer = maxf(_mantle_timer - delta, 0.0)
	var t: float = 1.0 - (_mantle_timer / MANTLE_TIME)
	global_position = _mantle_from.lerp(_mantle_to, smoothstep(0.0, 1.0, t))
	velocity = Vector3.ZERO


## A world-layer ray query that excludes the player body. Helper for the mantle probes.
func _ray(from: Vector3, to: Vector3) -> PhysicsRayQueryParameters3D:
	var q := PhysicsRayQueryParameters3D.create(from, to, MANTLE_MASK)
	q.exclude = [get_rid()]
	return q


# ── Climbing (palm trunks) ────────────────────────────────────────────────────

## Latches onto `palm` at curve param `t` and enters climb mode: attacks/guard cancelled, gravity
## suspended (the body is placed kinematically each frame by _process_climb). The orbit angle keeps
## the player's current side of the trunk so the latch doesn't teleport them around it.
func _enter_climb(palm: Node3D, t: float) -> void:
	_cancel_attacks()
	_set_blocking(false)
	_stop_auto_harvest()
	_climbing = true
	_climb_palm = palm
	_climb_t = clampf(t, 0.0, 1.0)
	velocity = Vector3.ZERO
	floor_snap_length = 0.0
	var v: Vector3 = global_position - _climb_axis_point(_climb_t)
	v.y = 0.0
	if v.length() < 0.05:
		v = global_position - palm.global_position
		v.y = 0.0
	_climb_yaw = atan2(v.z, v.x) if v.length() > 0.001 else 0.0
	_gate_crown_platforms()   # drop this palm's crown disc immediately (descend-through)


## Detaches from the trunk: gravity resumes and the body falls free (X mid-climb, reaching the
## ground, or the climbed palm being felled / freed out from under us).
func _exit_climb() -> void:
	_climbing = false
	_climb_palm = null
	floor_snap_length = FLOOR_SNAP_LENGTH
	velocity = Vector3.ZERO
	_gate_crown_platforms()


## Climbed past the crown: seat the player standing on the crown platform and leave climb mode
## (the gating pass runs immediately so the disc is solid before the next physics step).
func _top_out() -> void:
	var axis: Vector3 = _climb_axis_point(1.0)
	_climbing = false
	_climb_palm = null
	floor_snap_length = FLOOR_SNAP_LENGTH
	velocity = Vector3.ZERO
	global_position = axis + Vector3.UP * (PalmMeshBuilder.CROWN_PLATFORM_LIFT \
			+ PalmMeshBuilder.CROWN_PLATFORM_HEIGHT * 0.5 + PLAYER_FOOT_OFFSET + 0.05)
	_gate_crown_platforms()


## One climbing step: W/S ascend/descend along the trunk's curved centreline (CLIMB_SPEED — slower
## than walking), A/D orbit around it, the body held at CLIMB_BODY_GAP off the tapering trunk
## surface and faced into it. Top: ascending past t=1 seats the player on the crown platform.
## Bottom: descending past t=0 (the trunk base is at ground level) releases to a step-off. The palm
## being felled or freed mid-climb releases to a fall.
func _process_climb(delta: float) -> void:
	var trunk: MeshInstance3D = _climb_trunk()
	if trunk == null or WorldHarvest.is_felled_or_felling(_climb_palm):
		_exit_climb()
		return
	var input_dir: Vector2 = _read_move_input()
	var up_input: float = -input_dir.y   # W = up the trunk, S = down
	var trunk_len: float = maxf(trunk.scale.y, 0.5)
	_climb_t += up_input * CLIMB_SPEED * delta / trunk_len
	_climb_yaw -= input_dir.x * CLIMB_ORBIT_SPEED * delta
	if _climb_t >= 1.0 and up_input > 0.0:
		_top_out()
		return
	if _climb_t <= 0.0 and up_input < 0.0:
		_exit_climb()
		return
	_climb_t = clampf(_climb_t, 0.0, 1.0)
	var axis: Vector3 = _climb_axis_point(_climb_t)
	var surface_r: float = lerpf(PalmMeshBuilder.TRUNK_BOTTOM_R, PalmMeshBuilder.TRUNK_TOP_R, _climb_t) \
			* maxf(trunk.scale.x, 0.01) + CLIMB_BODY_GAP
	var radial: Vector3 = Vector3(cos(_climb_yaw), 0.0, sin(_climb_yaw))
	global_position = axis + radial * surface_r
	velocity = Vector3.ZERO
	# Face into the trunk (model forward = (sin yaw, cos yaw), so aim it along -radial).
	player_model.rotation.y = atan2(-radial.x, -radial.z)


## The climbed palm's Trunk MeshInstance3D — its scale carries the real thickness (x) + length (y).
## Null when the palm is gone (chunk unload / chopped away).
func _climb_trunk() -> MeshInstance3D:
	if _climb_palm == null or not is_instance_valid(_climb_palm):
		return null
	return _climb_palm.get_node_or_null("Trunk") as MeshInstance3D


## World-space point on the climbed trunk's centreline at curve param `t` (PalmMeshBuilder's
## lower-third-bend curve × the trunk's grown (r, len, r) scale, through the palm's transform).
func _climb_axis_point(t: float) -> Vector3:
	var trunk: MeshInstance3D = _climb_trunk()
	var variant: int = int(_climb_palm.get_meta(PalmMeshBuilder.PALM_VARIANT_META, 0))
	var r: float = trunk.scale.x if trunk != null else 1.0
	var trunk_len: float = trunk.scale.y if trunk != null else 4.0
	return _climb_palm.to_global(PalmMeshBuilder.curve_point(variant, t) * Vector3(r, trunk_len, r))


## The curve param matching the player's current height on `palm`, so X latches on in place.
func _climb_t_for_height(palm: Node3D) -> float:
	var trunk: MeshInstance3D = palm.get_node_or_null("Trunk") as MeshInstance3D
	var trunk_len: float = maxf(trunk.scale.y if trunk != null else 4.0, 0.5)
	return clampf(palm.to_local(global_position).y / trunk_len, 0.02, 0.95)


## The nearest standing palm trunk within CLIMB_REACH of the body, or null. Palms live on the
## damageable layer and carry PALM_MESH_META (clustered splits included); felled / felling ones
## (and felled-log segments, which lack the meta) don't climb.
func _find_climbable_palm() -> Node3D:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return null
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = CLIMB_REACH
	q.shape = sph
	q.transform = Transform3D(Basis(), global_position)
	q.collision_mask = DAMAGEABLE_MASK
	q.exclude = [get_rid()]
	var best: Node3D = null
	var best_d: float = INF
	for hit: Dictionary in space.intersect_shape(q, 12):
		var palm: Node3D = hit.get("collider") as Node3D
		if palm == null or not palm.has_meta(PalmMeshBuilder.PALM_MESH_META):
			continue
		if WorldHarvest.is_felled_or_felling(palm):
			continue
		var d: float = (palm.global_position - global_position).length_squared()
		if d < best_d:
			best_d = d
			best = palm
	return best


## One-way crown platforms: Godot 3D has no one-way collision, so the palm crown discs (added
## DISABLED by PalmMeshBuilder) are enabled here only while the player's FEET are above the disc
## and this palm isn't being climbed or already felled — walk/fall onto a crown from above and
## it's solid; approach from below (climbing through the fronds, or descending after X on the
## crown) and it doesn't exist. Discs that leave range are re-disabled. Also records the crown
## being stood on (_crown_stand_palm) for the X drop-through.
func _gate_crown_platforms() -> void:
	_crown_gate_timer = CROWN_GATE_INTERVAL
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var previous: Array[CollisionShape3D] = _gated_crowns
	_gated_crowns = []
	_crown_stand_palm = null
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = CROWN_GATE_RANGE
	q.shape = sph
	q.transform = Transform3D(Basis(), global_position)
	q.collision_mask = DAMAGEABLE_MASK
	q.exclude = [get_rid()]
	var feet_y: float = global_position.y - PLAYER_FOOT_OFFSET
	for hit: Dictionary in space.intersect_shape(q, 16):
		var palm: Node3D = hit.get("collider") as Node3D
		if palm == null or not palm.has_meta(PalmMeshBuilder.PALM_MESH_META):
			continue
		var disc: CollisionShape3D = palm.get_node_or_null(
				PalmMeshBuilder.CROWN_PLATFORM_NAME) as CollisionShape3D
		if disc == null:
			continue
		_gated_crowns.append(disc)
		var top_y: float = disc.global_position.y + PalmMeshBuilder.CROWN_PLATFORM_HEIGHT * 0.5
		var above: bool = feet_y >= top_y - 0.1
		var climbing_this: bool = _climbing and _climb_palm == palm
		disc.disabled = not above or climbing_this or WorldHarvest.is_felled_or_felling(palm)
		# Standing on this crown? (solid disc, on the floor, feet at its top, inside its footprint)
		if not disc.disabled and is_on_floor() and absf(feet_y - top_y) < 0.5:
			var flat: Vector2 = Vector2(global_position.x - disc.global_position.x,
					global_position.z - disc.global_position.z)
			var cyl: CylinderShape3D = disc.shape as CylinderShape3D
			if cyl != null and flat.length() <= cyl.radius + 0.3:
				_crown_stand_palm = palm
	# Discs that left the gating range stay one-way: re-disable them.
	for disc: CollisionShape3D in previous:
		if is_instance_valid(disc) and not _gated_crowns.has(disc):
			disc.disabled = true


## The camera_rotate_left / camera_rotate_right actions orbit the camera left / right around the
## player at a steady rate while held — a keyboard alternative to mouse-look that works in both the
## third-person orbit and the top-down isometric (RTS) view (RTS suppresses mouse-look but still
## allows these turns). Both ship UNBOUND (the old hard-wired Q/E collided with Interact and the
## CyberGIRL tab keys); the player binds them in the pause menu's Controls panel. A deliberate
## keyboard turn defers auto-center the same way mouse-look does, so the orbit camera holds the new
## angle instead of being dragged straight back toward the player's heading.
func _apply_keyboard_camera_rotation(delta: float) -> void:
	var rotate_dir: float = 0.0
	if Input.is_action_pressed("camera_rotate_left"):
		rotate_dir += 1.0
	if Input.is_action_pressed("camera_rotate_right"):
		rotate_dir -= 1.0
	if rotate_dir == 0.0:
		return
	camera_gimbal.rotation.y += rotate_dir * CAMERA_KEY_ROTATE_SPEED * delta
	_auto_center_active = false
	_steady_move_timer = 0.0
	_mouse_cooldown = MOUSE_ACTIVE_COOLDOWN


## Build-mode input: with the cursor freed for placement, the normal raw-motion free-look
## is suppressed, so the camera is instead orbited by dragging with the MIDDLE mouse button
## (left/right stay free for the build tools). Space toggles a gravity-free fly mode so the
## player can soar over the map to place things from above.
func _handle_build_input(event: InputEvent) -> void:
	if event.is_action_pressed("build_fly_toggle"):
		_toggle_fly_mode()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		# With the cursor CAPTURED (no build menu open) mouse motion drives normal free-look, like
		# regular play. With it FREED (a menu panel is open) the cursor is for the UI, so only look
		# while MIDDLE is held. (BuildModeController owns the captured/free state — _sync_build_cursor.)
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			camera_gimbal.rotation.y -= event.relative.x * MOUSE_SENSITIVITY
			camera_arm.rotation.x = clampf(
				camera_arm.rotation.x - event.relative.y * MOUSE_SENSITIVITY,
				deg_to_rad(CAMERA_PITCH_MIN),
				deg_to_rad(CAMERA_PITCH_MAX)
			)
			# Keep the lerp target synced so the pitch doesn't spring back next frame.
			_camera_rig.set_target_pitch(camera_arm.rotation.x)
			_mouse_cooldown = MOUSE_ACTIVE_COOLDOWN


## Toggles build-mode fly: gravity is disabled and movement becomes full 3D (camera forward
## includes pitch, plus the fly_up / fly_down actions, default R / F). Floor-snap is suspended
## while soaring so the body doesn't get yanked back to the ground. (The defaults are R/F rather
## than E/Q so the fly controls never collide with E = "interact" near a terminal/chest.)
func _toggle_fly_mode() -> void:
	_fly_mode = not _fly_mode
	if _fly_mode:
		floor_snap_length = 0.0
		velocity = Vector3.ZERO
	else:
		floor_snap_length = FLOOR_SNAP_LENGTH


## Lands the player if they're in cheat flight — called when godmode is switched off so they don't stay
## stuck aloft with no way to toggle down (the space→fly binding only exists while godmode is on).
func exit_fly() -> void:
	if _fly_mode:
		_toggle_fly_mode()


## Reads movement into a normalized 2D vector (y = forward/back, x = left/right). Shared by the
## walking and flying movement paths. The move_* actions are remappable (KeybindManager); the
## built-in ui_* arrow actions stay wired as a fixed secondary so the arrow keys always walk.
func _read_move_input() -> Vector2:
	var input_dir := Vector2.ZERO
	if Input.is_action_pressed("move_forward") or Input.is_action_pressed("ui_up"):
		input_dir.y -= 1.0
	if Input.is_action_pressed("move_backward") or Input.is_action_pressed("ui_down"):
		input_dir.y += 1.0
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("ui_left"):
		input_dir.x -= 1.0
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("ui_right"):
		input_dir.x += 1.0
	return input_dir.normalized()


## True when the player is in a state where a left-mouse attack (melee swing OR spell cast) is allowed:
## on foot, not in a menu / build mode / water / flight / mount, not blocking, not mid-roll. Gates both
## the input and the per-frame ticks.
func _can_attack() -> bool:
	return _input_enabled and not _build_mode and not _blocking \
		and _mounted_horse == null and _mounted_boat == null \
		and not _swimming and not _fly_mode and not _climbing \
		and _melee != null and (_motor == null or not _motor.is_rolling())


## True when the Mage Staff is the equipped weapon — left-mouse then casts spells instead of swinging.
func _staff_equipped() -> bool:
	return EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED) == OverworldMagic.STAFF_ITEM \
		or EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON) == OverworldMagic.STAFF_ITEM


## True when ANY spell is equipped — the Mage Staff OR a hand spell (SPELL_RIGHT / SPELL_LEFT). Locks combat
## to the magic system: melee punch + shield block are disabled, left-click casts, the crosshair is the circle.
func _any_spell_equipped() -> bool:
	return _staff_equipped() \
		or _has_hand_spell(EquipmentData.Slot.SPELL_RIGHT) \
		or _has_hand_spell(EquipmentData.Slot.SPELL_LEFT)


## The spell id left-click casts through OverworldMagic: a hand spell (right preferred, else left), else &""
## for the staff (which fires its built-in bolt).
func _active_spell_id() -> StringName:
	if _has_hand_spell(EquipmentData.Slot.SPELL_RIGHT):
		return StringName(EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_RIGHT))
	if _has_hand_spell(EquipmentData.Slot.SPELL_LEFT):
		return StringName(EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_LEFT))
	return &""


## True when a ranged weapon (firearm / bow) is the equipped weapon — gates the reload action + aim reticle.
func _ranged_equipped() -> bool:
	if not RangedConstants.RANGED_ENABLED:
		return false
	var id: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED)
	if id == "":
		id = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON)
	if id == "":
		return false
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(id))
	return bp != null and RangedConstants.is_ranged_family(bp.weapon_type)



## Drops the equipped weapon (a blueprint / ranged instance) into the world as a WorldDroppedItem pickup,
## unequipping it and removing it from inventory. Built-in props (book / staff / shields) are not droppable.
func _drop_equipped_weapon() -> void:
	var slot: int = EquipmentData.Slot.TWO_HANDED
	var id: String = EquipmentMgr.equipped_in_slot(slot)
	if id == "":
		slot = EquipmentData.Slot.WEAPON
		id = EquipmentMgr.equipped_in_slot(slot)
	if id == "" or not WeaponBlueprintRegistry.is_blueprint(StringName(id)):
		return
	EquipmentMgr.unequip_slot(slot)
	InventoryManager.remove_item(id, 1)
	_spawn_dropped_weapon(id)


## Spawns a WorldDroppedItem holding `item_id` a step in front of the player, parented to the world root.
func _spawn_dropped_weapon(item_id: String) -> void:
	var world: Node = get_parent()
	if world == null:
		return
	var item: WorldDroppedItem = WorldDroppedItem.new()
	item.setup(item_id)
	world.add_child(item)
	var fwd: Vector3 = Vector3.FORWARD
	if player_model != null:
		fwd = Vector3(sin(player_model.rotation.y), 0.0, cos(player_model.rotation.y))
	item.global_position = global_position + fwd * 1.0 + Vector3(0.0, 0.2, 0.0)


## Faces the model toward the camera's flat forward, so an attack / spell lands where the player looks.
func _face_camera_forward() -> void:
	player_model.rotation.y = _camera_flat_yaw()


## The yaw (model rotation.y) that faces the camera's flat forward direction; the current model yaw when
## the camera has no usable horizontal forward. Shared by _face_camera_forward and the stance strafe-lock.
func _camera_flat_yaw() -> float:
	var fwd: Vector3 = -camera_gimbal.global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 0.001:
		return atan2(fwd.x, fwd.z)
	return player_model.rotation.y


## Cancels any in-progress melee swing AND spell charge (whichever combat mode is live). Called on
## state changes that should interrupt combat: rolling, swimming, boating, flying, blocking, a weapon
## swap, or a menu taking input.
func _cancel_attacks() -> void:
	# Cancel BOTH hands so a roll / swim / menu can't strand a charging off-hand spell orb or a queued swing.
	if _hand_right != null:
		_hand_right.cancel()
	if _hand_left != null:
		_hand_left.cancel()


## True when a two-handed weapon (both hands) is equipped — its left-click drives the weapon and its right
## click keeps the legacy block (melee) / aim-zoom (ranged) behaviour.
func _two_handed_equipped() -> bool:
	return EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED) != ""


## True when the player may raise a block. Block now requires a GUARD: a shield in the off hand, OR a
## two-handed melee weapon (a weapon parry). A bare / sword-only / spell / firearm hand no longer blocks —
## the right mouse button drives the off hand instead. Still gated on foot, not mid-roll / mid-swing.
func _can_block() -> bool:
	if not (_input_enabled and not _build_mode \
			and _mounted_horse == null and _mounted_boat == null \
			and not _swimming and not _fly_mode \
			and _animator != null \
			and not _hand_right.is_attacking() and not _hand_left.is_attacking() \
			and (_motor == null or not _motor.is_rolling())):
		return false
	# A shield in the off hand guards; so does a two-handed MELEE weapon (not a ranged two-hander).
	if _hand_left.resolve_mode() == HandCombat.MODE_SHIELD:
		return true
	if _two_handed_equipped() and not _hand_right.is_ranged():
		return true
	return false


## Enters / leaves the block stance, acting only on the transition: entering cancels any charging /
## queued swing. The held shield POSE + half-speed leg locomotion is applied by the shared upper-body
## stance overlay, driven each frame in _update_stance (the same path the spell charge uses).
func _set_blocking(on: bool) -> void:
	if on == _blocking:
		return
	_blocking = on
	if on:
		_cancel_attacks()


## Drives the shared upper-body stance overlay every frame from the current block / charge state: it
## holds the shield (BLOCK_IDLE) or spell-charge (SPELL_CHARGE) pose on the torso + arms while the legs
## keep their (half-speed) locomotion, foot IK planting them. Eases influence in/out and (re)captures the
## pose whenever the stance turns on or switches between block and charge. Called from _drive_animator so
## it ticks on every movement path (the fade-out still runs after a forced cancel into swim/fly/etc).
func _update_stance(delta: float) -> void:
	if _stance == null or _animator == null:
		return
	# The held upper-body POSE: the shield block, the spell charge, or — while a firearm is out and not
	# mid-shot/reload — the gun-point aim (Idle_Gun_Pointing), held on the arms while the legs walk. The
	# firing / reload one-shot briefly suppresses the gun hold (is_showing_action) so it reads on the arms.
	# Precedence across BOTH hands: a block pose wins, then a spell charge (either hand), then a firearm aim
	# hold (either hand). One shared upper body → last-writer-wins; the other hand's FSM still ticks + fires.
	var want_clip: StringName = &""
	if _blocking:
		want_clip = HumanoidClipMap.BLOCK_IDLE
	elif _hand_right.is_charging() or _hand_left.is_charging():
		want_clip = HumanoidClipMap.SPELL_CHARGE
	elif (_hand_right.firearm_aim_hold() or _hand_left.firearm_aim_hold()) \
			and _camera_rig.is_orbit() and not _swimming and not _fly_mode \
			and _mounted_horse == null and _mounted_boat == null:
		want_clip = HumanoidClipMap.AIM_GUN
	if want_clip != _stance_clip:
		_stance_clip = want_clip
		if want_clip != &"":
			_engage_stance(want_clip)
		else:
			_disengage_stance()
	var target: float = 1.0 if _stance_clip != &"" else 0.0
	_stance.influence = move_toward(_stance.influence, target, STANCE_BLEND_SPEED * delta)
	# Aim pitch: bend the spine toward the look direction so attacks/casts/shots go where the camera looks
	# (all combat modes). Persistent while a firearm is out (aim posture); otherwise only during an actual
	# swing / cast. Independent of the pose hold above, so melee (no hold) still aims up/down.
	# FIREARM FIX: the Idle_Gun_Pointing pose aims the gun DOWN at the floor and reads INVERTED (look down →
	# gun rises to the horizon, look up → gun swings back through the legs). Melee/magic aim the same spine
	# the correct way, so the correction is scoped to firearms only: negate the look pitch (so up = up) and
	# add a level offset that lifts the resting aim from the floor to the horizon. AIM_PITCH_FIREARM_OFFSET
	# is the pose's downward rest angle — tune it in-engine so an idle aim sits on the horizon.
	var aiming: bool = _combat_aiming()
	if not aiming:
		_stance.aim_pitch = 0.0
	elif _aiming_firearm():
		_stance.aim_pitch = -_look_pitch() - AIM_PITCH_FIREARM_OFFSET
	else:
		_stance.aim_pitch = _look_pitch()
	_stance.aim_influence = move_toward(_stance.aim_influence, 1.0 if aiming else 0.0, AIM_PITCH_BLEND_SPEED * delta)
	# The overlay must run while EITHER a pose hold or the aim pitch is in effect.
	_stance.active = _stance.influence > 0.001 or _stance.aim_influence > 0.001
	# Strafe lock: while the stance holds a pose, keep the body facing the camera / aim direction so the
	# movement keys STRAFE (side-step) instead of turning the model toward travel — you keep facing where
	# you aim, the standard aim-strafe feel. (Runs after the motor's own rotation, overriding it.)
	# (While locked on a target the motor's AIM facing already points the body at it — don't override.)
	if _stance_clip != &"" and _lock_target == null:
		player_model.rotation.y = _camera_flat_yaw()


## Downward rest angle of the Idle_Gun_Pointing pose (radians): the firearm aim is lifted by this so an idle
## aim points at the horizon, not the floor. Tune in-engine (a bigger value lifts the resting muzzle higher).
const AIM_PITCH_FIREARM_OFFSET: float = 0.96   # ≈ 55°


## The camera look pitch (radians, + = up) used to aim the upper body / swings, or 0 outside the
## over-the-shoulder orbit view (RTS / birds-eye don't express a look pitch to aim along).
func _look_pitch() -> float:
	return camera_arm.rotation.x if _camera_rig.is_orbit() else 0.0


## True while a firearm is the weapon being aimed (either hand). Scopes the gun-specific aim-pitch fix so
## melee / magic / bow aiming is left untouched.
func _aiming_firearm() -> bool:
	return (_hand_right.is_ranged() and _hand_right.ranged.firearm_equipped()) \
			or (_hand_left.is_ranged() and _hand_left.ranged.firearm_equipped())


## True when the upper body should bend toward the look pitch: on foot in orbit with a firearm out (a
## persistent aim posture), or mid-swing / mid-cast (so that one attack aims where you look).
func _combat_aiming() -> bool:
	if not _input_enabled or _build_mode or not _camera_rig.is_orbit() \
			or _mounted_horse != null or _mounted_boat != null or _swimming or _fly_mode:
		return false
	if _hand_right.is_ranged() or _hand_left.is_ranged():
		return true
	if _hand_right.is_charging() or _hand_left.is_charging():
		return true
	return _hand_right.is_attacking() or _hand_left.is_attacking()


## Captures the held pose for `clip_state` onto the stance overlay and turns on foot IK. Falls back to a
## full-body loop action (the old behaviour: pose only while standing still) when the rig lacks the clip.
func _engage_stance(clip_state: StringName) -> void:
	var captured: bool = _stance.capture(_animator.get_player(), _animator.clip_for(clip_state), 0.0)
	_stance.active = captured
	if captured:
		_animator.clear_loop_action()
		_set_stance_foot_ik(true)
	else:
		_animator.set_loop_action(clip_state)


## Releases the stance: the overlay's influence eases to 0 in _update_stance (then deactivates), the
## fallback loop action is cleared, and the stance-forced foot IK is turned back off.
func _disengage_stance() -> void:
	_animator.clear_loop_action()
	_set_stance_foot_ik(false)


## Turns foot IK on/off FOR THE STANCE only — tracked so it restores cleanly and never fights a future
## globally-enabled IK toggle (set_ik_enabled). No-op when the body has no IK rig.
func _set_stance_foot_ik(on: bool) -> void:
	if _ik == null:
		return
	if on and not _stance_forced_foot_ik:
		_stance_forced_foot_ik = true
		_ik.set_foot_enabled(true)
	elif not on and _stance_forced_foot_ik:
		_stance_forced_foot_ik = false
		_ik.set_foot_enabled(false)


## The aiming reticle the HUD should show this frame (see AimCrosshair): a circle in magic mode (staff
## equipped), a plus-sign in ranged mode (bow / firearm equipped), a triangle in melee / combat mode,
## hidden outside normal on-foot orbit play. Magic takes precedence over ranged (a staff is never both).
func aim_crosshair_mode() -> int:
	if not _crosshair_active():
		return AimCrosshair.MODE_NONE
	return _hand_right.crosshair_mode()


## The OFF-hand (right mouse) combat mode, drawn as a small secondary reticle beside the primary. NONE when
## the off hand is empty or holding a shield (no aim reticle for those). Fed to AimCrosshair.set_modes.
func aim_crosshair_secondary() -> int:
	if not _crosshair_active():
		return AimCrosshair.MODE_NONE
	return _hand_left.crosshair_mode()


## True in normal on-foot orbit play (the only state that shows an aim reticle).
func _crosshair_active() -> bool:
	return _input_enabled and not _build_mode and _camera_rig.is_orbit() \
		and _mounted_horse == null and _mounted_boat == null and not _swimming and not _fly_mode


## The equipped ranged module driving the crosshair (right hand first, then the off hand), or null.
func _active_ranged() -> OverworldRanged:
	if _hand_right.is_ranged():
		return _hand_right.ranged
	if _hand_left.is_ranged():
		return _hand_left.ranged
	return null


## Reload progress 0..1 for the crosshair's donut (0 when no ranged weapon / not reloading). HUD polls this.
func aim_reload_progress() -> float:
	if not _crosshair_active():
		return 0.0
	var r: OverworldRanged = _active_ranged()
	return r.reload_progress() if r != null else 0.0


## True while the equipped ranged weapon is mid-reload (gates the crosshair donut). HUD polls this.
func aim_is_reloading() -> bool:
	if not _crosshair_active():
		return false
	var r: OverworldRanged = _active_ranged()
	return r != null and r.is_reloading()


## Returns true once after a dry fire / misfire (then clears it) — HUD polls this to pulse the red-X.
func consume_aim_dry_fire() -> bool:
	var r: OverworldRanged = _active_ranged()
	return r != null and r.consume_dry_fire()


## Widowmaker fuse: remaining fraction 1→0 for the crosshair's red reversed donut (0 when none armed).
func aim_fuse_progress() -> float:
	if not _crosshair_active():
		return 0.0
	var r: OverworldRanged = _active_ranged()
	return r.fuse_progress() if r != null else 0.0


## True while a hand-cannon fuse is burning down (gates the crosshair's red reversed donut). HUD polls this.
func aim_fuse_active() -> bool:
	if not _crosshair_active():
		return false
	var r: OverworldRanged = _active_ranged()
	return r != null and r.is_fusing()


## The equipped-weapon / ammo readout for the HUD's bottom-left weapon bar (OverworldHUD polls this).
## Returns { name, offhand, is_ranged, loaded, capacity, reserve, reloading, ammo_name }. `name` is the
## primary held weapon (or "Unarmed"); `offhand` is a hand-spell in the other hand (else ""); the ranged
## fields are populated only when a firearm / bow is equipped (from OverworldRanged.hud_ammo()).
func weapon_hud_status() -> Dictionary:
	var out: Dictionary = {
		"name": "", "offhand": "", "is_ranged": false,
		"loaded": 0, "capacity": 0, "reserve": 0, "reloading": false, "ammo_name": "",
	}
	var two: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED)
	var main: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON)
	var spell_r: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_RIGHT)
	var spell_l: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_LEFT)
	var primary_id: String = two if two != "" else (main if main != "" else spell_r)
	out["name"] = _weapon_display_name(primary_id, primary_id != "" and primary_id == spell_r)
	# A hand-spell in the OTHER hand reads as the off-hand weapon (dual-wielded spells).
	if spell_l != "" and spell_l != primary_id:
		out["offhand"] = _weapon_display_name(spell_l, true)
	if _ranged != null and _ranged_equipped():
		out["is_ranged"] = true
		var a: Dictionary = _ranged.hud_ammo()
		out["loaded"] = int(a.get("loaded", 0))
		out["capacity"] = int(a.get("capacity", 0))
		out["reserve"] = int(a.get("reserve", 0))
		out["reloading"] = bool(a.get("reloading", false))
		out["ammo_name"] = String(a.get("ammo_name", ""))
	return out


## The display name of a held item for the weapon bar: a SpellData name when `is_spell`, else the
## ItemDatabase item name (covers weapons, the staff / book / scroll, and forged-blueprint instances).
## "Unarmed" for an empty hand.
func _weapon_display_name(item_id: String, is_spell: bool) -> String:
	if item_id == "":
		return "Unarmed"
	if is_spell and SpellData.is_spell(item_id):
		return SpellData.get_display_name(item_id)
	var item: Dictionary = ItemDatabase.get_item(item_id)
	return String(item.get("name", item_id)) if not item.is_empty() else item_id


## The magic cost that would be spent if the player released the cast right now (drives the HUD magic
## bar's flash preview), or -1 when no spell is charging.
func magic_cast_preview() -> int:
	if _magic != null and _magic.is_charging():
		return _magic.current_cost()
	if _magic_l != null and _magic_l.is_charging():
		return _magic_l.current_cost()
	return -1


## True while the player holds a block. Damage mitigation hook for a future incoming-damage pipeline.
func is_blocking() -> bool:
	return _blocking


## The player's current high-level movement state (see MovementState). Classified in priority order from
## the mode flags — the single place that names "what owns the body right now".
func movement_state() -> int:
	if _build_mode:
		return MovementState.BUILD
	if _mantle_timer > 0.0:
		return MovementState.MANTLING
	if _climbing:
		return MovementState.CLIMBING
	if _fly_mode:
		return MovementState.FLYING
	if _mounted_boat != null:
		return MovementState.BOATING
	if _swimming:
		return MovementState.SWIMMING
	if _mounted_horse != null:
		return MovementState.MOUNTED
	if _motor != null and _motor.is_rolling():
		return MovementState.ROLLING
	if _lock_target != null:
		return MovementState.LOCKED_ON
	if _blocking or (_hand_right != null and _hand_right.is_charging()) \
			or (_hand_left != null and _hand_left.is_charging()):
		return MovementState.STANCE
	if not is_on_floor():
		return MovementState.AIRBORNE
	return MovementState.GROUNDED


## True when the spell equipped in `slot` (SPELL_RIGHT / SPELL_LEFT) is a castable SpellData spell.
func _has_hand_spell(slot: int) -> bool:
	return SpellData.is_spell(EquipmentMgr.equipped_in_slot(slot))


## Dispatches a cast spell to its runtime effect (re-casting refreshes that effect's timer).
func _activate_spell(spell_id: String) -> void:
	var spell: Dictionary = SpellData.get_spell(spell_id)
	match SpellData.get_effect(spell_id):
		SpellData.Effect.MAGELIGHT:
			_magic_kit.start(self, SpellData.get_duration(spell_id), SpellData.get_color(spell_id))
		SpellData.Effect.HEAL:
			_magic_kit.start_heal(player_model, SpellData.get_duration(spell_id), float(spell.get("potency", 10)))
		SpellData.Effect.QUICKSTRIDE:
			_magic_kit.start_quickstride(SpellData.get_duration(spell_id), float(spell.get("speed_mult", 2.0)))


## Advances the active overworld spell effects each frame (Magelight orb hover/expiry, Heal-over-time +
## green glow, Quickstride countdown) via the magic kit, and applies the heal HP the kit accrued this
## frame. The Quickstride speed multiplier is read back in _configure_motor_for_context.
func _update_spell_effects(delta: float) -> void:
	var heal_hp: int = _magic_kit.tick(delta)
	if heal_hp > 0:
		PlayerVitals.heal(heal_hp)


## Gravity-free flight step (build mode only). Movement is relative to the full camera
## basis so looking up/down flies up/down; R/F add explicit vertical, Shift sprints.
func _process_fly(delta: float) -> void:
	var input_dir := _read_move_input()
	var lift: float = 0.0
	if Input.is_action_pressed("fly_up"):
		lift += 1.0
	if Input.is_action_pressed("fly_down"):
		lift -= 1.0

	var move := Vector3.ZERO
	if input_dir.length_squared() > 0.01:
		# Full (un-flattened) camera basis so flight follows where the camera looks.
		var forward := -camera.global_basis.z
		var right := camera.global_basis.x
		move = forward * (-input_dir.y) + right * input_dir.x
	move.y += lift

	var speed := MOVE_SPEED
	if Input.is_action_pressed("sprint"):
		speed *= SPRINT_MULTIPLIER

	if move.length_squared() > 0.0:
		velocity = move.normalized() * speed
		# Face horizontal travel so the model doesn't drift sideways while flying.
		var flat := Vector2(move.x, move.z)
		if flat.length_squared() > 0.001:
			player_model.rotation.y = lerp_angle(
				player_model.rotation.y, atan2(move.x, move.z), ROTATION_SPEED * delta
			)
	else:
		velocity = Vector3.ZERO

	move_and_slide()


## Feeds the current movement state to the body's HumanoidAnimator so the GLB character plays the
## matching baked clip (idle/walk/run, crouch/swim variants, jump/fall when the rig has them), and
## ticks foot IK when enabled. Called from every movement path (ground / swim / fly / roll). No-op for
## the procedural placeholder body, which has no animator.
func _drive_animator(delta: float) -> void:
	if _motor == null:
		return
	# The motor relays the crouch/swim/sit flags to the animator and ticks it from the body velocity;
	# the overworld owns the swim/sit context, so set those before driving. IK ticks after the animator.
	_motor.swimming = _swimming
	_motor.sitting = _mounted_horse != null
	_motor.boating = _mounted_boat != null   # steering a ship → the lantern idle (see HumanoidAnimator)
	if _animator != null:
		if _is_overworld_layer():
			if _overworld_profile_animator != _animator:
				_animator.configure_locomotion(2.4, OverworldFootGait.WALK_MPS, OverworldFootGait.JOG_MPS)
				_overworld_profile_animator = _animator
		elif _overworld_profile_animator == _animator:
			# The shell keeps the same player across maps. Only restore an animator we changed.
			_animator.configure_locomotion(HumanoidAnimator.WALK_RUN_THRESHOLD,
				HumanoidAnimator.NOMINAL_WALK_SPEED,HumanoidAnimator.NOMINAL_RUN_SPEED)
			_overworld_profile_animator = null
	_motor.sync_animator(delta)
	if _ik != null:
		_ik.tick(delta)
	# Hold the shield / spell pose on the upper body over the locomotion the motor just drove (ticked
	# here so its fade-out still runs on the swim / fly / boat paths after a forced cancel).
	_update_stance(delta)


## The horizontal direction a roll should travel: the camera-relative move input when one is held,
## otherwise the model's current facing. Always normalized and flat (y = 0).
func _roll_direction() -> Vector3:
	var input_dir := _read_move_input()
	if input_dir.length_squared() > 0.01:
		var forward := -camera_gimbal.global_basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var right := camera_gimbal.global_basis.x
		right.y = 0.0
		right = right.normalized()
		return (forward * (-input_dir.y) + right * input_dir.x).normalized()
	# No input: roll forward along the model's current heading (model faces -Z at yaw 0).
	return Vector3(sin(player_model.rotation.y), 0.0, cos(player_model.rotation.y))


## Toggles the optional IK features on the player rig (both off by default for the integrated-GPU
## budget). head = head look-at; foot = ground-conforming foot placement. No-op when the current body
## has no skeleton (the procedural placeholder). Exposed for a future pause-menu Video toggle.
func set_ik_enabled(head: bool, foot: bool) -> void:
	if _ik == null:
		return
	_ik.set_look_enabled(head)
	_ik.set_foot_enabled(foot)


## The head's current depth below the water surface (0 when not submerged) — the screen-tint
## consumer (OverworldHUD) reads this each frame for the fade intensity.
func underwater_depth() -> float:
	return _underwater_depth


## Updates the underwater state, emitting underwater_changed only on the enter/exit transition.
## Depth is refreshed on every call so a continuous reader sees the live dive depth.
func _set_underwater(on: bool, depth: float) -> void:
	_underwater_depth = depth if on else 0.0
	if on == _underwater:
		return
	_underwater = on
	underwater_changed.emit(on, _underwater_depth)


## Samples the water surface under the player and classifies the contact: sets `_in_water`
## (feet submerged → wading or swimming) and `_swimming` (water too deep to stand). The
## water surface is queried through WaterSurface so it matches the drawn water on both the
## finite and infinite maps. Cleared in build/fly mode or when there is no active terrain.
func _evaluate_water() -> void:
	_in_water = false
	_swimming = false
	if _build_mode or _fly_mode:
		return
	if MapContext.instance == null:
		return
	var wx: float = global_position.x
	var wz: float = global_position.z
	# CLASSIFY against the STILL waterline (base_level_at), not the wave-displaced surface: a passing
	# crest / rogue swell must never flip the player out of "swimming" (which is what let them float up
	# and skate on the surface). The DISPLACED surface (level_at) still drives the visual bob target.
	var still_y: float = WaterSurface.base_level_at(wx, wz)
	if not WaterSurface.has_water(still_y):
		return
	var ground_y: float = WaterSurface.bed_level_at(wx, wz)
	var column: float = still_y - ground_y        # still-line water depth (doesn't flicker with the swell)
	if column <= 0.0:
		return
	_water_surface_y = WaterSurface.level_at(wx, wz)   # displaced surface — the bob target for _process_swim
	var feet_y: float = global_position.y - PLAYER_FOOT_OFFSET
	var submersion: float = still_y - feet_y      # how deep the feet sit below the still surface
	_in_water = submersion > WATER_ENTER_DEPTH
	# Swim once the water is too deep to stand in (head would submerge) AND the body is at or
	# below the surface — so standing on a high bank beside a deep pool doesn't trigger it.
	var body_at_surface: bool = global_position.y < still_y + 0.5
	_swimming = _in_water and body_at_surface and column >= SWIM_STAND_DEPTH


## Buoyant swimming step. Movement is full camera-relative 3D (any direction within the
## water) at a slowed swim speed; an idle/level swimmer floats up to rest at the surface,
## Jump boosts upward (to surface or climb out), and looking down dives. While the head is
## underwater the breath drain spends stamina, then — once it is empty — chips at health.
func _process_swim(delta: float) -> void:
	var surface_y: float = _water_surface_y

	# Drowning: only while the head is actually below the surface (diving). Regen is paused
	# so the drain can deplete the pool instead of being cancelled by the steady refill.
	var head_y: float = global_position.y + HEAD_TOP_OFFSET
	var underwater: bool = surface_y > head_y
	PlayerVitals.set_regen_suppressed(underwater)
	_set_underwater(underwater, maxf(0.0, surface_y - head_y))
	if underwater:
		_breath_accum += SWIM_DRAIN_PER_SEC * delta
		var whole: int = int(_breath_accum)
		if whole > 0:
			_breath_accum -= float(whole)
			if PlayerVitals.current_stamina >= whole:
				PlayerVitals.spend_stamina(whole)
			else:
				# Spend whatever stamina is left, then drown the remainder out of health.
				var deficit: int = whole - PlayerVitals.current_stamina
				if PlayerVitals.current_stamina > 0:
					PlayerVitals.spend_stamina(PlayerVitals.current_stamina)
				PlayerVitals.damage(deficit)
	else:
		_breath_accum = 0.0

	# Direction: full camera basis so looking up/down swims up/down through the water.
	var input_dir := _read_move_input()
	var move := Vector3.ZERO
	if input_dir.length_squared() > 0.01:
		var forward := -camera.global_basis.z
		var right := camera.global_basis.x
		move = forward * (-input_dir.y) + right * input_dir.x
	var ascend: float = 1.0 if Input.is_action_pressed("jump") else 0.0

	# Lust "Siren's Grace / Tidecaller / Depths Denizen" scale swim speed (SWIM_SPEED channel; ×1.0 with no perk).
	var speed: float = SWIM_SPEED * SkillEffects.get_mult(SkillEffectDef.Channel.SWIM_SPEED)
	if Input.is_action_pressed("sprint"):
		speed *= SWIM_SPRINT_MULT

	var target_y: float = surface_y - SWIM_FLOAT_DEPTH
	if move.length_squared() < 0.01 and ascend == 0.0:
		# Idle: bob up and rest at the surface.
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y = clampf((target_y - global_position.y) * SWIM_BUOYANCY, -SWIM_SPEED, SWIM_SPEED)
	else:
		var v: Vector3 = move.normalized() * speed if move.length_squared() > 0.0 else Vector3.ZERO
		v.y += ascend * SWIM_ASCEND_SPEED
		# Stay at the surface while swimming level; only an explicit dive (looking down) or
		# nothing-pressed sink takes you under.
		if absf(move.y) < 0.05 and ascend == 0.0:
			v.y += clampf((target_y - global_position.y) * SWIM_BUOYANCY, -SWIM_SPEED, SWIM_SPEED)
		velocity = v
		var flat := Vector2(move.x, move.z)
		if flat.length_squared() > 0.001:
			player_model.rotation.y = lerp_angle(
				player_model.rotation.y, atan2(move.x, move.z), ROTATION_SPEED * delta
			)

	move_and_slide()
	_clamp_swim_y()


## Clamps the swimmer's body centre into the navigable band so a wave crest / rogue swell can't
## float the player up and let them skate across the surface (the "walk on water" bug). Mirrors
## shark_creature._clamp_y, but ceilings on the STILL waterline (base_level_at) so the body bobs down
## into troughs yet never rises above open water — the feet stay submerged, so the swim state holds and
## the slow in-water movement is preserved. Diving (down to the seabed) and climbing out at the shore
## (where the state flips to walking) are unaffected.
func _clamp_swim_y() -> void:
	if MapContext.instance == null:
		return
	var wx: float = global_position.x
	var wz: float = global_position.z
	var still_y: float = WaterSurface.base_level_at(wx, wz)
	if not WaterSurface.has_water(still_y):
		return
	var top: float = still_y                                          # body centre never crests the still line
	var bottom: float = WaterSurface.bed_level_at(wx, wz) + PLAYER_FOOT_OFFSET   # feet clear the seabed
	if bottom > top:
		return
	global_position.y = clampf(global_position.y, bottom, top)


## Adjusts the camera zoom by one scroll tick (delegated to PlayerCameraRig). `direction` is -1 to zoom
## in (closer) or +1 to zoom out (further). Public so build mode (BuildModeController) can drive the zoom
## while it owns the mouse and suppresses the normal handler.
func adjust_camera_zoom(direction: int) -> void:
	_camera_rig.adjust_zoom(direction)


## Returns camera state for save/load (delegated to PlayerCameraRig). Public — FF27SaveManager reads it.
func get_camera_state() -> Dictionary:
	return _camera_rig.get_state()


## Restores camera state from save data (delegated to PlayerCameraRig). Public — FF27SaveManager writes it.
func set_camera_state(data: Dictionary) -> void:
	_camera_rig.set_state(data)


## Registers / clears a mountable horse the player is standing next to. Called by Horse from its
## proximity Area3D (entering = true on body_entered, false on body_exited). Only clears when the
## departing horse is the one currently tracked, so overlapping horse ranges don't blank each other.
func set_nearby_horse(horse: Node3D, entering: bool) -> void:
	if entering:
		_nearby_horse = horse
	elif _nearby_horse == horse:
		_nearby_horse = null


## True while riding a horse or sailing a boat.
func is_mounted() -> bool:
	return _mounted_horse != null or _mounted_boat != null


## True while sailing a boat. The OceanRenderer reads this to switch OFF the wave-Doppler softening while
## aboard: a boat samples the true (un-drifted) buoyant surface, so the drawn swell must match it exactly
## (its own gentler BOAT_SPRINT_MULT already tames the traversal Doppler — see docs/games/festquest-overworld/water.md).
func is_boating() -> bool:
	return _mounted_boat != null


## Mounts `horse`: lifts the rider model onto its back and hands the horse the mount handshake. No-op
## if already mounted or the horse is gone.
func _mount(horse: Node3D) -> void:
	if _mounted_horse != null or horse == null or not is_instance_valid(horse):
		return
	# Stand up before mounting so the crouch squash/drop doesn't fight the horse-seat model lift. The
	# motor writes the model squash only on a crouch toggle, so cancelling it here keeps the mount lift
	# (which also writes player_model.position.y) from being clobbered by a later un-squash.
	if _motor != null:
		_motor.cancel_crouch()
	_mounted_horse = horse
	player_model.position.y += MOUNT_MODEL_LIFT
	if horse.has_method("on_mounted"):
		horse.on_mounted(self)


## Dismounts the current horse: drops the rider model back down and tells the horse to resume
## wandering. Safe to call when not mounted (or when the horse was already freed).
func _dismount() -> void:
	if _mounted_horse == null:
		return
	var horse: Node3D = _mounted_horse
	_mounted_horse = null
	player_model.position.y -= MOUNT_MODEL_LIFT
	if is_instance_valid(horse) and horse.has_method("on_dismounted"):
		horse.on_dismounted()


## Forces the player off the boat they're riding — called by a Boat when its hull is destroyed and starts
## to sink, so the rider isn't force-seated to a foundering helm (they drop into the water and swim).
func force_dismount_boat() -> void:
	if _mounted_boat != null:
		_dismount_boat()


## Registers / clears a rideable boat the player is standing next to. Called by Boat from its
## proximity Area3D (mirrors set_nearby_horse).
func set_nearby_boat(boat: Node3D, entering: bool) -> void:
	if entering:
		_nearby_boat = boat
	elif _nearby_boat == boat:
		_nearby_boat = null


## Boards `boat`: hands the body to boat mode and tells the boat. No-op if already mounted/boating or
## the boat is gone. The body floats from here (no floor snap) until disembark.
func _mount_boat(boat: Node3D) -> void:
	if _mounted_boat != null or _mounted_horse != null or boat == null or not is_instance_valid(boat):
		return
	if _motor != null:
		_motor.cancel_crouch()
	_mounted_boat = boat
	_boat_stamina_accum = 0.0
	_swimming = false
	_in_water = false
	_was_swimming = false
	velocity = Vector3.ZERO
	floor_snap_length = 0.0
	if boat.has_method("on_mounted"):
		boat.on_mounted(self)


## Disembarks the current boat: restores ground physics. The player is left standing at the helm — the
## boat re-solidifies its deck (on_dismounted) so they stand on it as a passenger; walk off the edge to
## drop into the water (the swim system then takes over). Safe to call when not boating.
func _dismount_boat() -> void:
	if _mounted_boat == null:
		return
	var boat: Node3D = _mounted_boat
	_mounted_boat = null
	floor_snap_length = FLOOR_SNAP_LENGTH
	if is_instance_valid(boat) and boat.has_method("on_dismounted"):
		boat.on_dismounted()


## Water-borne mount step. Camera-relative XZ sailing at BOAT_SPEED (sprint-boosted + stamina-gated). The
## boat is now the movement AUTHORITY (a RigidBody3D): the driver feeds it a desired velocity + heading and
## the rider's body is force-seated onto the boat's helm each frame (rider follows the boat, so hull-to-hull
## collisions + ramming resolve in physics). The boat itself keeps off the beach + at the water line.
func _process_boat(delta: float) -> void:
	var boat: Boat = _mounted_boat as Boat
	if boat == null:
		_dismount_boat()
		return

	# Camera-relative heading, flattened — boats sail the surface, not up / down.
	var input_dir := _read_move_input()
	var move := Vector3.ZERO
	if input_dir.length_squared() > 0.01:
		var forward := -camera_gimbal.global_basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var right := camera_gimbal.global_basis.x
		right.y = 0.0
		right = right.normalized()
		move = forward * (-input_dir.y) + right * input_dir.x

	var speed: float = BOAT_SPEED
	if move.length_squared() > 0.0 and Input.is_action_pressed("sprint") and PlayerVitals.current_stamina > 0:
		speed *= BOAT_SPRINT_MULT
		_boat_stamina_accum += BOAT_SPRINT_STAMINA_DRAIN * delta
		var whole: int = int(_boat_stamina_accum)
		if whole > 0:
			_boat_stamina_accum -= float(whole)
			PlayerVitals.spend_stamina(mini(whole, PlayerVitals.current_stamina))

	var desired: Vector3 = Vector3.ZERO
	if move.length_squared() > 0.0:
		var dirn: Vector3 = move.normalized()
		desired = dirn * speed
		player_model.rotation.y = lerp_angle(player_model.rotation.y, atan2(dirn.x, dirn.z), ROTATION_SPEED * delta)

	# Hand the desired velocity + heading to the boat (the physics authority), then seat the rider onto its
	# helm so the body rides the hull wherever the solver carries it.
	boat.set_drive(desired, player_model.rotation.y)
	var seat: Vector3 = boat.rider_seat_position(player_model.rotation.y)
	global_position = Vector3(seat.x, seat.y + PLAYER_FOOT_OFFSET, seat.z)
	velocity = Vector3.ZERO


func _rochester_foot_contact() -> bool:
	return _normal_foot_controls() and visible and (collision_layer & 1)!=0 and _is_rochester_world()


## Standing Rochester locals can defend themselves only against a normal
## on-foot player. Health and existing block/armor/roll modifiers are unchanged.
func can_receive_rochester_melee() -> bool:
	return _rochester_foot_contact() and PlayerVitals.current_health>0


func receive_rochester_melee(amount: int) -> void:
	if can_receive_rochester_melee():
		PlayerVitals.damage(amount)


## Ambient traffic and breakaway props may touch the real Rochester foot capsule.
## Existing player death/health/regen handling remains the single authority.
func receive_rochester_impact(world_point: Vector3, impact_velocity: Vector3, severity: float) -> bool:
	if not _rochester_foot_contact() or not impact_velocity.is_finite() or not is_finite(severity) or severity<2.4:
		return false
	var velocity_at_contact := impact_velocity.limit_length(21.0)*0.47+Vector3.UP*0.75
	var knocked_down := RochesterRagdoll.start_rider(self,velocity_at_contact,world_point)
	# Do not duplicate fall/vitals logic or allow an unsupported cosmetic rig
	# to grant immunity. For a poor rig, existing stun animates the shorter hit.
	if not knocked_down:
		_stun_timer = maxf(_stun_timer,0.45)
	PlayerVitals.damage(clampi(roundi(4.0+severity*1.25),1,33))
	return true


func _is_rochester_world() -> bool:
	var context := MapContext.instance
	var world := context.active_map if context != null else null
	return is_instance_valid(world) and world.map_id == ROCHESTER_MAP_ID


## Only use tap/hold on normal Overworld foot transport. A VR game's Shift,
## a vehicle's boost, and developer controls have no authority over the pace latch.
func _overworld_gait_available() -> bool:
	return _normal_foot_controls() and _stun_timer <= 0.0 and _auto_harvest_target == null \
		and _is_overworld_layer()


func _is_overworld_layer() -> bool:
	var ctx := MapContext.instance
	var world := ctx.active_map if ctx != null else null
	return is_instance_valid(world) and FestQuestMapLayer.for_map(world.map_id) == FestQuestMapLayer.Kind.OVERWORLD


func _normal_foot_controls() -> bool:
	return is_input_enabled() and not (_dead or _build_mode or _fly_mode or _swimming
		or _climbing or _mantle_timer > 0.0 or _mounted_horse != null or _mounted_boat != null)


## Mounted, swimming, climbing, developer and UI-owned paths have no walking speed readout.
func is_on_foot_speed_available() -> bool:
	return _normal_foot_controls() and _is_rochester_world()


func on_foot_gait_name() -> String:
	return _foot_gait.label(_foot_sprinting)


## True horizontal travel from the last physics step. Body.velocity is the
## requested motion and can still point into an obstacle while travel is zero.
func on_foot_speed_mps() -> float:
	if not is_on_foot_speed_available():
		return 0.0
	var moved := get_real_velocity()
	return Vector2(moved.x,moved.z).length()


## True location of the ground-contact reference (the body origin is elevated).
func world_feet_y() -> float:
	return global_position.y - PLAYER_FOOT_OFFSET


## True while normal player input is live (no menu / overlay owns it). The cheat console reads this so it
## won't open over a deeper menu, and restores exactly this state on close.
func is_input_enabled() -> bool:
	return _input_enabled and not _rochester_knockdown


## Independent gate: timed impact recovery never reopens input owned by an
## overlay, transition, or death screen.
func set_rochester_knockdown(active: bool) -> void:
	if _rochester_knockdown == active:
		return
	_rochester_knockdown = active
	if active:
		_clear_disabled_control_state()


## Called by OverworldController when CyberGIRL opens or closes.
func set_input_enabled(enabled: bool) -> void:
	# While dead, input stays frozen no matter who asks to re-enable it (loading veil, CyberGIRL close):
	# only revive() lifts the freeze. Disabling is always honoured.
	if _dead and enabled:
		return
	_input_enabled = enabled
	if not enabled:
		_clear_disabled_control_state()


func _clear_disabled_control_state() -> void:
	_cancel_foot_gesture()
	velocity = Vector3.ZERO
	# Don't leave breath drain, underwater tint or a held attack/block active.
	PlayerVitals.set_regen_suppressed(false)
	_set_underwater(false, 0.0)
	_cancel_attacks()
	_set_blocking(false)


## True while the favorites quick-equip popup is open — polled by OverworldHUD to show/hide the popup.
func favorites_open() -> bool:
	return _favorites_open


## The favorites popup's active tab (FavoritesPopup.Tab) — polled by OverworldHUD to sync the popup.
func favorites_tab() -> int:
	return _favorites_tab


## Opens / closes the favorites quick-equip popup: frees the cursor + gates the rest of player input
## while open (so the popup can be clicked and the player can't act / recapture the mouse underneath),
## restoring captured-mouse play on close. The OverworldHUD shows the popup when favorites_open() is true.
func set_favorites_open(open: bool) -> void:
	if open == _favorites_open:
		return
	# Never open over a deeper menu / build mode that already owns input.
	if open and (_build_mode or not is_input_enabled()):
		return
	_favorites_open = open
	if open:
		_favorites_tab = 0   # always open on the Favorites tab; TAB cycles from there
	set_input_enabled(not open)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


## Called by BuildModeController when the in-world editor is toggled. While active the
## mouse is freed for placement; camera look-around is offered via MIDDLE-mouse drag and
## Space toggles fly mode (see _handle_build_input). Movement stays enabled so the player
## can reposition. Leaving build mode always drops fly mode and restores ground physics.
func set_build_mode_active(enabled: bool) -> void:
	if enabled:
		_cancel_foot_gesture()
	_build_mode = enabled
	if not enabled and _fly_mode:
		_fly_mode = false
		floor_snap_length = FLOOR_SNAP_LENGTH


## Continuous force applied (in the walk direction) to a felled-log rigid body the player is pressing
## into. Self-limiting: the force only acts while actually touching the log, so the log never travels
## faster than the player walking behind it — the exact magnitude just needs to overcome inertia + damping.
const LOG_PUSH_FORCE: float = 220.0


## After the motor's move_and_slide, shove any felled-log RigidBody3D the player is walking into so a downed
## trunk slides when pushed rather than acting as an immovable wall. Driven by the movement INTENT
## (`move_dir`, world-space) — not the post-slide velocity, which a head-on block would have zeroed — and
## only pushes a log the player is actually heading toward (horizontal only, so we never launch it skyward).
func _push_felled_logs(move_dir: Vector3) -> void:
	var wish: Vector3 = Vector3(move_dir.x, 0.0, move_dir.z)
	if wish.length_squared() < 0.0001:
		return
	wish = wish.normalized()
	for i: int in get_slide_collision_count():
		var c: KinematicCollision3D = get_slide_collision(i)
		var col: Object = c.get_collider()
		if col is RigidBody3D and (col as Node).is_in_group(WorldHarvest.PUSHABLE_LOG_GROUP):
			var into: Vector3 = -c.get_normal()
			into.y = 0.0
			if into.length_squared() < 0.0001 or wish.dot(into.normalized()) <= 0.0:
				continue
			var log_body: RigidBody3D = col as RigidBody3D
			log_body.sleeping = false   # a continuous force alone won't wake a sleeping body
			log_body.apply_central_force(wish * LOG_PUSH_FORCE)


## Applies fall damage for a hard landing at impact speed `impact_vy` (negative = downward). No damage
## when landing into water (the splash breaks the fall), and half on sand/beach. Damage scales with the
## SQUARE of how far the impact speed exceeds the safe threshold (∝ fall height). Below the threshold, or
## while a cheat god-mode is on, this is a no-op (PlayerVitals.damage ignores mitigated-to-zero amounts).
func _apply_fall_damage(impact_vy: float) -> void:
	# Landing into water is fully cushioned (a deep-water plunge never even reaches this grounded path).
	if _in_water:
		return
	var excess: float = (-impact_vy) - (-FALL_SAFE_VY)   # how much faster than the safe touchdown speed
	if excess <= 0.0:
		return
	var dmg: int = int(round(FALL_DAMAGE_SCALE * excess * excess))
	if dmg <= 0:
		return
	# Sand / beach cushions the landing: half damage (min 1 so a graze still registers).
	if _on_sand():
		dmg = maxi(1, int(round(float(dmg) * FALL_SAND_MULT)))
	PlayerVitals.damage(dmg)


## True when the player is standing on a sandy territory (beach or the wet-sand dock apron), used to
## soften fall damage. Interior grass/hills/rock are NOT sand, so only shore landings are cushioned.
func _on_sand() -> bool:
	var terr: int = ZoneData.territory_at(global_position)
	return terr == ZoneData.Territory.BEACH or terr == ZoneData.Territory.DOCKS


## Health hit 0 (PlayerVitals.died): freeze input and hold the death animation. The OverworldController
## shows the "You Died" screen (it also listens to PlayerVitals.died) and calls revive() on Retry.
func _on_died() -> void:
	if _dead:
		return
	_dead = true
	_cancel_attacks()
	_set_blocking(false)
	set_input_enabled(false)
	velocity = Vector3.ZERO
	if _animator != null:
		_animator.set_dead(true)


## The Retry flow owns this latch even if a healing effect changes the health pool.
func is_dead() -> bool:
	return _dead


## Respawn after a death: clear the death state, restore the death-frozen animator, and re-enable input.
## The OverworldController has already restored health + repositioned the body at the map spawn.
func revive() -> void:
	if not _dead:
		return
	var knockdown := get_node_or_null("RochesterImpactRecovery")
	if is_instance_valid(knockdown):
		knockdown.cancel_rider_recovery()
	_dead = false
	if _animator != null:
		_animator.set_dead(false)
	velocity = Vector3.ZERO
	set_input_enabled(true)
