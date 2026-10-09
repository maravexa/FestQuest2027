## DevConsoleController — the Dev Console, opened from the ">_" button the Mods submenu adds
## to the ProfileBar. It uses the same triptych layout as the Campaign screen: three panels paged
## left/right with Q/E (cybergirl_tab_left/right), with the Back button pinned to the bottom-right.
##
##   - Left panel — EDITORS: the context-aware top-level authoring tools shipped by this mini-game
##     and its active mod context.
##   - Middle panel — DEV CONSOLE (green): a diegetic terminal, a scrolling output log above a
##     command line. Typed cheat commands manipulate the live autoloads (currency, Campaign tier
##     unlocks, the card collection) so a fresh profile can exercise gated features without grinding.
##   - Right panel — LOG VIEWER (orange): a read-only terminal with no command line. It tails
##     Godot's on-disk log file (user://logs/godot.log by default), so it mirrors the exact
##     stdout/stderr stream a developer sees when launching the executable from a terminal —
##     every print(), push_warning(), push_error(), and engine message. It seeds from the file's
##     current contents, then polls on a Timer and appends each newly written line live.
##
## Commands are slash-prefixed (so the convention matches the in-match combat-log console) and are
## filtered by which mini-game opened this console (see `game_context` / DevCheats):
##   /ilovemoney <amount>  — add <amount> doubloons (copper units) to the purse        [all games]
##   /help                 — list the available commands                               [all games]
##   /clear                — clear the output log                                      [all games]
##   /unlock <tier>        — unlock a Campaign bounty tier: odd | rare | exotic | tournament  [I&M]
##   /cardcollector        — add 5 copies of every card to the collection (unlocks all cards)  [I&M]
##   /achieve <all|name>   — unlock every achievement, or the one with the given id            [I&M]
##   /curator              — unlock all concept art and card-art skins                          [I&M]
##   /deckmaxxing          — unlock all S25 cards + save every Exotic deck to the editor        [I&M]
##   /opensesame           — unlock everything (tiers, Season 26 + the unreleased Season 27, cards,
##                           doubloons, decks, achievements, banners)                          [I&M]
## The actual cheats live in DevCheats (shared) so this console and the combat-log console share one
## registry; this screen only renders DevCheats' output lines and owns `/clear`.
##
## Opened as an overlay child of a ProfileBar; it emits back_requested (and consumes ui_cancel
## itself, like the Player Profile screen) so closing it never bubbles up to pop the TCG layer.
class_name DevConsoleController
extends PanelContainer

signal back_requested
signal editor_requested(entry: Dictionary)

## Which mini-game opened this console (set by the ProfileBar before add_child) — forwarded to
## DevCheats so the cheat set is filtered to that game. Defaults to Icons & Minions.
var game_context: int = DevCheats.Game.ICONS_MINIONS

## Panel accent colours: the Dev Console reads green, the Log Viewer orange.
const DEV_GREEN: Color = Color("#5CE65C")
const LOG_ORANGE: Color = Color("#FF9A3C")
const EDITOR_BLUE: Color = Color("#63D7FF")

## The three triptych panels, paged with Q/E. Keep the console as the initial page so adding the
## Editors page does not change where the existing >_ button lands.
const PAGE_EDITORS: int = 0
const PAGE_CONSOLE: int = 1
const PAGE_LOG: int = 2
const PAGE_COUNT: int = 3

## Horizontal travel of the slide-in when paging between panels (mirrors the Campaign screen).
const PAGE_SLIDE_OFFSET: float = 80.0
const PAGE_SLIDE_DURATION: float = 0.18

## Fixed width reserved at each end of a panel's heading line for the Q/E paging hints, so the
## centred title stays centred whether or not a hint is shown.
const HINT_SLOT_WIDTH: float = 150.0

## Project-setting key for Godot's log-file path, and the engine default it falls back to. The
## Log Viewer tails whatever file the engine is actually writing.
const LOG_PATH_SETTING: String = "debug/file_logging/log_path"
const DEFAULT_LOG_PATH: String = "user://logs/godot.log"

