## CombatLogController — the shared in-match top bar + combat log used by ALL THREE mini-games
## (Icons & Minions card battles, IconsTD waves, Empire Icon skirmishes). It collapses to a thin top
## bar carrying the log toggle, a one-line preview, and the always-present Exit (X) button
## (top-right) that asks the host to quit; it expands into a floating overlay log that does not
## resize the game beneath it. The expanded log floats its category filter at the upper-right and
## pins a chat/command box to its bottom.
##
## Time stamps. Every line is prefixed with a timestamp captured when the event is appended (so
## scrolling back never rewrites it). The format depends on `time_mode`: TURN_PHASE shows the literal
## `[<turn>:<phase>]` (Icons & Minions, driven by set_turn_context); ELAPSED shows `[mm:ss]` of match
## time (IconsTD / Empire Icon, accumulated by this node).
##
## Chat + cheats. The bottom box is ALWAYS available: a message with no leading slash is posted to the
## log as chat; a message starting with "/" is a dev command. Cheats only run while Dev Tools is on,
## and are filtered by `game_context` through the shared DevCheats registry — `/help` / `/ilovemoney`
## everywhere, the rest only in Icons & Minions. `/clear` (this log) is handled here; anything DevCheats
## doesn't own is emitted via `command_submitted` for the host (e.g. Icons & Minions' `/sandbox`).
class_name CombatLogController
extends VBoxContainer

signal exit_requested

## Emitted for a slash command Dev Tools is on for but neither this log (/clear) nor DevCheats owns —
## i.e. a host-specific command. Carries the command text with the leading slash already stripped
## (e.g. "sandbox"). Hosts without custom commands can ignore it (or warn).
signal dev_command_executed(command: String)
signal command_submitted(command: String)

## How the per-line timestamp is rendered. TURN_PHASE → `[<turn>:<phase>]` (Icons & Minions);
## ELAPSED → `[mm:ss]` of accumulated match time (IconsTD / Empire Icon).
enum TimeMode { TURN_PHASE, ELAPSED }

## Set by the host before add_child(). TURN_PHASE is the Icons & Minions default.
var time_mode: int = TimeMode.TURN_PHASE

## Which mini-game this log runs under — forwarded to DevCheats so cheats filter per game.
var game_context: int = DevCheats.Game.ICONS_MINIONS

## The author label prepended to a chat line ("You: …"). Hosts may set a username.
var chat_author: String = "You"

## Help lines for host-specific commands (e.g. Icons & Minions' /sandbox), shown in /help after the
## shared cheats. This log always advertises its own /clear on top of these.
var extra_command_help: Array = []

var _is_expanded: bool = false
var _all_events: Array[Dictionary] = []  ## [{prefix, text, type}]
var _active_filter: String = "All"
## Opt-in card-game rows; other games retain the compact text log. Resolver receives an explicit
## public card key and returns {texture, name, focus?}. No card is inferred from ordinary prose.
var card_row_height: int = 0
var card_reference_resolver: Callable
const CARD_ROW_HEIGHT: int = 56
var _card_reference_re: RegEx
var _log_rows: VBoxContainer
var _log_scroll: ScrollContainer

## Accumulated match time (seconds) for ELAPSED time_mode; unused in TURN_PHASE.
var _elapsed: float = 0.0

## Syslog-style turn/phase context for TURN_PHASE mode. Captured at the moment each event is
## appended so scrolling back never rewrites an old line. Updated via set_turn_context().
var _cur_turn: int = 0
var _cur_phase: String = "-"

## Lazily-compiled matcher that strips BBCode tags (`[color=…]`, `[bgcolor=…]`, `[/color]`, …)
## from a rich line so the plain-Label preview bar never shows raw markup. The numeric
## `[<turn>:<phase>]` prefix is held separately and is never run through this.
var _bbcode_re: RegEx = null

var _toggle_btn: Button = null
var _preview_label: Label = null
var _filter_btn: OptionButton = null
## The compact speaker button left of the Exit X — opens the shared audio mixer without leaving the
## match. Shared with the ProfileBar's; see shared/ui/sound_button.gd.
var _sound_btn: SoundButton = null

