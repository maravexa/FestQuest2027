## HumanoidAnimator — the reusable animation driver for ANY humanoid model with a standard rig.
##
## This is the single component shared by the overworld third-person player (PlayerController →
## PlayerAvatar) and the 3D minigames (e.g. Empire Icon's EIUnit) so every animated humanoid is
## driven the same way. It is deliberately ignorant of WHICH layer drives it: callers feed it a
## planar speed + a few state flags each frame and fire one-shot actions; it decides which clip to
## play and crossfades between them.
##
## How it drives the model
## -----------------------
## It discovers the model's own AnimationPlayer (the one Godot's glTF importer generates from the
## clips baked into the .glb) and plays clips on it directly, crossfading with AnimationPlayer's
## built-in blend and scaling playback speed (`speed_scale`) to the movement speed so the feet track
## the ground. Clip names are resolved through HumanoidClipMap, so the same logical states (IDLE,
## WALK, RUN, ATTACK, …) work whether the rig names them "CharacterArmature|Walk" (Quaternius, what
## the project ships), "Walk", or "mixamo.com" — making the driver rig-agnostic and reusable.
##
## Why direct-AnimationPlayer crossfade and not an AnimationTree blend graph: this project has no
## Godot binary in the build environment to validate a code-built AnimationTree's node-path
## resolution, and a mis-wired tree fails *silently* (animates nothing). Crossfading the importer's
## AnimationPlayer is path-unambiguous, never pops, and matches foot speed per-clip. Upgrading the
## ground locomotion sub-state to an AnimationNodeBlendSpace1D for true walk⇄run blending is an
## isolated future enhancement (see docs/systems/character/animation.md) that does not change this API.
##
## Graceful degradation: a logical state the rig has no clip for (e.g. JUMP on the shipped 24-clip
## pack) simply doesn't play — locomotion keeps showing and the body still moves, because movement is
## code-driven, not root-motion. Drop in a supplemental animation .glb (see the asset README) and
## those states light up automatically through HumanoidClipMap with no code change.
##
## Pure of autoloads; only touches the model subtree handed to it. Lives under shared/3d so any layer
## can use it.
class_name HumanoidAnimator
extends Node

## Fired when a locking one-shot action (its lock window) finishes and locomotion resumes. `state` is
## the logical action id that ended. Consumers can chain follow-ups (e.g. a combo) off this.
signal action_finished(state: StringName)

# ── Tuning ───────────────────────────────────────────────────────────────────────────────────
## Crossfade time when switching between looping locomotion clips (idle↔walk↔run, etc.).
const LOCO_BLEND: float = 0.18
## Crossfade time into a one-shot action (snappier than locomotion so hits read immediately).
const ACTION_BLEND: float = 0.12
## Planar speed (m/s) below which the model is considered standing still (plays the idle of the mode).
const IDLE_SPEED_EPS: float = 0.15
## Planar speed (m/s) at/above which ground locomotion uses RUN rather than WALK.
const WALK_RUN_THRESHOLD: float = 9.0
## Movement speed (m/s) at which the WALK / RUN clip plays at its natural rate (speed_scale 1.0). The
## clip's playback speed scales with the actual speed around these so the feet don't slide, clamped.
const NOMINAL_WALK_SPEED: float = 6.0
const NOMINAL_RUN_SPEED: float = 22.0
## Clamp on the locomotion playback speed multiplier so legs neither freeze nor blur at speed extremes
## (the overworld's 5× arcade sprint would otherwise blur the run cycle).
const SPEED_SCALE_MIN: float = 0.7
const SPEED_SCALE_MAX: float = 1.6

