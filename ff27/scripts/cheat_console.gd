## CheatConsole — the overworld's Quake-style drop-down cheat console.
##
## Dropped and raised with the ` (backtick / grave) key: a dark terminal panel slides down from the top of
## the screen, a scrolling output log above a command line. It reuses the DevConsole terminal look (mono
## font, green screen) and delegates every command to OverworldCheats.run(), which acts on the overworld
## autoloads + CheatState flags. `clear` wipes the log; the rest are cheats.
##
## While open it frees the mouse and gates player input (PlayerController.set_input_enabled(false)) so
## typing never drives the character, restoring captured-mouse play on close. Built entirely in code (no
## .tscn) and hosted on its own high CanvasLayer so it draws over the HUD. Instanced by OverworldHUD.
class_name CheatConsole
extends CanvasLayer

## Fraction of the screen height the console panel covers when down.
const DROP_FRACTION: float = 0.42
const SLIDE_TIME: float = 0.16
const DEV_GREEN: Color = Color("#5CE65C")
const PROMPT_AMBER: Color = Color("#FFD24A")

var _panel: PanelContainer = null
var _output: RichTextLabel = null
var _cmd_line: LineEdit = null
var _open: bool = false
var _sliding: bool = false
var _height: float = 0.0
var _prev_mouse_mode: int = Input.MOUSE_MODE_CAPTURED


func _ready() -> void:
	layer = 80                                   # above the HUD / crosshair
	process_mode = Node.PROCESS_MODE_ALWAYS      # usable even if some overlay pauses the world
	_build_ui()
	_layout()
	_print_welcome()
	get_viewport().size_changed.connect(_layout)


## Toggles on the ` key regardless of focus (caught before the LineEdit so the backtick is never typed).
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_QUOTELEFT:
		_toggle()
		get_viewport().set_input_as_handled()


# ── UI construction ──────────────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _screen_style())
	add_child(_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	_output = RichTextLabel.new()
	_output.bbcode_enabled = true
	_output.scroll_active = true
	_output.scroll_following = true
	_output.selection_enabled = true
	_output.focus_mode = Control.FOCUS_NONE
	_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_output.add_theme_font_override("normal_font", _mono_font())
	_output.add_theme_font_size_override("normal_font_size", 20)
	column.add_child(_output)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)

	var prompt: Label = Label.new()
	prompt.text = ">"
	prompt.add_theme_font_override("font", _mono_font())
	prompt.add_theme_font_size_override("font_size", 22)
	prompt.add_theme_color_override("font_color", DEV_GREEN)
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(prompt)

	_cmd_line = LineEdit.new()
	_cmd_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cmd_line.placeholder_text = "type a cheat and press Enter (try: help)"
	_cmd_line.caret_blink = true
	_cmd_line.add_theme_font_override("font", _mono_font())
	_cmd_line.add_theme_font_size_override("font_size", 20)
	_cmd_line.text_submitted.connect(_on_submit)
	row.add_child(_cmd_line)


## Sizes the panel to the top DROP_FRACTION of the screen and parks it (off-screen when closed, flush at
## the top when open). Re-run on every resize.
func _layout() -> void:
	if _panel == null:
		return
	var screen: Vector2 = get_viewport().get_visible_rect().size
	_height = floorf(screen.y * DROP_FRACTION)
	_panel.size = Vector2(screen.x, _height)
	_panel.position = Vector2(0.0, 0.0 if _open else -_height)


# ── Open / close ─────────────────────────────────────────────────────────────────────────────────────

func _toggle() -> void:
	if _sliding:
		return
	if _open:
		_close()
	else:
		_open_console()


func _open_console() -> void:
	var player: Node = _player()
	# Don't open over a deeper menu that already owns input (e.g. CyberGIRL / a station menu).
	if player != null and player.has_method("is_input_enabled") and not player.is_input_enabled():
		return
	_open = true
	if player != null and player.has_method("set_input_enabled"):
		player.set_input_enabled(false)
	_prev_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_slide_to(0.0)
	_cmd_line.call_deferred("grab_focus")


func _close() -> void:
	_open = false
	_cmd_line.release_focus()
	_slide_to(-_height)
	var player: Node = _player()
	if player != null and player.has_method("set_input_enabled"):
		player.set_input_enabled(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Slides the panel to `target_y`, guarding re-entrancy until the tween settles.
func _slide_to(target_y: float) -> void:
	_sliding = true
	var tween: Tween = create_tween()
	tween.tween_property(_panel, "position:y", target_y, SLIDE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _sliding = false)


# ── Commands ─────────────────────────────────────────────────────────────────────────────────────────

func _on_submit(text: String) -> void:
	var line: String = text.strip_edges()
	_cmd_line.clear()
	if not line.is_empty():
		_echo("[color=#5CE65C]>[/color] %s" % line)
		if line.to_lower() == "clear":
			_output.clear()
		else:
			for entry: Dictionary in OverworldCheats.run(line, _player()):
				_print_line(entry)
	# Keep focus so commands can be chained without re-clicking (deferred — a synchronous grab inside
	# text_submitted is undone as the LineEdit finishes handling the Enter this frame).
	_cmd_line.call_deferred("grab_focus")


func _print_welcome() -> void:
	_echo("[color=#5CE65C]FestQuest 2027 — Overworld Cheat Console[/color]")
	_echo("Type [color=#FFD24A]help[/color] for the command list. Press [color=#FFD24A]`[/color] to close.")
	_echo("")


func _print_line(entry: Dictionary) -> void:
	var text: String = entry.get("text", "")
	match entry.get("level", "info"):
		"ok":
			_echo("[color=#5CE65C]OK[/color] %s" % text)
		"error":
			_echo("[color=#FF6B6B]ERR[/color] %s" % text)
		"head":
			_echo("[color=#9AD8FF]%s[/color]" % text)
		_:
			_echo(text)


func _echo(bbcode: String) -> void:
	_output.append_text(bbcode + "\n")


# ── Helpers ──────────────────────────────────────────────────────────────────────────────────────────

func _player() -> Node:
	return MapContext.instance.player if MapContext.instance else null


func _mono_font() -> Font:
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(["monospace", "Courier New", "DejaVu Sans Mono"])
	return font


## Dark green-bordered terminal panel (matches the mini-game Dev Console screen).
func _screen_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.05, 0.03, 0.96)
	style.border_color = Color(0.2, 0.5, 0.2, 1.0)
	style.set_border_width_all(2)
	style.border_width_top = 0
	return style
