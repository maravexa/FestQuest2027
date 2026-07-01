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
# colour live in SpellData; these tune the shared visuals.
const _EMISSIVE_SHADER: Shader = preload("res://ff27/shaders/emissive.gdshader")
const MAGELIGHT_HEIGHT: float = 2.2     # how high above the body centre the Magelight orb floats
const MAGELIGHT_RANGE: float = 12.0     # the orb's OmniLight3D range — modest for the iGPU / Compatibility budget
const MAGELIGHT_ENERGY: float = 2.0     # the orb's OmniLight3D energy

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
const CAMERA_DISTANCE_MIN: float = 1.5      # closest zoom — tight over-the-shoulder
const CAMERA_DISTANCE_MAX: float = 48.0     # furthest zoom — wide overhead / map-editing view
const CAMERA_ZOOM_STEP: float = 2.5         # meters per scroll tick (covers the wider range)
const CAMERA_ZOOM_SMOOTH: float = 8.0       # lerp speed for zoom transition
const CAMERA_PITCH_SMOOTH: float = 10.0     # lerp speed for pitch transitions (mode switches)
const CAMERA_COLLISION_MASK: int = 1 << 0   # spring-arm collides with the world/terrain layer (1)
const CAMERA_COLLISION_MARGIN: float = 0.3  # keep the camera this far off the surface it would hit
# Ranged zoom-aim (hold right mouse with a firearm/bow): pull the camera in over the shoulder and narrow
# the FOV so the crosshair frames a tighter, steadier aim. Eased in/out with the existing zoom smoothing.
const RANGED_AIM_DISTANCE: float = 3.2       # camera pull-in distance while zoom-aiming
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
const CAMERA_KEY_ROTATE_SPEED: float = 2.0  # radians/sec — keyboard orbit (camera_rotate_left/right actions)

# RTS / isometric camera mode (toggled with V). A shallow-ish overhead angle and a wide
# pull-back, mouse-look suppressed — pans with the player like a strategy game. The
# shallower angle lets the view see further along the map, which helps when editing.
# Zooming is multiplicative (a constant ratio per scroll tick) with its own, much wider
# clamps than the orbit camera: in to an over-the-shoulder close-up, out far enough to
# survey most of the map from the isometric angle.
const RTS_PITCH: float = -45.0              # degrees, fixed isometric look-down angle
const RTS_DISTANCE: float = 24.0            # meters, default overhead pull-back on entering the mode
const RTS_DISTANCE_MIN: float = 1.0         # closest isometric zoom — tight on the player
const RTS_DISTANCE_MAX: float = 600.0       # furthest isometric zoom — half the world span away
const RTS_ZOOM_FACTOR: float = 1.25         # multiplicative distance change per scroll tick

# Birds-eye full-map mode — the third entry in the V-key view playlist. A straight-down
# orthographic camera parked over the centre of the world, framing the whole terrain at
# once for large-scale terraforming. Unlike ORBIT/RTS it does NOT follow the player: it
# locks to the map so the entire surface stays in view while sculpting, and the straight-
# down orthographic projection makes the build cursor map 1:1 onto world X/Z.
const BIRDS_EYE_PITCH: float = -90.0                          # degrees, straight down
const BIRDS_EYE_ALTITUDE: float = 1000.0                      # meters above the ground plane, clear of peak terrain
const BIRDS_EYE_SIZE_MARGIN: float = 1.15             # ortho span = live world size × this (frames the whole map + margin)
const BIRDS_EYE_SIZE_MIN: float = 10.0                        # tightest ortho span — close enough to inspect single props
# Span change per scroll tick is multiplicative — a fixed step can't serve both the
# full-map and close-up ends of the (now much wider) zoom range.
const BIRDS_EYE_ZOOM_FACTOR: float = 1.25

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

enum CameraMode { ORBIT, RTS, BIRDS_EYE }

