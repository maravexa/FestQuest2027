# body_v1 export and historical bone-map mismatch — 2026-11-17

## Finding

The current checked-in `shared/3d/bodies/body_v1.glb` has 62 skin joints named for
the UE-Mannequin rig (`pelvis`, `spine_01`, `hand_l`, etc.). Its exporter explicitly
describes binding the MakeHuman-derived surface to that rig; see
[`export_body_v1.py`](../../tools/blender/export_body_v1.py). The supplemental
Universal Animation Library packs use the same names and animate the body through
HumanoidAnimator's existing matching/track-retarget path.

`CharacterBoneMap.for_body_v1()` instead describes the historical MakeHuman
Default source skeleton (`spine04`, `wrist.L`, `finger1-1.L`, etc.). Its full live
56-profile-bone validation therefore fails against the shipped body. The current
export also has no eye/jaw deform joints; the face uses morphs. A static registry
check without a live skeleton cannot demonstrate imported-rig conformance.

## Scope and disposition

This mismatch predates the Arena integration; the body GLB, exporter, frozen
CharacterStandard and historical CharacterBoneMap are unchanged by that work.
Arena uses the same current body and animator as the overworld. Its acceptance
checks actual imported bone names, resolved clips, a single animator, rig mounts,
locomotion/crouch/roll/fire/death/respawn and first-person views. These establish
runtime integration, not complete skeleton_v1 map conformance.

A future character-standard change should add an explicit map for the exported UE
rig and decide how absent facial joints are represented. Preserve the frozen
profile and historical mapping rather than silently aliasing missing eye/jaw
bones to Head to make a validator pass. This finding does not authorize changing
the character standard or rewriting the original mapping.
