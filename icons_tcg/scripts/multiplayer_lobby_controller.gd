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
var _deck_btn: Button = null
var _rules_btn: Button = null
var _rules_dialog: TCGMatchSettingsDialog = null
## Small caption under DECK SELECT naming the deck currently registered for this session.
var _deck_caption: Label = null
## The DECK SELECT popup (built per open, freed on close). Null while closed.
var _deck_popup: Control = null
## The saved deck this session is registered to play with. Seeded from the active deck (the same
## active-or-first fallback the browser used to build the handshake), then follows the popup picks.
## Lobby-scoped on purpose: picking here retargets THIS session, not DeckMgr's global active deck.
var _selected_deck_name: StringName = &""

## Esc-to-back confirmation, driven from _unhandled_input.

var _is_ready: bool = false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	var current: DeckDefinition = _session_deck()
	if current != null:
		_selected_deck_name = current.deck_name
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

	_rules_btn = _make_action_button("MATCH RULES")
	_rules_btn.pressed.connect(_open_match_rules)
	actions.add_child(_rules_btn)

	# Pins DECK SELECT to the very bottom of the action column, visually separating the loadout
	# control from the session verbs above it.
	var action_spacer: Control = Control.new()
	action_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_child(action_spacer)

	# Every peer gets it — not only the 1v1 seats. A tournament contestant sits in the lobby with
	# the SPECTATOR role, yet the deck they registered is what the leader seats them with, so
	# hiding the picker by role would strand exactly the players who most need it.
	_deck_btn = _make_action_button("DECK SELECT")
	_deck_btn.pressed.connect(_open_deck_popup)
	actions.add_child(_deck_btn)

	_deck_caption = Label.new()
	_deck_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deck_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_deck_caption.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	_deck_caption.add_theme_font_size_override("font_size", UITouch.font_px(16))
	actions.add_child(_deck_caption)
	_update_deck_caption()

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


## Esc / pad-B leaves the lobby immediately — unless the DECK SELECT popup is up, in which case it
## only closes the popup (leaving disconnects the session, far too costly for a mis-aimed back).
## Driven from this root node so any overlay opened above gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before leaving: backing out frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	if _deck_popup != null and is_instance_valid(_deck_popup):
		_close_deck_popup()
		return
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
	_rules_btn.visible = is_host
	# A tournament can start with any contestant present; gate it on the roster having >1 peer.
	_tournament_btn.disabled = session.lobby_roster.size() < 2
	_ready_btn.visible = not is_host
	if is_host:
		_status.text = "Waiting for an opponent to join…"
	else:
		_status.text = "Connected. Ready up when you are set."


func _open_match_rules() -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	if _rules_dialog != null and is_instance_valid(_rules_dialog):
		return
	var current: TCGMatchRules = TCGMatchRules.from_dict(session.match_rules) \
		if not session.match_rules.is_empty() else TCGMatchRules.standard()
	_rules_dialog = TCGMatchSettingsDialog.new()
	add_child(_rules_dialog)
	_rules_dialog.rules_applied.connect(func(edited: TCGMatchRules) -> void:
		session.set_match_rules(edited.to_dict())
		_rules_dialog = null
		_status.text = "Custom match rules ready; they will be sent to every player.")
	_rules_dialog.canceled.connect(func() -> void:
		if _rules_dialog != null:
			_rules_dialog.queue_free()
		_rules_dialog = null)
	_rules_dialog.close_requested.connect(func() -> void:
		if _rules_dialog != null:
			_rules_dialog.queue_free()
		_rules_dialog = null)
	_rules_dialog.setup(current, DevTools.is_dev_tools_enabled() and BuildProfile.allow_save_to_core())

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
# DECK SELECT — pick which saved deck this session plays with
# ---------------------------------------------------------------------------

## Width of the popup panel; rows and the message label size themselves against it.
const DECK_POPUP_WIDTH: float = 460.0
## The deck list scrolls once it outgrows this height (a collection can hold many saved decks).
const DECK_POPUP_LIST_MAX_HEIGHT: float = 400.0
## One deck row's height; also the basis for sizing the scroll area to its content below the cap.
const DECK_ROW_HEIGHT: int = 48

## The deck this session is currently registered with: the popup pick if one was made, else the
## same active-or-first fallback the browser derived the handshake payload from.
func _session_deck() -> DeckDefinition:
	if _selected_deck_name != &"":
		var picked: DeckDefinition = DeckMgr.get_deck(_selected_deck_name)
		if picked != null:
			return picked
	var deck: DeckDefinition = DeckMgr.get_active_deck()
	if deck != null:
		return deck
	var all_decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	return all_decks[0] if not all_decks.is_empty() else null