## How often the Log Viewer re-reads the log file for newly appended lines.
const LOG_POLL_INTERVAL: float = 0.5

var _output: RichTextLabel = null
var _input: LineEdit = null
var _log_output: RichTextLabel = null

## Resolved path of the log file being tailed, and the byte offset up to which it has been
## consumed. A poll appends only the bytes past this offset, advancing it line-by-line.
var _log_path: String = ""
var _log_read_offset: int = 0
## The Timer that drives the live tail.
var _log_poll_timer: Timer = null

## The clip viewport that holds the three panels and crops the slide-in.
var _page_area: Control = null
## One page (heading line + panel) per triptych panel; only the active page is visible at a time.
var _pages: Array[Control] = []
## Index into _pages of the panel currently shown.
var _active_page: int = PAGE_CONSOLE
## True while a page slide tween is running, to swallow further Q/E until it settles.
var _page_sliding: bool = false

func _ready() -> void:
	game_context = TCGModContext.effective_game(game_context)
	MenuStyle.apply_black_background(self)
	_build_ui()
	_print_welcome()

## Pages the panels left (Q) / right (E) between Editors, console and log viewer, and closes the
## console on Escape (ui_cancel) — consumed here, like the Player Profile screen, so it never
## bubbles up to pop the whole TCG layer. Handled as unhandled input so the command line keeps
## first dibs on typed keys while it has focus.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cybergirl_tab_left"):
		_change_page(_active_page - 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_change_page(_active_page + 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		# Consumed before the emit: closing this overlay can free it, after which get_viewport()
		# is null. (No confirmation prompt here — this is a self-closing dev overlay, not a menu.)
		get_viewport().set_input_as_handled()
		back_requested.emit()

func _build_ui() -> void:
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay.
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	frame.add_theme_constant_override("margin_bottom", 40)
	add_child(frame)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	frame.add_child(column)

	# The panels live in a clipped viewport so a paged-in panel slides in from the side without
	# spilling over the back button. A plain Control (not a container) so each page can be
	# positioned/sized manually for the slide.
	_page_area = Control.new()
	_page_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_area.clip_contents = true
	column.add_child(_page_area)

	var editors_page: Control = _build_editors_page()
	editors_page.visible = (_active_page == PAGE_EDITORS)
	_page_area.add_child(editors_page)
	_pages.append(editors_page)

	var console_page: Control = _build_console_page()
	console_page.visible = (_active_page == PAGE_CONSOLE)
	_page_area.add_child(console_page)
	_pages.append(console_page)

	var log_page: Control = _build_log_page()
	log_page.visible = (_active_page == PAGE_LOG)
	_page_area.add_child(log_page)
	_pages.append(log_page)

	# The same top bar carried by every title screen — but this one suppresses its own ">_"
	# Dev Console button so the console can't recursively reopen itself.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.show_dev_console_button = false
	profile_bar.game_context = game_context
	# The bar's red ✕ is this screen's back control (there is no bottom bar) — see ExitButton.
	profile_bar.exit_action = func() -> void: back_requested.emit()
	add_child(profile_bar)

	# Size the pages to the viewport once it has a real size, and on every resize.
	_page_area.resized.connect(_layout_pages)
	_layout_pages.call_deferred()

## Builds the context-aware editor launcher. Resource availability and the effective mod context are
## resolved when the screen opens, so stripped builds and a disabled Iconic Elements pack cannot
## leave dead buttons behind.
func _build_editors_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 16)
	page.add_child(_build_heading_line("EDITORS", EDITOR_BLUE, PAGE_EDITORS))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)

	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)

	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 520
	list.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	list.add_theme_constant_override("separation", 14)
	center.add_child(list)

	var entries: Array[Dictionary] = DevEditorRegistry.entries(game_context)
	for entry: Dictionary in entries:
		var button := Button.new()
		button.name = "EditorEntry_%s" % str(entry.get("id", "editor"))
		button.text = str(entry.get("label", "EDITOR"))
		button.tooltip_text = "Open %s (%s)" % [button.text.to_lower(), str(entry.get("source", "FestQuest"))]
		MenuStyle.style_menu_button(button, 22, 520, 58)
		MenuStyle.style_dev_tool_button(button)
		button.pressed.connect(_on_editor_button_pressed.bind(entry))
		list.add_child(button)
	if entries.is_empty():
		var empty := EditorWidgets.mini_label("No editors are available in this build and context.")
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty)
	return page

