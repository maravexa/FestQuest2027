## verify_help_menu.gd — headless checks for the Help reader and the two entry points that open it.
##
## What it gates:
##   1. The reader itself: one page per tutorial hint in authored order, a navigation row per page
##      under its lesson heading, clicking a row jumping to it, LEFT/RIGHT paging (clamped, not
##      wrapped) at both ends, and the page actually rendering the hint it claims — title, body and
##      the hint's own looping demo board.
##   2. The entry points: the shared pause menu offers Help for the card game and NOT for a
##      mini-game with no help script, and the Player Profile's Settings tab carries a HELP button
##      between ABOUT and PROFILE MANAGER.
##
##   godot --headless tools/verify_help_menu.tscn
extends Node

var _failures: int = 0

## Sections that must run to completion. A GDScript runtime error aborts the enclosing function
## silently, so without this a section that died half-way would report as a clean pass.
const REQUIRED_SECTIONS: Array[String] = ["pages", "navigation", "paging", "small screen", "entry points"]
var _completed: Array[String] = []

var _help: HelpMenu = null


func _ready() -> void:
	get_viewport().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	await _build_reader()
	if _help != null:
		_check_pages()
		await _check_navigation()
		await _check_paging()
	await _check_small_screen()
	await _check_entry_points()
	for section: String in REQUIRED_SECTIONS:
		if section not in _completed:
			_failures += 1
			print("  FAIL section '%s' did not run to completion" % section)
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)


func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])


func _build_reader() -> void:
	_help = HelpMenu.new()
	add_child(_help)
	await get_tree().process_frame
	await get_tree().process_frame


# ---------------------------------------------------------------------------
# 1. Pages — the reader is a second READER over TutorialLevels, never a second copy
# ---------------------------------------------------------------------------

func _check_pages() -> void:
	print("\n-- pages --")
	# The expected order, derived here from the registry rather than from HelpMenu's own flatten,
	# so a reordering bug in one is not silently blessed by the other.
	var expected: Array[String] = []
	for level: Dictionary in TutorialLevels.LEVELS:
		for hint: Dictionary in level.get("hints", []):
			expected.append(str(hint.get("id", "")))
	_ok("a page per tutorial hint (%d)" % expected.size(), _help._pages.size() == expected.size(),
		"reader has %d" % _help._pages.size())

	var order_ok: bool = _help._pages.size() == expected.size()
	for i: int in mini(_help._pages.size(), expected.size()):
		if str((_help._pages[i]["hint"] as Dictionary).get("id", "")) != expected[i]:
			order_ok = false
	_ok("pages are in the tutorial's own order", order_ok)

	var lessons_ok: bool = true
	for page: Dictionary in _help._pages:
		var idx: int = int(page["lesson_index"])
		if idx < 1 or idx > TutorialLevels.LEVELS.size():
			lessons_ok = false
		elif str(page["lesson"]) != str(TutorialLevels.LEVELS[idx - 1].get("label", "")):
			lessons_ok = false
	_ok("every page names the lesson it came from", lessons_ok)
	_ok("has_content() agrees there is something to read", HelpMenu.has_content())
	_completed.append("pages")


# ---------------------------------------------------------------------------
# 2. Navigation — one row per page, and clicking one jumps to it
# ---------------------------------------------------------------------------

func _check_navigation() -> void:
	print("\n-- navigation --")
	_ok("a nav row per page (%d)" % _help._pages.size(),
		_help._nav_buttons.size() == _help._pages.size(),
		"%d rows" % _help._nav_buttons.size())

	var titles_ok: bool = true
	for i: int in _help._nav_buttons.size():
		var want: String = str((_help._pages[i]["hint"] as Dictionary).get("title", ""))
		if _help._nav_buttons[i].text != want:
			titles_ok = false
	_ok("each row is titled with its hint", titles_ok)

	# Arrow keys must page the reader, so no control on this screen may hold focus and eat them.
	var focus_ok: bool = true
	for button: Button in _help._nav_buttons:
		if button.focus_mode != Control.FOCUS_NONE:
			focus_ok = false
	_ok("nav rows take no focus, so the arrow keys reach the reader", focus_ok)

	# Jump to the last page by pressing its row, exactly as a click does.
	var last: int = _help._pages.size() - 1
	_help._nav_buttons[last].pressed.emit()
	await get_tree().process_frame
	_ok("pressing a row jumps to that page", _help._index == last, "landed on %d" % _help._index)
	_ok("...and the page follows the row", _page_title() == _hint_title(last),
		"page shows '%s'" % _page_title())

	# The navigation column folds away — it is a table of contents, not a control kept open.
	var wrapper: CollapsiblePanel = null
	for node: Node in _help.find_children("*", "CollapsiblePanel", true, false):
		wrapper = node as CollapsiblePanel
	_ok("the nav column is collapsible", wrapper != null)
	if wrapper != null:
		var wide: float = wrapper.get_combined_minimum_size().x
		wrapper.set_collapsed(true)
		await get_tree().process_frame
		var slim: float = wrapper.get_combined_minimum_size().x
		_ok("collapsing hands its width to the page (%.0f -> %.0f)" % [wide, slim], slim < wide)
		wrapper.set_collapsed(false)
		await get_tree().process_frame
		_ok("...and it comes back", wrapper.get_combined_minimum_size().x == wide)
	_completed.append("navigation")


