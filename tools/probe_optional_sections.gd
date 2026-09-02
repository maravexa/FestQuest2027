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