## Set by the host BEFORE add_child() to put an animation-speed cycler beside the speaker. Opt-in
## rather than automatic because this bar is shared by all three mini-games and the setting it drives
## is per-game: only a game that actually declares a pacing key in MiniGameSettings.VIDEO has
## anything for the button to cycle. Icons & Minions declares `animation_speed`; TD and Empire Icon
## pace themselves by other means and leave this false.
var show_speed_button: bool = false
## Emitted for bar, Settings and profile preference changes; mods share one timing contract.
signal animation_speed_changed(level: int)
## Which per-game video key the speed button drives, when one is shown.
var speed_setting_game: StringName = &"tcg"
var speed_setting_key: StringName = &"animation_speed"
var speed_descending_cycle := true
var speed_glyphs: Dictionary = SpeedButton.GLYPHS
var speed_display_names: Array[String] = []
## The compact speed cycler left of the speaker; null unless show_speed_button was set.
var _speed_btn: SpeedButton = null
## Whether to show the "?" hover-info toggle (the battle enables it on touch devices only).
var show_info_button: bool = false
var _info_btn: Button = null
var _exit_btn: Button = null
## Optional match action supplied before add_child(). It stays at the exact horizontal center;
## the log/preview use the left half and presentation controls remain at the right edge.
var center_action: Control = null
## Optional persistent match action placed before the log controls. Alternate boards use this for
## a touch-sized END control while retaining the log summary in the bar's center.
var left_action: Control = null
var _center_action_host: Control = null
var _center_left: HBoxContainer = null
var _center_right: HBoxContainer = null

## Height every control on the top bar shares, and the side of the three SQUARE tiles at its right
## end (speed / sound / exit). Everything on the row is pinned to it so nothing is a different
## height from anything else.
##
## 34 is not arbitrary: it is the tallest NATURAL minimum on the row (the themed filter dropdown's),
## and custom_minimum_size is a floor rather than a cap — anything shorter would simply be ignored
## by that control and the row would go back to being ragged. The exit button needs its stylebox
## margins squashed to reach it (see _build_ui), since style_menu_button's 20/8 padding is sized for
## a full-screen menu button and made the X 50x39.
const TOP_BAR_CONTROL_HEIGHT: int = 34
## The bar's own height: the controls plus the panel's 4 px content margin on each side.
const TOP_BAR_HEIGHT: int = TOP_BAR_CONTROL_HEIGHT + 8

## Touch-aware control height: on a touchscreen every control in the bar grows to a tappable
## square (UITouch.MIN_TARGET_PX) and the bar grows with it; desktop keeps the authored 34.
static func control_height() -> int:
	return UITouch.button_height(TOP_BAR_CONTROL_HEIGHT)

## The bar's touch-aware total height (controls + the panel's 4 px margins).
static func bar_height() -> int:
	return control_height() + 8

## The shared log is mounted by several games. Its selector follows the host's explicit play theme
## rather than ThemedDropdown's empty-context fallback; Elements deliberately shares TCG play chrome.
func _theme_context() -> StringName:
	match game_context:
		DevCheats.Game.ICONS_TD:
			return &"td_play"
		DevCheats.Game.EMPIRE_ICON:
			return &"empire_play"
		DevCheats.Game.ICON_ARENA:
			return &"arena_play"
		DevCheats.Game.ICON_BRAWL:
			return &"brawl_play"
		DevCheats.Game.ICONIC_ELEMENTS:
			# Elements deliberately shares the TCG card-play palette; it has no independent theme
			# context in UIThemeMgr yet, so make that ownership explicit instead of using "".
			return &"tcg_play"
		_:
			return &"tcg_play"
var _log_panel: PanelContainer = null
var _log_text: RichTextLabel = null
## Chat / command box pinned to the bottom of the expanded log panel — always present. Plain text
## posts a chat line; a "/"-prefixed message runs a dev command (gated on Dev Tools).
var _command_input: LineEdit = null

const EVENT_COLORS: Dictionary = {
	"normal": "#CCCCCC",
	"combat": "#CCCCCC",
	"elements": "#44DDFF",
	"specials": "#DD88FF",
	"error": "#CC2222",
	"warning": "#CCCC22",
	"keywords": "#88FF88",
	"upkeep": "#55C9A6",
	"chat": "#9AD8FF",
}

const FILTER_OPTIONS: Array[String] = ["All", "Combat", "Elements", "Upkeep", "Specials", "Errors", "Keywords"]
const LOG_PANEL_HEIGHT_RATIO: float = 0.50  # 50% of viewport height

func _ready() -> void:
	_build_ui()
	MiniGameSettings.video_changed.connect(_animation_setting_changed)

