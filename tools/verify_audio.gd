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

	var isolated_root: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated_root.is_empty() or not OS.get_user_data_dir().begins_with(isolated_root + "/"):
		printerr("FAIL  run through tools/run_tcg_contract_checks.py for an isolated profile")
		audio.request_quit(1)
		return false

	_check_buses()
	_check_sfx_registry(audio)
	_check_element_coverage(audio)
	_check_music(audio)
	_check_music_unlocks(audio)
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


## ELEMENT_SFX must cover every damage/healing element with a registered sound; NONE is a
## utility-only sentinel, explicitly not an attack affinity (see core_enums.gd).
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
		if str(element_name) == "NONE":
			_ok("NONE utility sentinel has no attack sound", not (audio.ELEMENT_SFX as Dictionary).has(value))
			continue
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


func _check_music_unlocks(audio: Node) -> void:
	print("- music discovery and radio")
	var track_id := &"verification_discovery"
	audio.register_music(track_id, "res://assets/audio/music/menu_theme.ogg", "Verification Discovery", "Verification", true, 3.0)
	_ok("registered locked music starts hidden", not audio.is_music_unlocked(track_id) and track_id not in audio.music_ids(true))
	_ok("registered music retains its loudness trim", is_equal_approx(audio.music_gain_db(track_id), 3.0))
	var notifications: Array = []
	audio.music_unlocked.connect(func(id: StringName, title: String) -> void: notifications.append([id, title]), CONNECT_ONE_SHOT)
	_ok("first encounter unlocks music", audio.unlock_music(track_id))
	_ok("unlocked music enters browser", audio.is_music_unlocked(track_id) and track_id in audio.music_ids(true))
	_ok("music unlock emits display metadata", notifications == [[track_id, "Verification Discovery"]])
	_ok("repeat encounter is idempotent", not audio.unlock_music(track_id))

	var popup_script := load("res://shared/ui/audio_settings_popup.gd") as GDScript
	var popup: Control = popup_script.new()
	root.add_child(popup)
	_ok("audio popup includes radio mode", popup._radio != null and popup._radio.radio_mode)
	_ok("radio lists unlocked track", popup._radio._find_entry(track_id).get("title", "") == "Verification Discovery")
	popup.queue_free()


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

	# Restore the isolated fixture settings for the remaining checks.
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
	_ok("fade reached the track's normalized gain (not NaN/-inf)",
		is_finite(player.volume_db) and is_equal_approx(player.volume_db, audio.music_gain_db(&"menu")),
		"%.2f dB" % player.volume_db)

	# Re-requesting the same track must not restart it — menus rely on this.
	audio.play_music(&"menu", FADE)
	_ok("same-track play_music is a no-op", audio._music_players[audio._music_active] == player)

	audio.stop_music(0.0)
	_ok("stop_music clears the track", str(audio.current_music()) == "")
	# Both players are live during a crossfade; cancelling it must retire both, not just its front.
	audio.play_music(&"menu", 0.0)
	audio.play_music(&"battle", FADE)
	audio.stop_music(0.0)
	var all_stopped: bool = true
	for voice: AudioStreamPlayer in audio._music_players:
		all_stopped = all_stopped and not voice.playing and voice.stream == null
	_ok("interrupted crossfade stops and detaches both tracks", all_stopped)


	# Awaited, so its results are counted before the verdict is printed. Calling it bare would let
	# the summary run first and report PASSED for checks that had not happened yet.
	await _check_settings_ui(audio)
	await _check_sound_button(audio)
	await _check_jukebox(audio)

	print("=== %s ===" % ("PASSED" if _failures == 0 else "%d FAILURE(S)" % _failures))
	audio.request_quit(1 if _failures > 0 else 0)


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

	await _check_visualiser_feeds(panel)
	_check_jukebox_palettes(panel)
	_check_menu_music_toggle(audio, panel)
	await _check_jukebox_prefs(panel_script)

	# free() rather than queue_free(): the verdict and quit() land on this same frame, so a
	# QUEUED deletion would still be pending at exit and the panel's audio player would be reported
	# as a leak. Freeing outright also runs _exit_tree() (and so _hand_back) before the count below.
	panel.free()
	await process_frame
	_ok("analysis effects removed with the tab",
		AudioServer.get_bus_effect_count(master) == effects_before,
		"%d effects left" % AudioServer.get_bus_effect_count(master))