## High-level movement state, classified each query from the mode flags below. Exposed (movement_state)
## so the HUD / debug / external systems can ask what the player is doing without reaching into private
## flags. NOTE: a full explicit state-machine REWRITE of _physics_process was intentionally deferred —
## the existing chain drives many working modes (swim/boat/horse/fly/build/stance/lock-on/mantle) that
## can't be regression-tested without the engine; this classifier is the safe consolidation for now.
enum MovementState { GROUNDED, AIRBORNE, SWIMMING, FLYING, BOATING, MOUNTED, ROLLING, MANTLING, LOCKED_ON, STANCE, BUILD }

var _input_enabled: bool = true
## Coconut-to-the-head stun: while > 0 the player is frozen (input + movement) and plays the hit-react.
var _stun_timer: float = 0.0
## E-to-auto-harvest a felled tree: the target being chopped + the per-swing cadence timer.
var _auto_harvest_target: Node3D = null
var _auto_harvest_timer: float = 0.0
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
# Lock-on: the damageable the camera + body are locked onto (null = free look). Set by middle-mouse.
var _lock_target: Node3D = null
# Mantle: while >0 the body is climbing a ledge along _mantle_from → _mantle_to (movement suspended).
var _mantle_timer: float = 0.0
var _mantle_from: Vector3 = Vector3.ZERO
var _mantle_to: Vector3 = Vector3.ZERO
# Right-mouse edge tracking (press/release detection for the off-hand combat action + block/zoom poll).
var _rmb_prev: bool = false
# Ranged zoom-aim: holding right mouse with a ranged weapon pulls the camera in (over-the-shoulder) and
# narrows the FOV instead of raising a block. Set each frame from the RMB state in the movement drive.
var _aim_zoom_active: bool = false
var _target_camera_distance: float = CAMERA_DISTANCE  # initialize to current default
var _target_camera_pitch: float = deg_to_rad(CAMERA_START_PITCH)  # pitch the arm lerps toward
var _mouse_cooldown: float = 0.0
var _steady_move_timer: float = 0.0
var _last_model_yaw: float = 0.0
var _auto_center_active: bool = false
var _camera_mode: CameraMode = CameraMode.ORBIT
var _saved_orbit_pitch: float = deg_to_rad(CAMERA_START_PITCH)  # remembered when leaving ORBIT
var _saved_orbit_distance: float = CAMERA_DISTANCE             # remembered when leaving ORBIT
var _birds_eye_size: float = TerrainGenerator.DEFAULT_WORLD_SIZE * BIRDS_EYE_SIZE_MARGIN  # placeholder; _enter_birds_eye reframes to the live map

# --- Overworld spell effects (cast from the equipped hand spells; see SpellData) ---
var _magelight_orb: Node3D = null              # the floating amber light, null when Magelight is inactive
var _magelight_timer: float = 0.0              # seconds of Magelight remaining
var _magelight_bob: float = 0.0                # phase accumulator for the orb's gentle hover
var _heal_timer: float = 0.0                   # seconds of Heal-over-time remaining
var _heal_per_sec: float = 0.0                 # HP/sec the active Heal restores
var _heal_accum: float = 0.0                   # fractional-HP carry so per-frame healing isn't truncated
var _heal_pulse: float = 0.0                   # phase accumulator for the green highlight pulse
var _heal_overlay_mat: StandardMaterial3D = null   # additive green glow laid over the body meshes
var _heal_highlight: Array[MeshInstance3D] = []    # body meshes currently wearing the glow (to clear on expiry)
var _speed_buff_timer: float = 0.0             # seconds of Quickstride remaining
var _speed_buff_mult: float = 1.0              # active move-speed multiplier (1.0 = none)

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

	_build_player_model()
	_setup_motor()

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
	# While the popup is open, Esc closes it (instead of toggling mouse capture).
	if _favorites_open and event.is_action_pressed("ui_cancel"):
		set_favorites_open(false)
		get_viewport().set_input_as_handled()
		return

	if not _input_enabled:
		return
	if _stun_timer > 0.0:
		return

	# Cheat: godmode repurposes the jump key (space) as a FLY toggle — soar anywhere (R/F = up/down,
	# camera-relative WASD, see _process_fly). Entering flight swallows the same-frame jump.
	if CheatState.godmode and event.is_action_pressed("jump"):
		_toggle_fly_mode()
		get_viewport().set_input_as_handled()
		return

	# Lock-on toggle (middle mouse): grab/drop the nearest damageable so the camera + body track it.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE \
			and not _build_mode and _camera_mode == CameraMode.ORBIT:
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
	if _camera_mode == CameraMode.RTS or _camera_mode == CameraMode.BIRDS_EYE:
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
		_target_camera_pitch = camera_arm.rotation.x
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