# ---------------------------------------------------------------------------
# 3. Paging — LEFT / RIGHT walk the script, clamped at both ends
# ---------------------------------------------------------------------------

func _check_paging() -> void:
	print("\n-- paging --")
	_help._show_page(0)
	await get_tree().process_frame
	_ok("page 1 renders its hint", _page_title() == _hint_title(0), _page_title())
	_ok("page 1 renders its body", _page_body() != "")
	_ok("PREV is disabled on the first page", _help._prev_button.disabled)
	_ok("the counter reads 1 / %d" % _help._pages.size(),
		_help._position_label.text == "1 / %d" % _help._pages.size(), _help._position_label.text)

	_press("ui_right")
	await get_tree().process_frame
	_ok("RIGHT advances one page", _help._index == 1, "on %d" % _help._index)
	_ok("...and the page follows", _page_title() == _hint_title(1))

	_press("ui_left")
	await get_tree().process_frame
	_ok("LEFT goes back one page", _help._index == 0, "on %d" % _help._index)

	# Clamped, not wrapped: an ordered course must not silently loop the reader to the other end.
	_press("ui_left")
	await get_tree().process_frame
	_ok("LEFT on the first page stays put", _help._index == 0, "on %d" % _help._index)

	_help._show_page(_help._pages.size() - 1)
	await get_tree().process_frame
	_ok("NEXT is disabled on the last page", _help._next_button.disabled)
	_press("ui_right")
	await get_tree().process_frame
	_ok("RIGHT on the last page stays put",
		_help._index == _help._pages.size() - 1, "on %d" % _help._index)

	# Every page must build — a bad demo address or card id would die here, not mid-read.
	var demo_pages: int = 0
	for i: int in _help._pages.size():
		_help._show_page(i)
		await get_tree().process_frame
		if _page_title() != _hint_title(i):
			_ok("page %d renders its own hint" % (i + 1), false, _page_title())
		if _find_demo() != null:
			demo_pages += 1
	_ok("all %d pages render, %d of them with a demo board" % [_help._pages.size(), demo_pages],
		demo_pages > 0)

	# Escape backs out exactly like the BACK button.
	var backed: Array[bool] = [false]
	_help.back_requested.connect(func() -> void: backed[0] = true)
	_press("ui_cancel")
	await get_tree().process_frame
	_ok("Escape backs out", backed[0])
	_completed.append("paging")


func _check_small_screen() -> void:
	print("\n-- small-screen containment --")
	var host := Control.new()
	host.size = Vector2(1024, 600)
	add_child(host)
	var reader := HelpMenu.new()
	host.add_child(reader)
	await get_tree().process_frame
	await get_tree().process_frame
	var back: Button = null
	for node: Node in reader.find_children("*", "Button", true, false):
		if (node as Button).text == "BACK":
			back = node as Button
			break
	_ok("1024x600 keeps BACK reachable", back != null
		and back.global_position.y + back.size.y <= host.global_position.y + host.size.y + 0.5)
	_ok("1024x600 keeps PREV reachable", reader._prev_button.global_position.y
		+ reader._prev_button.size.y <= host.global_position.y + host.size.y + 0.5)
	_ok("1024x600 keeps NEXT reachable", reader._next_button.global_position.x
		+ reader._next_button.size.x <= host.global_position.x + host.size.x + 0.5
		and reader._next_button.global_position.y + reader._next_button.size.y
		<= host.global_position.y + host.size.y + 0.5)
	host.queue_free()
	await get_tree().process_frame
	_completed.append("small screen")


# ---------------------------------------------------------------------------
# 4. Entry points — the pause menu and the profile's Settings tab
# ---------------------------------------------------------------------------

