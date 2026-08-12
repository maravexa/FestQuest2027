## verify_audio.gd — headless smoke test for the audio system.
##
##     godot --headless --script tools/verify_audio.gd
##
## Checks the things a compile pass cannot: that the bus layout actually installed, that every
## sound id in AudioMgr.SOUNDS resolves to a loadable stream, that ELEMENT_SFX covers the whole
## ElementType enum, that music streams load AND come back looping, and that the mix round-trips
## through user://settings/audio.json. Prints one line per check and exits non-zero on any failure,
## so it can be dropped into CI as-is.
##
## Two engine gotchas this works around (both documented in tools/tcg_sim/README.md):
##   • Autoload names are NOT global identifiers while a --script tool is compiling — the tool IS
##     the main loop, so it compiles before the autoload list is applied. Autoloads are therefore
##     fetched from the tree by name, never referenced as `AudioMgr`.
##   • Autoload _ready() runs AFTER SceneTree._initialize(), so the work happens on a later frame
##     from _process(), not in _initialize().
extends SceneTree

## Frames to wait before testing, so every autoload's _ready() has run.
const WARMUP_FRAMES: int = 3

var _frame: int = 0
var _failures: int = 0

## Set once the checks have been kicked off, so _process doesn't restart them every frame while
## the async playback check is still awaiting.
var _started: bool = false


func _initialize() -> void:
	print("=== audio verification ===")


## Returning true from SceneTree._process quits the main loop immediately — which would kill the
## async playback check mid-await — so this always returns false and the run ends via quit() from
## _check_playback instead.
func _process(_delta: float) -> bool:
	_frame += 1
	if _started or _frame < WARMUP_FRAMES:
		return false
	_started = true

	var audio: Node = root.get_node_or_null("AudioMgr")
	if audio == null:
		printerr("FAIL  AudioMgr autoload not found")
		quit(1)
		return false

	_check_buses()
	_check_sfx_registry(audio)
	_check_element_coverage(audio)
	_check_music(audio)
	_check_mix_roundtrip(audio)
	# Playback is checked last and asynchronously: it needs real frames to elapse for the
	# crossfade tween to run, which the synchronous checks above do not. It prints the verdict
	# and calls quit() when it finishes.
	_check_playback(audio)
	return false


func _ok(label: String, passed: bool, detail: String = "") -> void:
	if passed:
		print("  ok    %s%s" % [label, "" if detail == "" else "  (%s)" % detail])
	else:
		_failures += 1
		printerr("  FAIL  %s%s" % [label, "" if detail == "" else "  (%s)" % detail])


# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------

## The bus layout is registered in project.godot; if that line is missing or the .tres failed to
## load, the engine falls back to a lone Master bus and every volume call is a silent no-op.
func _check_buses() -> void:
	print("- audio buses")
	for bus_name: String in ["Master", "Music", "SFX"]:
		_ok("bus '%s' exists" % bus_name, AudioServer.get_bus_index(bus_name) >= 0)
	var music_idx: int = AudioServer.get_bus_index("Music")
	var sfx_idx: int = AudioServer.get_bus_index("SFX")
	if music_idx >= 0:
		_ok("Music routes to Master", AudioServer.get_bus_send(music_idx) == &"Master")
	if sfx_idx >= 0:
		_ok("SFX routes to Master", AudioServer.get_bus_send(sfx_idx) == &"Master")


## Every registered sound must point at a file that exists and loads as an AudioStream. A typo here
## is otherwise invisible until that exact sound is triggered in a match.
func _check_sfx_registry(audio: Node) -> void:
	print("- sound registry (%d entries)" % (audio.SOUNDS as Dictionary).size())
	for sfx_id: Variant in (audio.SOUNDS as Dictionary):
		var entry: Dictionary = (audio.SOUNDS as Dictionary)[sfx_id]
		var path: String = str(entry["path"])
		if not ResourceLoader.exists(path):
			_ok(str(sfx_id), false, "missing file %s" % path)
			continue
		var res: Resource = load(path)
		_ok(str(sfx_id), res is AudioStream, path.get_file())