func _physics_process(delta: float) -> void:
	if _camera_mode == CameraMode.BIRDS_EYE:
		# The map-locked overhead view ignores the follow-cam rig and is driven straight
		# from the world geometry, so the player can keep walking/flying underneath it.
		_apply_birds_eye_camera()
	else:
		# Pitch lerp first so the arm transform is current for the collision ray below. (Runs even when
		# input is disabled so in-progress transitions — incl. the orbit ⇄ RTS switch — finish cleanly.)
		camera_arm.rotation.x = lerp_angle(camera_arm.rotation.x, _target_camera_pitch, CAMERA_PITCH_SMOOTH * delta)
		# Spring-arm collision: never let the camera sit further back than the first wall/terrain between
		# it and the player. Pull IN instantly (no clipping); ease back OUT toward the wanted zoom.
		var safe_dist: float = _camera_collision_distance()
		# Ranged zoom-aim pulls the camera no further back than RANGED_AIM_DISTANCE (collision can still pull
		# it closer). Released → safe_dist returns to the normal zoom and the camera eases back out.
		if _aim_zoom_active:
			safe_dist = minf(safe_dist, RANGED_AIM_DISTANCE)
		if safe_dist < camera.position.z:
			camera.position.z = safe_dist
		else:
			camera.position.z = lerpf(camera.position.z, safe_dist, CAMERA_ZOOM_SMOOTH * delta)

	if not _input_enabled:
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

	# A mantle (ledge climb) owns the body for its short duration: lerp along the validated path and
	# skip all normal movement until it finishes.
	if _mantle_timer > 0.0:
		_advance_mantle(delta)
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
			and _camera_mode == CameraMode.ORBIT and not _build_mode \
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
	var want_sprint: bool = Input.is_action_pressed("sprint") and not attacking and not _blocking \
		and not charging and not reloading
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
	# Sprint FOV kick (orbit only), and the hard-landing recovery clip.
	_update_sprint_fov(want_sprint and move_dir.length_squared() > 0.0 and is_on_floor(), delta)
	if is_on_floor() and not pre_on_floor and pre_fall_vy < LAND_HARD_VY and _animator != null:
		_animator.request_action(HumanoidClipMap.LAND, LAND_RECOVERY)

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
		if _camera_mode == CameraMode.ORBIT and _mouse_cooldown <= 0.0:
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
		_motor.move_speed = MOVE_SPEED
		_motor.sprint_multiplier = SPRINT_MULTIPLIER
		_motor.sprint_stamina_drain = SPRINT_STAMINA_DRAIN
		_motor.speed_mult = WADE_SPEED_MULT if _in_water else 1.0
		_motor.allow_crouch = true
		_motor.sitting = false
	# Quickstride (and any future movement buff) multiplies the resolved speed — applies mounted or on foot.
	_motor.speed_mult *= _speed_buff_mult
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

## Cycles the camera through the V-key view playlist: third-person ORBIT → top-down
## isometric RTS → full-map BIRDS_EYE → back to ORBIT. ORBIT and RTS share the follow-cam
## rig (their pitch/zoom transitions are smoothed by the lerps in _physics_process);
## BIRDS_EYE swaps to a map-locked orthographic overview for large-scale terraforming.
## The player's hand-tuned orbit angle/zoom is saved when leaving ORBIT and restored when
## the cycle wraps back around to it.
func _toggle_camera_mode() -> void:
	match _camera_mode:
		CameraMode.ORBIT:
			# Remember where the orbit camera was so the cycle can return to it.
			_saved_orbit_pitch = _target_camera_pitch
			_saved_orbit_distance = _target_camera_distance
			_enter_rts()
		CameraMode.RTS:
			_enter_birds_eye()
		_:  # BIRDS_EYE → wrap back to the third-person orbit view
			_enter_orbit()