## Supplemental animation .glb(s) whose clips are merged into a character's AnimationPlayer at attach
## time so the states the character's own baked clips lack (jump / fall / crouch / swim / sit / …)
## light up with no per-character work. The list spans BOTH shipped rigs; the merge is rig-aware
## (see `_merge_one` / `_rig_compatible`), so each character only absorbs the packs whose skeleton
## matches its own — listing multiple rigs here is safe. Missing files are skipped silently.
const SUPPLEMENTAL_ANIM_GLBS: Array[String] = [
	# Optional zero-config drop-in on the shipped Quaternius "Ultimate Animated Characters" rig
	# (see ff27/assets/characters/animations/README.md). Absent by default.
	"res://ff27/assets/characters/animations/extra_animations.glb",
	# Quaternius "Universal Animation Library" — full clip sets on the UE-Mannequin rig the Universal
	# Base Characters use (root/pelvis/spine_01/…/thigh_l/calf_l/foot_l). These carry the locomotion
	# + jump/fall/crouch/swim/sit/… those base characters (which ship with no baked clips) need.
	"res://ff27/assets/characters/animations/UAL1_Standard.glb",
	"res://ff27/assets/characters/animations/UAL2_Standard.glb",
	# (UAL2_Mannequin_F.glb is a rig-reference mannequin carrying 0 clips — nothing to merge.)
]

## Minimum fraction of a supplemental pack's bones that must exist on the target skeleton for its
## clips to be merged. Same-rig packs score ~1.0; a different rig (e.g. UE-Mannequin clips against the
## Quaternius rig) scores ~0 and is skipped, so a pack never merges clips that would animate nothing.
const RIG_MATCH_THRESHOLD: float = 0.5

## Session cache of each supplemental file's parsed contents, so a (possibly large, mesh-bearing)
## .glb is instantiated at most once: path → { "bones": PackedStringArray, "clips": { name: Animation } }.
## An empty Dictionary caches a missing / unusable file (negative result).
static var _supp_cache: Dictionary = {}

# ── Discovered model nodes ─────────────────────────────────────────────────────────────────────
var _player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
## logical StringName → actual clip name String ("" when the rig has no clip for that state).
var _clips: Dictionary = {}

# ── Runtime state ──────────────────────────────────────────────────────────────────────────────
var _current_clip: String = ""        # the clip currently playing (locomotion or action)
var _action_state: StringName = &""   # logical id of the in-progress locking action (&"" when none)
var _action_lock: bool = false        # while true, locomotion is suppressed (an action owns the body)
var _action_time_left: float = 0.0    # seconds remaining on the current action lock
var _dead: bool = false               # death pose held; tick() is inert until cleared
## A SUSTAINED looping "work" state (harvest / build) that replaces the idle pose while the body is
## stationary on the ground; &"" when none. Set via set_loop_action(); locomotion overrides it when
## the unit moves. Unlike _action_state (a timed one-shot), this persists until changed.
var _loop_action: StringName = &""

# Caller-set context flags (set before tick(); see the setters). Priority boat > sit > swim > crouch > air.
var _crouching: bool = false
var _swimming: bool = false
var _sitting: bool = false
## True while steering a boat — plays the lantern-holding idle (a hand-on-the-tiller look) instead of
## the seated pose. Set via set_boating() before tick(). Resolves via HumanoidClipMap.BOAT (the
## Quaternius UAL2 `Idle_Lantern_Loop`), falling back to SIT then IDLE on a rig without it.
var _boating: bool = false
## True while the body is hauling a load — swaps the ground WALK clip for the carry-walk clip (when the
## rig has one; else WALK via the clip map's fallback). Set via set_carrying() before tick().
var _carrying: bool = false

# Per-instance locomotion tuning, initialised from the consts above (so a caller that never touches
# them keeps the player's exact behaviour) and overridable via configure_locomotion(). The shipped
# values suit the overworld player's arcade speeds; a slow ambient quadruped (the overworld
# creatures) sets a much lower walk→run threshold and nominal gait speeds so its Walk⇄Gallop reads
# at its own ~1.5/6 m/s instead of never reaching the 9 m/s player threshold.
var _walk_run_threshold: float = WALK_RUN_THRESHOLD
var _nominal_walk_speed: float = NOMINAL_WALK_SPEED
var _nominal_run_speed: float = NOMINAL_RUN_SPEED