func animation_delay() -> float:
	return MatchAnimation.step_delay(speed_setting_game, speed_setting_key)

func animation_duration(base_seconds: float) -> float:
	return MatchAnimation.duration(base_seconds, speed_setting_game, speed_setting_key)

func _animation_setting_changed(game: StringName, key: StringName) -> void:
	if game == speed_setting_game and (key == speed_setting_key or key == &""):
		animation_speed_changed.emit(MatchAnimation.speed_index(speed_setting_game, speed_setting_key))

## Reserve independent halves so unequal side controls cannot move the match action off center.
func _layout_center_action() -> void:
	if _center_action_host == null or not is_instance_valid(center_action):
		return
	var extent := _center_action_host.size
	var minimum := center_action.get_combined_minimum_size()
	var side_minimum := maxf(_center_left.get_combined_minimum_size().x, _center_right.get_combined_minimum_size().x)
	_center_action_host.custom_minimum_size = Vector2(minimum.x + side_minimum * 2 + 16, maxf(control_height(), minimum.y))
	center_action.size = Vector2(minimum.x, maxf(control_height(), minimum.y))
	center_action.position = (extent - center_action.size) * 0.5
	var left_width := maxf(0, center_action.position.x - 8)
	_center_left.position = Vector2.ZERO
	_center_left.size = Vector2(left_width, extent.y)
	var right_start := center_action.position.x + center_action.size.x + 8
	_center_right.position = Vector2(right_start, 0)
	_center_right.size = Vector2(maxf(0, extent.x - right_start), extent.y)

