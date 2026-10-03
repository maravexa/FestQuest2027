## Requests immediate application shutdown with active/replaced/freed audio owners.
## The runner checks the process exit and post-marker teardown log for leaked resources.
extends Node

var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	var isolated_root: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated_root.is_empty() or not OS.get_user_data_dir().begins_with(isolated_root + "/"):
		check("isolated profile required", false)
		AudioMgr.request_quit(1)
		return
	# Silence output for the real-driver variant; muted streams still exercise playback lifetimes.
	AudioMgr.set_muted(&"master", true)
	AudioMgr.play_music(&"menu", 0.0)
	AudioMgr.play_music(&"battle", 0.5)
	var active_music: int = 0
	for player: AudioStreamPlayer in AudioMgr._music_players:
		if player.has_stream_playback():
			active_music += 1
	check("both music voices are active during crossfade", active_music == 2)
	# More sounds than pool voices forces replacement before the old playback can retire.
	for id: StringName in AudioMgr.sound_ids():
		AudioMgr.play_sfx(id)
	check("SFX replacement retains weak retirement observations",
		AudioMgr._pending_playbacks() >= AudioMgr.SFX_VOICES + 2)
	var owned := AudioStreamPlayer.new()
	add_child(owned)
	owned.stream = AudioMgr.get_sound_stream(&"ui_click")
	AudioMgr.play_stream(owned)
	owned.stream = AudioMgr.get_sound_stream(&"ui_back")
	AudioMgr.play_stream(owned)
	owned.free()
	check("scene-owned player can exit before its server handles retire", not is_instance_valid(owned))
	var count_before: int = AudioMgr._pending_playbacks()
	# Exercise the real native-close notification on demand, with the same deferred lifecycle.
	if "--window-close" in OS.get_cmdline_user_args() and failures == 0:
		AudioMgr.notification(NOTIFICATION_WM_CLOSE_REQUEST)
	else:
		AudioMgr.request_quit(1 if failures > 0 else 0)
	AudioMgr.play_music(&"menu", 0.0)
	AudioMgr.play_sfx(&"ui_confirm")
	check("shutdown rejects new playback", AudioMgr._quit_requested and AudioMgr._pending_playbacks() <= count_before)
	check("native auto-quit delegates to application lifecycle", not get_tree().auto_accept_quit)
	# Repeated requests are idempotent and preserve a failure exit code.
	AudioMgr.request_quit(1 if failures > 0 else 0)
	print("AUDIO LIFECYCLE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