func _on_editor_button_pressed(entry: Dictionary) -> void:
	editor_requested.emit(entry)

## Builds the Dev Console panel: a green title, the scrolling output terminal, and the
## green command line beneath it.
func _build_console_page() -> Control:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 16)
	page.add_child(_build_heading_line("DEV CONSOLE", DEV_GREEN, PAGE_CONSOLE))

	# The scrolling output log sits in a bordered dark panel so it reads as a terminal screen.
	var screen: PanelContainer = PanelContainer.new()
	screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.add_theme_stylebox_override("panel", _make_screen_style(
		Color(0.2, 0.45, 0.2, 1.0), Color(0.04, 0.06, 0.04, 1.0)))
	page.add_child(screen)

	_output = RichTextLabel.new()
	_output.bbcode_enabled = true
	_output.scroll_active = true
	_output.scroll_following = true
	_output.selection_enabled = true
	_output.focus_mode = Control.FOCUS_NONE
	_output.add_theme_font_override("normal_font", _mono_font())
	_output.add_theme_font_size_override("normal_font_size", 22)
	screen.add_child(_output)

	# Command line: a green prompt glyph beside the input field.
	var input_row: HBoxContainer = HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 10)
	page.add_child(input_row)

	var prompt: Label = Label.new()
	prompt.text = ">"
	prompt.add_theme_font_override("font", _mono_font())
	prompt.add_theme_font_size_override("font_size", 26)
	prompt.add_theme_color_override("font_color", DEV_GREEN)
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	input_row.add_child(prompt)

	_input = LineEdit.new()
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.placeholder_text = "type a command and press Enter (try: /help)"
	_input.caret_blink = true
	_input.context_menu_enabled = false
	_input.add_theme_font_override("font", _mono_font())
	_input.add_theme_font_size_override("font_size", 24)
	_input.text_submitted.connect(_on_command_submitted)
	input_row.add_child(_input)

	return page

## Builds the Log Viewer panel: an orange title above a read-only terminal (no command line) that
## tails Godot's on-disk log file — seeding from its current contents, then polling on a Timer to
## append newly written lines live.
func _build_log_page() -> Control:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 16)
	page.add_child(_build_heading_line("LOG VIEWER", LOG_ORANGE, PAGE_LOG))

	var screen: PanelContainer = PanelContainer.new()
	screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.add_theme_stylebox_override("panel", _make_screen_style(
		LOG_ORANGE, Color(0.07, 0.055, 0.035, 1.0)))
	page.add_child(screen)

	# Plain-text (no BBCode) so arbitrary log content — e.g. a mod error carrying brackets —
	# is never reinterpreted as markup. Read-only: no command line on this panel.
	_log_output = RichTextLabel.new()
	_log_output.bbcode_enabled = false
	_log_output.scroll_active = true
	_log_output.scroll_following = true
	_log_output.selection_enabled = true
	_log_output.focus_mode = Control.FOCUS_NONE
	_log_output.add_theme_font_override("normal_font", _mono_font())
	_log_output.add_theme_font_size_override("normal_font_size", 20)
	screen.add_child(_log_output)

	# Resolve the file the engine is actually logging to, seed from its current contents, then
	# poll it on a Timer to follow new lines live.
	_log_path = String(ProjectSettings.get_setting(LOG_PATH_SETTING, DEFAULT_LOG_PATH))
	_seed_log()

	_log_poll_timer = Timer.new()
	_log_poll_timer.wait_time = LOG_POLL_INTERVAL
	_log_poll_timer.timeout.connect(_poll_log)
	add_child(_log_poll_timer)
	_log_poll_timer.start()

	return page