## Discovers `model_root`'s AnimationPlayer (and Skeleton3D), wires up the clip map, parents a new
## HumanoidAnimator under `model_root`, and starts it idling. Returns the animator, or null when the
## model has no AnimationPlayer (e.g. the procedural placeholder humanoid) — callers treat null as
## "this body can't be animated" and simply skip driving it. `overrides` ({ logical: "Exact Clip" })
## is forwarded to HumanoidClipMap for rigs the name heuristics guess wrong.
static func attach(model_root: Node3D, overrides: Dictionary = {}) -> HumanoidAnimator:
	if model_root == null:
		return null
	var existing := _existing_animator(model_root)
	if existing != null: return existing
	var player: AnimationPlayer = _first_of_type(model_root, "AnimationPlayer") as AnimationPlayer
	var skeleton: Skeleton3D = _first_of_type(model_root, "Skeleton3D") as Skeleton3D
	# A character whose .glb ships no baked clips (e.g. the Universal Base Characters) imports with a
	# Skeleton3D but NO AnimationPlayer — Godot's glTF importer only makes one when clips are present.
	# Synthesise an empty player so the supplemental libraries below can drive the rig; with no
	# skeleton either there is nothing to animate, so the caller falls back to the placeholder body.
	if player == null:
		if skeleton == null:
			return null
		player = AnimationPlayer.new()
		player.name = "AnimationPlayer"
		model_root.add_child(player)
		# Resolve bone-track paths relative to model_root (see _retarget_bone_tracks).
		player.root_node = player.get_path_to(model_root)
	var anim := HumanoidAnimator.new()
	anim.name = "HumanoidAnimator"
	anim._player = player
	anim._skeleton = skeleton
	# Merge any supplemental animation libraries (extra clips on a MATCHING rig) BEFORE resolving the
	# clip map, so jump/fall/crouch/swim/… map immediately when a compatible pack is present.
	for extra_path: String in SUPPLEMENTAL_ANIM_GLBS:
		anim._merge_one(extra_path)
	anim._clips = HumanoidClipMap.resolve(player, overrides)
	model_root.add_child(anim)
	anim._force_loops()
	anim._start_idle()
	return anim


static func _existing_animator(node: Node) -> HumanoidAnimator:
	for child: Node in node.get_children():
		if child is HumanoidAnimator: return child
		var found := _existing_animator(child)
		if found != null: return found
	return null


# ── Per-frame driving ─────────────────────────────────────────────────────────────────────────

## Drives locomotion for this frame. Call once per (physics) frame from the owner:
##   planar_speed  — horizontal speed in m/s (Vector2(velocity.x, velocity.z).length()).
##   grounded      — on the floor (false → airborne; uses JUMP/FALL when the rig has them).
##   vertical_vel  — velocity.y, used only to pick JUMP (rising) vs FALL (descending) when airborne.
##   delta         — frame time, to advance the action-lock timer.
## While a locking action is mid-play this suppresses locomotion until the lock elapses.
func tick(planar_speed: float, grounded: bool, vertical_vel: float, delta: float) -> void:
	if not is_instance_valid(_player) or _dead:
		return
	if _action_lock:
		_action_time_left -= delta
		if _action_time_left > 0.0:
			return
		_action_lock = false
		var finished: StringName = _action_state
		_action_state = &""
		action_finished.emit(finished)
		# Fall through and pick locomotion immediately so there is no idle blip after the action.
	_drive_locomotion(planar_speed, grounded, vertical_vel)


