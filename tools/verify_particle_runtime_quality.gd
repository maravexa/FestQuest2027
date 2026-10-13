extends Node
## Focused runtime checks for ADR 0072. Run with an isolated user-data directory.
## TCG_CONTRACT_USER_ROOT=/tmp/fq-particles XDG_DATA_HOME=/tmp/fq-particles \
##   godot --headless --path . tools/verify_particle_runtime_quality.tscn

const Quality = preload("res://shared/vfx/particle_quality.gd")
const Library = preload("res://shared/util/particle_preset_library.gd")
const Picker = preload("res://shared/ui/particle_preset_picker.gd")
const Overlay = preload("res://shared/ui/attack_arrows_overlay.gd")
const ProfileButton = preload("res://shared/ui/particle_profile_button.gd")
const ElementDefaults = preload("res://shared/vfx/element_particle_defaults.gd")

var failures := 0

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Particle runtime quality verifier requires disposable TCG_CONTRACT_USER_ROOT")
		get_tree().quit(2)
		return
	for game: StringName in [&"tcg", &"td", &"iconic_elements"]:
		_check(MiniGameSettings.video_value(game, &"particle_quality") != null,
			"%s owns particle quality" % game)
	var original := MiniGameSettings.video_index(&"tcg", &"particle_quality")
	for tier_value in range(4):
		MiniGameSettings.set_video(&"tcg", &"particle_quality", tier_value)
		var expected: int = [0, 24, 50, 100][tier_value]
		_check(Quality.scaled_amount(100, &"tcg") == expected,
			"tier %d applies its runtime density" % tier_value)
	MiniGameSettings.set_video(&"tcg", &"particle_quality", original)
	var td_original := MiniGameSettings.video_index(&"td", &"particle_quality")
	MiniGameSettings.set_video(&"td", &"particle_quality", Quality.Tier.LOW)
	_check(MiniGameSettings.video_index(&"tcg", &"particle_quality") == original,
		"TD quality changes do not alter TCG scope")
	MiniGameSettings.set_video(&"td", &"particle_quality", td_original)
	var alias_notifications: Array[StringName] = []
	var collect_alias := func(game: StringName, key: StringName) -> void:
		if key == &"animation_speed":
			alias_notifications.append(game)
	MiniGameSettings.video_changed.connect(collect_alias)
	var speed_original := MiniGameSettings.video_index(&"tcg", &"animation_speed")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", (speed_original + 1) % 3)
	_check(&"tcg" in alias_notifications and &"iconic_elements" in alias_notifications,
		"owner speed changes notify the Elements alias view")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", speed_original)
	MiniGameSettings.video_changed.disconnect(collect_alias)

	var effective := Library.effective_entries(&"iconic_elements")
	var ids: Dictionary = {}
	for entry: Dictionary in effective:
		var id := str(entry.preset.preset_id)
		_check(not ids.has(id), "effective catalogue contains one entry for %s" % id)
		ids[id] = true
	_check(Library.load_by_id("__definitely_missing__", &"iconic_elements") == null,
		"missing preset lookup is safe")
	_check(Library.load_by_id("__definitely_missing__", &"iconic_elements") == null,
		"missing preset lookup remains negatively cached")
	var before_reload := Library.effective_entries(&"iconic_elements").size()
	_check(Library.reload_context(&"iconic_elements").size() == before_reload,
		"explicit reload invalidates and rebuilds the context index")
	# Create a deterministic duplicate-ID override whose renamed display sort would otherwise put it
	# after core. Saving it twice also proves successful saves invalidate resolved resources.
	var core_entry: Dictionary = effective[0]
	var duplicate_id := str(core_entry.preset.preset_id)
	var override: Resource = (core_entry.preset as Resource).duplicate(true)
	override.display_name = "ZZZ Runtime Override"
	_check(Library.save(override, &"runtime_quality_fixture", false) == OK,
		"fixture saves a context-local duplicate ID")
	var resolved: Resource = Library.load_by_id(duplicate_id, &"runtime_quality_fixture")
	_check(resolved != null and resolved.display_name == "ZZZ Runtime Override",
		"runtime lookup prefers mod override regardless of display sort")
	_check(Library.effective_entries(&"runtime_quality_fixture").any(func(candidate: Dictionary) -> bool:
		return candidate.scope == "mod" and str(candidate.preset.preset_id) == duplicate_id),
		"effective picker catalogue uses the same mod override")
	override.display_name = "AAA Updated Override"
	_check(Library.save(override, &"runtime_quality_fixture", false) == OK,
		"updated override save succeeds")
	_check(Library.load_by_id(duplicate_id, &"runtime_quality_fixture").display_name == "AAA Updated Override",
		"successful save invalidates the resolved preset cache")
	var fixture_path := EditorPersistence.mod_path("particles/runtime_quality_fixture", duplicate_id)
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture_path)) == OK,
		"fixture override cleanup succeeds")
	Library.invalidate(&"runtime_quality_fixture")

	var preset: Resource = effective[0].preset if not effective.is_empty() else null
	if preset != null:
		var standalone := ProfileButton.new()
		standalone.configure(&"standalone", "Standalone", preset)
		add_child(standalone)
		await get_tree().process_frame
		_check(standalone._preview_active and (standalone._particles != null or standalone._companion != null),
			"standalone profile buttons retain a live authored preview")
		standalone.queue_free()
		MiniGameSettings.set_video(&"tcg", &"particle_quality", Quality.Tier.HIGH)
		var overlay := Overlay.new()
		overlay.size = Vector2(500, 300)
		add_child(overlay)
		overlay.add_flash_arrow(Vector2(20, 20), Vector2(300, 160), 5, Constants.ElementType.NONE,
			Vector2.ZERO, 1.0, 0, 1.0, -1, Color.TRANSPARENT,
			StringName(str(preset.preset_id)), &"", &"iconic_elements")
		_check(not overlay._particle_effects.is_empty(), "High spawns an authored runtime effect")
		MiniGameSettings.set_video(&"tcg", &"particle_quality", Quality.Tier.OFF)
		_check(overlay._particle_effects.is_empty(), "live Off retires active runtime effects")
		_check(not bool(overlay._arrows[0].custom_tracer), "live Off restores readable basic tracer feedback")
		overlay.queue_free()
		MiniGameSettings.set_video(&"tcg", &"particle_quality", original)

	var beam: Resource = Library.load_by_id("iconic_elements_flame_beam", &"iconic_elements")
	if beam != null:
		MiniGameSettings.set_video(&"tcg", &"particle_quality", Quality.Tier.HIGH)
		var beam_overlay := Overlay.new()
		beam_overlay.size = Vector2(500, 300)
		add_child(beam_overlay)
		beam_overlay.add_flash_arrow(Vector2(20, 80), Vector2(320, 80), 5,
			Constants.ElementType.FIRE, Vector2.ZERO, 1.0, 0, 1.0,
			Constants.AttackType.MELEE, Color.TRANSPARENT,
			&"iconic_elements_flame_beam", &"", &"iconic_elements")
		var beam_arrow: Dictionary = beam_overlay._arrows[0]
		var beam_effect: Node2D = beam_overlay._particle_effects[0]
		var beam_particles: CPUParticles2D = beam_effect._particles
		_check(bool(beam_arrow.path_bound_tracer) and bool(beam_arrow.custom_tracer),
			"beam particles decorate the readable tracer core")
		_check(beam_particles.emission_shape == CPUParticles2D.EMISSION_SHAPE_RECTANGLE
			and is_equal_approx(beam_particles.emission_rect_extents.x, 150.0)
			and beam_particles.emission_rect_extents.y <= 5.0,
			"beam particles occupy a narrow full-length band")
		_check(beam_particles.initial_velocity_max <= 28.0,
			"beam accent motion cannot widen into a source fan")
		_check(beam_particles.scale_amount_max <= 0.55,
			"beam accent textures keep only a small overflow")
		beam_overlay.queue_free()
		MiniGameSettings.set_video(&"tcg", &"particle_quality", original)

	_check(Overlay.parallel_count(7) == 3
		and Overlay.parallel_offset(Vector2.ZERO, Vector2(100, 0), 0) == Vector2.ZERO
		and Overlay.parallel_offset(Vector2.ZERO, Vector2(100, 0), 1).y > 0.0
		and Overlay.parallel_offset(Vector2.ZERO, Vector2(100, 0), 2).y < 0.0,
		"repeated attacks use centre/right/left lanes with a three-tracer cap")
	_check(ElementDefaults.tracer_for(Constants.ElementType.FIRE) == &"iconic_elements_flame_beam"
		and ElementDefaults.tracer_for(Constants.ElementType.STORM) == &"core_element_storm_beam"
		and ElementDefaults.tracer_for(Constants.ElementType.MAGIC) == &"core_element_generic_beam"
		and ElementDefaults.tracer_for(Constants.ElementType.NONE) == &"",
		"Icons TCG automatic tracers select dedicated or generic element beams")
	MiniGameSettings.set_video(&"tcg", &"particle_quality", Quality.Tier.HIGH)
	var status_overlay := Overlay.new()
	status_overlay.size = Vector2(500, 300)
	add_child(status_overlay)
	status_overlay.play_particle_at(Vector2(120, 90), &"common_buff_rise",
		Constants.ElementType.FIRE)
	var status_effect: Node2D = status_overlay._particle_effects[0] \
		if not status_overlay._particle_effects.is_empty() else null
	var status_gradient: Gradient = status_effect._particles.color_initial_ramp \
		if status_effect != null else null
	_check(status_gradient != null and status_gradient.colors.has(
		preload("res://shared/vfx/element_palette.gd").for_element(Constants.ElementType.FIRE).core_color()),
		"buff/debuff presets inherit the resolved event element colour")
	status_overlay.queue_free()
	MiniGameSettings.set_video(&"tcg", &"particle_quality", original)

	var picker := Picker.new()
	picker.configure(&"iconic_elements", &"", &"iconic_elements_quanta_generation", "Automatic")
	add_child(picker)
	picker.position = Vector2(8, 8)
	picker.size = Vector2(390, 560)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(picker._grid.columns <= 2, "particle picker adapts to narrow width")
	var active := _active_preview_count(picker)
	_check(active > 0, "visible picker starts live previews")
	_check(active <= picker.ACTIVE_PREVIEW_BUDGET, "particle picker bounds active previews")
	picker._filter("__no_profile_can_match_this__")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_active_preview_count(picker) == 0, "filtered picker suspends every live preview")
	picker._filter("")
	picker.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_active_preview_count(picker) == 0, "hidden picker suspends every live preview")
	picker.show()
	await _capture_if_requested(picker)
	picker.queue_free()

	print("PARTICLE RUNTIME QUALITY: %s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	get_tree().quit(0 if failures == 0 else 1)

func _active_preview_count(picker: Control) -> int:
	var count := 0
	for tile: Button in picker._tiles:
		if tile._preview_active:
			count += 1
	return count

func _capture_if_requested(picker: Control) -> void:
	var directory := OS.get_environment("PARTICLE_QUALITY_CAPTURE_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(directory)
	for dimensions: Vector2i in [Vector2i(390, 560), Vector2i(980, 560)]:
		get_window().content_scale_size = dimensions + Vector2i(16, 16)
		get_window().size = dimensions + Vector2i(16, 16)
		picker.size = dimensions
		await get_tree().process_frame
		await get_tree().create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join(
			"particle-picker-%dx%d.png" % [dimensions.x, dimensions.y]))

func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   ", label)
	else:
		failures += 1
		push_error("  FAIL " + label)