## Reads the log file's current contents into the viewer and parks the read offset at the end, so
## subsequent polls only append what is written afterwards. Shows a hint if file logging is off or
## the file does not exist yet (a poll will pick it up once it appears).
func _seed_log() -> void:
	var file: FileAccess = FileAccess.open(_log_path, FileAccess.READ)
	if file == null:
		_log_output.add_text("(waiting for log file: %s — is file logging enabled?)\n" % _log_path)
		_log_read_offset = 0
		return
	var length: int = file.get_length()
	var bytes: PackedByteArray = file.get_buffer(length)
	file.close()
	_log_read_offset = length
	if bytes.is_empty():
		_log_output.add_text("(log file is empty: %s)\n" % _log_path)
	else:
		_log_output.add_text(bytes.get_string_from_utf8())

## Appends any bytes written to the log file since the last poll, consuming only up to the final
## newline so a half-written line (or a multi-byte character split across the boundary) is left
## intact for the next poll. Restarts from the top if the file shrinks (rotation/truncation).
func _poll_log() -> void:
	if _log_output == null:
		return
	var file: FileAccess = FileAccess.open(_log_path, FileAccess.READ)
	if file == null:
		return
	var length: int = file.get_length()
	if length < _log_read_offset:
		_log_read_offset = 0
	if length > _log_read_offset:
		file.seek(_log_read_offset)
		var bytes: PackedByteArray = file.get_buffer(length - _log_read_offset)
		var cut: int = _last_newline_index(bytes)
		if cut >= 0:
			var consumed: PackedByteArray = bytes.slice(0, cut + 1)
			_log_read_offset += consumed.size()
			_log_output.add_text(consumed.get_string_from_utf8())
	file.close()

## Index of the last newline (0x0A) byte in `bytes`, or -1 if there is none. A newline is always a
## single byte and never appears inside a UTF-8 multi-byte sequence, so cutting here keeps both
## lines and characters whole.
func _last_newline_index(bytes: PackedByteArray) -> int:
	for i: int in range(bytes.size() - 1, -1, -1):
		if bytes[i] == 10:
			return i
	return -1

## Builds a panel's heading line: a centred coloured title framed by "◄ Q" / "E ►" paging hints
## at the far ends (the left hint is hidden on the first panel, the right hint on the last).
func _build_heading_line(text: String, color: Color, index: int) -> Control:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)

	# Left end: pages back (Q), shown except on the first panel.
	line.add_child(_make_hint_slot("◄ Q", index > 0, HORIZONTAL_ALIGNMENT_LEFT))

	var title: Label = Label.new()
	MenuStyle.style_heading(title, text, 64)
	title.add_theme_color_override("font_color", color)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(title)

	# Right end: pages on (E), shown except on the last panel.
	line.add_child(_make_hint_slot("E ►", index < PAGE_COUNT - 1, HORIZONTAL_ALIGNMENT_RIGHT))

	return line

## A fixed-width end slot holding a dim Q/E paging hint, aligned to its outer edge. The slot keeps
## its width even when the hint is hidden so the centred title stays centred.
func _make_hint_slot(hint_text: String, show_hint: bool, align: HorizontalAlignment) -> Control:
	var slot: Control = Control.new()
	slot.custom_minimum_size = Vector2(HINT_SLOT_WIDTH, 0)
	var hint: Label = Label.new()
	hint.text = hint_text
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	hint.horizontal_alignment = align
	hint.visible = show_hint
	slot.add_child(hint)
	return slot

## A monospace system font for the terminal look, falling back to the engine default where no
## monospace family is installed.
func _mono_font() -> Font:
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(["monospace", "Courier New", "DejaVu Sans Mono"])
	return font