## Selects and plays the looping clip for the current base mode + speed.
func _drive_locomotion(planar_speed: float, grounded: bool, vertical_vel: float) -> void:
	var moving: bool = planar_speed >= IDLE_SPEED_EPS
	var clip: String = ""
	var speed_scale: float = 1.0

	if _boating:
		# Steering a ship: hold the lantern idle (the clip map resolves it to the merged clip's actual
		# name — library prefix included — and falls back to the seated pose, then idle, on rigs without it).
		clip = _clip(HumanoidClipMap.BOAT)
	elif _sitting:
		clip = _clip(HumanoidClipMap.SIT)
	elif _swimming:
		clip = _clip(HumanoidClipMap.SWIM) if moving else _clip(HumanoidClipMap.SWIM_IDLE)
	elif _crouching:
		clip = _clip(HumanoidClipMap.CROUCH_WALK) if moving else _clip(HumanoidClipMap.CROUCH_IDLE)
	elif not grounded:
		clip = _clip(HumanoidClipMap.JUMP) if vertical_vel > 0.5 else _clip(HumanoidClipMap.FALL)
		# No air clip on this rig: hold whatever is playing rather than snapping to idle mid-air.
		if clip == "":
			clip = _current_clip
	else:
		if not moving:
			# A sustained work action (harvest / build) replaces the idle pose while the unit stands and
			# works; the moment it moves the walk/run branches below take over again. A rig missing the
			# work clip ("") simply falls through to idle.
			if _loop_action != &"":
				var work_clip: String = _clip(_loop_action)
				if work_clip != "":
					_play_work_loop(work_clip)
					return
			clip = _clip(HumanoidClipMap.IDLE)
		elif planar_speed < _walk_run_threshold:
			# Carrying a load swaps in the carry-walk clip (CARRY falls back to WALK on rigs without it).
			clip = _clip(HumanoidClipMap.CARRY) if _carrying else _clip(HumanoidClipMap.WALK)
			speed_scale = _gait_scale(planar_speed, _nominal_walk_speed)
		else:
			clip = _clip(HumanoidClipMap.RUN)
			speed_scale = _gait_scale(planar_speed, _nominal_run_speed)

	if clip == "":
		clip = _clip(HumanoidClipMap.IDLE)
	_play_loop(clip, speed_scale)


# ── Actions ────────────────────────────────────────────────────────────────────────────────────

## Fires a one-shot action clip (ATTACK, ROLL, WAVE, CAST, INTERACT, HIT, …). Returns false when the
## rig has no clip for `state` (caller can branch on that). `lock_time` controls how long locomotion
## is suppressed so the action reads:
##   < 0  → lock for the clip's full length (default; the action plays to completion).
##   0    → no lock (the action blends but the very next move input overrides it — for cancelable
##          flourishes layered over movement).
##   > 0  → lock for exactly this many seconds (e.g. a dodge whose movement window is shorter than the
##          long roll clip).
func request_action(state: StringName, lock_time: float = -1.0) -> bool:
	return _play_action(_clip(state), state, lock_time, false)


## An exact animation from a caller-owned library, optionally played to a fixed deadline.
## Logical states and normal-rate playback remain available through request_action().
func request_named_action(clip: StringName, lock_time: float) -> bool:
	return _play_action(String(clip), clip, lock_time, true)


func _play_action(clip: String, state: StringName, lock_time: float, fit: bool) -> bool:
	if not is_instance_valid(_player) or _dead or clip.is_empty() or not _player.has_animation(clip):
		return false
	var length := _clip_length(clip)
	var t := lock_time if lock_time >= 0.0 else length
	_player.speed_scale = length / t if fit and t > 0.0 else 1.0
	# A fitted follow-through starts on the actual contact pose. Normal locomotion
	# and legacy actions retain their usual blend.
	_player.play(clip, 0.0 if fit else ACTION_BLEND)
	if fit:
		_player.seek(0.0, true)
	_current_clip = clip
	_action_state = state
	_action_lock = t > 0.0
	_action_time_left = t
	return true


## True while a locking action owns the body (so the owner can, e.g., suppress new attacks).
func is_action_playing() -> bool:
	return _action_lock


## Sets a SUSTAINED looping "work" action (e.g. harvesting / building) that plays while the body is
## otherwise stationary on the ground, in place of the idle pose; locomotion still takes over the
## moment the unit moves. Unlike request_action() (a timed one-shot that locks out locomotion), this
## persists until you change it or call clear_loop_action(). Pass a logical state (HumanoidClipMap.CHOP
## / GATHER / BUILD / …). Returns true when the rig actually has a clip for `state` (else the unit just
## keeps idling while it works — graceful). Cheap and idempotent: safe to call every frame.
func set_loop_action(state: StringName) -> bool:
	_loop_action = state
	return _clip(state) != ""


## Clears any sustained loop action set by set_loop_action() (next tick returns to idle / locomotion).
func clear_loop_action() -> void:
	_loop_action = &""


