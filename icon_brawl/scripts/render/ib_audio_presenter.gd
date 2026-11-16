extends Node
## Scene-owned audio; never advances combat or resolves damage.
func start() -> void: AudioMgr.play_music(&"battle", 0.5)
func cue(id: StringName) -> void:
	if id not in [&"", &"__none__"] and AudioMgr.sound_path(id) != "":
		AudioMgr.play_sfx(id, 0.0, get_instance_id())
func hit(element: int) -> void: AudioMgr.play_ability_hit(&"", element, 0.0, get_instance_id())
func finish(won: bool) -> void: cue(&"victory" if won else &"defeat")
func _exit_tree() -> void:
	AudioMgr.stop_sfx_owner(get_instance_id())
	AudioMgr.play_music(&"menu", 0.5)
