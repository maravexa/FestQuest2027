## CharacterBoneMap — maps the MakeHuman-derived body_v1 export's bone names onto the canonical
## `SkeletonProfileHumanoid` (skeleton_v1). Every profile bone gets a CONCRETE mapping here; the
## retarget tooling and the future animation pipeline read this to bind source rigs onto the contract.
##
## We DO NOT trust the editor's green-dot BoneMap UI (it silently treats a "good enough" guess as mapped).
## Instead validate_bonemap() walks EVERY one of the 56 profile bones and asserts a concrete source, and —
## when handed a live Skeleton3D — verifies each chosen source bone actually exists on the rig and logs
## every collapse / rename / uncertain / extra bone EXPLICITLY.
##
## The mapping is keyed to the MakeHuman "Default" skeleton naming (the richest, most divergent export, so
## the divergence report is honest). Each entry lists CANDIDATE source names in preference order so a sister
## export (Default-no-toes / Game-engine / CMU) still resolves. The reason a clean BoneMap matters: the
## MakeHuman rig is a SUPERSET with twist/helper bones and a longer spine/neck than the profile, so the
## retarget must deliberately COLLAPSE and DROP — those decisions are recorded, not left implicit.
class_name CharacterBoneMap
extends Resource

## How a profile bone is fed from the source rig. All four are "concrete" (a non-empty source list); the
## non-DIRECT kinds are the ones that "did not map cleanly" and inform the retarget tooling.
enum MapKind {
	DIRECT = 0,     ## 1:1, same role, same/obvious name.
	RENAMED = 1,    ## 1:1 role but the source uses a different name (wrist→Hand, clavicle→Shoulder).
	COLLAPSED = 2,  ## several source bones fold into this one profile bone (5-seg spine, 3-seg neck, toes).
	UNCERTAIN = 3,  ## a plausible source exists but the binding needs an in-editor verify (eyes, jaw).
}

@export var body_version: StringName = CharacterStandard.BODY_VERSION

