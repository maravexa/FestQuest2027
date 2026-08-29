## MultiplayerLobbyController — the pre-match lobby for a LAN game. Shows the server name, the
## live roster (each peer's name, role, and ready state), and the role-appropriate controls:
##
##   - HOST: a "START MATCH" button, enabled once the single PLAYER seat is filled.
##   - PLAYER / SPECTATOR: a "READY" toggle.
##
## All roster data flows from the shared MultiplayerSession (`lobby_changed`). When the host
## starts, the session fires `match_starting` on every peer; this controller forwards it as
## `match_started`, and the TCG main controller transitions everyone into the battle scene.
##
## Back-navigation emits `back_requested`; the main controller disconnects and returns to the
## browser.
class_name MultiplayerLobbyController
extends PanelContainer

## Leave the lobby (disconnect) and return to the browser.
signal back_requested

## The match is starting; carries the host-built match config.
signal match_started(config: Dictionary)

## Shared connection spine, assigned by the parent before `add_child`.
var session: MultiplayerSession = null

var _title: Label = null
var _role_label: Label = null
var _roster_box: VBoxContainer = null
var _status: Label = null
var _ready_btn: Button = null
var _start_btn: Button = null
var _tournament_btn: Button = null

## Esc-to-back confirmation, driven from _unhandled_input.

var _is_ready: bool = false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()

	if session != null:
		session.lobby_changed.connect(_on_lobby_changed)
		session.player_slot_changed.connect(_on_player_slot_changed)
		session.match_starting.connect(_on_match_starting)
		session.server_disconnected.connect(_on_server_disconnected)
		session.connection_failed.connect(_on_connection_failed)
		_apply_role()
		_on_lobby_changed(session.lobby_roster)
		_on_player_slot_changed(session.has_player_slot_filled())

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

## Same 20/80 split as the browser: actions down the left, the roster filling the right.
## Left action column / right content split, and the height of one action button — the browser's
## proportions, so the two multiplayer screens read as one.
const ACTION_COLUMN_RATIO: float = 0.2
const CONTENT_COLUMN_RATIO: float = 0.8
const ACTION_BUTTON_HEIGHT: int = 72
## Top margin that clears the ProfileBar (BAR_BOTTOM = 134).
const TOP_BAR_CLEARANCE: int = 150

## One action button, sized for the left column: full column width, finger-height, larger type.
func _make_action_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 24, 0, ACTION_BUTTON_HEIGHT)
	# style_menu_button centres its buttons; in a column they should fill it instead.
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_text = true
	return btn

func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 64)
	# Clears the ProfileBar this screen now carries (ProfileBar.BAR_BOTTOM = 134).
	margin.add_theme_constant_override("margin_top", TOP_BAR_CLEARANCE)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	_title = Label.new()
	MenuStyle.style_heading(_title, "LOBBY", 52)
	column.add_child(_title)

	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)

	# --- Left 20%: role, then the actions. LEAVE is the top bar's red ✕. ---
	var actions: VBoxContainer = VBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.size_flags_stretch_ratio = ACTION_COLUMN_RATIO
	actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(actions)
	# The action column folds to a slim slice (see CollapsiblePanel), giving the list the width.
	CollapsiblePanel.wrap(actions, true)

	# Not a subtitle: it carries live information ("You are the HOST") that appears nowhere else,
	# so it moves into the action column rather than being dropped like the browser's was.
	_role_label = Label.new()
	_role_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_role_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_role_label.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	_role_label.add_theme_font_size_override("font_size", UITouch.font_px(22))
	actions.add_child(_role_label)

	_ready_btn = _make_action_button("READY")
	_ready_btn.pressed.connect(_on_ready_pressed)
	actions.add_child(_ready_btn)

	_start_btn = _make_action_button("START MATCH")
	_start_btn.pressed.connect(_on_start_pressed)
	actions.add_child(_start_btn)

	# Host-only: run the whole lobby as a LAN tournament instead of a single 1v1 match. Enabled as
	# soon as at least one contestant is connected (the field is padded to 16 with Exotic bots).
	_tournament_btn = _make_action_button("START TOURNAMENT")
	_tournament_btn.pressed.connect(_on_tournament_pressed)
	actions.add_child(_tournament_btn)

	# --- Right 80%: the roster and its status line. ---
	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_stretch_ratio = CONTENT_COLUMN_RATIO
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(content)

	var players_header: Label = Label.new()
	players_header.text = "PLAYERS"
	players_header.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	players_header.add_theme_font_size_override("font_size", UITouch.font_px(18))
	content.add_child(players_header)

	var roster_panel: PanelContainer = PanelContainer.new()
	roster_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var roster_bg: StyleBoxFlat = StyleBoxFlat.new()
	roster_bg.bg_color = Color(0.08, 0.08, 0.11, 0.95)
	roster_bg.border_color = Color(0.3, 0.3, 0.4, 0.8)
	roster_bg.set_border_width_all(1)
	roster_bg.set_corner_radius_all(6)
	roster_bg.content_margin_left = 16
	roster_bg.content_margin_right = 16
	roster_bg.content_margin_top = 12
	roster_bg.content_margin_bottom = 12
	roster_panel.add_theme_stylebox_override("panel", roster_bg)
	content.add_child(roster_panel)

	# A tournament lobby seats up to MultiplayerSession.MAX_PEERS, which never fit in the fixed
	# panel this used to be — the overflowing rows simply had nowhere to go.
	var roster_scroll: ScrollContainer = ScrollContainer.new()
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	roster_panel.add_child(roster_scroll)

	_roster_box = VBoxContainer.new()
	_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_box.add_theme_constant_override("separation", 8)
	roster_scroll.add_child(_roster_box)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color(0.8, 0.78, 0.5))
	_status.add_theme_font_size_override("font_size", UITouch.font_px(18))
	content.add_child(_status)

	# The same top bar every other menu carries — this screen never had one. Its red ✕ is the
	# LEAVE button that used to sit in the action row.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.exit_action = _on_back_pressed
	add_child(profile_bar)

	# Seed keyboard/controller focus so the lobby is navigable without a mouse.
	_ready_btn.grab_focus.call_deferred()

	# This back disconnects the LAN session, so an accidental press is especially costly.


