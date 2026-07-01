## AquaticCreature — a swimming marine animal (dolphin / fish / manta / shark / whale). The catalogue
## entry's GLB is dressed on by ModelMeshBuilder (the shared "model" seam) before _ready; here we just
## start its built-in swim/idle animation looping. Movement comes from a SwimMover attached by the
## spawner (ChunkManager). The aquatic counterpart of Creature (which drives a quadruped gait via
## HumanoidAnimator) — fish carry their own single looping animation, so this is deliberately simpler.
class_name AquaticCreature
extends Node3D


func _ready() -> void:
	# Join the shared aquatic-body group so fish/rays/dolphins separate from each other and from sharks
	# (SwimMover / SharkCreature push apart on this group) instead of clipping through one another.
	add_to_group(&"aquatic_body")
	var ap: AnimationPlayer = _find_anim_player(self)
	if ap == null:
		return
	var clips: PackedStringArray = ap.get_animation_list()
	if clips.is_empty():
		return
	# Prefer an explicit swim / idle clip; else the first one.
	var clip: String = clips[0]
	for c: String in clips:
		var lc: String = c.to_lower()
		if lc.contains("swim") or lc.contains("idle"):
			clip = c
			break
	var anim: Animation = ap.get_animation(clip)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR
	ap.play(clip)


## First AnimationPlayer anywhere under `node` (the dressed GLB carries its own), or null.
func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c: Node in node.get_children():
		var r: AnimationPlayer = _find_anim_player(c)
		if r != null:
			return r
	return null