func _check_entry_points() -> void:
	print("\n-- entry points --")
	var tcg_ui: Dictionary = PluginLoader.get_ui_descriptor(&"icons_and_minions")
	var help_path: String = str(tcg_ui.get("help_scene_path", ""))
	_ok("the card game plugin has a help reader registered", not help_path.is_empty())
	_ok("registered reader '%s' exists" % help_path, ResourceLoader.exists(help_path))

	var pause: PauseOverlay = PauseOverlay.new()
	add_child(pause)
	pause.setup(&"tcg_play", "Quit Match")
	await get_tree().process_frame
	_ok("the TCG pause menu offers Help", pause._help_btn.visible)
	# Between Settings and Quit, which is the whole point of where it was asked for.
	_ok("Help sits between Settings and Quit (%d < %d < %d)"
			% [pause._settings_btn.get_index(), pause._help_btn.get_index(), pause._quit_btn.get_index()],
		pause._settings_btn.get_index() < pause._help_btn.get_index()
			and pause._help_btn.get_index() < pause._quit_btn.get_index())
	# ...and out of the way in the developer submenu.
	pause._set_dev_menu(true)
	_ok("the dev submenu hides Help", not pause._help_btn.visible)
	pause._set_dev_menu(false)

	# A mini-game with no help script must not offer an empty reader.
	var other: PauseOverlay = PauseOverlay.new()
	add_child(other)
	other.setup(&"empire_play", "Quit Match")
	await get_tree().process_frame
	_ok("a mini-game with no help script hides the entry", not other._help_btn.visible)

	# The reader opens over the paused match, above the pause menu that launched it. Counted rather
	# than found by type: this test is itself holding a HelpMenu open, so "is there one" is not the
	# question — "did one MORE appear" is.
	var before: int = _readers_open()
	pause._on_help()
	await get_tree().process_frame
	var opened: HelpMenu = pause._help_menu as HelpMenu
	_ok("pressing Help opens the reader", opened != null and _readers_open() == before + 1)
	if opened != null:
		_ok("...above the pause menu it came from (%d > %d)" % [opened.z_index, pause.z_index],
			opened.z_index > pause.z_index)
		# Pressing Help while a reader is already up must not stack a second one on top of it.
		pause._on_help()
		await get_tree().process_frame
		_ok("...and pressing Help again does not stack a second one",
			_readers_open() == before + 1, "%d open" % _readers_open())
		# Escape must close the READER, not the pause menu underneath it. The reader takes Esc in
		# _input, ahead of the match screen's own _input handler; this asserts the pause menu's
		# belt-and-braces guard as well, since that is what survives if the ordering ever shifts.
		var escape: InputEventAction = InputEventAction.new()
		escape.action = "ui_cancel"
		escape.pressed = true
		pause._unhandled_input(escape)
		_ok("Escape does not resume the match out from under the reader",
			is_instance_valid(pause) and pause.is_inside_tree())
		opened.back_requested.emit()
		await get_tree().process_frame
		_ok("backing out of the reader frees it", _readers_open() == before)
	pause.queue_free()
	other.queue_free()
	await get_tree().process_frame

	# The Player Profile's Settings tab: HELP between ABOUT and PROFILE MANAGER.
	var profile: PlayerProfileController = load("res://icons_tcg/scenes/player_profile.tscn").instantiate()
	add_child(profile)
	await get_tree().process_frame
	var page: Control = profile._build_settings_page()
	add_child(page)
	await get_tree().process_frame
	var labels: Array[String] = []
	for button: Node in page.find_children("*", "Button", true, false):
		labels.append((button as Button).text)
	var about_at: int = labels.find("ABOUT")
	var help_at: int = labels.find("HELP")
	var manager_at: int = labels.find("PROFILE MANAGER")
	_ok("Settings carries a HELP button", help_at >= 0, str(labels))
	_ok("...between ABOUT and PROFILE MANAGER (%d < %d < %d)" % [about_at, help_at, manager_at],
		about_at >= 0 and help_at > about_at and manager_at > help_at, str(labels))
	page.queue_free()
	profile.queue_free()
	await get_tree().process_frame
	_completed.append("entry points")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _press(action: String) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	_help._input(event)


func _hint_title(page_index: int) -> String:
	return str((_help._pages[page_index]["hint"] as Dictionary).get("title", ""))


## The title actually rendered in the reading pane — the TITLE-role Label, which is the second
## Label in the page column (the lesson breadcrumb is the first).
func _page_title() -> String:
	var labels: Array[Node] = _help._page_host.find_children("*", "Label", true, false)
	return (labels[1] as Label).text if labels.size() > 1 else ""


func _page_body() -> String:
	for node: Node in _help._page_host.find_children("*", "RichTextLabel", true, false):
		return (node as RichTextLabel).text
	return ""


## How many HelpMenus are alive under the viewport right now — including this test's own.
func _readers_open() -> int:
	var count: int = 0
	for node: Node in get_viewport().find_children("*", "HelpMenu", true, false):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			count += 1
	return count


func _find_demo() -> TutorialDemoBoard:
	for node: Node in _help._page_host.find_children("*", "TutorialDemoBoard", true, false):
		return node as TutorialDemoBoard
	return null
