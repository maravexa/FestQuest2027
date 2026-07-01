## UpperBodyStance — a skeleton modifier that holds an UPPER-BODY pose (torso + arms + head) captured
## from one animation clip, while the LEGS keep playing whatever locomotion the AnimationPlayer drives.
##
## The shared HumanoidAnimator deliberately uses a single AnimationPlayer with direct crossfades (no
## AnimationTree / no bone-mask blending — a tree can't be validated without a Godot binary and fails
## silently). So to get "the legs walk while the arms hold the shield / spell pose" we run a tiny custom
## SkeletonModifier3D: each frame, AFTER the AnimationPlayer has posed the whole skeleton, this overrides
## only the upper-body bones with a pose sampled once from a held clip (Idle_Shield_Loop / Spell_Charge),
## blended in by `influence` (0 = no effect, 1 = full hold) so it eases in and out.
##
## Used by both the shield BLOCK stance and the spell CHARGE stance (PlayerController drives one of these
## for both — they are "the same thing": half move speed + leg locomotion/IK + a held upper-body pose).
##
## Reusable on any humanoid rig — the upper-body bone set is matched by name keyword (spine / chest /
## neck / head / shoulder / clavicle / arm / hand / fingers), excluding hips and the whole leg chain so
## the lower body is left entirely to the locomotion animation + foot IK.
class_name UpperBodyStance
extends SkeletonModifier3D

## Name keywords (lower-case, substring) identifying an UPPER-body bone. The leg chain (hips / pelvis /
## upperleg / lowerleg / thigh / calf / knee / foot / toe) carries none of these, so it is never held.
const _UPPER_KEYWORDS: PackedStringArray = [
	"spine", "chest", "torso", "neck", "head",
	"shoulder", "clavicle", "arm", "hand", "finger", "thumb", "index", "middle", "ring", "pinky",
]
## Defensive exclusions: bones that might otherwise contain an upper keyword as a substring but belong
## to the lower body and must stay with the locomotion animation. ("forearm" still matches "arm" and is
## kept; nothing in the leg chain matches an upper keyword, but this guards odd rig naming.)
const _EXCLUDE_KEYWORDS: PackedStringArray = ["leg", "thigh", "calf", "shin", "knee", "foot", "toe", "hip", "pelvis"]

## bone_index → {"rot": Quaternion (optional), "pos": Vector3 (optional)} captured from the held clip.
var _poses: Dictionary = {}

## Aim pitch (radians, + = look/aim up) bent into the spine chain AFTER the pose blend, so the upper body
## leans to aim / strike where the camera looks (look down → strike low, look up → strike high). It is
## INDEPENDENT of the captured hold pose — it applies even with no pose (melee / magic aim), scaled by
## `aim_influence` (0 = level, 1 = full pitch). Driven each frame by PlayerController from the camera pitch.
var aim_pitch: float = 0.0
var aim_influence: float = 0.0
## The vertical spine/chest chain the aim pitch bends (cached once), and its cache guard.
var _spine_bones: Array[int] = []
var _spine_cached: bool = false


## Attaches a fresh stance modifier under `skeleton` (inactive, zero influence). Mirrors HumanoidIK.attach.
static func attach(skeleton: Skeleton3D) -> UpperBodyStance:
	if skeleton == null:
		return null
	var s := UpperBodyStance.new()
	s.name = "UpperBodyStance"
	s.active = false
	s.influence = 0.0
	skeleton.add_child(s)
	return s