## In ELAPSED time_mode, accumulate the shared match clock for new log lines.
func _process(delta: float) -> void:
	if time_mode == TimeMode.ELAPSED:
		_elapsed += delta

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)

	# TopBar — always visible thin bar
	var top_bar_panel: PanelContainer = PanelContainer.new()
	top_bar_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar_panel.custom_minimum_size = Vector2(0, bar_height())
	var bar_style: StyleBoxFlat = StyleBoxFlat.new()
	bar_style.bg_color = Color(0, 0, 0, 0.7)
	bar_style.set_content_margin_all(4)
	top_bar_panel.add_theme_stylebox_override("panel", bar_style)
	add_child(top_bar_panel)

	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_theme_constant_override("separation", 8)
	var right_bar: HBoxContainer = top_bar
	if center_action == null:
		top_bar_panel.add_child(top_bar)
	else:
		_center_action_host = Control.new()
		_center_action_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_center_action_host.custom_minimum_size.y = control_height()
		top_bar_panel.add_child(_center_action_host)
		_center_left = top_bar
		_center_action_host.add_child(top_bar)
		_center_right = HBoxContainer.new()
		_center_right.alignment = BoxContainer.ALIGNMENT_END
		_center_right.add_theme_constant_override("separation", 8)
		_center_action_host.add_child(_center_right)
		_center_action_host.add_child(center_action)
		right_bar = _center_right
		_center_action_host.resized.connect(_layout_center_action)
		center_action.minimum_size_changed.connect(_layout_center_action)
	if left_action != null:
		left_action.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		left_action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top_bar.add_child(left_action)
		var left_spacer := Control.new()
		left_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_bar.add_child(left_spacer)

	_toggle_btn = Button.new()
	_toggle_btn.text = "▼ LOG"
	_toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_toggle_btn.custom_minimum_size = Vector2(76, control_height())
	_toggle_btn.pressed.connect(_toggle_log)
	top_bar.add_child(_toggle_btn)

	_preview_label = Label.new()
	_preview_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if left_action != null else Control.SIZE_EXPAND_FILL
	if left_action != null:
		_preview_label.custom_minimum_size.x = 0
	_preview_label.add_theme_font_size_override("font_size", 24)
	_preview_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_label.clip_text = true
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_bar.add_child(_preview_label)
	if left_action != null:
		var right_spacer := Control.new()
		right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_bar.add_child(right_spacer)

	_filter_btn = ThemedDropdown.new()
	_filter_btn.theme_context = _theme_context()
	_filter_btn.custom_minimum_size = Vector2(150, control_height())
	_filter_btn.tooltip_text = "Filter combat log"
	_filter_btn.visible = false
	for f: String in FILTER_OPTIONS:
		_filter_btn.add_item(f)
	_filter_btn.item_selected.connect(_on_filter_changed)

	# The speed cycler sits immediately left of the speaker: both are "how the match presents itself"
	# controls, and grouping them keeps the bar's right end a single cluster of presentation toggles
	# ahead of the Exit X.
	if show_speed_button:
		_speed_btn = SpeedButton.make_square(speed_setting_game, speed_setting_key, control_height())
		_speed_btn.descending_cycle = speed_descending_cycle
		_speed_btn.glyphs = speed_glyphs
		_speed_btn.display_names = speed_display_names
		_speed_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		_speed_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		right_bar.add_child(_speed_btn)

	# The "?" toggle — hover card-info previews on/off, persisted as Settings -> Video ->
	# Card Hover Info (read by CardPreviewController). Enabled on touch devices only: there a
	# tap is hover and click at once, so the preview panel can cover the squares the player is
	# about to play, and this is the on-board escape hatch.
	if show_info_button:
		_info_btn = Button.new()
		_info_btn.text = "?"
		_info_btn.toggle_mode = true
		_info_btn.button_pressed = bool(MiniGameSettings.video_value(&"tcg", &"hover_info"))
		_info_btn.add_theme_font_size_override("font_size", UITouch.font_px(20))
		_info_btn.custom_minimum_size = Vector2(control_height(), control_height())
		_info_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		_info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_info_btn.tooltip_text = "Card hover info on/off"
		_info_btn.toggled.connect(func(on: bool) -> void: MiniGameSettings.set_video(&"tcg", &"hover_info", on))
		right_bar.add_child(_info_btn)

	# The audio button sits immediately left of the Exit X, so the mixer is reachable mid-match
	# without going out to a menu. Same component (and same popup) as the ProfileBar's, in its
	# compact form. Its popup parents to the tree root, not to this bar — the bar is a thin strip and
	# a full-rect modal inside it would be squeezed to 34 px tall.
	_sound_btn = SoundButton.make_square(control_height())
	_sound_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_sound_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_bar.add_child(_sound_btn)

	_exit_btn = Button.new()
	_exit_btn.text = "X"
	MenuStyle.style_menu_button(_exit_btn, 16, control_height(), control_height())
	MenuStyle.style_exit_button(_exit_btn)
	# style_menu_button sets its own minimum from the width/height it was given AND re-centres the
	# button; pin the exact square back on and keep it at the bar's right end.
	_exit_btn.custom_minimum_size = Vector2(control_height(), control_height())
	_exit_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_exit_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# style_menu_button's padding (20 px sides, 8 px top/bottom) is sized for a full-screen menu
	# button and made this one 50x39 — wider than it is tall, and taller than everything beside it.
	# Squash all four states down so the square minimum above is what actually decides the size.
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var box: StyleBoxFlat = (_exit_btn.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		box.set_content_margin_all(2)
		_exit_btn.add_theme_stylebox_override(state, box)
	# A bolder X. The engine's regular font has no bold face here, so the glyph is thickened with a
	# white outline in its own colour — the same trick AuraSlotDisplay uses on its effect names.
	_exit_btn.add_theme_constant_override("outline_size", 4)
	for state: String in ["font_outline_color", "font_hover_outline_color", "font_pressed_outline_color"]:
		_exit_btn.add_theme_color_override(state, Color.WHITE)
	_exit_btn.pressed.connect(func() -> void: exit_requested.emit())
	right_bar.add_child(_exit_btn)
	if center_action != null:
		_layout_center_action.call_deferred()
	resized.connect(_fit_ui36_chrome)
	_fit_ui36_chrome.call_deferred()

	# LogPanel — overlay, attached to parent CardBattleController via attach_overlay().
	# NOT added to self (VBoxContainer) — attaching here would push the board.
	_log_panel = PanelContainer.new()
	_log_panel.visible = false
	var log_style: StyleBoxFlat = StyleBoxFlat.new()
	log_style.bg_color = Color(0.133, 0.133, 0.133, 0.5)  # #222222 at 50%
	log_style.corner_radius_bottom_left = 6
	log_style.corner_radius_bottom_right = 6
	log_style.content_margin_top = 6
	log_style.content_margin_bottom = 6
	log_style.content_margin_left = 10
	log_style.content_margin_right = 10
	_log_panel.add_theme_stylebox_override("panel", log_style)

	# The panel stacks the scrolling log above a dev-console command input pinned to its bottom.
	var log_vbox: VBoxContainer = VBoxContainer.new()
	log_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_vbox.add_theme_constant_override("separation", 4)
	_log_panel.add_child(log_vbox)

	var log_scroll: ScrollContainer = ScrollContainer.new()
	_log_scroll = log_scroll
	log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_vbox.add_child(log_scroll)

	_log_text = RichTextLabel.new()
	_log_text.bbcode_enabled = true
	_log_text.scroll_following = true
	_log_text.selection_enabled = true
	_log_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.add_theme_font_size_override("normal_font_size", 24)
	log_scroll.add_child(_log_text)
	if card_row_height > 0:
		_log_text.hide()
		_log_rows = VBoxContainer.new()
		_log_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_log_rows.add_theme_constant_override("separation", 0)
		log_scroll.add_child(_log_rows)
		log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	# Chat / command box — pinned to the bottom of the combat log and ALWAYS present. Plain text is
	# posted to the log as chat; a "/"-prefixed message is a dev command (only runs while Dev Tools is
	# on). The hosting controller acts on `command_submitted` for any command this log/DevCheats don't
	# own. Because it's a focused LineEdit, the host's hotkeys skip while it holds focus.
	_command_input = LineEdit.new()
	_command_input.placeholder_text = "Chat… or /help for dev commands"
	_command_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_input.add_theme_font_size_override("font_size", UITouch.font_px(20))
	_command_input.clear_button_enabled = true
	_command_input.text_submitted.connect(_on_command_input_submitted)
	log_vbox.add_child(_command_input)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Call this once after the CombatLogController is added to the scene tree.
## Attaches the expandable log panel to [parent] as an absolute-positioned overlay,
## positioned below the top bar at [top_offset] pixels from the viewport top.
func attach_overlay(parent: Control, top_offset: float) -> void:
	parent.add_child(_log_panel)
	_log_panel.anchor_left = 0.0
	_log_panel.anchor_right = 1.0
	_log_panel.anchor_top = 0.0
	_log_panel.anchor_bottom = 0.0
	_log_panel.offset_left = 0.0
	_log_panel.offset_right = 0.0
	_log_panel.offset_top = top_offset
	var log_height: float = parent.get_viewport_rect().size.y * LOG_PANEL_HEIGHT_RATIO
	_log_panel.offset_bottom = top_offset + log_height
	# The filter belongs to the dropdown console rather than the permanent match bar. Parenting it
	# beside the panel keeps it floating above the scroll content instead of consuming a text row.
	parent.add_child(_filter_btn)
	_filter_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_filter_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_filter_btn.offset_left = -160.0
	_filter_btn.offset_right = -10.0
	_filter_btn.offset_top = top_offset + 8.0
	_filter_btn.offset_bottom = top_offset + 8.0 + control_height()
	_filter_btn.z_index = _log_panel.z_index + 1


func _exit_tree() -> void:
	# attach_overlay() reparents these controls beside the log, so normal recursive destruction no
	# longer owns them. Retire both explicitly or a closed match leaves its selector/popup canvas in
	# the next screen's viewport.
	for external: Control in [_filter_btn, _log_panel]:
		if external != null and is_instance_valid(external) and external.get_parent() != self:
			external.queue_free()

## When valid, every appended line is also forwarded as sink.call(prefix, text, event_type, action)
## — the match-replay recorder sets this to capture the rendered log verbatim (BBCode included), so
## a replayed match can show the exact lines the live match showed. Never fires for lines injected
## by playback itself (add_event_prerendered), so a replay cannot re-record its own output.
var event_sink: Callable = Callable()

## Appends one line to the log. [text] may carry BBCode (faction-coloured creature names,
## element chips); it is rendered as-is in the expanded rich log and stripped for the preview
## bar. [action] is the fine-grained syslog action tag (e.g. "spawn", "attack", "burn") shown
## as `[action]` after the turn/phase prefix; pass "" to omit it.
func add_event(text: String, event_type: String = "normal", action: String = "", card_references: Array = []) -> void:
	var prefix: String = _format_prefix(action)
	var parsed := _extract_card_references(text)
	text = parsed.text
	var references: Array = parsed.references if card_references.is_empty() else card_references
	var event := {prefix = prefix, text = text, type = event_type, cards = _resolve_card_references(text, references) if event_type != "chat" else []}
	_all_events.append(event)
	_preview_label.text = "%s %s" % [prefix, _strip_bbcode(text)]
	if _is_expanded and _passes_filter(event_type):
		_append_event_line(prefix, text, event_type, event.cards)
	if event_sink.is_valid():
		event_sink.call(prefix, text, event_type, action)

## Appends a line whose syslog prefix was captured when it was first logged (replay playback):
## renders exactly as recorded rather than restamping with this log's current turn context.
## Deliberately does NOT feed event_sink — see its doc above.
func add_event_prerendered(prefix: String, text: String, event_type: String = "normal") -> void:
	_all_events.append({prefix = prefix, text = text, type = event_type})
	_preview_label.text = "%s %s" % [prefix, _strip_bbcode(text)]
	if _is_expanded and _passes_filter(event_type):
		_append_event_line(prefix, text, event_type)

func clear() -> void:
	_all_events.clear()
	_preview_label.text = ""
	if _log_text != null:
		_log_text.clear()
	_clear_card_rows()

## Sets the syslog line context used to prefix subsequent events. [turn] is the literal
## game-turn number (zero-padded to two digits); [phase] is the single-letter phase code
## (D/P/C/E). Called by the hosting battle controller on every turn / phase transition.
func set_turn_context(turn: int, phase: String) -> void:
	_cur_turn = turn
	_cur_phase = phase

func toggle_expanded() -> void:
	_toggle_log()

func set_filter(filter: String) -> void:
	var idx: int = FILTER_OPTIONS.find(filter)
	if idx >= 0:
		_filter_btn.selected = idx
		_active_filter = filter
	if _is_expanded:
		_rebuild_visible_log()

# ---------------------------------------------------------------------------
# Chat / command box
# ---------------------------------------------------------------------------

## Handles a submitted line, then clears the field and keeps focus so the player can keep typing.
## No leading slash → a chat message posted straight to the log (always allowed). Leading slash →
## a dev command (see _run_slash_command). Empty / whitespace-only input is ignored.
func _on_command_input_submitted(text: String) -> void:
	var entry: String = text.strip_edges()
	_command_input.clear()
	if entry.is_empty():
		return
	if entry.begins_with("/"):
		_run_slash_command(entry)
	else:
		add_event("%s: %s" % [chat_author, entry], "chat", "chat")
	_command_input.grab_focus()

## Runs a "/"-prefixed command. Cheats only work while Dev Tools is on (chatting never needs it).
## `/clear` wipes this log; any cheat DevCheats owns (filtered by game_context) runs there and its
## output is printed; anything else is emitted via command_submitted for the host to interpret.
func _run_slash_command(slash_text: String) -> void:
	if not DevTools.is_button_visible():
		add_event("Dev commands need Dev Tools (Mods → Dev Tools). Type without '/' to chat.", "warning", "dev")
		return
	var body: String = slash_text.substr(1).strip_edges()
	if body.is_empty():
		return
	var base: String = body.split(" ", false)[0].to_lower()
	if base == "clear":
		clear()
		return
	if DevCheats.is_available(base, game_context):
		var extra: Array = ["  /clear                 clear the combat log"] + extra_command_help
		if base != "help": dev_command_executed.emit(body)
		for entry: Dictionary in DevCheats.run(body, game_context, extra):
			add_event(str(entry.get("text", "")), _level_to_type(str(entry.get("level", "info"))), "dev")
		return
	# Not a shared cheat (and not /clear) — let the host handle it (e.g. Icons & Minions' /sandbox).
	command_submitted.emit(body)

## Maps a DevCheats output level to a combat-log event type / colour.
func _level_to_type(level: String) -> String:
	match level:
		"ok":
			return "keywords"
		"error":
			return "error"
		_:
			return "normal"

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _toggle_log() -> void:
	_is_expanded = not _is_expanded
	if _is_expanded:
		var target_height: float = get_viewport_rect().size.y * LOG_PANEL_HEIGHT_RATIO
		_log_panel.custom_minimum_size.y = target_height
		_log_panel.visible = true
		_filter_btn.visible = true
		_log_panel.modulate.a = 0.0
		var tween: Tween = create_tween()
		tween.tween_property(_log_panel, "modulate:a", 1.0, 0.15)
		_toggle_btn.text = "▲ LOG"
		_rebuild_visible_log()
	else:
		var tween: Tween = create_tween()
		tween.tween_property(_log_panel, "modulate:a", 0.0, 0.15)
		tween.tween_callback(func() -> void:
			_log_panel.visible = false
			_filter_btn.visible = false
			_log_panel.custom_minimum_size.y = 0
		)
		_toggle_btn.text = "▼ LOG"

func _passes_filter(event_type: String) -> bool:
	match _active_filter:
		"All":
			return true
		"Combat":
			return event_type not in ["elements", "specials", "keywords", "upkeep"]
		"Elements":
			return event_type == "elements"
		"Upkeep":
			return event_type == "upkeep"
		"Specials":
			return event_type == "specials"
		"Errors":
			return event_type in ["error", "warning"]
		"Keywords":
			return event_type == "keywords"
	return true

## Renders one stored event into the rich log: a dimmed syslog prefix followed by the message
## in its category colour. Embedded BBCode in [text] (faction names, element chips) overrides
## the outer category colour for its own span.
func _append_event_line(prefix: String, text: String, event_type: String, cards: Array = []) -> void:
	var color: String = EVENT_COLORS.get(event_type, "#CCCCCC")
	_log_text.append_text("[color=#888888]%s[/color] [color=%s]%s[/color]\n" % [prefix, color, text])
	if _log_rows == null:
		return
	var row := RichTextLabel.new()
	row.bbcode_enabled = true
	row.fit_content = true
	row.scroll_active = false
	row.selection_enabled = true
	row.custom_minimum_size.y = card_row_height
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_font_size_override("normal_font_size", 24)
	row.add_theme_color_override("default_color", Color(color))
	row.tooltip_text = "%s %s" % [prefix, _strip_bbcode(text)]
	row.accessibility_name = row.tooltip_text
	row.set_meta("card_references", cards)
	_log_rows.add_child(row)
	row.append_text("[color=#888888]%s[/color] " % prefix)
	var cursor := 0
	for card: Dictionary in cards:
		row.append_text(text.substr(cursor, int(card.start) - cursor))
		var extent := maxi(16, card_row_height - 8)
		row.add_image(card.texture, extent, extent, Color.WHITE, INLINE_ALIGNMENT_CENTER, Rect2(), card.key, false, card.name, RichTextLabel.IMAGE_UNIT_PIXEL, RichTextLabel.IMAGE_UNIT_PIXEL, card.name)
		cursor = int(card.start) + int(card.length)
	row.append_text(text.substr(cursor))
	_follow_rows.call_deferred()

func _follow_rows() -> void:
	if is_instance_valid(_log_scroll):
		_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)