## Dark, coloured-border panel behind a terminal's output log. The border and fill are passed in
## so the green Dev Console and the orange Log Viewer share one builder.
func _make_screen_style(border: Color, bg: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style

# ---------------------------------------------------------------------------
# Triptych paging (Q/E), mirroring the Campaign screen
# ---------------------------------------------------------------------------

## Stretches every panel to fill the clip viewport and parks the active panel at the origin. Run
## after layout (deferred) and on every resize so the panels track the window.
func _layout_pages() -> void:
	if _page_area == null:
		return
	for page: Control in _pages:
		page.size = _page_area.size
	if _active_page >= 0 and _active_page < _pages.size():
		_pages[_active_page].position = Vector2.ZERO

## Pages to the panel at `target`, clamped to the valid range (no wrap — the ends are dead stops).
## The incoming panel slides in from the side of travel while the outgoing one slides out the
## opposite way.
func _change_page(target: int) -> void:
	if _page_sliding:
		return
	if target < 0 or target >= _pages.size() or target == _active_page:
		return

	var dir: float = 1.0 if target > _active_page else -1.0
	var outgoing: Control = _pages[_active_page]
	var incoming: Control = _pages[target]
	_active_page = target
	_page_sliding = true

	incoming.size = _page_area.size
	incoming.position = Vector2(dir * PAGE_SLIDE_OFFSET, 0.0)
	incoming.modulate.a = 0.0
	incoming.visible = true

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(incoming, "position:x", 0.0, PAGE_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(incoming, "modulate:a", 1.0, PAGE_SLIDE_DURATION)
	tween.tween_property(outgoing, "position:x", -dir * PAGE_SLIDE_OFFSET, PAGE_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(outgoing, "modulate:a", 0.0, PAGE_SLIDE_DURATION)
	tween.chain().tween_callback(func() -> void:
		outgoing.visible = false
		outgoing.position = Vector2.ZERO
		outgoing.modulate.a = 1.0
		_page_sliding = false
	)

# ---------------------------------------------------------------------------
# Command handling
# ---------------------------------------------------------------------------

func _on_command_submitted(text: String) -> void:
	var line: String = text.strip_edges()
	_input.clear()
	if not line.is_empty():
		# Echo the command as the player typed it, behind the prompt.
		_echo("[color=#5CE65C]>[/color] %s" % line)
		_run_command(line)
	# Re-grab focus after the submit settles so the player can keep typing and stringing commands
	# without clicking back into the field. Deferred because grabbing focus synchronously inside
	# text_submitted is undone as the LineEdit finishes processing the Enter this same frame.
	_input.call_deferred("grab_focus")

## Runs one slash-prefixed command. `/clear` is this screen's own action (wipe the terminal); every
## other cheat is delegated to the shared DevCheats registry, filtered by this console's game_context,
## and its output lines are printed back. A bare (non-slash) word is rejected with a nudge so the
## slash convention is consistent with the in-match combat-log console.
func _run_command(raw: String) -> void:
	if not raw.begins_with("/"):
		_error("dev commands start with '/'. Try /help.")
		return
	var body: String = raw.substr(1).strip_edges()
	var command: String = body.split(" ", false)[0].to_lower() if not body.is_empty() else ""
	if command == "clear":
		_output.clear()
		return
	for entry: Dictionary in DevCheats.run(raw, game_context, _EXTRA_HELP):
		_print_line(entry)

## Host-only commands DevCheats doesn't own, advertised in its /help output (every game has /clear).
const _EXTRA_HELP: Array = ["  /clear                 clear the console"]

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------

func _print_welcome() -> void:
	_echo("[color=#5CE65C]FestQuest 2027 — Dev Console — %s[/color]" % DevCheats.GAME_NAMES.get(game_context, "?"))
	_echo("Type [color=#FFD24A]/help[/color] for the command list. Press [color=#FFD24A]E[/color] for the Log Viewer.")
	_echo("")

## Renders one DevCheats output line ({text, level}) in this terminal's colours.
func _print_line(entry: Dictionary) -> void:
	var text: String = entry.get("text", "")
	match entry.get("level", "info"):
		"ok":
			_success(text)
		"error":
			_error(text)
		"head":
			_echo("[color=#9AD8FF]%s[/color]" % text)
		_:
			_echo(text)

func _echo(bbcode: String) -> void:
	_output.append_text(bbcode + "\n")

func _success(message: String) -> void:
	_echo("[color=#5CE65C]OK[/color] %s" % message)

func _error(message: String) -> void:
	_echo("[color=#FF6B6B]ERR[/color] %s" % message)
