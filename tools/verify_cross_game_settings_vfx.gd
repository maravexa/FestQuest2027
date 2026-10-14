extends Node
## Run only in disposable user data: pad edits intentionally exercise settings persistence.
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Settings = preload("res://autoloads/mini_game_settings.gd")
const SettingsPopup = preload("res://shared/ui/mini_game_settings_popup.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func frames(count: int = 4) -> void:
	for i: int in count: await get_tree().process_frame

func _ready() -> void:
	if not Guard.require_isolated("Cross-game settings/VFX"):
		get_tree().quit(2)
		return
	var brawl_default: Dictionary = MiniGameSettings.get_pad_binding(&"brawl", &"brawl_jump")
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_PADDLE1
	MiniGameSettings.rebind_pad(&"arena", &"arena_jump", event)
	check(MiniGameSettings.get_pad_binding(&"arena", &"arena_jump").get("button") == JOY_BUTTON_PADDLE1, "Controller binding applies")
	check(MiniGameSettings.get_pad_binding(&"brawl", &"brawl_jump") == brawl_default, "Controller binding is isolated per game")
	var reloaded := Settings.new()
	add_child(reloaded)
	check(reloaded.get_pad_binding(&"arena", &"arena_jump").get("button") == JOY_BUTTON_PADDLE1, "JSON controller binding survives restart")
	reloaded.reset_action(&"arena", &"arena_jump")
	check(reloaded.get_pad_binding(&"arena", &"arena_jump").get("button") == JOY_BUTTON_A, "Reset restores shipped controller default")
	var reloaded_again := Settings.new()
	add_child(reloaded_again)
	check(reloaded_again.get_pad_binding(&"arena", &"arena_jump").get("button") == JOY_BUTTON_A, "Controller reset persists")
	for dimensions: Vector2i in [Vector2i(640, 360), Vector2i(360, 640), Vector2i(1280, 720), Vector2i(600, 900)]:
		var viewport := SubViewport.new()
		viewport.size = dimensions
		add_child(viewport)
		var popup := SettingsPopup.new()
		viewport.add_child(popup)
		for tab: StringName in [&"controls", &"audio", &"video"]:
			popup.open(&"arena", tab)
			await frames()
			popup._fit_shell()
			await frames()
			var rect: Rect2 = popup._panel.get_global_rect()
			check(rect.position.x >= -1 and rect.position.y >= -1 and rect.end.x <= dimensions.x + 1 and rect.end.y <= dimensions.y + 1, "Settings %s panel fits %s; actual=%s" % [tab, dimensions, rect])
		viewport.queue_free()
		await frames(1)
	var world := Node3D.new()
	add_child(world)
	MiniGameSettings.set_video(&"arena", &"particle_quality", 0)
	ImpactBurst.spawn(world, Vector3.ZERO, Constants.ElementType.FIRE, 1.0, 1.0, &"arena")
	ProjectileFx3D.spawn_cone(world, Vector3.ZERO, Vector3.RIGHT, Constants.ElementType.FIRE, 0.6, 1.0, &"arena")
	check(world.get_child_count() == 0, "Particle Off suppresses allocation of impact and cone")
	MiniGameSettings.set_video(&"arena", &"particle_quality", 1)
	for i: int in 100: ImpactBurst.spawn(world, Vector3.ZERO, Constants.ElementType.FIRE, 1.0, 100.0, &"arena")
	check(world.get_child_count() <= ParticleQuality.active_effect_cap(&"arena"), "Low bounds concurrent impact effects")
	for child: Node in world.get_children():
		if child is CPUParticles3D: check(child.amount <= ParticleQuality.EFFECT_CAP[ParticleQuality.Tier.LOW], "Low bounds authored density")
	MiniGameSettings.set_video(&"brawl", &"particle_quality", 3)
	var retained := Node3D.new()
	world.add_child(retained)
	ParticleQuality.track(retained, &"brawl")
	var before: int = world.get_child_count()
	MiniGameSettings.set_video(&"arena", &"particle_quality", 0)
	await frames(2)
	check(world.get_child_count() < before and is_instance_valid(retained) and not retained.is_queued_for_deletion() and world.get_child_count() == 1, "Changing arena Off removes its live effects and preserves Brawl scope")
	MiniGameSettings.set_video(&"brawl", &"particle_quality", 0)
	await frames(2)
	check(world.get_child_count() == 0, "Live scoped effects respond immediately to Off")
	world.queue_free()
	reloaded.queue_free()
	reloaded_again.queue_free()
	print("CROSS GAME SETTINGS VFX: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