func _update_deck_caption() -> void:
	if _deck_caption == null:
		return
	var deck: DeckDefinition = _session_deck()
	if deck != null:
		_deck_caption.text = "Deck: %s" % String(deck.deck_name)
	else:
		_deck_caption.text = "Deck: —"

## Builds and shows the small framed picker: the StyledConfirmDialog chrome (dim catcher +
## gold-bordered centred panel) around a scrollable list of the profile's saved decks. Unlike the
## confirm dialogs the backdrop click CLOSES it — nothing here is destructive.
func _open_deck_popup() -> void:
	_close_deck_popup()
	_deck_popup = Control.new()
	_deck_popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_deck_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_deck_popup)

	var catcher: ColorRect = ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			_close_deck_popup()
	)
	_deck_popup.add_child(catcher)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deck_popup.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(DECK_POPUP_WIDTH, 0)
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title: Label = Label.new()
	title.text = "DECK SELECT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	vbox.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Pick the saved deck you'll play this match with."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size = Vector2(DECK_POPUP_WIDTH - 40.0, 0)
	subtitle.add_theme_font_size_override("font_size", UITouch.font_px(16))
	subtitle.add_theme_color_override("font_color", Color(0.9, 0.9, 0.92))
	vbox.add_child(subtitle)

	var decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	if decks.is_empty():
		var empty_label: Label = Label.new()
		empty_label.text = "No saved decks — build one in the Deck Builder first."
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_label.custom_minimum_size = Vector2(DECK_POPUP_WIDTH - 40.0, 0)
		empty_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
		empty_label.add_theme_color_override("font_color", Color(0.8, 0.78, 0.5))
		vbox.add_child(empty_label)
	else:
		var scroll: ScrollContainer = ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		# Sized to the rows it holds, capped so a big collection scrolls instead of towering.
		var sep: int = 8
		var content_height: float = float(decks.size() * (DECK_ROW_HEIGHT + sep) - sep)
		scroll.custom_minimum_size = Vector2(0, minf(content_height, DECK_POPUP_LIST_MAX_HEIGHT))
		vbox.add_child(scroll)

		var list: VBoxContainer = VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", sep)
		scroll.add_child(list)

		var current: DeckDefinition = _session_deck()
		var focus_row: Button = null
		for deck: DeckDefinition in decks:
			var row: Button = _make_deck_row(deck, current != null and deck.deck_name == current.deck_name)
			list.add_child(row)
			if focus_row == null or (current != null and deck.deck_name == current.deck_name):
				focus_row = row
		if focus_row != null:
			focus_row.grab_focus.call_deferred()

	var close_btn: Button = Button.new()
	MenuStyle.style_menu_button(close_btn, 18, 160, 44)
	close_btn.text = "Close"
	close_btn.pressed.connect(_close_deck_popup)
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_child(close_btn)
	vbox.add_child(btn_row)

## One pressable deck row: name, representative guild, and card count, with the current session
## deck marked. Pressing it registers the deck with the session and closes the popup.
func _make_deck_row(deck: DeckDefinition, is_current: bool) -> Button:
	var row: Button = Button.new()
	var guild_name: String = String(Constants.GUILD_DISPLAY_NAMES.get(
		MultiplayerSession.deck_guild_of(deck), ""))
	var text: String = "%s   ·   %s   ·   %d cards" % [String(deck.deck_name), guild_name, deck.card_ids.size()]
	if is_current:
		text = "✓  " + text
	MenuStyle.style_menu_button(row, 18, 0, DECK_ROW_HEIGHT)
	row.text = text
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.clip_text = true
	if is_current:
		row.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	row.pressed.connect(func() -> void: _pick_deck(deck))
	return row

## Registers `deck` as this session's deck: the session updates its handshake payload (and, for a
## client, relays the change so the host's authoritative roster entry follows). Lobby-scoped —
## DeckMgr's global active deck is deliberately left alone.
func _pick_deck(deck: DeckDefinition) -> void:
	if deck == null or session == null:
		return
	_selected_deck_name = deck.deck_name
	session.set_local_deck(MultiplayerSession.deck_ids_of(deck), MultiplayerSession.deck_guild_of(deck))
	_update_deck_caption()
	_close_deck_popup()

func _close_deck_popup() -> void:
	if _deck_popup != null and is_instance_valid(_deck_popup):
		_deck_popup.queue_free()
	_deck_popup = null
	if _deck_btn != null:
		_deck_btn.grab_focus.call_deferred()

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
