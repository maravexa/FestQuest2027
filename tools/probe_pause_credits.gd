extends Node

## Verifies the two pause-menu additions that are loaded BY PATH, and so are invisible to the parse
## checker: the in-match Credits panel, and the Help reader it sits beside.

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var pause: PauseOverlay = PauseOverlay.new()
	get_tree().root.add_child(pause)
	pause.setup(&"tcg_play", "Quit Match")
	for i in range(8):
		await get_tree().process_frame
	print("pause: help=%s credits=%s" % [pause._help_btn.visible, pause._credits_btn.visible])

	pause._on_credits()
	for i in range(12):
		await get_tree().process_frame
	var screen: Control = pause._credits_screen
	var ok: bool = screen != null
	var bars: int = 0
	var has_credits_title: bool = false
	if ok:
		for n: Node in _walk(screen):
			if n is ProfileBar:
				bars += 1
			if n is Label and String((n as Label).text) == "Credits":
				has_credits_title = true
	print("credits panel: built=%s  ProfileBars=%d  'Credits' title=%s" % [ok, bars, has_credits_title])

	# Pressing again must not stack a second copy.
	pause._on_credits()
	await get_tree().process_frame
	print("second press reused the open panel: %s" % (pause._credits_screen == screen))

	# It must draw ABOVE the menu that opened it, and stay live while the tree is paused — without
	# PROCESS_MODE_ALWAYS it never sees Esc and the ✕ does not click.
	var z_ok: bool = screen != null and screen.z_index > pause.z_index
	var proc_ok: bool = screen != null and screen.process_mode == Node.PROCESS_MODE_ALWAYS
	print("credits z=%d vs pause z=%d -> above=%s   process_mode=ALWAYS -> %s" % [
		screen.z_index if screen else -1, pause.z_index, z_ok, proc_ok])

	# Esc closes the credits panel and must NOT also resume the match underneath.
	get_tree().paused = true
	var esc: InputEventAction = InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	Input.parse_input_event(esc)
	for i in range(6):
		await get_tree().process_frame
	var closed: bool = screen == null or not is_instance_valid(screen)
	print("Esc closed the credits panel=%s   pause menu still open=%s" % [
		closed, is_instance_valid(pause) and pause.visible])
	get_tree().paused = false

	# The Help reader must still build with its heading gone.
	var help: HelpMenu = HelpMenu.open_for(pause)
	for i in range(10):
		await get_tree().process_frame
	var help_headings: int = 0
	for n: Node in _walk(help):
		if n is Label and String((n as Label).text) == "Help":
			help_headings += 1
	print("help: built=%s  'Help' heading labels=%d (want 0)" % [help != null, help_headings])

	var pass_all: bool = ok and bars == 0 and has_credits_title and help_headings == 0 \
		and z_ok and proc_ok and closed
	print("RESULT: %s" % ("PASS" if pass_all else "FAIL"))
	get_tree().quit(0 if pass_all else 1)


func _walk(root: Node) -> Array[Node]:
	var out: Array[Node] = [root]
	for c: Node in root.get_children():
		out.append_array(_walk(c))
	return out