## Plays clip `clip_name` directly by its actual (rig) name, bypassing the logical-state map and the
## locomotion driver — for tooling that previews ANY specific clip a rig (or a merged supplemental
## pack) carries, not just the ~24 logical states. Returns false when the player has no such clip.
## The 3D Object Editor drives this instead of tick(), so locomotion never overrides the chosen clip;
## it clears any death / action lock first so the preview always takes. It does NOT mutate the clip's
## loop_mode (those Animation resources are shared across scene instances) — a caller that wants a
## one-shot to repeat in a preview re-issues it on the player's `animation_finished` signal.
func play_named(clip_name: String) -> bool:
	if not is_instance_valid(_player) or not _player.has_animation(clip_name):
		return false
	_dead = false
	_action_lock = false
	_action_state = &""
	_player.speed_scale = 1.0
	_player.play(clip_name, ACTION_BLEND)
	_current_clip = clip_name
	return true


## Plays the death clip and freezes on its last frame; tick()/actions go inert until cleared with
## set_dead(false). No-op visual when the rig has no death clip (state still latches).
func set_dead(on: bool) -> void:
	_dead = on
	if not is_instance_valid(_player):
		return
	if on:
		_action_lock = false
		var clip: String = _clip(HumanoidClipMap.DEATH)
		if clip != "":
			_player.speed_scale = 1.0
			_player.play(clip, ACTION_BLEND)
			_current_clip = clip
	else:
		_current_clip = ""   # force locomotion re-selection next tick


## Resume after an external pose driver (e.g. a temporary physics reaction).
## Force the actual player back to the current ground clip after that driver
## has borrowed the AnimationPlayer, without overriding the death latch.
func begin_ground_locomotion() -> void:
	if _dead:
		return
	_current_clip=""
	_action_lock=false
	_action_state=&""
	_drive_locomotion(0.0,true,0.0)


# ── Context setters (call before tick when the mode changes; cheap to call every frame) ──────────

func set_crouching(on: bool) -> void:
	_crouching = on

func set_swimming(on: bool) -> void:
	_swimming = on

func set_sitting(on: bool) -> void:
	_sitting = on

## Marks the body as steering a boat (plays the lantern idle via HumanoidClipMap.BOAT). Cheap + idempotent.
func set_boating(on: bool) -> void:
	_boating = on

## Marks the body as carrying a load (swaps WALK → carry-walk while moving on the ground). Cheap and
## idempotent; safe to call every frame.
func set_carrying(on: bool) -> void:
	_carrying = on


## Retunes the speed→gait mapping for a non-player rig. `walk_run_threshold` is the planar speed
## (m/s) at/above which ground locomotion switches from WALK to RUN; `nominal_walk` / `nominal_run`
## are the speeds at which the WALK / RUN clip plays at its natural rate (speed_scale 1.0), so the
## feet track the actual movement. Defaults (kept when this is never called) are the player's arcade
## values; the ambient creatures call this with their own slow walk / gallop speeds.
func configure_locomotion(walk_run_threshold: float, nominal_walk: float, nominal_run: float) -> void:
	_walk_run_threshold = walk_run_threshold
	_nominal_walk_speed = maxf(nominal_walk, 0.01)
	_nominal_run_speed = maxf(nominal_run, 0.01)


# ── Introspection (UI / debug / IK wiring) ──────────────────────────────────────────────────────

## The model's Skeleton3D (or null) — handed to HumanoidIK / HumanoidAttachments.
func get_skeleton() -> Skeleton3D:
	return _skeleton

## The driven AnimationPlayer (or null).
func get_player() -> AnimationPlayer:
	return _player

## True when the rig actually has a clip for `state` (after fallbacks). Lets a caller avoid requesting
## actions that would no-op.
func has_state(state: StringName) -> bool:
	return _clip(state) != ""

## The actual AnimationPlayer clip name a logical `state` resolves to (after overrides + fallbacks), or
## "" when the rig has none. Public so a stance overlay can SAMPLE the clip's pose (see UpperBodyStance).
func clip_for(state: StringName) -> String:
	return _clip(state)

## The resolved logical→clip table (copy) — handy for a debug overlay listing what mapped to what.
func resolved_clips() -> Dictionary:
	return _clips.duplicate()


