extends Node

## Regression probe for the path-loaded optional sections of the Icons TCG title screen.
##
## TCGMainController reaches LAN multiplayer and the Mods screen through path constants rather than
## by class name, so a product can leave those files out of the pack (see docs/systems/build/web.md). That
## indirection is exactly the kind of change that compiles, parses and ships broken: nothing in
## verify_scripts_parse.tscn or a headless boot ever opens either screen. This does.

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var packed: PackedScene = load("res://icons_tcg/scenes/tcg_main.tscn")
	var main: Node = packed.instantiate()
	get_tree().root.add_child(main)
	for i in range(20):
		await get_tree().process_frame

	var fails: int = 0

	# --- LAN multiplayer: session node + server browser ---
	main._show_multiplayer_browser()
	for i in range(10):
		await get_tree().process_frame
	var session: Node = main._mp_session
	var browser: Control = main._mp_browser_instance
	print("MP session=%s (%s)  browser=%s (%s)" % [
		session != null, session.get_class() if session else "-",
		browser != null, browser.get_script().resource_path.get_file() if browser and browser.get_script() else "-"])
	if session == null or browser == null:
		fails += 1
	elif String(session.name) != "MultiplayerSession" and session.name == StringName():
		fails += 1
	print("MP session node name=%s" % (String(session.name) if session else "-"))
	if browser != null:
		var deck_btn: Button = browser._deck_profile_btn
		var caption_bar: PanelContainer = browser._deck_caption_bar
		var spacer: Control = browser._deck_action_spacer
		var caption_ok: bool = caption_bar != null and caption_bar.get_parent() == deck_btn \
			and (caption_bar.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a >= 0.5
		var placement_ok: bool = spacer != null \
			and not bool(spacer.size_flags_vertical & Control.SIZE_EXPAND) \
			and spacer.custom_minimum_size.y <= 32.0
		var deck_rect: Rect2 = deck_btn.get_global_rect()
		var refresh_rect: Rect2 = browser._refresh_btn.get_global_rect()
		var actions_rect: Rect2 = (browser._host_btn.get_parent() as Control).get_global_rect()
		var geometry_ok: bool = deck_rect.position.y >= refresh_rect.end.y \
			and not deck_rect.intersects(refresh_rect) and actions_rect.encloses(deck_rect)
		print("MP deck square caption plate=%s  upward spacer=%s  geometry=%s (%s after %s)" % [
			caption_ok, placement_ok, geometry_ok, str(deck_rect), str(refresh_rect)])
		if not caption_ok or not placement_ok:
			fails += 1
		if not geometry_ok:
			fails += 1

	# The tournament bridge is built from a second path constant; make sure that one resolves too.
	main._ensure_mp_tournament_bridge()
	await get_tree().process_frame
	print("MP tournament bridge=%s name=%s" % [
		main._mp_tournament_bridge != null,
		String(main._mp_tournament_bridge.name) if main._mp_tournament_bridge else "-"])
	if main._mp_tournament_bridge == null:
		fails += 1

	main._on_mp_browser_back()
	for i in range(6):
		await get_tree().process_frame

	# --- Mods screen ---
	main._show_mods()
	for i in range(10):
		await get_tree().process_frame
	var mods: Control = main._mods_instance
	print("MODS instance=%s (%s)" % [
		mods != null, mods.get_script().resource_path.get_file() if mods and mods.get_script() else "-"])
	if mods == null:
		fails += 1

	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)