## ELEMENT_SFX must cover the whole ElementType enum, and every value must name a registered sound.
## A gap is survivable at run time (play_element_sfx falls back to the physical hit) but means an
## element silently shares another's voice, which is a content bug, not a design choice.
func _check_element_coverage(audio: Node) -> void:
	var constants: Node = root.get_node_or_null("Constants")
	if constants == null:
		_ok("Constants autoload present", false)
		return
	var elements: Dictionary = constants.ElementType
	print("- element coverage (%d elements)" % elements.size())
	for element_name: Variant in elements:
		var value: int = int(elements[element_name])
		var sfx_id: Variant = (audio.ELEMENT_SFX as Dictionary).get(value, &"")
		if str(sfx_id) == "":
			_ok(str(element_name), false, "no ELEMENT_SFX row")
			continue
		_ok(str(element_name), (audio.SOUNDS as Dictionary).has(sfx_id), str(sfx_id))


## Music must load AND report looping. The loop flag is set at load time by AudioMgr rather than in
## the .import file precisely so a reimport can't break it — this asserts that it took.
func _check_music(audio: Node) -> void:
	print("- music tracks (%d)" % (audio.MUSIC as Dictionary).size())
	for track_id: Variant in (audio.MUSIC as Dictionary):
		var path: String = str((audio.MUSIC as Dictionary)[track_id])
		if not ResourceLoader.exists(path):
			_ok(str(track_id), false, "missing file %s" % path)
			continue
		# Go through the manager, so the loop flag is applied exactly as it is at run time.
		var stream: AudioStream = audio._load_music_stream(track_id)
		if stream == null:
			_ok(str(track_id), false, "did not load")
			continue
		var loops: bool = (stream is AudioStreamOggVorbis) and (stream as AudioStreamOggVorbis).loop
		_ok(str(track_id), loops, "%.1fs, looping" % stream.get_length() if loops else "NOT looping")


## Setting a level must reach the bus and survive a save/load cycle. This is the check that would
## have caught a silently-failing settings write.
func _check_mix_roundtrip(audio: Node) -> void:
	print("- mix round-trip")
	var restore_volume: float = audio.get_volume(&"music")
	var restore_muted: bool = audio.is_muted(&"sfx")

	audio.set_volume(&"music", 0.25)
	var music_idx: int = AudioServer.get_bus_index("Music")
	var applied_db: float = AudioServer.get_bus_volume_db(music_idx) if music_idx >= 0 else 0.0
	_ok("volume reaches the bus", is_equal_approx(applied_db, linear_to_db(0.25)),
		"%.2f dB" % applied_db)

	audio.set_muted(&"sfx", true)
	var sfx_idx: int = AudioServer.get_bus_index("SFX")
	_ok("mute reaches the bus", sfx_idx >= 0 and AudioServer.is_bus_mute(sfx_idx))

	# Force the debounced write out now, then re-read the file the manager would load on next boot.
	audio._save_settings()
	_ok("settings file written", FileAccess.file_exists(audio.SETTINGS_PATH), audio.SETTINGS_PATH)
	var file: FileAccess = FileAccess.open(audio.SETTINGS_PATH, FileAccess.READ)
	if file != null:
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		var data: Dictionary = parsed as Dictionary if parsed is Dictionary else {}
		var volumes: Dictionary = data.get("volume", {})
		var mutes: Dictionary = data.get("muted", {})
		_ok("volume persisted", is_equal_approx(float(volumes.get("music", -1.0)), 0.25))
		_ok("mute persisted", bool(mutes.get("sfx", false)))

	# Leave the developer's own settings as they were.
	audio.set_volume(&"music", restore_volume)
	audio.set_muted(&"sfx", restore_muted)
	audio._save_settings()


