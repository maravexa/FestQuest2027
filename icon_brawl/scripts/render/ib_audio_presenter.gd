extends Node
## Scene-owned audio; never advances combat or resolves damage.
const MENU := &"brawl_menu"
const MATCH := &"brawl_match"


static func register_music() -> void:
	AudioMgr.register_music(MENU, "res://icon_brawl/assets/music/from_here_to_where.ogg",
		"From Here to Where?", "Icon Brawl", false, -4.0, "Écrivain")
	AudioMgr.register_music(MATCH, "res://icon_brawl/assets/music/basilisk_boss_battle.ogg",
		"Basilisk Boss Battle Loop", "Icon Brawl", false, -7.0, "beardalaxy")


func start() -> void:
	if AudioMgr.music_path(MATCH).is_empty():
		register_music()
	AudioMgr.play_music(MATCH)

func cue(id: StringName) -> void:
	if id not in [&"", &"__none__"] and AudioMgr.sound_path(id) != "":
		AudioMgr.play_sfx(id, 0.0, get_instance_id())
func hit(element: int) -> void: AudioMgr.play_ability_hit(&"", element, 0.0, get_instance_id())
func finish(won: bool) -> void: cue(&"victory" if won else &"defeat")
func _exit_tree() -> void:
	AudioMgr.stop_sfx_owner(get_instance_id())