## Every visualiser driven through the feeds it will really see — including the awkward ones, which
## is the whole point of this check. A visualiser is arithmetic over two arrays whose length it does
## not control, so the failure mode is a divide-by-zero or an out-of-range index on a frame nobody
## wrote it for: the frame before the capture has produced anything (empty feeds), a spectrum of a
## different width than the author assumed, a silenced master (all-zero bands), and a stage that has
## not been laid out yet (zero size). None of those are reachable from a compile, and all four
## happen in normal play.
##
## _draw() really does run here — headless still services the canvas — so this exercises the drawing
## code, not just push_analysis. A runtime error inside either prints immediately above the line for
## the visualiser that raised it.
func _check_visualiser_feeds(panel: Node) -> void:
	var list: Array = (panel.get_script() as GDScript).visualizers()
	var full_bands := PackedFloat32Array()
	var full_samples := PackedFloat32Array()
	var full_stereo := PackedVector2Array()
	for i: int in 48:
		full_bands.append(float(i) / 48.0)
	for i: int in 2048:
		full_samples.append(sin(float(i) * 0.05) * 0.6)
		full_stereo.append(Vector2(sin(float(i) * 0.05), cos(float(i) * 0.04)) * 0.6)

	var survived: int = 0
	for index: int in list.size():
		panel._set_visualizer(index)
		var vis: Control = panel._visualizer
		if vis == null:
			continue

		# 1: nothing at all, on a stage with no size yet.
		vis.size = Vector2.ZERO
		vis.stereo = PackedVector2Array()
		vis.flux = 0.0
		vis.beat = false
		vis.push_analysis(PackedFloat32Array(), PackedFloat32Array(), 0.0)
		await process_frame

		# 2: a one-band spectrum and a one-sample window — every "count - 1" divisor's worst case.
		vis.size = Vector2(640.0, 360.0)
		var one_band := PackedFloat32Array([0.5])
		var one_sample := PackedFloat32Array([0.5])
		vis.push_analysis(one_band, one_sample, 0.5)
		await process_frame

		# 3: a silenced master — the panel's own silence path, zeroed bands and no samples.
		var silent := PackedFloat32Array()
		silent.resize(48)
		vis.push_analysis(silent, PackedFloat32Array(), 0.0)
		await process_frame

		# 4: a full frame with a beat, so the beat-driven ones spawn and integrate at least once.
		vis.stereo = full_stereo
		vis.flux = 0.9
		vis.beat = true
		vis.push_analysis(full_bands, full_samples, 0.9)
		await process_frame

		if is_instance_valid(vis):
			survived += 1
	_ok("every visualiser survives empty, narrow, silent and full feeds",
		survived == list.size(), "%d of %d" % [survived, list.size()])


## Jukebox preferences survive the save round trip AND are actually applied to a fresh panel. The
## second half is the part that matters: the ids are matched against lists that are not stable (a
## mod can add a visualiser, the palette list follows the profile's season unlocks), so "it restored"
## has to mean "it came up on the thing the player chose", not "it restored something".
func _check_jukebox_prefs(panel_script: GDScript) -> void:
	var store: Node = root.get_node_or_null("IconsSaveManager")
	if store == null:
		_ok("IconsSaveManager autoload present", false)
		return
	var restore: Dictionary = store.get_jukebox_prefs()

	store.set_jukebox_prefs({
		"visualizer": "kaleido", "palette": "guild_3", "cycle": true, "hold": 40.0, "fade": 0.5,
	})
	var payload: Dictionary = store.serialize()
	store.set_jukebox_prefs({})
	store.deserialize(payload)
	var loaded: Dictionary = store.get_jukebox_prefs()
	_ok("jukebox prefs survive the save round trip",
		str(loaded.get("visualizer", "")) == "kaleido"
		and str(loaded.get("palette", "")) == "guild_3"
		and bool(loaded.get("cycle", false))
		and is_equal_approx(float(loaded.get("hold", 0.0)), 40.0)
		and is_equal_approx(float(loaded.get("fade", 0.0)), 0.5))

	var restored: Node = panel_script.new()
	root.add_child(restored)
	await process_frame
	var visualizers: Array = panel_script.visualizers()
	var came_up_on: String = str(visualizers[restored._visualizer_index]["id"])
	var palette_id: String = str(restored._palettes[restored._palette_index]["id"])
	_ok("a fresh panel opens on the saved visualiser and palette",
		came_up_on == "kaleido" and palette_id == "guild_3", "%s / %s" % [came_up_on, palette_id])
	_ok("…and on the saved cycle settings",
		restored._cycle_enabled and is_equal_approx(restored._hold_seconds, 40.0)
		and is_equal_approx(restored._fade_seconds, 0.5))

	# A saved id that no longer resolves must leave the default up rather than land on whatever now
	# occupies that index — the case a mod being removed, or a season being re-locked, produces.
	store.set_jukebox_prefs({"visualizer": "no_such_vis", "palette": "no_such_palette"})
	var fallback: Node = panel_script.new()
	root.add_child(fallback)
	await process_frame
	_ok("an unknown saved id falls back to the default",
		fallback._visualizer_index == 0 and fallback._palette_index == 0)

	restored.free()
	fallback.free()
	await process_frame
	store.set_jukebox_prefs(restore)