## Actually plays things, then waits real frames and inspects the players.
##
## This is the half a static check cannot do. A crossfade that tweens volume_db to or from -inf
## produces NaN and leaves the track stuck silent — the code reads fine, the registry validates,
## and the game is quiet. So: start a track, let the fade run, and assert the incoming player is
## playing at a finite volume that actually arrived at unity.
##
## Headless uses the dummy audio driver, which still advances players and tweens; nothing is
## audible, but every state transition under test is real.
func _check_playback(audio: Node) -> void:
	print("- playback")
	audio.play_sfx(&"ui_click")
	var voice_playing: bool = false
	for voice: Node in audio._sfx_voices:
		if (voice as AudioStreamPlayer).playing:
			voice_playing = true
			break
	_ok("play_sfx starts a voice", voice_playing)

	const FADE: float = 0.2
	audio.play_music(&"menu", FADE)
	_ok("play_music sets the current track", str(audio.current_music()) == "menu")

	# Let the crossfade finish, then read where it actually landed.
	await create_timer(FADE + 0.3).timeout

	var player: AudioStreamPlayer = audio._music_players[audio._music_active]
	_ok("music player is playing", player.playing)
	_ok("fade reached unity (not NaN/-inf)",
		is_finite(player.volume_db) and is_equal_approx(player.volume_db, 0.0),
		"%.2f dB" % player.volume_db)

	# Re-requesting the same track must not restart it — menus rely on this.
	audio.play_music(&"menu", FADE)
	_ok("same-track play_music is a no-op", audio._music_players[audio._music_active] == player)

	audio.stop_music(0.0)
	_ok("stop_music clears the track", str(audio.current_music()) == "")

	# Awaited, so its results are counted before the verdict is printed. Calling it bare would let
	# the summary run first and report PASSED for checks that had not happened yet.
	await _check_settings_ui(audio)
	await _check_sound_button(audio)
	await _check_jukebox(audio)

	print("=== %s ===" % ("PASSED" if _failures == 0 else "%d FAILURE(S)" % _failures))
	quit(1 if _failures > 0 else 0)


## Builds the settings UI for real and drives it, because the panels are constructed entirely in
## code — there is no .tscn for the editor to validate, so nothing else catches a bad node setup
## until a player opens the screen.
##
## The round-trip through the widget is the point: moving the slider must reach AudioMgr, and a
## change made elsewhere must come back to the widget through `mix_changed`.
##
## The scripts are load()ed by path rather than referenced by their class_name. Global class names
## are not reliably resolvable while a --script tool compiles (the tool IS the main loop, so it
## compiles ahead of the project's class registry) — the same reason autoloads have to be fetched
## from the tree here. `is AudioSettingsPanel` is unavailable for the same reason, so the panel is
## identified by comparing its script.
func _check_settings_ui(audio: Node) -> void:
	print("- settings UI")
	var popup_script: GDScript = load("res://shared/ui/audio_settings_popup.gd")
	var panel_script: GDScript = load("res://shared/ui/audio_settings_panel.gd")
	if popup_script == null or panel_script == null:
		_ok("settings UI scripts load", false)
		return

	var popup: Node = popup_script.new()
	root.add_child(popup)
	await process_frame
	_ok("AudioSettingsPopup builds", is_instance_valid(popup))

	var panel: Node = _find_by_script(popup, panel_script)
	if panel == null:
		_ok("panel found inside popup", false)
		popup.queue_free()
		return
	_ok("panel built a row per channel", (panel._rows as Dictionary).size() == (audio.CHANNELS as Array).size(),
		"%d rows" % (panel._rows as Dictionary).size())

	var restore: float = audio.get_volume(&"sfx")
	var slider: HSlider = (panel._rows[&"sfx"] as Dictionary)["slider"]

	# UI → manager.
	slider.value = 0.33
	_ok("slider writes through to AudioMgr", is_equal_approx(audio.get_volume(&"sfx"), 0.33),
		"%.2f" % audio.get_volume(&"sfx"))

	# Manager → UI (the mix_changed path), including the readout text.
	audio.set_volume(&"sfx", 0.66)
	await process_frame
	_ok("AudioMgr writes back to the slider", is_equal_approx(slider.value, 0.66),
		"%.2f" % slider.value)
	var readout: Label = (panel._rows[&"sfx"] as Dictionary)["readout"]
	_ok("readout tracks the value", readout.text == "66%", readout.text)

	audio.set_muted(&"sfx", true)
	await process_frame
	_ok("readout shows Muted", readout.text == "Muted", readout.text)

	audio.set_muted(&"sfx", false)
	audio.set_volume(&"sfx", restore)
	popup.queue_free()
	await process_frame