## Samples `clip_name` (an AnimationPlayer clip) at `time` and records the LOCAL pose of every
## upper-body bone, so _process_modification can hold it. Returns false (and captures nothing) when the
## clip is missing or the rig exposes no upper-body bones — the caller then leaves the modifier inactive.
func capture(player: AnimationPlayer, clip_name: String, time: float = 0.0) -> bool:
	_poses.clear()
	var skel: Skeleton3D = get_skeleton()
	if skel == null or player == null or clip_name == "" or not player.has_animation(clip_name):
		return false
	var anim: Animation = player.get_animation(clip_name)
	if anim == null:
		return false
	var t: float = clampf(time, 0.0, anim.length)
	for ti: int in range(anim.get_track_count()):
		var bone_name: String = String(anim.track_get_path(ti).get_concatenated_subnames())
		if bone_name == "" or not _is_upper(bone_name):
			continue
		var bi: int = skel.find_bone(bone_name)
		if bi < 0:
			continue
		var entry: Dictionary = _poses.get(bi, {})
		match anim.track_get_type(ti):
			Animation.TYPE_ROTATION_3D:
				entry["rot"] = anim.rotation_track_interpolate(ti, t)
			Animation.TYPE_POSITION_3D:
				entry["pos"] = anim.position_track_interpolate(ti, t)
		if not entry.is_empty():
			_poses[bi] = entry
	return not _poses.is_empty()


## True when `bone_name` names an upper-body bone (matches an upper keyword and no exclusion keyword).
func _is_upper(bone_name: String) -> bool:
	var n: String = bone_name.to_lower()
	for ex: String in _EXCLUDE_KEYWORDS:
		if n.contains(ex):
			return false
	for kw: String in _UPPER_KEYWORDS:
		if n.contains(kw):
			return true
	return false


## Runs in the skeleton's modifier stack AFTER the AnimationPlayer has posed the body: blends each
## captured upper-body bone from its animated pose toward the held stance pose by `influence`, leaving
## the legs (and everything not captured) exactly as the locomotion animation set them.
func _process_modification() -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	var amount: float = clampf(influence, 0.0, 1.0)
	if amount > 0.0 and not _poses.is_empty():
		for bi: int in _poses:
			var entry: Dictionary = _poses[bi]
			if entry.has("rot"):
				var cur_rot: Quaternion = skel.get_bone_pose_rotation(bi)
				skel.set_bone_pose_rotation(bi, cur_rot.slerp(entry["rot"], amount))
			if entry.has("pos"):
				var cur_pos: Vector3 = skel.get_bone_pose_position(bi)
				skel.set_bone_pose_position(bi, cur_pos.lerp(entry["pos"], amount))
	# Aim pitch bends the spine AFTER the pose blend — runs even when no pose is held (so a melee swing /
	# spell cast still aims up/down), which is why _process_modification no longer early-returns on an
	# empty pose set. The stance must be `active` (PlayerController keeps it active while aiming).
	_apply_aim_pitch(skel)


## Bends the cached spine/chest chain by `aim_pitch` (scaled by aim_influence), spread evenly across the
## chain so the whole upper body leans smoothly toward the aim. A no-op when the pitch or influence is
## ~0, or the rig exposes no spine chain.
func _apply_aim_pitch(skel: Skeleton3D) -> void:
	var amount: float = clampf(aim_influence, 0.0, 1.0)
	if amount <= 0.0 or is_zero_approx(aim_pitch):
		return
	if not _spine_cached:
		_cache_spine_bones(skel)
	if _spine_bones.is_empty():
		return
	var per: float = (aim_pitch * amount) / float(_spine_bones.size())
	var q: Quaternion = Quaternion(Vector3.RIGHT, per)   # local-X pitch (+ = up), applied per spine bone
	for bi: int in _spine_bones:
		skel.set_bone_pose_rotation(bi, skel.get_bone_pose_rotation(bi) * q)


## Collects the vertical spine/chest/torso chain (the bones the aim pitch bends), excluding the leg
## chain. Cached once — the skeleton's bone set is fixed for a given rig.
func _cache_spine_bones(skel: Skeleton3D) -> void:
	_spine_cached = true
	_spine_bones.clear()
	for bi: int in range(skel.get_bone_count()):
		var n: String = skel.get_bone_name(bi).to_lower()
		if not (n.contains("spine") or n.contains("chest") or n.contains("torso")):
			continue
		var excluded: bool = false
		for ex: String in _EXCLUDE_KEYWORDS:
			if n.contains(ex):
				excluded = true
				break
		if not excluded:
			_spine_bones.append(bi)