func _clear_card_rows() -> void:
	if _log_rows == null:
		return
	for row: Node in _log_rows.get_children():
		_log_rows.remove_child(row)
		row.queue_free()

func _rebuild_visible_log() -> void:
	if _log_text == null:
		return
	_log_text.clear()
	_clear_card_rows()
	for event: Dictionary in _all_events:
		var etype: String = event.get("type", "normal")
		if _passes_filter(etype):
			_append_event_line(event.get("prefix", ""), event.get("text", ""), etype, event.get("cards", []))

## Markers exist only between the formatter and add_event. Saved text and the replay sink keep
## the original readable BBCode name, while the live row stores its explicit reference separately.
static func fmt_card_reference(key: String, label: String) -> String:
	return "[card_ref=%s]%s[/card_ref]" % [key.uri_encode(), label]

func _extract_card_references(text: String) -> Dictionary:
	if _card_reference_re == null:
		_card_reference_re = RegEx.new()
		_card_reference_re.compile("\\[card_ref=([^\\]]+)\\]([\\s\\S]*?)\\[/card_ref\\]")
	var clean := ""
	var references: Array = []
	var cursor := 0
	for found: RegExMatch in _card_reference_re.search_all(text):
		clean += text.substr(cursor, found.get_start() - cursor)
		var label := found.get_string(2)
		references.append({"start": clean.length(), "length": label.length(), "key": found.get_string(1).uri_decode()})
		clean += label
		cursor = found.get_end()
	clean += text.substr(cursor)
	return {"text": clean, "references": references}