# ── Internals ───────────────────────────────────────────────────────────────────────────────────

## Plays `clip` as the looping base if it differs from what's playing (crossfading in), and keeps its
## playback speed synced to the movement each frame without restarting it.
func _play_loop(clip: String, speed_scale: float) -> void:
	if clip == "":
		return
	if clip != _current_clip:
		_player.play(clip, LOCO_BLEND)
		_current_clip = clip
	# Only one clip plays at a time (no blend tree), so the global speed_scale IS this clip's speed.
	_player.speed_scale = speed_scale


## Plays a sustained "work" clip (harvest / build) looped at its natural speed, crossfading in. Forces
## the clip's loop_mode (glTF clips usually import unlooped) so the work cycles instead of freezing on
## the last frame. Safe to call every frame — only (re)issues the play when switching to a new clip.
## The clip here is a per-animator merged duplicate (supplemental packs are duplicated before being
## added), so mutating its loop_mode does not leak across other characters.
func _play_work_loop(clip: String) -> void:
	if clip == "":
		return
	if clip != _current_clip:
		if _player.has_animation(clip):
			var anim: Animation = _player.get_animation(clip)
			if anim != null and anim.loop_mode == Animation.LOOP_NONE:
				anim.loop_mode = Animation.LOOP_LINEAR
		_player.play(clip, ACTION_BLEND)
		_current_clip = clip
	_player.speed_scale = 1.0


func _start_idle() -> void:
	var clip: String = _clip(HumanoidClipMap.IDLE)
	if clip != "":
		_player.play(clip)
		_current_clip = clip


## Forces the looping states' clips to loop, since glTF-imported clips often default to no-loop (a
## walk that played once and froze would look broken). One-shots (attack/roll/death/…) are left
## unlooped so they play once and, for death, hold the last frame.
func _force_loops() -> void:
	var looping: Array[StringName] = [
		HumanoidClipMap.IDLE, HumanoidClipMap.WALK, HumanoidClipMap.RUN,
		HumanoidClipMap.RUN_BACK, HumanoidClipMap.STRAFE_L, HumanoidClipMap.STRAFE_R,
		HumanoidClipMap.CROUCH_IDLE, HumanoidClipMap.CROUCH_WALK,
		HumanoidClipMap.SWIM, HumanoidClipMap.SWIM_IDLE,
		HumanoidClipMap.JUMP, HumanoidClipMap.FALL, HumanoidClipMap.SIT,
		HumanoidClipMap.BOAT, HumanoidClipMap.CARRY,
	]
	var done: Dictionary = {}
	for state: StringName in looping:
		var clip: String = _clip(state)
		if clip == "" or done.has(clip):
			continue
		done[clip] = true
		if _player.has_animation(clip):
			var anim: Animation = _player.get_animation(clip)
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR


## Merges every clip from an animation-only .glb at `path` into this rig's AnimationPlayer, then
## re-resolves the clip map so newly-available states (jump/fall/…) take effect, and re-applies loops.
## Returns how many clips were added. Public so a layer can hot-add a clip set at runtime; the .glb
## must rig to the same skeleton (same bone names) for its clips to actually drive this character.
func add_animation_glb(path: String) -> int:
	if not is_instance_valid(_player):
		return 0
	var added: int = _merge_one(path)
	if added > 0:
		_clips = HumanoidClipMap.resolve(_player)
		_force_loops()
	return added