## The speaker button shared by the ProfileBar and the in-match top bar. Built for real (again: no
## .tscn to validate it) and driven through a mute, because the glyph's crossed-out state is the only
## thing on those bars that reports whether the game is silenced — a stuck icon is a silent lie.
func _check_sound_button(audio: Node) -> void:
	print("- sound button")
	var button_script: GDScript = load("res://shared/ui/sound_button.gd")
	var icon_script: GDScript = load("res://shared/ui/sound_icon.gd")
	if button_script == null or icon_script == null:
		_ok("sound button scripts load", false)
		return

	var restore_muted: bool = audio.is_muted(&"master")
	audio.set_muted(&"master", false)

	var button: Node = button_script.new()
	root.add_child(button)
	await process_frame
	_ok("SoundButton builds", is_instance_valid(button))

	var icon: Node = _find_by_script(button, icon_script)
	_ok("button carries a SoundIcon", icon != null)
	if icon != null:
		_ok("icon reads unmuted at rest", not bool(icon.muted))
		audio.set_muted(&"master", true)
		await process_frame
		_ok("icon crosses out when master is muted", bool(icon.muted))
		audio.set_muted(&"master", false)
		await process_frame
		_ok("icon uncrosses when master is unmuted", not bool(icon.muted))

	# The compact form is what the in-match top bar uses; it must build with the same wiring.
	var compact: Node = button_script.make_compact(22)
	root.add_child(compact)
	await process_frame
	_ok("compact SoundButton builds", _find_by_script(compact, icon_script) != null)

	audio.set_muted(&"master", restore_muted)
	button.queue_free()
	compact.queue_free()
	await process_frame


## The Jukebox tab. Two things here cannot be caught by a compile: that the browser enumerates the
## WHOLE registry (a clip the game can play but the browser cannot list is a content bug), and that
## the analysis effects it installs on the Master bus are taken back off again — leaving them there
## would tax every screen in the game for a tab nobody is looking at.
func _check_jukebox(audio: Node) -> void:
	print("- jukebox")
	var panel_script: GDScript = load("res://icons_tcg/ui/jukebox_panel.gd")
	if panel_script == null:
		_ok("JukeboxPanel script loads", false)
		return

	var master: int = AudioServer.get_bus_index("Master")
	var effects_before: int = AudioServer.get_bus_effect_count(master)

	var panel: Node = panel_script.new()
	root.add_child(panel)
	await process_frame
	_ok("JukeboxPanel builds", is_instance_valid(panel))

	var expected: int = (audio.SOUNDS as Dictionary).size() + (audio.MUSIC as Dictionary).size()
	var listed: int = (panel._entries as Array).size()
	_ok("browser lists every registered clip", listed == expected, "%d of %d" % [listed, expected])

	_ok("analysis effects installed on Master",
		AudioServer.get_bus_effect_count(master) == effects_before + 2,
		"%d → %d" % [effects_before, AudioServer.get_bus_effect_count(master)])

	# Every shipped visualiser must instantiate — a registry entry pointing at a script that isn't a
	# JukeboxVisualizer falls back silently in play, so the failure has to surface here.
	var built: int = 0
	for i: int in (panel_script.visualizers() as Array).size():
		panel._set_visualizer(i)
		if panel._visualizer != null and panel._visualizer_index == i:
			built += 1
	var total: int = (panel_script.visualizers() as Array).size()
	_ok("every registered visualiser instantiates", built == total, "%d of %d" % [built, total])

	# Auditioning a music track hands the ambient loop off, and stopping puts it back.
	audio.play_music(&"menu", 0.0)
	panel.play_entry(&"battle")
	_ok("auditioning music stops the ambient loop", str(audio.current_music()) == "")
	panel.stop_playback()
	_ok("stopping restores the ambient loop", str(audio.current_music()) == "menu")
	audio.stop_music(0.0)

	panel.queue_free()
	await process_frame
	_ok("analysis effects removed with the tab",
		AudioServer.get_bus_effect_count(master) == effects_before,
		"%d effects left" % AudioServer.get_bus_effect_count(master))


## Depth-first search for the node running `script`, so the check doesn't depend on the popup's
## exact container nesting.
func _find_by_script(node: Node, script: GDScript) -> Node:
	if node.get_script() == script:
		return node
	for child: Node in node.get_children():
		var found: Node = _find_by_script(child, script)
		if found != null:
			return found
	return null