func _resolve_card_references(text: String, references: Array) -> Array:
	var result: Array = []
	if card_row_height <= 0 or not card_reference_resolver.is_valid():
		return result
	var cursor := 0
	for reference: Variant in references:
		if not reference is Dictionary or not reference.get("start") is int or not reference.get("length") is int or not reference.get("key") is String:
			continue
		var start: int = reference.start
		var length: int = reference.length
		if start < cursor or length < 1 or start + length > text.length():
			continue
		var resolved: Variant = card_reference_resolver.call(reference.key)
		if not resolved is Dictionary or not resolved.get("texture") is Texture2D:
			continue
		var name := str(resolved.get("name", _strip_bbcode(text.substr(start, length))))
		# The card identity must name exactly the selected span; invalid metadata stays readable.
		if name != _strip_bbcode(text.substr(start, length)):
			continue
		result.append({"start": start, "length": length, "key": reference.key, "name": name,
			"texture": ArtFocus.make_atlas(resolved.texture, resolved.get("focus") as ArtFocus)})
		cursor = start + length
	return result

# ---------------------------------------------------------------------------
# Syslog prefix + BBCode helpers
# ---------------------------------------------------------------------------

## Builds the timestamp (optionally ` [action]`) prefix for the current context. TURN_PHASE →
## `[<turn>:<phase>]` (Icons & Minions); ELAPSED → `[mm:ss]` of match time (IconsTD / Empire Icon).
func _format_prefix(action: String) -> String:
	var prefix: String
	if time_mode == TimeMode.ELAPSED:
		var secs: int = int(_elapsed)
		prefix = "[%02d:%02d]" % [secs / 60, secs % 60]
	else:
		prefix = "[%02d:%s]" % [_cur_turn, _cur_phase]
	if not action.is_empty():
		prefix += " [%s]" % action
	return prefix