## Copies clips from the animation .glb at `path` into the default library WITHOUT re-resolving (the
## caller batches that). Returns the count added; 0 when the file is missing, carries no clips, or
## targets an incompatible rig. Names already present are skipped so the character's own baked clips
## always win. A pack that carries its own skeleton must share this character's bone names (the rig
## gate); a clip-only pack (no skeleton) is trusted. Merged clips are duplicated and their bone-track
## paths retargeted onto THIS character's skeleton, so a pack imported standalone drives this rig.
func _merge_one(path: String) -> int:
	if not is_instance_valid(_player):
		return 0
	var entry: Dictionary = _load_supplemental(path)
	if entry.is_empty():
		return 0
	# Rig gate: a pack that ships a skeleton must match this character's bone names. A clip-only pack
	# (no skeleton to compare) can't be checked, so it's trusted — the documented same-rig contract.
	var src_bones: PackedStringArray = entry.get("bones", PackedStringArray())
	if src_bones.size() > 0 and not _rig_compatible(src_bones):
		return 0
	var lib: AnimationLibrary = _ensure_default_library()
	var skel_rel: String = _skeleton_track_prefix()
	var target_bones: Dictionary = _target_bone_set()
	var clips: Dictionary = entry.get("clips", {})
	var added: int = 0
	for clip_name: String in clips:
		var key: StringName = StringName(clip_name)
		if lib.has_animation(key):
			continue
		var src_anim: Animation = clips[clip_name]
		if src_anim == null:
			continue
		var anim_copy: Animation = src_anim.duplicate(true)
		if skel_rel != "" and not target_bones.is_empty():
			_retarget_bone_tracks(anim_copy, skel_rel, target_bones)
		lib.add_animation(key, anim_copy)
		added += 1
	return added


## Loads + parses a supplemental .glb once and caches the result for the session: its skeleton bone
## names and a name→Animation map. Heavy (mesh-bearing) packs are instantiated at most once total.
## Returns {} for a missing/unloadable file or one with no clips (cached as a negative result).
static func _load_supplemental(path: String) -> Dictionary:
	if _supp_cache.has(path):
		return _supp_cache[path]
	var result: Dictionary = {}
	if ResourceLoader.exists(path):
		var packed: PackedScene = load(path) as PackedScene
		if packed != null:
			var temp: Node = packed.instantiate()
			var src_player: AnimationPlayer = _first_of_type(temp, "AnimationPlayer") as AnimationPlayer
			var src_skel: Skeleton3D = _first_of_type(temp, "Skeleton3D") as Skeleton3D
			var bones := PackedStringArray()
			if src_skel != null:
				for i: int in src_skel.get_bone_count():
					bones.append(src_skel.get_bone_name(i))
			var clips: Dictionary = {}
			if src_player != null:
				for clip_name: String in src_player.get_animation_list():
					var a: Animation = src_player.get_animation(clip_name)
					if a != null:
						# Duplicate so the cached copy outlives `temp` and stays pristine (each merge
						# re-duplicates before retargeting).
						clips[clip_name] = a.duplicate(true)
			temp.free()
			if not clips.is_empty():
				result = {"bones": bones, "clips": clips}
	_supp_cache[path] = result
	return result


## True when `src_bones` (a supplemental pack's skeleton) shares at least RIG_MATCH_THRESHOLD of its
## bones with this character's skeleton — i.e. its clips can actually drive this rig.
func _rig_compatible(src_bones: PackedStringArray) -> bool:
	if _skeleton == null:
		return false
	return rig_match_fraction(src_bones, _target_bone_set()) >= RIG_MATCH_THRESHOLD


## Peeks an animation-bearing .glb / .gltf WITHOUT instancing it into a live scene: returns its
## skeleton bone names and the names + lengths of every baked clip, reusing the same cached parse the
## supplemental merge uses (so a file is loaded at most once per session). Public, reusable
## introspection for tooling — the 3D Object Editor's project-wide animation index calls this on every
## model file to learn which carry clips and on which rig. Returns {} for a missing / unloadable file
## or one carrying no clips. Shape: { "bones": PackedStringArray, "clips": Array[Dictionary] } where
## each clip is { "name": String, "length": float }.
static func inspect_glb(path: String) -> Dictionary:
	var entry: Dictionary = _load_supplemental(path)
	if entry.is_empty():
		return {}
	var clips_in: Dictionary = entry.get("clips", {})
	var clips_out: Array[Dictionary] = []
	for clip_name: String in clips_in:
		var a: Animation = clips_in[clip_name]
		clips_out.append({"name": clip_name, "length": a.length if a != null else 0.0})
	return {"bones": entry.get("bones", PackedStringArray()), "clips": clips_out}