## Esc / pad-B leaves the lobby immediately. Driven from this root node so
## any overlay opened above gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before leaving: backing out frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_on_back_pressed()

# ---------------------------------------------------------------------------
# Role-driven layout
# ---------------------------------------------------------------------------

func _apply_role() -> void:
	var is_host: bool = session.role == MultiplayerSession.Role.HOST
	if is_host:
		_title.text = session.server_name if session.server_name != "" else "LOBBY"
	_role_label.text = "You are the %s" % MultiplayerSession.role_label(session.role)
	# Host drives the start; everyone else readies up.
	_start_btn.visible = is_host
	_tournament_btn.visible = is_host
	# A tournament can start with any contestant present; gate it on the roster having >1 peer.
	_tournament_btn.disabled = session.lobby_roster.size() < 2
	_ready_btn.visible = not is_host
	if is_host:
		_status.text = "Waiting for an opponent to join…"
	else:
		_status.text = "Connected. Ready up when you are set."

# ---------------------------------------------------------------------------
# Roster
# ---------------------------------------------------------------------------

func _on_lobby_changed(roster: Array) -> void:
	for child: Node in _roster_box.get_children():
		child.queue_free()
	for entry: Dictionary in roster:
		_roster_box.add_child(_make_roster_row(entry))
	# Keep the host's "Start Tournament" gate in sync as contestants join/leave.
	if _tournament_btn != null and session != null and session.role == MultiplayerSession.Role.HOST:
		_tournament_btn.disabled = roster.size() < 2

func _make_roster_row(entry: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label: Label = Label.new()
	var suffix: String = "  (you)" if bool(entry.get("is_local", false)) else ""
	name_label.text = String(entry.get("name", "Player")) + suffix
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(22))
	name_label.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(name_label)

	var role_int: int = int(entry.get("role", MultiplayerSession.Role.SPECTATOR))
	var role_label: Label = Label.new()
	role_label.text = MultiplayerSession.role_label(role_int)
	role_label.custom_minimum_size = Vector2(140, 0)
	role_label.add_theme_font_size_override("font_size", UITouch.font_px(20))
	role_label.add_theme_color_override("font_color", _role_color(role_int))
	row.add_child(role_label)

	var ready_label: Label = Label.new()
	# The host has no ready state; spectators don't gate the start either.
	if role_int == MultiplayerSession.Role.HOST:
		ready_label.text = "—"
	else:
		ready_label.text = "Ready" if bool(entry.get("ready", false)) else "Not Ready"
	ready_label.custom_minimum_size = Vector2(120, 0)
	ready_label.add_theme_font_size_override("font_size", UITouch.font_px(20))
	ready_label.add_theme_color_override("font_color",
		Color(0.4, 0.85, 0.4) if bool(entry.get("ready", false)) else Color(0.7, 0.7, 0.75))
	row.add_child(ready_label)

	return row

func _role_color(role_int: int) -> Color:
	match role_int:
		MultiplayerSession.Role.HOST:
			return Color(0.95, 0.8, 0.35)
		MultiplayerSession.Role.PLAYER:
			return Color(0.5, 0.8, 0.95)
		_:
			return Color(0.7, 0.7, 0.78)

# ---------------------------------------------------------------------------
# Buttons / session events
# ---------------------------------------------------------------------------

func _on_ready_pressed() -> void:
	_is_ready = not _is_ready
	_ready_btn.text = "READY ✓" if _is_ready else "READY"
	session.set_ready(_is_ready)

func _on_start_pressed() -> void:
	session.start_match()

func _on_tournament_pressed() -> void:
	session.start_tournament()

func _on_back_pressed() -> void:
	back_requested.emit()

func _on_player_slot_changed(filled: bool) -> void:
	if session.role != MultiplayerSession.Role.HOST:
		return
	_start_btn.disabled = not filled
	_status.text = "Opponent ready in the lobby — press START MATCH." if filled \
		else "Waiting for an opponent to join…"

func _on_match_starting(config: Dictionary) -> void:
	match_started.emit(config)

func _on_server_disconnected() -> void:
	_status.text = "The host closed the game."
	back_requested.emit()

func _on_connection_failed(reason: String) -> void:
	_status.text = "Disconnected: %s" % reason
	back_requested.emit()
