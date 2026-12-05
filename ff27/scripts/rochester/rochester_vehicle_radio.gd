extends RefCounted
## In-vehicle station selection. AudioMgr still owns playback, mixer and unlocks.
const BrawlAudio = preload("res://icon_brawl/scripts/render/ib_audio_presenter.gd")
const ElementsMusic = preload("res://shared/audio/iconic_elements_music_catalog.gd")

# Some mini-games intentionally share the same shipped audio. Keep their station
# names independent so each can get its own track without touching playback code.
const STATIONS := [
	["Icons TCG", [&"battle"]],
	["IconsTD", [&"battle"]],
	["Empire Icon", [&"menu"]],
	["Icon Brawl", [&"brawl_match"]],
	["Icon Arena", [&"battle"]],
	["Iconic Elements", [&"iconic_elements_intro_extended", &"iconic_elements_intro_piano",
		&"iconic_elements_intro_guitar", &"iconic_elements_false_god"]],
]

var station_index := -1
var _registered := false
var _owned_track: StringName
var _prior_track: StringName
var _prior_paused := false


func cycle() -> void:
	if not _registered:
		BrawlAudio.register_music()
		ElementsMusic.register()
		_registered = true
	if _owned_track != &"" and AudioMgr.current_music() != _owned_track:
		_clear()
	for index in range(station_index + 1, STATIONS.size()):
		var track := _available_track(index)
		if track == &"":
			continue
		if _owned_track == &"":
			_prior_track = AudioMgr.current_music()
			_prior_paused = AudioMgr.music_paused
		AudioMgr.play_music(track, 0.25)
		if AudioMgr.current_music() == track:
			_owned_track = track
			station_index = index
			return
	stop()


func display() -> String:
	if station_index < 0 or AudioMgr.current_music() != _owned_track:
		return "Radio off"
	return "%s · %s" % [STATIONS[station_index][0], AudioMgr.music_title(_owned_track)]


func stop() -> void:
	if _owned_track != &"" and AudioMgr.current_music() == _owned_track:
		if _prior_track == &"":
			AudioMgr.stop_music(0.25)
		else:
			AudioMgr.play_music(_prior_track, 0.25)
			AudioMgr.set_music_paused(_prior_paused)
	_clear()


func _clear() -> void:
	station_index = -1
	_owned_track = &""
	_prior_track = &""
	_prior_paused = false


func _available_track(index: int) -> StringName:
	for id: StringName in STATIONS[index][1]:
		var path := AudioMgr.music_path(id)
		if not path.is_empty() and AudioMgr.is_music_unlocked(id) and ResourceLoader.exists(path):
			return id
	return &""