## The Jukebox's colour palettes. Two things a compile cannot catch: that the list is season-gated
## (a palette for a guild the player has not unlocked would leak a season the rest of the game hides)
## and that every palette is actually VISIBLE — the authored guild colours run from pure black to
## bone white, and a palette that dims to invisible on a near-black stage is a palette that reads as
## a broken visualiser.
func _check_jukebox_palettes(panel: Node) -> void:
	var constants: Node = root.get_node_or_null("Constants")
	if constants == null:
		_ok("Constants autoload present", false)
		return
	var palettes: Array = panel._palettes
	var unlocked: Array = panel._unlocked_seasons()
	var guild_seasons: Dictionary = constants.GUILD_SEASON_MAP

	# Stated as the invariant rather than as a count, so adding a season-independent palette (Rainbow
	# was the second) does not turn this into a failing arithmetic check: every guild palette present
	# must belong to an unlocked season, and every guild of an unlocked season must be present.
	var present: Array[String] = []
	for entry: Dictionary in palettes:
		present.append(str(entry["id"]))
	var leaked: int = 0
	var missing: int = 0
	for guild: int in guild_seasons:
		var id: String = "guild_%d" % guild
		var is_unlocked: bool = guild_seasons[guild] in unlocked
		if present.has(id) and not is_unlocked:
			leaked += 1
		elif is_unlocked and not present.has(id):
			missing += 1
	_ok("palette list is season-gated", leaked == 0 and missing == 0,
		"%d palettes, %d leaked, %d missing" % [palettes.size(), leaked, missing])

	var readable: int = 0
	for entry: Dictionary in palettes:
		var primary: Color = entry["primary"]
		var secondary: Color = entry["secondary"]
		if primary.v >= 0.8 and primary.a >= 1.0 and secondary.a > 0.2 and secondary.v > 0.2:
			readable += 1
	_ok("every palette draws visibly", readable == palettes.size(),
		"%d of %d" % [readable, palettes.size()])

	# Rainbow is the one palette whose colours are rewritten every frame. Two ways it can be broken
	# without anything erroring: the hue stops moving (a dead animation reads as an odd fixed
	# colour), or the two ends converge (which would make it a single hue, not a rainbow).
	var rainbow: int = panel._rainbow_index()
	if rainbow < 0:
		_ok("rainbow palette present", false)
	else:
		var before: Color = panel._palettes[rainbow]["primary"]
		panel._advance_rainbow(panel.RAINBOW_PERIOD * 0.25)
		var after: Color = panel._palettes[rainbow]["primary"]
		_ok("rainbow hue advances", not before.is_equal_approx(after),
			"h %.2f → %.2f" % [before.h, after.h])
		var pair_spread: float = absf(fposmod(
			panel._palettes[rainbow]["primary"].h - panel._palettes[rainbow]["secondary"].h, 1.0))
		_ok("rainbow keeps its two ends apart on the wheel", pair_spread > 0.05,
			"%.2f turns" % pair_spread)

	# Cycling has to move the selection AND land the crossfade; a transition that never completes
	# leaves the stage stuck on an interpolated colour belonging to no palette.
	panel._select_palette(0, false)
	panel.set_fade_seconds(0.5)
	panel.set_hold_seconds(panel.HOLD_MIN)
	panel.set_cycle_enabled(true)
	panel._advance_palette(panel.HOLD_MIN + 0.1)
	var stepped: bool = panel._palette_index == 1
	panel._advance_palette(1.0)
	_ok("cycle advances and settles", stepped and panel._palette_index == 1 and panel._fade_elapsed < 0.0)
	_ok("the settled palette is the one selected",
		panel._primary.is_equal_approx(panel._palettes[1]["primary"]))
	panel.set_cycle_enabled(false)
	panel._select_palette(0, false)


## The MENU MUSIC toggle. The interesting case is not that it stops the loop but that an audition
## ending afterwards does not put it back — a deliberate silence has to outrank the audition's
## automatic restore, or the loop returns underneath the clip the player wanted to hear alone.
func _check_menu_music_toggle(audio: Node, panel: Node) -> void:
	audio.play_music(&"menu", 0.0)
	panel.set_menu_music_enabled(false)
	_ok("MENU MUSIC off stops the ambient loop", str(audio.current_music()) == "")

	panel.play_entry(&"attack_fire")
	panel.stop_playback()
	_ok("an audition does not resurrect the silenced loop", str(audio.current_music()) == "")

	panel.set_menu_music_enabled(true)
	_ok("MENU MUSIC on restores the ambient loop", str(audio.current_music()) == "menu")

	# Leaving the tab always hands the loop back, however the player left the toggle.
	panel.set_menu_music_enabled(false)
	panel._hand_back()
	_ok("leaving the tab restores the loop", str(audio.current_music()) == "menu")
	# Two restores ran here, each starting a crossfade; the second killed the first's chained
	# stop-the-old-player callback, so the player it retired has to be stopped by hand — otherwise it
	# is still running (at -60 dB) under every check that follows.
	audio.stop_music(0.0)
	for player: AudioStreamPlayer in audio._music_players:
		player.stop()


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