## Enters the fixed top-down isometric RTS view. Only reached from ORBIT (which is always
## perspective), so the projection is already correct. Drops any pending auto-center so
## the view doesn't drift mid-switch.
func _enter_rts() -> void:
	_camera_mode = CameraMode.RTS
	_target_camera_pitch = deg_to_rad(RTS_PITCH)
	_target_camera_distance = RTS_DISTANCE
	_auto_center_active = false
	_steady_move_timer = 0.0


## Enters the full-map birds-eye view: switches the camera to orthographic and lets
## _apply_birds_eye_camera (run each physics frame) park it over the map and set the span.
func _enter_birds_eye() -> void:
	_camera_mode = CameraMode.BIRDS_EYE
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# Reframe to the active map's live extent (the island world is several times larger than the
	# festival default), so birds-eye always opens framing the whole current map.
	_birds_eye_size = _birds_eye_size_full()
	_auto_center_active = false
	_steady_move_timer = 0.0


## The orthographic span that frames the whole of the currently loaded map (its live world extent
## plus a margin). Computed from TerrainGenerator.WORLD_SIZE so it tracks per-map size changes.
static func _birds_eye_size_full() -> float:
	return TerrainGenerator.WORLD_SIZE * BIRDS_EYE_SIZE_MARGIN


## Returns to the third-person orbit view. Only reached from BIRDS_EYE, whose per-frame
## override leaves the camera node carrying a stale ortho/global transform — so restore
## perspective and reseat the camera on the follow rig before the pitch/zoom lerps resume.
func _enter_orbit() -> void:
	_camera_mode = CameraMode.ORBIT
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.rotation = Vector3.ZERO
	camera.position = Vector3(CAMERA_SHOULDER_OFFSET, 0.0, _saved_orbit_distance)
	_target_camera_pitch = _saved_orbit_pitch
	_target_camera_distance = _saved_orbit_distance


## Parks the camera straight above the centre of the world looking down, framing the whole
## terrain orthographically. Runs every physics frame while in BIRDS_EYE so the map stays
## locked in view no matter where the player walks; the span (_birds_eye_size) is adjusted
## with the scroll wheel to zoom into a region. The terrain spans x∈[0, WORLD_SIZE] and
## z∈[-WORLD_SIZE, 0], so its centre sits at (WORLD_SIZE/2, -WORLD_SIZE/2).
func _apply_birds_eye_camera() -> void:
	var half: float = TerrainGenerator.WORLD_SIZE * 0.5
	camera.global_transform = Transform3D(
		Basis.from_euler(Vector3(deg_to_rad(BIRDS_EYE_PITCH), 0.0, 0.0)),
		Vector3(half, BIRDS_EYE_ALTITUDE, -half)
	)
	camera.size = _birds_eye_size


## Manual spring-arm: the furthest the camera may sit behind the player without a wall/terrain between
## them. Casts from the shoulder pivot to the wanted camera spot (world layer 1); on a hit, clamps to
## just short of it. Returns the wanted zoom when the line of sight is clear.
func _camera_collision_distance() -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return _target_camera_distance
	var arm: Transform3D = camera_arm.global_transform
	var origin: Vector3 = arm.origin + arm.basis.x * CAMERA_SHOULDER_OFFSET
	var desired: Vector3 = origin + arm.basis.z * _target_camera_distance   # camera sits at +Z local of the arm
	var q := PhysicsRayQueryParameters3D.create(origin, desired, CAMERA_COLLISION_MASK)
	q.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return _target_camera_distance
	return clampf(origin.distance_to(hit["position"]) - CAMERA_COLLISION_MARGIN, CAMERA_DISTANCE_MIN, _target_camera_distance)


## Eases the camera FOV toward the sprint kick while sprinting on foot (orbit view only), back to base
## otherwise — a subtle sense of speed.
func _update_sprint_fov(sprinting: bool, delta: float) -> void:
	if _camera_mode != CameraMode.ORBIT:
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
			_target_camera_pitch = camera_arm.rotation.x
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
		and not _swimming and not _fly_mode \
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
			and _camera_mode == CameraMode.ORBIT and not _swimming and not _fly_mode \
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
	return camera_arm.rotation.x if _camera_mode == CameraMode.ORBIT else 0.0


