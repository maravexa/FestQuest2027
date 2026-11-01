extends Node

const Preset = preload("res://shared/types/particle_preset.gd")
const Library = preload("res://shared/util/particle_preset_library.gd")
const ColorMappings = preload("res://shared/util/particle_color_mapping_library.gd")
const Editor = preload("res://shared/ui/particle_editor/particle_editor.gd")

var failures := 0
var checks := 0

func check(value: bool, label: String) -> void:
	checks += 1
	if value:
		print("  ok   " + label)
	else:
		failures += 1
		push_error("Particle Editor: " + label)

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var preset: Resource = Preset.new()
	preset.preset_id = "particle_editor_roundtrip"
	preset.display_name = "Particle Editor Round Trip"
	preset.amount = 37
	preset.gravity = Vector2(12, -34)
	preset.emission_shape = Preset.EmissionShape.CIRCLE
	preset.texture_shape = Preset.TextureShape.FROST
	preset.tangential_accel_min = 18.0
	preset.tangential_accel_max = 42.0
	preset.base_color = Color("39d98a")
	check(Library.save(preset, &"verification", false) == OK,
		"Save to Mod writes a context-local reusable preset")
	var loaded: Resource = Library.load_by_id("particle_editor_roundtrip", &"verification")
	check(loaded != null and loaded.amount == 37 and loaded.gravity == Vector2(12, -34)
		and loaded.emission_shape == Preset.EmissionShape.CIRCLE
		and loaded.texture_shape == Preset.TextureShape.FROST
		and loaded.tangential_accel_max == 42.0
		and loaded.base_color == Color("39d98a"), "preset browser reloads serialized tuning fields")
	var emitter := CPUParticles2D.new()
	add_child(emitter)
	loaded.apply_to(emitter, 200.0)
	check(emitter.amount == 37 and emitter.emission_shape == CPUParticles2D.EMISSION_SHAPE_SPHERE
		and is_equal_approx(emitter.emission_sphere_radius, 84.0)
		and emitter.tangential_accel_min == 18.0 and emitter.tangential_accel_max == 42.0
		and emitter.texture != null and emitter.color_initial_ramp != null,
		"a loaded preset configures particle shape, curved motion and generated texture")
	var template_ids := ["iconic_elements_flame_scatter", "iconic_elements_flame_ball",
		"iconic_elements_flame_beam", "iconic_elements_spark_scatter",
		"iconic_elements_spark_ball", "iconic_elements_spark_bolt",
		"iconic_elements_frost_scatter", "iconic_elements_frost_ball",
		"iconic_elements_frost_beam"]
	check(template_ids.all(func(id: String) -> bool:
		return Library.load_by_id(id, &"iconic_elements") != null),
		"Iconic Elements supplies flame, spark and frost templates in all three shapes")
	var core_element_ids := ["core_element_fire_burst", "core_element_storm_arc",
		"core_element_frost_freeze", "core_element_poison_cloud", "core_element_magic_orbit",
		"core_element_physical_impact", "core_element_heal_rise", "core_element_sanguine_drain",
		"core_element_hex_spiral", "core_element_shred_impact"]
	var iconic_element_ids := ["iconic_elements_chroma_flux", "iconic_elements_entropy_vortex",
		"iconic_elements_death_wisps", "iconic_elements_gravity_implosion",
		"iconic_elements_earth_debris", "iconic_elements_life_bloom",
		"iconic_elements_fire_inferno", "iconic_elements_water_splash",
		"iconic_elements_light_radiance", "iconic_elements_air_gust",
		"iconic_elements_time_spiral", "iconic_elements_darkness_veil",
		"iconic_elements_aether_orbit"]
	var quanta_beam_ids := ["iconic_elements_chroma_beam", "iconic_elements_entropy_beam",
		"iconic_elements_death_beam", "iconic_elements_gravity_beam",
		"iconic_elements_earth_beam", "iconic_elements_life_beam",
		"iconic_elements_flame_beam", "iconic_elements_frost_beam",
		"iconic_elements_light_beam", "iconic_elements_air_beam",
		"iconic_elements_time_beam", "iconic_elements_darkness_beam",
		"iconic_elements_aether_beam"]
	var common_ids := ["common_explosion", "common_smoke_puff", "common_dust_impact",
		"common_hit_sparks", "common_healing_aura", "common_shield_shimmer",
		"common_teleport_burst", "common_buff_rise", "common_debuff_fall",
		"common_rain_splash", "common_snow_fall", "common_magic_cast"]
	var complete_catalogue: Array = core_element_ids + iconic_element_ids + quanta_beam_ids + common_ids
	check(complete_catalogue.all(func(id: String) -> bool:
		return Library.load_by_id(id, &"iconic_elements") != null),
		"the shipped catalogue covers every core element, all thirteen quanta beams and common game effects")
	var catalogue_applies := true
	for id: String in complete_catalogue:
		var catalogue_preset: Resource = Library.load_by_id(id, &"iconic_elements")
		var catalogue_emitter := CPUParticles2D.new()
		add_child(catalogue_emitter)
		catalogue_preset.apply_to(catalogue_emitter, 200.0)
		catalogue_applies = catalogue_applies and catalogue_emitter.texture != null \
			and catalogue_emitter.amount > 0 and catalogue_emitter.lifetime > 0.0
		catalogue_emitter.queue_free()
	check(catalogue_applies, "every comprehensive catalogue template configures a usable emitter")
	check(Library.entries(&"iconic_elements").all(func(entry: Dictionary) -> bool:
		return entry.scope == "core"),
		"promoted Iconic Elements presets leave only shipped core resources in that dropdown")
	var orbit: Resource = Library.load_by_id("core_element_magic_orbit", &"core")
	var orbit_emitter := CPUParticles2D.new()
	add_child(orbit_emitter)
	orbit.apply_to(orbit_emitter, 200.0)
	check(orbit_emitter.emission_shape == CPUParticles2D.EMISSION_SHAPE_POINTS
		and orbit_emitter.emission_points.size() == 96
		and orbit_emitter.scale_amount_curve != null,
		"ring emission and lifetime scale curves configure performant reusable orbit effects")
	var physical: Resource = Library.load_by_id("core_element_physical_impact", &"core")
	var physical_emitter := CPUParticles2D.new()
	add_child(physical_emitter)
	physical.apply_to(physical_emitter, 200.0)
	check(physical_emitter.linear_accel_min < 0.0 and physical_emitter.angular_velocity_min < 0.0
		and physical.texture_shape == Preset.TextureShape.SHARD,
		"impact presets expose acceleration, rotation and procedural debris shapes")
	# Verify shipped baselines directly; a developer's context-local tuning intentionally shadows these.
	var spark_bolt: Resource = load("res://shared/data/particles/iconic_elements_spark_bolt.tres")
	check(spark_bolt.emission_shape == Preset.EmissionShape.POINT
		and spark_bolt.texture_shape == Preset.TextureShape.GLOW
		and spark_bolt.visual_mode == Preset.VisualMode.LIGHTNING_BOLT
		and spark_bolt.amount <= 18 and spark_bolt.base_color.h > 0.1 and spark_bolt.base_color.h < 0.2,
		"the spark bolt is a coherent yellow lightning visual with only sparse secondary sparks")
	var lightning: Node2D = spark_bolt.make_companion(200.0)
	add_child(lightning)
	lightning.restart()
	check(lightning._primary.size() == spark_bolt.bolt_segments + 1
		and lightning._branches.size() == spark_bolt.bolt_branches
		and lightning.material is CanvasItemMaterial
		and lightning.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD,
		"the lightning companion generates one dancing arcing stroke with additive glow and forks")
	check(lightning._sparks.emission_shape == CPUParticles2D.EMISSION_SHAPE_POINTS
		and lightning._sparks.emission_points.size() > 0
		and not lightning._sparks.one_shot and lightning._sparks.amount <= 18
		and lightning._sparks.scale_amount_max <= 0.301,
		"tiny circular sparks emit from points along the lightning path instead of a fan beam")
	lightning.queue_free()
	var spark_scatter: Resource = load("res://shared/data/particles/iconic_elements_spark_scatter.tres")
	var spark_ball: Resource = load("res://shared/data/particles/iconic_elements_spark_ball.tres")
	check(spark_scatter.visual_mode == Preset.VisualMode.ELECTRIC_SCATTER
		and spark_ball.visual_mode == Preset.VisualMode.ELECTRIC_BALL
		and spark_scatter.base_color == spark_bolt.base_color
		and spark_ball.base_color == spark_bolt.base_color
		and is_equal_approx(spark_ball.bolt_jitter, 0.03)
		and is_equal_approx(spark_bolt.glow_power, 2.0)
		and spark_bolt.bolt_branches == 6 and is_equal_approx(spark_scatter.bolt_length, 0.28),
		"scatter, ball and bolt use dedicated yellow electricity visuals")
	var flame_ball: Resource = load("res://shared/data/particles/iconic_elements_flame_ball.tres")
	var frost_ball: Resource = load("res://shared/data/particles/iconic_elements_frost_ball.tres")
	var quanta: Resource = load("res://shared/data/particles/iconic_elements_quanta_generation.tres")
	check(flame_ball.amount == 60 and is_equal_approx(flame_ball.brightness, 1.5)
		and flame_ball.texture_size == 55 and frost_ball.amount == 66
		and frost_ball.texture_size == 55 and is_equal_approx(frost_ball.glow_power, 0.8)
		and quanta.amount == 99 and is_equal_approx(quanta.lifetime, 1.44),
		"the tuned mod flame, frost and quanta values have been promoted into shipped resources")
	var overlay := AttackArrowsOverlay.new()
	overlay.size = Vector2(800, 500)
	add_child(overlay)
	overlay.add_flash_arrow(Vector2(100, 200), Vector2(500, 200), 5,
		Constants.ElementType.STORM, Vector2.ZERO, 1.0, ProjectileShape.Kind.BOLT, 1.0,
		Constants.AttackType.SPELL, Color.TRANSPARENT, &"iconic_elements_spark_bolt",
		&"iconic_elements_spark_scatter", &"core", &"attack_magic")
	check(overlay._arrows.back().custom_tracer and overlay._arrows.back().custom_impact
		and overlay._particle_effects.size() == 1,
		"damage tracers start an authored travel preset and retain a separate impact preset")
	overlay._process(overlay.TRAVEL_TIME)
	check(overlay._particle_effects.size() == 2 and overlay._arrows.back().impact_spawned,
		"the selected impact preset bursts when the tracer reaches its target")
	overlay.clear_all()
	overlay.add_flash_arrow(Vector2(100, 200), Vector2(500, 200), 5,
		Constants.ElementType.FIRE, Vector2.ZERO, 1.0, ProjectileShape.Kind.BOLT, 1.0,
		Constants.AttackType.SPELL, Color.TRANSPARENT, &"missing_tracer",
		&"missing_impact", &"core")
	check(not overlay._arrows.back().custom_tracer and overlay._arrows.back().custom_impact,
		"a missing tracer falls back to the classic line and a missing impact to the element default")
	overlay.queue_free()
	var cards: Array = CardDatabase.get_all_cards()
	var editor = Editor.open_for(self, &"verification", cards.slice(0, mini(4, cards.size())))
	await get_tree().process_frame
	await get_tree().process_frame
	check(editor._fields.size() >= 47 and editor.ORIGINAL_COLORS.size() == 12
		and editor._fields.has("emission_shape") and editor._fields.has("texture_shape")
		and editor._fields.has("emission_inner_ratio") and editor._fields.has("linear_accel_min")
		and editor._fields.has("angular_velocity_min") and editor._fields.has("scale_curve")
		and editor._fields.has("tangential_accel_min") and editor._fields.has("bolt_jitter"),
		"live editor exposes particle and composite-lightning tuning plus twelve Original quick colors")
	var preview_column: Control = editor._preview_stage.get_parent() as Control
	var editor_split: Control = preview_column.get_parent() as Control
	var editor_controls: Control = editor_split.get_child(1) as Control
	check(preview_column.get_index() == 0 and editor_split.get_child_count() == 2,
		"particle preview occupies the left split panel and tuning controls occupy the right")
	check(absf(preview_column.size.x - editor_controls.size.x) <= 2.0
		and editor._preview_stage.get_global_rect().end.x <= editor_controls.global_position.x
		and editor._preview_canvas.global_position.is_equal_approx(
			editor._preview_stage.global_position + editor._preview_stage.size * 0.5),
		"CENTER targets the bounded left preview pane and the two editor panes share available width")
	var editor_dropdowns: Array[Node] = editor.find_children("*", "ThemedDropdown", true, false)
	check(editor._preset_choice.get_index() < editor._edit_name_button.get_index()
		and editor_dropdowns.size() == 9
		and editor_dropdowns.all(func(dropdown: ThemedDropdown) -> bool:
			return dropdown.theme_context == &"tcg_menu")
		and editor._fields.emission_shape.get_item_id(1) == Preset.EmissionShape.CIRCLE
		and editor._fields.texture_shape.get_item_id(3) == Preset.TextureShape.FROST
		and editor._fields.path_style.get_item_id(4) == Preset.PathStyle.LIGHTNING_BOLT,
		"particle value selectors use the searchable themed dropdown and retain stable enum IDs")
	check(editor.find_child("LoadParticlePreset", true, false) == null
		and editor.find_child("NewParticlePreset", true, false) != null
		and editor.find_child("CloseParticleEditor", true, false) != null,
		"preset selection loads directly while New and Close live in the bottom action bar")
	check(editor._preset_name_edit != null and not editor._preset_name_edit.visible
		and editor.find_child("EditParticlePresetName", true, false) != null,
		"the title bar provides inline particle-name editing instead of a left-panel display-name field")
	check(editor.ORIGINAL_COLORS.all(func(color: Color) -> bool:
		return color.s >= 0.999 or color.s <= 0.001),
		"Original particle quick colors are fully saturated or intentionally achromatic")
	check(ColorMappings.color_for(&"iconic_elements", "11", Color.WHITE) == Color.BLACK
		and ColorMappings.blend_mode_for(&"iconic_elements", "11", Preset.Blend.ADD) == Preset.Blend.MIX,
		"Darkness maps its tuned black color and non-glowing Mix blend")
	check(editor._rainbow.get_parent() == editor._quick_grid.get_parent()
		and editor._rainbow.get_index() < editor._quick_grid.get_index()
		and editor._rainbow.size_flags_horizontal == Control.SIZE_EXPAND_FILL,
		"one full-width rainbow gradient button sits above the quick-color grid")
	editor.preset = load("res://shared/data/particles/core_element_fire_burst.tres").duplicate(true)
	editor._sync_controls_from_preset()
	var authored_palette_size: int = editor.preset.palette_colors.size()
	editor._read_controls_into_preset()
	check(authored_palette_size > 1 and editor.preset.palette_colors.size() == authored_palette_size,
		"motion edits preserve authored multi-color palettes until the author deliberately chooses a color")
	check(editor._preview_canvas.position.is_equal_approx(editor._preview_stage.size * 0.5),
		"preview canvas initially centers the card and particles")
	editor._preview_pan = Vector2(24, -16)
	editor._layout_preview_canvas()
	check(editor._preview_canvas.position.is_equal_approx(editor._preview_stage.size * 0.5 + Vector2(24, -16)),
		"preview pan moves the card and particles together")
	check(editor.find_child("SaveParticlePreset", true, false).text == "SAVE TO MOD"
		and editor._preset_choice.item_count >= 2, "mod context shows Save to Mod and browses core plus mod presets")
	await capture_dropdown_popups(editor)
	var original_entry: int = editor._loaded_entry_index
	var other_entry: int = 1 if original_entry == 0 else 0
	editor._dirty = true
	editor._request_load_entry(other_entry)
	check(is_instance_valid(editor._guard_dialog) and editor._loaded_entry_index == original_entry,
		"switching presets with unsaved work opens the save/discard guard before loading")
	editor._guard_dialog.canceled.emit()
	await get_tree().process_frame
	editor._dirty = false
	if not cards.is_empty():
		editor._set_card(cards[0])
		await get_tree().process_frame
		check(editor._card_host.get_child_count() == 1 and editor._card_host.get_child(0) is CardSlot,
			"core catalogue selection layers the real field-card rendering beneath the emitter")
	editor.queue_free()
	await get_tree().process_frame
	var core_editor = Editor.open_for(self, &"core")
	await get_tree().process_frame
	await get_tree().process_frame
	check(core_editor._quick_entries.size() == Constants.GUILD_LOAD_ORDER.size()
		and core_editor._quick_entries[0].name == Constants.GUILD_DISPLAY_NAMES[Constants.GUILD_LOAD_ORDER[0]],
		"core Icons TCG quick colors use the complete faction palette")
	core_editor.queue_free()
	await get_tree().process_frame
	print("PARTICLE EDITOR: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(failures)

func capture_dropdown_popups(editor: Control) -> void:
	var directory := OS.get_environment("PARTICLE_EDITOR_DROPDOWN_CAPTURE_DIR")
	if not directory.is_empty():
		DirAccess.make_dir_recursive_absolute(directory)
	var original_size := get_window().size
	var original_content_scale_size := get_window().content_scale_size
	for dimensions: Vector2i in [Vector2i(1024, 600), Vector2i(600, 900)]:
		get_window().content_scale_size = dimensions
		get_window().size = dimensions
		await get_tree().process_frame
		await get_tree().process_frame
		var viewport_bounds := Rect2(Vector2.ZERO, Vector2(dimensions))
		var chrome_contained := viewport_bounds.encloses(editor._top_bar.get_global_rect()) \
			and viewport_bounds.encloses(editor._editor_split.get_global_rect()) \
			and viewport_bounds.encloses(editor._preview_stage.get_global_rect()) \
			and viewport_bounds.encloses(editor._controls_scroll.get_global_rect())
		for control_name: String in ["NewParticlePreset", "SaveParticlePreset", "CloseParticleEditor"]:
			chrome_contained = chrome_contained and viewport_bounds.encloses(
				editor.find_child(control_name, true, false).get_global_rect())
		check(chrome_contained and editor._editor_split.vertical
			and editor._controls_scroll.get_v_scroll_bar().max_value
				> editor._controls_scroll.get_v_scroll_bar().page
			and editor._controls_scroll.get_v_scroll_bar().page >= 150.0,
			"particle editor stacks readable panes and scroll-owns its form at %s" % dimensions)
		var last_field: Control = editor._fields.blend_mode
		last_field.grab_focus()
		editor._controls_scroll.ensure_control_visible(last_field)
		await get_tree().process_frame
		check(last_field.has_focus() and editor._controls_scroll.get_global_rect().intersects(
			last_field.get_global_rect()), "focused particle fields scroll into reach at %s" % dimensions)
		editor._controls_scroll.scroll_vertical = 0
		editor._preset_choice.grab_focus()
		await get_tree().process_frame
		if not directory.is_empty() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			check(get_viewport().get_texture().get_image().save_png(
				directory.path_join("particle-editor-%dx%d.png" % [dimensions.x, dimensions.y])) == OK,
				"capture closed particle editor at %s" % dimensions)
		editor._preset_choice._show_custom_popup()
		await get_tree().process_frame
		var popup_rect: Rect2 = editor._preset_choice._custom_panel.get_global_rect()
		check(viewport_bounds.encloses(popup_rect),
			"particle dropdown popup stays inside %s" % dimensions)
		if not directory.is_empty() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			check(get_viewport().get_texture().get_image().save_png(
				directory.path_join("particle-dropdown-%dx%d.png" % [dimensions.x, dimensions.y])) == OK,
				"capture particle dropdown at %s" % dimensions)
		editor._preset_choice._hide_custom_popup(false)
	get_window().content_scale_size = original_content_scale_size
	get_window().size = original_size
	await get_tree().process_frame