## Fraction of `src_bones` (a candidate clip pack's skeleton) whose names also exist in `target_bones`
## (a { bone_name: true } set, e.g. from skeleton_bone_set()) — the rig-match score the merge gate and
## the 3D Object Editor's animation index both rank by: ~1.0 for the same rig, ~0 for an unrelated one.
## Static + public so tooling can score / filter animation sources without an attached animator. Returns
## 0.0 when either side is empty (nothing to match against).
static func rig_match_fraction(src_bones: PackedStringArray, target_bones: Dictionary) -> float:
	if src_bones.is_empty() or target_bones.is_empty():
		return 0.0
	var hits: int = 0
	for b: String in src_bones:
		if target_bones.has(b):
			hits += 1
	return float(hits) / float(src_bones.size())


## A skeleton's bone names as a set ({ name: true }) for fast membership tests, or {} when null.
## Static so tooling can build the rig-match target set straight from a model's Skeleton3D.
static func skeleton_bone_set(skel: Skeleton3D) -> Dictionary:
	var out: Dictionary = {}
	if skel == null:
		return out
	for i: int in skel.get_bone_count():
		out[skel.get_bone_name(i)] = true
	return out


## This character's skeleton bone names as a set ({ name: true }), or {} when there is no skeleton.
func _target_bone_set() -> Dictionary:
	return skeleton_bone_set(_skeleton)


## The path from the node the player's tracks are relative to (its `root_node`) down to the skeleton,
## used to rebuild merged bone-track paths so they resolve on this character. "" when unavailable.
func _skeleton_track_prefix() -> String:
	if _skeleton == null or not is_instance_valid(_player):
		return ""
	var anchor: Node = _player.get_node_or_null(_player.root_node)
	if anchor == null:
		anchor = _player.get_parent()
	if anchor == null:
		return ""
	return String(anchor.get_path_to(_skeleton))


## Rewrites every 3D bone-transform track in `anim` to address THIS character's skeleton
## (`skel_rel`:bone), so a clip authored against another instance of the same rig drives this one.
## Non-bone transform tracks (no bone subname) and bones absent from this skeleton are left untouched.
func _retarget_bone_tracks(anim: Animation, skel_rel: String, target_bones: Dictionary) -> void:
	for ti: int in anim.get_track_count():
		var ttype: int = anim.track_get_type(ti)
		if ttype != Animation.TYPE_POSITION_3D and ttype != Animation.TYPE_ROTATION_3D \
				and ttype != Animation.TYPE_SCALE_3D:
			continue
		var p: NodePath = anim.track_get_path(ti)
		var sub_count: int = p.get_subname_count()
		if sub_count < 1:
			continue  # a plain Node3D transform track, not a bone track
		var bone: String = p.get_subname(sub_count - 1)
		if not target_bones.has(bone):
			continue
		anim.track_set_path(ti, NodePath(skel_rel + ":" + bone))


## The AnimationPlayer's default ("") library, creating and attaching an empty one when absent.
func _ensure_default_library() -> AnimationLibrary:
	if _player.has_animation_library(&""):
		return _player.get_animation_library(&"")
	var lib := AnimationLibrary.new()
	_player.add_animation_library(&"", lib)
	return lib


## The actual clip name for a logical state ("" when unmapped).
func _clip(state: StringName) -> String:
	return str(_clips.get(state, ""))


## The length (seconds) of `clip`, or a short default when it can't be read.
func _clip_length(clip: String) -> float:
	if _player.has_animation(clip):
		var anim: Animation = _player.get_animation(clip)
		if anim != null:
			return anim.length
	return 0.5


## Movement-matched playback multiplier: speed / nominal, clamped so legs neither stall nor blur.
func _gait_scale(planar_speed: float, nominal: float) -> float:
	if nominal <= 0.0:
		return 1.0
	return clampf(planar_speed / nominal, SPEED_SCALE_MIN, SPEED_SCALE_MAX)


## First descendant of `root` of the given class name (depth-first), or null. Uses find_children with
## owned=false so it reaches into an instanced .glb subtree (whose nodes aren't owned by `root`).
static func _first_of_type(root: Node, type_name: String) -> Node:
	var found: Array[Node] = root.find_children("*", type_name, true, false)
	if found.is_empty():
		return null
	return found[0]