## The canonical body_v1 mapping: profile bone (StringName) -> { sources: Array[StringName], kind, note }.
## `sources[0]` is the preferred bind; the rest are accepted aliases. Authored as a const so it is the
## frozen default; `entries` (below) is seeded from it and is what instances serialise/override.
const BODY_V1: Dictionary = {
	# ── Spine column: MakeHuman's 5-segment spine + helper pelvis collapses onto profile's Hips + 3. The
	#    segment→profile boundary is a retarget choice, hence COLLAPSED/ambiguous. ─────────────────────
	&"Root": {"sources": [&"root"], "kind": MapKind.DIRECT, "note": ""},
	&"Hips": {"sources": [&"spine05", &"pelvis", &"hips"], "kind": MapKind.COLLAPSED, "note": "MakeHuman has no single hips bone; legs hang off pelvis.L/.R helpers parented to spine05. Bind Hips to spine05 and drop the pelvis helpers."},
	&"Spine": {"sources": [&"spine04", &"spine03"], "kind": MapKind.COLLAPSED, "note": "5-segment MakeHuman spine (spine05..spine01) folds into profile Spine/Chest/UpperChest; spine04/03 average into Spine."},
	&"Chest": {"sources": [&"spine02"], "kind": MapKind.COLLAPSED, "note": "spine02 chosen as Chest; the spine03/spine02 split is the ambiguous boundary."},
	&"UpperChest": {"sources": [&"spine01"], "kind": MapKind.COLLAPSED, "note": "spine01 (top thoracic) maps to UpperChest."},

	# ── Neck + head: 3-segment neck collapses to one Neck. ────────────────────────────────────────────
	&"Neck": {"sources": [&"neck01", &"neck02", &"neck03"], "kind": MapKind.COLLAPSED, "note": "MakeHuman neck01/neck02/neck03 fold into the single profile Neck; bind to neck01, intermediate segments dropped."},
	&"Head": {"sources": [&"head"], "kind": MapKind.DIRECT, "note": ""},

	# ── Face: present on the MakeHuman rig as helper bones but names vary by export; VERIFY in editor. ─
	&"LeftEye": {"sources": [&"eye.L", &"orbicularis03.L", &"eye_l"], "kind": MapKind.UNCERTAIN, "note": "MakeHuman eye deform bone naming varies (eye.L vs orbicularis*); confirm the correct deform bone before binding."},
	&"RightEye": {"sources": [&"eye.R", &"orbicularis03.R", &"eye_r"], "kind": MapKind.UNCERTAIN, "note": "see LeftEye."},
	&"Jaw": {"sources": [&"jaw", &"special04", &"temporalis02.L"], "kind": MapKind.UNCERTAIN, "note": "the MakeHuman Default face rig has no canonical single jaw deform bone; 'special04' is the usual jaw helper. VERIFY or leave the profile Jaw unbound (face is morph-driven, so this is low-risk)."},

	# ── Left arm: clavicle→Shoulder (rename); upperarm/lowerarm twist-split drops the *02 twist bones. ─
	&"LeftShoulder": {"sources": [&"clavicle.L"], "kind": MapKind.RENAMED, "note": "clavicle→Shoulder. MakeHuman also has a shoulder01.L deform helper with NO profile target — dropped on retarget."},
	&"LeftUpperArm": {"sources": [&"upperarm01.L", &"upperarm.L"], "kind": MapKind.COLLAPSED, "note": "MakeHuman splits the upper arm into upperarm01.L (bind) + upperarm02.L (twist, dropped)."},
	&"LeftLowerArm": {"sources": [&"lowerarm01.L", &"lowerarm.L"], "kind": MapKind.COLLAPSED, "note": "lowerarm01.L (bind) + lowerarm02.L (twist, dropped)."},
	&"LeftHand": {"sources": [&"wrist.L", &"hand.L"], "kind": MapKind.RENAMED, "note": "MakeHuman calls the hand root 'wrist.L'."},

	# Left fingers: MakeHuman finger<n>-<seg>.L. Per-finger metacarpals (metacarpal2..5.L) have no profile
	# target (they fold into Hand) and are dropped; the 3 phalanges map onto the profile's 3 joints.
	&"LeftThumbMetacarpal": {"sources": [&"finger1-1.L"], "kind": MapKind.RENAMED, "note": "MakeHuman thumb finger1-1=metacarpal."},
	&"LeftThumbProximal": {"sources": [&"finger1-2.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftThumbDistal": {"sources": [&"finger1-3.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftIndexProximal": {"sources": [&"finger2-1.L"], "kind": MapKind.RENAMED, "note": "MakeHuman per-finger metacarpal2.L (palm) has no profile target — dropped."},
	&"LeftIndexIntermediate": {"sources": [&"finger2-2.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftIndexDistal": {"sources": [&"finger2-3.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftMiddleProximal": {"sources": [&"finger3-1.L"], "kind": MapKind.RENAMED, "note": "metacarpal3.L dropped."},
	&"LeftMiddleIntermediate": {"sources": [&"finger3-2.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftMiddleDistal": {"sources": [&"finger3-3.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftRingProximal": {"sources": [&"finger4-1.L"], "kind": MapKind.RENAMED, "note": "metacarpal4.L dropped."},
	&"LeftRingIntermediate": {"sources": [&"finger4-2.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftRingDistal": {"sources": [&"finger4-3.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftLittleProximal": {"sources": [&"finger5-1.L"], "kind": MapKind.RENAMED, "note": "metacarpal5.L dropped."},
	&"LeftLittleIntermediate": {"sources": [&"finger5-2.L"], "kind": MapKind.RENAMED, "note": ""},
	&"LeftLittleDistal": {"sources": [&"finger5-3.L"], "kind": MapKind.RENAMED, "note": ""},

	# ── Right arm (mirror of left) ────────────────────────────────────────────────────────────────────
	&"RightShoulder": {"sources": [&"clavicle.R"], "kind": MapKind.RENAMED, "note": "clavicle→Shoulder; shoulder01.R helper dropped."},
	&"RightUpperArm": {"sources": [&"upperarm01.R", &"upperarm.R"], "kind": MapKind.COLLAPSED, "note": "upperarm02.R twist dropped."},
	&"RightLowerArm": {"sources": [&"lowerarm01.R", &"lowerarm.R"], "kind": MapKind.COLLAPSED, "note": "lowerarm02.R twist dropped."},
	&"RightHand": {"sources": [&"wrist.R", &"hand.R"], "kind": MapKind.RENAMED, "note": "wrist→Hand."},
	&"RightThumbMetacarpal": {"sources": [&"finger1-1.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightThumbProximal": {"sources": [&"finger1-2.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightThumbDistal": {"sources": [&"finger1-3.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightIndexProximal": {"sources": [&"finger2-1.R"], "kind": MapKind.RENAMED, "note": "metacarpal2.R dropped."},
	&"RightIndexIntermediate": {"sources": [&"finger2-2.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightIndexDistal": {"sources": [&"finger2-3.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightMiddleProximal": {"sources": [&"finger3-1.R"], "kind": MapKind.RENAMED, "note": "metacarpal3.R dropped."},
	&"RightMiddleIntermediate": {"sources": [&"finger3-2.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightMiddleDistal": {"sources": [&"finger3-3.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightRingProximal": {"sources": [&"finger4-1.R"], "kind": MapKind.RENAMED, "note": "metacarpal4.R dropped."},
	&"RightRingIntermediate": {"sources": [&"finger4-2.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightRingDistal": {"sources": [&"finger4-3.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightLittleProximal": {"sources": [&"finger5-1.R"], "kind": MapKind.RENAMED, "note": "metacarpal5.R dropped."},
	&"RightLittleIntermediate": {"sources": [&"finger5-2.R"], "kind": MapKind.RENAMED, "note": ""},
	&"RightLittleDistal": {"sources": [&"finger5-3.R"], "kind": MapKind.RENAMED, "note": ""},

	# ── Legs: twist-split drops the *02 bones; many MakeHuman toe bones collapse to one profile Toes. ──
	&"LeftUpperLeg": {"sources": [&"upperleg01.L", &"upperleg.L"], "kind": MapKind.COLLAPSED, "note": "upperleg02.L twist dropped."},
	&"LeftLowerLeg": {"sources": [&"lowerleg01.L", &"lowerleg.L"], "kind": MapKind.COLLAPSED, "note": "lowerleg02.L twist dropped."},
	&"LeftFoot": {"sources": [&"foot.L"], "kind": MapKind.DIRECT, "note": ""},
	&"LeftToes": {"sources": [&"toe1-1.L", &"ball.L"], "kind": MapKind.COLLAPSED, "note": "MakeHuman's per-toe bones (toe1-1.L..toe5-3.L) collapse to the single profile LeftToes; bind to the big-toe base / ball."},
	&"RightUpperLeg": {"sources": [&"upperleg01.R", &"upperleg.R"], "kind": MapKind.COLLAPSED, "note": "upperleg02.R twist dropped."},
	&"RightLowerLeg": {"sources": [&"lowerleg01.R", &"lowerleg.R"], "kind": MapKind.COLLAPSED, "note": "lowerleg02.R twist dropped."},
	&"RightFoot": {"sources": [&"foot.R"], "kind": MapKind.DIRECT, "note": ""},
	&"RightToes": {"sources": [&"toe1-1.R", &"ball.R"], "kind": MapKind.COLLAPSED, "note": "per-toe bones collapse to RightToes."},
}

## MakeHuman source bones that are INTENTIONALLY DROPPED on retarget (no profile target): twist/helper
## bones and the longer spine/neck/toe chains. Recorded so the retarget tooling can warn rather than
## silently lose them, and so the divergence report is complete.
const EXTRA_SOURCE_BONES: Array[StringName] = [
	&"pelvis.L", &"pelvis.R",
	&"shoulder01.L", &"shoulder01.R",
	&"upperarm02.L", &"upperarm02.R",
	&"lowerarm02.L", &"lowerarm02.R",
	&"upperleg02.L", &"upperleg02.R",
	&"lowerleg02.L", &"lowerleg02.R",
	&"metacarpal1.L", &"metacarpal2.L", &"metacarpal3.L", &"metacarpal4.L", &"metacarpal5.L",
	&"metacarpal1.R", &"metacarpal2.R", &"metacarpal3.R", &"metacarpal4.R", &"metacarpal5.R",
	&"neck02", &"neck03",
]

## Instance copy of BODY_V1 (so a .tres can override per-export). Seeded in _init from the const default.
@export var entries: Dictionary = {}


func _init() -> void:
	if entries.is_empty():
		entries = BODY_V1.duplicate(true)


## Factory for the canonical body_v1 bone map.
static func for_body_v1() -> CharacterBoneMap:
	var bm := CharacterBoneMap.new()
	bm.entries = BODY_V1.duplicate(true)
	return bm


## The preferred source bone name for a profile bone (sources[0]), or &"" when unmapped.
func source_for(profile_bone: StringName) -> StringName:
	var e: Dictionary = entries.get(profile_bone, {})
	var srcs: Array = e.get("sources", [])
	return StringName(str(srcs[0])) if not srcs.is_empty() else &""


## Validates that EVERY profile bone has a concrete mapping. When `skel` is supplied (a live MakeHuman
## export), additionally confirms at least one candidate source bone exists on it and records which exact
## name resolved. Returns:
##   { ok, errors[], unclean[]  (profile bones whose kind != DIRECT, each {bone,kind,note,resolved}),
##     missing_on_rig[] (profile bones whose candidates were all absent — only when skel given),
##     extra_on_rig[]   (source bones present on the rig but bound to nothing — only when skel given) }
## This is the "walk every bone, trust nothing" routine; it logs every non-clean case explicitly.
func validate_bonemap(skel: Skeleton3D = null) -> Dictionary:
	var errors: Array[String] = []
	var unclean: Array[Dictionary] = []
	var missing_on_rig: Array[StringName] = []

	for profile_bone: StringName in CharacterStandard.PROFILE_BONES:
		if not entries.has(profile_bone):
			errors.append("profile bone '%s' has NO entry in the bone map." % profile_bone)
			continue
		var e: Dictionary = entries[profile_bone]
		var srcs: Array = e.get("sources", [])
		if srcs.is_empty():
			errors.append("profile bone '%s' has an EMPTY source list (no concrete mapping)." % profile_bone)
			continue

		var kind: int = int(e.get("kind", MapKind.DIRECT))
		var resolved: StringName = &""
		if skel != null:
			resolved = _resolve_on_rig(skel, srcs)
			if resolved == &"":
				missing_on_rig.append(profile_bone)
				errors.append("profile bone '%s' maps to %s but NONE of those bones exist on the rig." % [profile_bone, str(srcs)])

		if kind != MapKind.DIRECT:
			unclean.append({
				"bone": profile_bone,
				"kind": _kind_name(kind),
				"note": str(e.get("note", "")),
				"resolved": resolved,
			})

	var extra_on_rig: Array[StringName] = []
	if skel != null:
		extra_on_rig = _extra_bones_present(skel)

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"unclean": unclean,
		"missing_on_rig": missing_on_rig,
		"extra_on_rig": extra_on_rig,
	}


## Convenience: runs validate_bonemap(skel), pushes each error as a warning, returns the ok flag.
func assert_valid(skel: Skeleton3D = null) -> bool:
	var r: Dictionary = validate_bonemap(skel)
	for e: String in r["errors"]:
		push_warning("CharacterBoneMap: " + e)
	return bool(r["ok"])


# ── Internal ────────────────────────────────────────────────────────────────────────────────────

## First candidate present on `skel` (exact, then case-insensitive), or &"" — mirrors the resolver in
## HumanoidBodyShape so on-rig binding behaves identically.
static func _resolve_on_rig(skel: Skeleton3D, candidates: Array) -> StringName:
	for c: Variant in candidates:
		if skel.find_bone(str(c)) != -1:
			return StringName(str(c))
	for c: Variant in candidates:
		var needle: String = str(c).to_lower()
		for i: int in range(skel.get_bone_count()):
			if skel.get_bone_name(i).to_lower() == needle:
				return StringName(skel.get_bone_name(i))
	return &""


## The EXTRA_SOURCE_BONES that actually exist on `skel` — the helper/twist bones the retarget will drop.
static func _extra_bones_present(skel: Skeleton3D) -> Array[StringName]:
	var out: Array[StringName] = []
	for b: StringName in EXTRA_SOURCE_BONES:
		if skel.find_bone(str(b)) != -1:
			out.append(b)
	return out


static func _kind_name(kind: int) -> String:
	match kind:
		MapKind.DIRECT: return "DIRECT"
		MapKind.RENAMED: return "RENAMED"
		MapKind.COLLAPSED: return "COLLAPSED"
		MapKind.UNCERTAIN: return "UNCERTAIN"
		_: return "UNKNOWN"