## Removes BBCode tags so the plain-Label preview bar shows readable text, not raw markup.
func _strip_bbcode(text: String) -> String:
	if text.find("[") == -1:
		return text
	if _bbcode_re == null:
		_bbcode_re = RegEx.new()
		# Matches an opening/closing BBCode tag whose name starts with a letter, so the numeric
		# `[02:P]` prefix (handled separately) could never be caught by it.
		_bbcode_re.compile("\\[/?[a-zA-Z][^\\]]*\\]")
	return _bbcode_re.sub(text, "", true)

# ---------------------------------------------------------------------------
# Static rich-text formatters (reusable by any log caller)
# ---------------------------------------------------------------------------

## Wraps a card/creature name in its faction's vibrant fill colour, lifted so dark factions
## (Redfang Armada, MercNet, …) stay legible on the dark log background.
static func fmt_creature(name: String, faction: int) -> String:
	var col: Color = Constants.GUILD_FILL_COLORS.get(faction, Color(0.8, 0.8, 0.8))
	if col.get_luminance() < 0.25:
		col = col.lightened(0.5)
	return "[color=#%s]%s[/color]" % [col.to_html(false), name]

## Renders an element type as a syslog chip: the element's colour as a background with a
## contrasting (black on light, white on dark) foreground label.
static func fmt_element(element: int) -> String:
	var bg: Color = Constants.ELEMENT_COLORS.get(element, Color(0.5, 0.5, 0.5))
	var fg: Color = Color.BLACK if bg.get_luminance() > 0.5 else Color.WHITE
	return "[bgcolor=#%s][color=#%s] %s [/color][/bgcolor]" % [
		bg.to_html(false), fg.to_html(false), _element_label(element)]

