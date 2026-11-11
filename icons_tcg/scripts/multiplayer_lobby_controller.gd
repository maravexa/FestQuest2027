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

## Optional ruleset-owned header; default consumers keep the shared ProfileBar.
var profile_bar_factory: Callable

const SAVED_DECK_PICKER_SCRIPT: GDScript = preload("res://icons_tcg/ui/saved_deck_picker_popup.gd")

## Leave the lobby (disconnect) and return to the browser.
signal back_requested

## The match is starting; carries the host-built match config.
signal match_started(config: Dictionary)

## Shared connection spine, assigned by the parent before `add_child`.
var session: MultiplayerSession = null

var _title: Label = null
var _role_label: Label = null
var _roster_box: VBoxContainer = null
var _actions: VBoxContainer = null
var _heading: Label = null
var _status: Label = null
var _ready_btn: Button = null
var _start_btn: Button = null
var _tournament_btn: Button = null
var _deck_btn: Button = null
var _rules_btn: Button = null
var _rules_dialog: TCGMatchSettingsDialog = null
## The DECK SELECT popup (built per open, freed on close). Null while closed.
var _deck_popup: Control = null
## The saved deck this session is registered to play with. Seeded from the active deck (the same
## active-or-first fallback the browser used to build the handshake), then follows the popup picks.
## Lobby-scoped on purpose: picking here retargets THIS session, not DeckMgr's global active deck.
var _selected_deck_name: StringName = &""
var _picked_deck: DeckDefinition

## Esc-to-back confirmation, driven from _unhandled_input.

var _is_ready: bool = false

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	var current: DeckDefinition = _session_deck()
	if current != null:
		_selected_deck_name = current.deck_name
	_build_ui()
	resized.connect(_layout_controls)
	_layout_controls.call_deferred()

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
	btn.clip_text = false
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return btn

func _layout_controls() -> void:
	var compact: bool = size.y < 720
	if _actions == null:
		return
	_actions.add_theme_constant_override("separation", 8 if compact else 16)
	_heading.add_theme_font_size_override("font_size", UITouch.font_px(32 if compact else 56))
	for button: Button in [_ready_btn, _start_btn, _tournament_btn, _rules_btn]:
		button.custom_minimum_size.y = UITouch.button_height(56 if compact else ACTION_BUTTON_HEIGHT)
		button.add_theme_font_size_override("font_size", UITouch.font_px(18 if compact else 24))


func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	# Clears the ProfileBar this screen now carries (ProfileBar.BAR_BOTTOM = 134).
	margin.add_theme_constant_override("margin_top", TOP_BAR_CLEARANCE)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	_title = Label.new()
	MenuStyle.style_heading(_title, "LOBBY", 56)
	column.add_child(_title)
	_heading = _title

	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)

	# --- Left 20%: role, then the actions. LEAVE is the top bar's red ✕. ---
	var actions: VBoxContainer = VBoxContainer.new()
	_actions = actions
	actions.add_theme_constant_override("separation", 12)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.size_flags_stretch_ratio = ACTION_COLUMN_RATIO
	actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(actions)
	# The action column folds to a slim slice (see CollapsiblePanel), giving the list the width.
	preload("res://shared/ui/design/action_rail.gd").wrap(actions, true)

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

	var action_spacer := Control.new()
	action_spacer.custom_minimum_size.y = 24
	actions.add_child(action_spacer)
	var deck_aspect := AspectRatioContainer.new()
	deck_aspect.ratio = 1.0
	deck_aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	deck_aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions.add_child(deck_aspect)
	_deck_btn = Button.new()
	_deck_btn.clip_contents = true
	_deck_btn.tooltip_text = "Choose session deck"
	_deck_btn.pressed.connect(_open_deck_popup)
	deck_aspect.add_child(_deck_btn)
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
	var profile_bar: ProfileBar = profile_bar_factory.call() if profile_bar_factory.is_valid() else ProfileBar.new()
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
	if not session.mod_identity.is_empty():
		_title.text = str(session.mod_identity.get("name", "MOD")).to_upper() + " LOBBY"
		_role_label.text += "\n" + str(session.mod_loadout.get("name", ""))
	# Host drives the start; everyone else readies up.
	_start_btn.visible = is_host
	_tournament_btn.visible = is_host and session.mod_identity.is_empty()
	_rules_btn.visible = is_host and session.mod_identity.is_empty()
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
		_roster_box.remove_child(child)
		child.queue_free()
	for entry: Dictionary in roster:
		_roster_box.add_child(_make_roster_row(entry))
	# Keep the host's "Start Tournament" gate in sync as contestants join/leave.
	if _tournament_btn != null and session != null and session.role == MultiplayerSession.Role.HOST:
		_tournament_btn.disabled = roster.size() < 2