## True while a firearm is the weapon being aimed (either hand). Scopes the gun-specific aim-pitch fix so
## melee / magic / bow aiming is left untouched.
func _aiming_firearm() -> bool:
	return (_hand_right.is_ranged() and _hand_right.ranged.firearm_equipped()) \
			or (_hand_left.is_ranged() and _hand_left.ranged.firearm_equipped())


## True when the upper body should bend toward the look pitch: on foot in orbit with a firearm out (a
## persistent aim posture), or mid-swing / mid-cast (so that one attack aims where you look).
func _combat_aiming() -> bool:
	if not _input_enabled or _build_mode or _camera_mode != CameraMode.ORBIT \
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
	return _input_enabled and not _build_mode and _camera_mode == CameraMode.ORBIT \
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
			_start_magelight(SpellData.get_duration(spell_id), SpellData.get_color(spell_id))
		SpellData.Effect.HEAL:
			_start_heal(SpellData.get_duration(spell_id), float(spell.get("potency", 10)))
		SpellData.Effect.QUICKSTRIDE:
			_start_quickstride(SpellData.get_duration(spell_id), float(spell.get("speed_mult", 2.0)))


## Advances the active overworld spell effects each frame: floats + expires the Magelight orb, ticks the
## Heal-over-time (fractional-accumulated so 10 HP/sec lands cleanly) and pulses its green body glow, and
## counts the Quickstride buff down. Independent timers — casting again refreshes that one effect.
func _update_spell_effects(delta: float) -> void:
	# Magelight — the floating amber lantern follows the player (it is parented to the body).
	if _magelight_timer > 0.0:
		_magelight_timer -= delta
		if _magelight_timer <= 0.0:
			_end_magelight()
		elif _magelight_orb != null and is_instance_valid(_magelight_orb):
			_magelight_bob += delta
			_magelight_orb.position.y = MAGELIGHT_HEIGHT + sin(_magelight_bob * 2.0) * 0.12

	# Heal — restore HP/sec for the duration, pulsing the additive green body glow.
	if _heal_timer > 0.0:
		_heal_timer -= delta
		_heal_accum += _heal_per_sec * delta
		var whole: int = int(_heal_accum)
		if whole > 0:
			_heal_accum -= float(whole)
			PlayerVitals.heal(whole)
		if _heal_overlay_mat != null:
			_heal_pulse += delta
			_heal_overlay_mat.albedo_color.a = 0.3 + 0.45 * (sin(_heal_pulse * 6.0) * 0.5 + 0.5)
		if _heal_timer <= 0.0:
			_end_heal()

	# Quickstride — expire the move-speed buff (applied each frame in _configure_motor_for_context).
	if _speed_buff_timer > 0.0:
		_speed_buff_timer -= delta
		if _speed_buff_timer <= 0.0:
			_speed_buff_timer = 0.0
			_speed_buff_mult = 1.0


## Magelight: conjures (or refreshes the timer on) the floating amber orb above the player. The orb is
## parented to the body (which never rotates) so it follows the player around the dungeons.
func _start_magelight(duration: float, color: Color) -> void:
	_magelight_timer = duration
	if _magelight_orb != null and is_instance_valid(_magelight_orb):
		return  # already lit — the refreshed timer just extends it
	_magelight_orb = _build_magelight_orb(color)
	add_child(_magelight_orb)
	_magelight_orb.position = Vector3(0.0, MAGELIGHT_HEIGHT, 0.0)