## Capitalised display label for an ElementType enum value ("Fire", "Physical", …).
static func _element_label(element: int) -> String:
	var keys: Array = Constants.ElementType.keys()
	if element >= 0 and element < keys.size():
		return String(keys[element]).capitalize()
	return "?"

func _on_filter_changed(index: int) -> void:
	if index >= 0 and index < FILTER_OPTIONS.size():
		_active_filter = FILTER_OPTIONS[index]
	if _is_expanded:
		_rebuild_visible_log()


## Hosts suspend world input while the expanded log owns the interaction.
func is_expanded() -> bool:
	return _is_expanded

## Keep the escape/sound/speed cluster reachable; history is still available in the log panel.
func _fit_ui36_chrome() -> void:
	if not is_inside_tree(): return
	if game_context not in [DevCheats.Game.ICONS_MINIONS,DevCheats.Game.ICONIC_ELEMENTS,DevCheats.Game.ICONS_TD]: return
	if _preview_label == null: return
	var compact := minf(size.x,get_viewport_rect().size.x) < 1000
	_preview_label.visible = not compact
	_toggle_btn.text = "▼" if compact else "▼ LOG"
	_toggle_btn.tooltip_text = "Open or close combat log"
	_toggle_btn.custom_minimum_size.x = 40 if compact else 76