func _make_roster_row(entry: Dictionary) -> Control:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var summary := HBoxContainer.new()
	summary.add_theme_constant_override("separation", 12)
	row.add_child(summary)
	var name_label := Label.new()
	var suffix: String = "  (you)" if bool(entry.get("is_local", false)) else ""
	name_label.text = String(entry.get("name", "Player")) + suffix
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(name_label, UITextStandard.Role.SUBTITLE, {"context": &"tcg_menu"})
	summary.add_child(name_label)
	var role_int: int = int(entry.get("role", MultiplayerSession.Role.SPECTATOR))
	var role_label := Label.new()
	role_label.text = MultiplayerSession.role_label(role_int)
	UITextStandard.attach(role_label, UITextStandard.Role.BODY, {"context": &"tcg_menu", "color": _role_color(role_int)})
	summary.add_child(role_label)
	var ready_label := Label.new()
	ready_label.text = "—" if role_int == MultiplayerSession.Role.HOST else ("Ready" if bool(entry.get("ready", false)) else "Not Ready")
	UITextStandard.attach(ready_label, UITextStandard.Role.BODY, {"context": &"tcg_menu", "color": Color(0.4, 0.85, 0.4) if bool(entry.get("ready", false)) else UITextStandard.COLOR_MUTED})
	summary.add_child(ready_label)
	var version_label := Label.new()
	version_label.name = "BuildIdentity"
	var build: String = str(entry.get("build_version", ""))
	version_label.text = "Build: %s · %s" % [MultiplayerSession.build_label(build), MultiplayerSession.BuildIdentity.label(entry)] + MultiplayerSession.BuildIdentity.mod_suffix(entry)
	version_label.tooltip_text = "Game version, operating system and binary architecture"
	version_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	version_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(version_label, UITextStandard.Role.CAPTION, {"context": &"tcg_menu", "color": Color.WHITE if build == Constants.BUILD_VERSION else Color(1.0, 0.65, 0.25)})
	row.add_child(version_label)
	row.add_child(HSeparator.new())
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

## The deck this session is currently registered with: the popup pick if one was made, else the
## same active-or-first fallback the browser derived the handshake payload from.
func _session_deck() -> DeckDefinition:
	if session != null and not session.mod_identity.is_empty():
		return session.mod_loadout.get("display_deck") as DeckDefinition
	if _picked_deck != null:
		return _picked_deck
	var decks: Array[DeckDefinition] = SavedDeckPickerPopup.available_decks()
	decks.append_array(SavedDeckPickerPopup.available_decks(true))
	if session != null:
		var ids: Array = session.local_deck_ids()
		for deck: DeckDefinition in decks:
			if MultiplayerSession.deck_ids_of(deck) == ids:
				_picked_deck = deck
				return deck
	var active: DeckDefinition = DeckMgr.get_active_deck()
	return active if active in decks else (decks[0] if not decks.is_empty() else null)

func _update_deck_caption() -> void:
	if _deck_btn != null:
		if session != null and not session.mod_identity.is_empty():
			_deck_btn.disabled = _available_deck_entries().is_empty()
			_deck_btn.tooltip_text = "Choose session deck"
		preload("res://icons_tcg/ui/multiplayer_deck_portrait.gd").populate(_deck_btn, _session_deck())

func _open_deck_popup() -> void:
	_close_deck_popup()
	_deck_popup = SAVED_DECK_PICKER_SCRIPT.new()
	var active: DeckDefinition = _session_deck()
	if session != null and not session.mod_identity.is_empty():
		_deck_popup.current_key = str(session.mod_loadout.get("selected_key", ""))
		_deck_popup.catalog_label = str(session.mod_identity.get("name", "MOD")).to_upper() + " DECKS"
		_deck_popup.entries_provider = _available_deck_entries
	else:
		if active != null:
			_deck_popup.current_key = SavedDeckPickerPopup.deck_key(active, active.card_ids.size() > 40)
	_deck_popup.entry_picked.connect(_pick_deck_entry)
	_deck_popup.dismissed.connect(_close_deck_popup)
	add_child(_deck_popup)
	if session != null and not session.mod_identity.is_empty():
		_deck_popup.configure_catalog(str(session.mod_identity.get("name", "MOD")).to_upper() + " DECKS", false, false)
		_deck_popup.set_search_context_menu_enabled(false)


func _pick_deck_entry(entry: Dictionary) -> void:
	if session != null and not session.mod_identity.is_empty():
		if not session.select_mod_deck_entry(entry, true):
			return
		_selected_deck_name = (entry.deck as DeckDefinition).deck_name
		_picked_deck = entry.deck
		_update_deck_caption()
		_close_deck_popup()
		return
	_pick_deck(entry.get("deck") as DeckDefinition)

## Registers `deck` as this session's deck: the session updates its handshake payload (and, for a
## client, relays the change so the host's authoritative roster entry follows). Lobby-scoped —
## DeckMgr's global active deck is deliberately left alone.
func _pick_deck(deck: DeckDefinition) -> void:
	if deck == null or session == null:
		return
	_selected_deck_name = deck.deck_name
	_picked_deck = deck
	session.set_local_deck(MultiplayerSession.deck_ids_of(deck), MultiplayerSession.deck_guild_of(deck))
	_update_deck_caption()
	_close_deck_popup()


func _available_deck_entries() -> Array:
	if session != null and not session.mod_identity.is_empty():
		return (session.mod_loadout.get("deck_entries", []) as Array).duplicate()
	var decks: Array[DeckDefinition] = SavedDeckPickerPopup.available_decks()
	decks.append_array(SavedDeckPickerPopup.available_decks(true))
	var entries: Array = []
	for deck: DeckDefinition in decks:
		entries.append({"deck": deck, "xl": deck.card_ids.size() > 40,
			"key": SavedDeckPickerPopup.deck_key(deck, deck.card_ids.size() > 40)})
	return entries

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