## Builds the Magelight orb: a small glowing sphere plus an OmniLight3D (shadows off for the iGPU budget).
func _build_magelight_orb(color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "MagelightOrb"
	var orb := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 8
	mesh.rings = 4
	orb.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = _EMISSIVE_SHADER
	mat.set_shader_parameter("emission_color", color)
	mat.set_shader_parameter("emission_energy", 2.5)
	mat.set_shader_parameter("pulse_speed", 1.5)
	mat.set_shader_parameter("pulse_min", 0.6)
	orb.material_override = mat
	root.add_child(orb)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = MAGELIGHT_ENERGY
	light.omni_range = MAGELIGHT_RANGE
	light.shadow_enabled = false
	light.add_to_group(ProfilerGroups.LIGHTS)
	root.add_child(light)
	return root


## Snuffs out the Magelight orb.
func _end_magelight() -> void:
	_magelight_timer = 0.0
	if _magelight_orb != null and is_instance_valid(_magelight_orb):
		_magelight_orb.queue_free()
	_magelight_orb = null


## Heal: starts (or refreshes) the heal-over-time and the green body glow.
func _start_heal(duration: float, per_sec: float) -> void:
	_heal_timer = duration
	_heal_per_sec = per_sec
	_apply_heal_highlight()


## Lays a pulsing additive-green glow over every body mesh via material_overlay, so the character still
## shows through (the overlay is an extra additive pass, not a material replacement). The pulse alpha is
## animated in _update_spell_effects; the glow is cleared on expiry.
func _apply_heal_highlight() -> void:
	if _heal_overlay_mat == null:
		_heal_overlay_mat = StandardMaterial3D.new()
		_heal_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_heal_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_heal_overlay_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_heal_overlay_mat.albedo_color = Color(0.1, 1.0, 0.35, 0.5)
	_clear_heal_highlight()
	for node: Node in player_model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi != null:
			mi.material_overlay = _heal_overlay_mat
			_heal_highlight.append(mi)


## Removes the green glow from every body mesh it was applied to.
func _clear_heal_highlight() -> void:
	for mi: MeshInstance3D in _heal_highlight:
		if is_instance_valid(mi):
			mi.material_overlay = null
	_heal_highlight.clear()


## Ends the Heal effect: stops the heal-over-time and clears the green glow.
func _end_heal() -> void:
	_heal_timer = 0.0
	_heal_accum = 0.0
	_clear_heal_highlight()


## Quickstride: starts (or refreshes) the timed movement-speed multiplier.
func _start_quickstride(duration: float, mult: float) -> void:
	_speed_buff_timer = duration
	_speed_buff_mult = mult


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
	var terrain: TerrainGenerator = MapContext.instance.terrain
	if terrain == null:
		return
	var wx: float = global_position.x
	var wz: float = global_position.z
	# CLASSIFY against the STILL waterline (base_level_at), not the wave-displaced surface: a passing
	# crest / rogue swell must never flip the player out of "swimming" (which is what let them float up
	# and skate on the surface). The DISPLACED surface (level_at) still drives the visual bob target.
	var still_y: float = WaterSurface.base_level_at(wx, wz)
	if not WaterSurface.has_water(still_y):
		return
	var ground_y: float = terrain.get_height_at(wx, wz)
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
	var terrain: TerrainGenerator = MapContext.instance.terrain
	if terrain == null:
		return
	var wx: float = global_position.x
	var wz: float = global_position.z
	var still_y: float = WaterSurface.base_level_at(wx, wz)
	if not WaterSurface.has_water(still_y):
		return
	var top: float = still_y                                          # body centre never crests the still line
	var bottom: float = terrain.get_height_at(wx, wz) + PLAYER_FOOT_OFFSET   # feet clear the seabed
	if bottom > top:
		return
	global_position.y = clampf(global_position.y, bottom, top)


## Adjusts the camera zoom by one scroll tick. `direction` is -1 to zoom in (closer)
## or +1 to zoom out (further). Public so build mode can drive the zoom while it owns the
## mouse and suppresses the normal handler. In ORBIT/RTS this changes the follow-cam
## distance; in BIRDS_EYE it tightens/widens the orthographic span over the map instead.
## The two overhead modes zoom multiplicatively against their own (much wider) clamps,
## so each tick stays meaningful from full-map framing down to a close-up.
func adjust_camera_zoom(direction: int) -> void:
	if _camera_mode == CameraMode.BIRDS_EYE:
		var span_factor: float = BIRDS_EYE_ZOOM_FACTOR if direction > 0 else 1.0 / BIRDS_EYE_ZOOM_FACTOR
		_birds_eye_size = clampf(
			_birds_eye_size * span_factor,
			BIRDS_EYE_SIZE_MIN,
			_birds_eye_size_full()
		)
		return
	if _camera_mode == CameraMode.RTS:
		var dist_factor: float = RTS_ZOOM_FACTOR if direction > 0 else 1.0 / RTS_ZOOM_FACTOR
		_target_camera_distance = clampf(
			_target_camera_distance * dist_factor,
			RTS_DISTANCE_MIN,
			RTS_DISTANCE_MAX
		)
		return
	_target_camera_distance = clampf(
		_target_camera_distance + float(direction) * CAMERA_ZOOM_STEP,
		CAMERA_DISTANCE_MIN,
		CAMERA_DISTANCE_MAX
	)


## Returns camera state for save/load.
func get_camera_state() -> Dictionary:
	return {
		"yaw": camera_gimbal.rotation.y,
		"pitch": camera_arm.rotation.x,
		"zoom": _target_camera_distance,
		"mode": int(_camera_mode),
		"birds_eye_size": _birds_eye_size,
	}


## Restores camera state from save data.
func set_camera_state(data: Dictionary) -> void:
	if "yaw" in data:
		camera_gimbal.rotation.y = data.yaw
	if "pitch" in data:
		camera_arm.rotation.x = data.pitch
		_target_camera_pitch = data.pitch
	if "zoom" in data:
		_target_camera_distance = data.zoom
		camera.position.z = data.zoom
	if "birds_eye_size" in data:
		_birds_eye_size = data.birds_eye_size
	if "mode" in data:
		# Restore the saved mode and put the camera projection back in the matching state.
		# When BIRDS_EYE is restored, _apply_birds_eye_camera re-parks the rig next frame.
		var saved_mode: int = int(data.mode)
		if saved_mode == int(CameraMode.BIRDS_EYE):
			_camera_mode = CameraMode.BIRDS_EYE
			camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		elif saved_mode == int(CameraMode.RTS):
			_camera_mode = CameraMode.RTS
			camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		else:
			_camera_mode = CameraMode.ORBIT
			camera.projection = Camera3D.PROJECTION_PERSPECTIVE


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
## (its own gentler BOAT_SPRINT_MULT already tames the traversal Doppler — see docs/WATER.md).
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


## True while normal player input is live (no menu / overlay owns it). The cheat console reads this so it
## won't open over a deeper menu, and restores exactly this state on close.
func is_input_enabled() -> bool:
	return _input_enabled


## Called by OverworldController when CyberGIRL opens or closes.
func set_input_enabled(enabled: bool) -> void:
	_input_enabled = enabled
	if not enabled:
		velocity = Vector3.ZERO
		# Don't leave the breath drain's regen pause stuck on while a menu owns input.
		PlayerVitals.set_regen_suppressed(false)
		# Don't leave the underwater tint stuck on behind a menu.
		_set_underwater(false, 0.0)
		# Drop any charging / in-progress swing or spell so a menu can't strand a held attack.
		_cancel_attacks()
		# Drop the block stance too, so a menu can't leave the guard pose / half-speed stuck on.
		_set_blocking(false)


## True while the favorites quick-equip popup is open — polled by OverworldHUD to show/hide the popup.
func favorites_open() -> bool:
	return _favorites_open


## Opens / closes the favorites quick-equip popup: frees the cursor + gates the rest of player input
## while open (so the popup can be clicked and the player can't act / recapture the mouse underneath),
## restoring captured-mouse play on close. The OverworldHUD shows the popup when favorites_open() is true.
func set_favorites_open(open: bool) -> void:
	if open == _favorites_open:
		return
	# Never open over a deeper menu / build mode that already owns input.
	if open and (_build_mode or not _input_enabled):
		return
	_favorites_open = open
	set_input_enabled(not open)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


## Called by BuildModeController when the in-world editor is toggled. While active the
## mouse is freed for placement; camera look-around is offered via MIDDLE-mouse drag and
## Space toggles fly mode (see _handle_build_input). Movement stays enabled so the player
## can reposition. Leaving build mode always drops fly mode and restores ground physics.
func set_build_mode_active(enabled: bool) -> void:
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
