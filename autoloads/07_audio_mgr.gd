## AudioMgr — sound effects and music playback manager.
## Full implementation deferred; stub exposes the expected API so call sites
## can be wired up now without runtime errors.
extends Node

func play_sfx(_sfx_id: StringName) -> void:
	pass

func play_music(_track_id: StringName, fade_in: float = 0.5) -> void:
	pass

func stop_music(fade_out: float = 0.5) -> void:
	pass

func set_sfx_volume(linear: float) -> void:
	pass

func set_music_volume(linear: float) -> void:
	pass
