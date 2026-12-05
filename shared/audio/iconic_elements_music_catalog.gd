extends RefCounted
## Shared registration; discovery remains owned by the mini-game.

const MUSIC_TRACKS: Array[Dictionary] = [
	{"id": &"iconic_elements_intro_extended", "path": "res://mods/iconic_elements/assets/music/etg_intro_piano_extended.mp3", "title": "Elements Intro — Piano (Extended)", "gain_db": 20.7},
	{"id": &"iconic_elements_intro_piano", "path": "res://mods/iconic_elements/assets/music/etg_intro_piano.mp3", "title": "Elements Intro — Piano", "gain_db": 1.2},
	{"id": &"iconic_elements_intro_guitar", "path": "res://mods/iconic_elements/assets/music/etg_intro_guitar.mp3", "title": "Elements Intro — Guitar", "gain_db": 8.0},
	{"id": &"iconic_elements_false_god", "path": "res://mods/iconic_elements/assets/music/etg_false_god.mp3", "title": "False God", "gain_db": -5.9},
]

static func register() -> void:
	for track: Dictionary in MUSIC_TRACKS:
		if ResourceLoader.exists(track.path):
			AudioMgr.register_music(track.id, track.path, track.title, "Iconic Elements", true,
				float(track.get("gain_db", 0.0)))
