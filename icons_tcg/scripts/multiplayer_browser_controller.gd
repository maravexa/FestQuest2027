## MultiplayerBrowserController — the LAN server browser for Icons & Minions.
## A scrollable server list sits beside the host, join, spectate and refresh actions.
##
## It owns a LISTENING LanDiscovery that scans the LAN and keeps the list live. Hosting and
## joining are delegated to the shared MultiplayerSession (assigned by the TCG main controller
## before this scene is added). On a successful host/join it emits `lobby_entered`, which the
## main controller turns into the lobby screen.
##
## Back-navigation: emits `back_requested`; the TCG main controller pops back to the menu and
## tears the session down.
class_name MultiplayerBrowserController
extends PanelContainer

## Optional ruleset-owned header; default consumers keep the shared ProfileBar.
var profile_bar_factory: Callable

const SAVED_DECK_PICKER_SCRIPT: GDScript = preload("res://icons_tcg/ui/saved_deck_picker_popup.gd")

## Step back to the Icons & Minions main menu.
signal back_requested

## A host/join succeeded — advance to the lobby screen.
signal lobby_entered

## Shared connection spine, assigned by the parent before `add_child`.
var session: MultiplayerSession = null

## Listening discovery that populates the server list. Separate from the session's advertiser.
var _discovery: LanDiscovery = null

## Latest discovered servers (parallel to the rows in `_server_list`).
var _servers: Array = []

var _server_list: ItemList = null
var _actions: VBoxContainer = null
var _heading: Label = null
var _status: Label = null
var _client_identity: Label = null
var _host_btn: Button = null
var _join_btn: Button = null
var _spectate_btn: Button = null
var _refresh_btn: Button = null
## Bottom-left loadout control: an art-first square with the active saved deck's name overlaid.
var _deck_profile_btn: Button = null
var _deck_action_spacer: Control = null
var _deck_popup: Control = null
var _picked_deck: DeckDefinition

## Esc-to-back confirmation, driven from _unhandled_input.

## Left action column / right content split, and the height of one action button.
const ACTION_COLUMN_RATIO: float = 0.2
const CONTENT_COLUMN_RATIO: float = 0.8
const ACTION_BUTTON_HEIGHT: int = 72
## Top margin that clears the ProfileBar (BAR_BOTTOM = 134).
const TOP_BAR_CLEARANCE: int = 150

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()
	resized.connect(_layout_controls)
	_layout_controls.call_deferred()

	_discovery = LanDiscovery.new()
	_discovery.name = "BrowserDiscovery"
	_configure_discovery(_discovery)
	add_child(_discovery)
	_discovery.servers_updated.connect(_on_servers_updated)

	# React to join outcomes routed through the session.
	if session != null:
		session.connection_succeeded.connect(_on_connection_succeeded)
		session.connection_failed.connect(_on_connection_failed)
	if _uses_deck_controls():
		DeckMgr.active_deck_changed.connect(_on_active_deck_changed)

	_start_scan()
	_refresh_action_state()

func _exit_tree() -> void:
	if _discovery != null:
		_discovery.stop()

# ---------------------------------------------------------------------------
# UI construction (built in code; the .tscn is just the scripted root)
# ---------------------------------------------------------------------------

## The screen is a 20/80 split: every action button in a column down the left, the server list
## filling the right. The old layout stacked title, subtitle, list and a centred row of five wide
## buttons vertically — on a phone the button row alone ate the bottom of the screen and the list
## it was meant to act on had nothing left. A column also lets each button be finger-sized without
## competing for width with four others.
func _layout_controls() -> void:
	var compact: bool = size.y < 720
	if _actions == null:
		return
	_actions.add_theme_constant_override("separation", 8 if compact else 16)
	_heading.add_theme_font_size_override("font_size", UITouch.font_px(32 if compact else 56))
	for button: Button in [_host_btn, _join_btn, _spectate_btn, _refresh_btn]:
		button.custom_minimum_size.y = UITouch.button_height(56 if compact else ACTION_BUTTON_HEIGHT)
		button.add_theme_font_size_override("font_size", UITouch.font_px(18 if compact else 24))


func _configure_discovery(_scanner: LanDiscovery) -> void:
	pass


func _uses_deck_controls() -> bool:
	return true


func _browser_title() -> String:
	return "MULTIPLAYER — LAN" if session == null or session.mod_identity.is_empty() else str(session.mod_identity.get("name", "MOD")).to_upper() + " — LAN"


func _build_extra_controls(_action_column: VBoxContainer, _content: VBoxContainer) -> void:
	pass


func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	# Clears the ProfileBar this screen now carries (ProfileBar.BAR_BOTTOM = 134), matching every
	# other bar-carrying screen.
	margin.add_theme_constant_override("margin_top", TOP_BAR_CLEARANCE)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	# The subtitle that used to sit here ("Local network games on this subnet") is gone: it restated
	# the "LAN" already in the title and cost a line of height to do it.
	var title: Label = Label.new()
	MenuStyle.style_heading(title, _browser_title(), 56)
	column.add_child(title)
	_heading = title

	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)

	# --- Left 20%: the actions, stacked. ---
	var actions: VBoxContainer = VBoxContainer.new()
	_actions = actions
	# Slightly tighter gaps reserve a bottom safety band for the full-width square loadout on short
	# landscape screens; without it the square's last pixels landed below the panel clip.
	actions.add_theme_constant_override("separation", 8)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.size_flags_stretch_ratio = ACTION_COLUMN_RATIO
	actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(actions)
	# The action column folds to a slim slice (see CollapsiblePanel), giving the list the width.
	preload("res://shared/ui/design/action_rail.gd").wrap(actions, true)

	_host_btn = _make_button("HOST SERVER")
	_host_btn.pressed.connect(_on_host_pressed)
	actions.add_child(_host_btn)

	_join_btn = _make_button("JOIN GAME")
	_join_btn.pressed.connect(_on_join_pressed)
	actions.add_child(_join_btn)

	_spectate_btn = _make_button("SPECTATE")
	_spectate_btn.pressed.connect(_on_spectate_pressed)
	actions.add_child(_spectate_btn)

	_refresh_btn = _make_button("REFRESH")
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	actions.add_child(_refresh_btn)

	if _uses_deck_controls():
		_build_deck_controls(actions)

	# --- Right 80%: the server list and its status line. BACK is the top bar's red ✕. ---
	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_stretch_ratio = CONTENT_COLUMN_RATIO
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(content)

	# Column headers above the list, so the server rows read like a table.
	var header: Label = Label.new()
	header.text = "SERVERS · PLAYERS · STATUS"
	header.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	header.add_theme_font_size_override("font_size", UITouch.font_px(16))
	content.add_child(header)

	_server_list = ItemList.new()
	_server_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_server_list.allow_reselect = true
	_server_list.max_text_lines = 2
	_server_list.icon_mode = ItemList.ICON_MODE_TOP
	_server_list.max_columns = 1
	_server_list.resized.connect(func() -> void:
		_server_list.fixed_column_width = maxi(1, int(_server_list.size.x) - 20))
	_server_list.add_theme_font_size_override("font_size", UITouch.font_px(20))
	# Finger-sized rows: an ItemList row is otherwise just the font's line height.
	_server_list.fixed_icon_size = Vector2i.ZERO
	_server_list.add_theme_constant_override("v_separation", UITouch.button_height(8))
	var list_bg: StyleBoxFlat = StyleBoxFlat.new()
	list_bg.bg_color = Color(0.08, 0.08, 0.11, 0.95)
	list_bg.border_color = Color(0.3, 0.3, 0.4, 0.8)
	list_bg.set_border_width_all(1)
	list_bg.set_corner_radius_all(6)
	_server_list.add_theme_stylebox_override("panel", list_bg)
	_server_list.item_selected.connect(_on_item_selected)
	_server_list.item_activated.connect(_on_item_activated)
	content.add_child(_server_list)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color(0.8, 0.78, 0.5))
	_status.add_theme_font_size_override("font_size", UITouch.font_px(18))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_status)
	_client_identity = Label.new()
	_client_identity.text = "Client: %s · %s" % [Constants.BUILD_VERSION,
		MultiplayerSession.BuildIdentity.label(MultiplayerSession.BuildIdentity.local_info())]
	if session != null:
		_client_identity.text += MultiplayerSession.BuildIdentity.mod_suffix({"mod": session.mod_identity})
	_client_identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_client_identity.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_client_identity, UITextStandard.Role.CAPTION, {"context": &"tcg_menu"})
	content.add_child(_client_identity)
	_build_extra_controls(actions, content)


	# The same top bar every other menu carries — this screen never had one. Its red ✕ is the
	# BACK button that used to sit in the action row.
	var profile_bar: ProfileBar = profile_bar_factory.call() if profile_bar_factory.is_valid() else ProfileBar.new()
	profile_bar.exit_action = _on_back_pressed
	add_child(profile_bar)

	# Seed keyboard/controller focus so the screen is navigable without a mouse.
	_host_btn.grab_focus.call_deferred()



func _build_deck_controls(actions: VBoxContainer) -> void:
	# Loadout lives at the foot of the control rail instead of competing with the session verbs.
	# Its square art treatment mirrors the deck tiles in Quickplay; opening it uses an in-game
	# framed popup, never an OS/system dialog.
	_deck_action_spacer = Control.new()
	# A small deliberate break groups the deck apart from REFRESH without pinning it to the bottom
	# of the rail. The old expanding spacer consumed every spare pixel and pushed the square (plus
	# its caption) through the bottom edge on short landscape windows.
	_deck_action_spacer.custom_minimum_size.y = 24.0
	_deck_action_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_child(_deck_action_spacer)

	var deck_aspect := AspectRatioContainer.new()
	deck_aspect.ratio = 1.0
	deck_aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	deck_aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The aspect container needs the rail's remaining HEIGHT as its allocation. Without EXPAND the
	# VBox handed it a 6px row; WIDTH_CONTROLS_HEIGHT still drew a 360px child centred on that sliver,
	# so the square overlapped SPECTATE and REFRESH and hid both buttons.
	deck_aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions.add_child(deck_aspect)

	_deck_profile_btn = Button.new()
	_deck_profile_btn.text = ""
	_deck_profile_btn.clip_contents = true
	_deck_profile_btn.tooltip_text = "Choose equipped deck"
	_deck_profile_btn.pressed.connect(_open_deck_popup)
	deck_aspect.add_child(_deck_profile_btn)

	_refresh_deck_profile()


## Esc / pad-B leaves the browser immediately. Driven from this root node so
## any overlay opened above gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if close_loadout():
		get_viewport().set_input_as_handled()
		return
	# Consumed before leaving: backing out frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_on_back_pressed()

func close_loadout() -> bool:
	if not is_instance_valid(_deck_popup):
		return false
	_close_deck_popup()
	return true


## One action button, sized for the left column: full column width, taller and larger-typed than
## the old row's, since a stacked column has the width to spend and a phone needs the height.
func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 24, 0, ACTION_BUTTON_HEIGHT)
	# style_menu_button centres its buttons; in a column they should fill it instead.
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_text = false
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return btn

# ---------------------------------------------------------------------------
# Discovery
# ---------------------------------------------------------------------------

func _start_scan() -> void:
	var err: int = _discovery.start_listening()
	if err != OK:
		_status.text = "Could not open the discovery port — another app may be using it."
	else:
		_status.text = "Scanning the local network…"

func _on_servers_updated(servers: Array) -> void:
	var selected: int = _server_list.get_selected_items()[0] if not _server_list.get_selected_items().is_empty() else -1
	var selected_key := ""
	if selected >= 0 and selected < _servers.size():
		selected_key = _server_key(_servers[selected])

	_servers = servers
	_server_list.clear()
	for s: Dictionary in _servers:
		_server_list.add_item(_format_row(s))

	# Keep the user's selection pinned to the same server across refreshes.
	for i: int in range(_servers.size()):
		if not selected_key.is_empty() and _server_key(_servers[i]) == selected_key:
			_server_list.select(i)
			break

	if _servers.is_empty():
		_status.text = "No games found. Host one, or wait for a server to appear…"
	else:
		_status.text = "%d game%s found." % [_servers.size(), "" if _servers.size() == 1 else "s"]
	_refresh_action_state()

static func _server_key(server: Dictionary) -> String:
	return "%s|%d" % [str(server.get("address", "")), int(server.get("port", 0))]


func _format_row(s: Dictionary) -> String:
	var disp_name: String = String(s.get("name", "LAN Game"))
	var players: int = int(s.get("players", 1))
	var max_players: int = int(s.get("max_players", 2))
	var status: String = "In Progress" if bool(s.get("in_progress", false)) else "In Lobby"
	var build: String = str(s.get("build_version", ""))
	return "%s · %d / %d · %s\nBuild: %s%s · %s" % [disp_name.left(44), players, max_players, status,
		MultiplayerSession.build_label(build), " — MISMATCH" if build != Constants.BUILD_VERSION else "",
		MultiplayerSession.BuildIdentity.label(s)] + MultiplayerSession.BuildIdentity.mod_suffix(s)

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func _on_host_pressed() -> void:
	var deck: DeckDefinition = _active_deck()
	if deck == null:
		return
	var player_name: String = _player_name()
	var srv_name: String = "%s's Game" % player_name
	var err: int = session.host_game(srv_name, player_name, _deck_ids(deck), _deck_guild(deck),
		_player_pic(), _player_board_background())
	if err != OK:
		_status.text = "Could not start a server (port %d may be busy)." % MultiplayerSession.GAME_PORT
		return
	lobby_entered.emit()

func _on_join_pressed() -> void:
	_attempt_join(false)

func _on_spectate_pressed() -> void:
	_attempt_join(true)

func _attempt_join(as_spectator: bool) -> void:
	var sel: PackedInt32Array = _server_list.get_selected_items()
	if sel.is_empty():
		_status.text = "Select a server from the list first."
		return
	var idx: int = sel[0]
	if idx < 0 or idx >= _servers.size():
		return
	var server: Dictionary = (_servers[idx] as Dictionary).duplicate()
	var compatibility_problem: String = _server_compatibility_error(server)
	if not compatibility_problem.is_empty():
		_status.text = compatibility_problem
		return
	var build: String = str(server.get("build_version", ""))
	if build != Constants.BUILD_VERSION:
		var dialog := StyledConfirmDialog.new()
		add_child(dialog)
		dialog.setup("VERSION MISMATCH", MultiplayerSession.compatibility_warning(
			build, Constants.BUILD_VERSION), "Join Anyway", "Cancel")
		dialog.confirmed.connect(func() -> void:
			dialog.queue_free()
			_connect_to_server(server, as_spectator))
		dialog.canceled.connect(dialog.queue_free)
		dialog.popup()
		return
	_connect_to_server(server, as_spectator)

func _server_compatibility_error(server: Dictionary) -> String:
	if not MultiplayerSession.BuildIdentity.same_mod({"mod": session.mod_identity}, server):
		return session.mod_mismatch_message(server)
	return MultiplayerSession.BuildIdentity.capability_error(session.mod_identity, server)

func _connect_to_server(server: Dictionary, as_spectator: bool) -> void:
	var deck: DeckDefinition = _active_deck()
	# Spectators don't play, so they don't strictly need a deck — pass an empty one if missing.
	var deck_ids: Array = _deck_ids(deck) if deck != null else []
	var guild: int = _deck_guild(deck) if deck != null else 0
	if deck == null and not as_spectator:
		return
	var address: String = String(server.get("address", ""))
	_status.text = "Connecting to %s…" % String(server.get("name", address))
	_set_actions_enabled(false)
	var err: int = session.join_game(address, as_spectator, _player_name(), deck_ids, guild, _player_pic(),
		str(server.get("build_version", "")), bool(server.get("build_info", false)),
		_player_board_background())
	if err != OK:
		_status.text = "Could not connect to %s." % address
		_set_actions_enabled(true)

func _on_refresh_pressed() -> void:
	_discovery.clear_servers()
	_start_scan()


# ---------------------------------------------------------------------------
# Equipped-deck profile + saved-deck picker
# ---------------------------------------------------------------------------

func _on_active_deck_changed(_deck_name: StringName) -> void:
	_refresh_deck_profile()
	_refresh_action_state()


func _refresh_deck_profile() -> void:
	if _deck_profile_btn == null:
		return
	var deck: DeckDefinition = _active_deck()
	if session != null and not session.mod_identity.is_empty():
		_deck_profile_btn.disabled = _available_deck_entries().is_empty()
		_deck_profile_btn.tooltip_text = "Choose equipped deck"
		preload("res://icons_tcg/ui/multiplayer_deck_portrait.gd").populate(_deck_profile_btn, deck)
		return
	if deck != null and deck.card_ids.size() <= 40 and DeckMgr.get_active_deck_name() != StringName(deck.deck_name):
		DeckMgr.set_active_deck(StringName(deck.deck_name))
		return
	_deck_profile_btn.disabled = _available_decks().is_empty()
	preload("res://icons_tcg/ui/multiplayer_deck_portrait.gd").populate(_deck_profile_btn, deck)


func _open_deck_popup() -> void:
	_close_deck_popup()
	_deck_popup = SAVED_DECK_PICKER_SCRIPT.new()
	var active: DeckDefinition = _active_deck()
	if session != null and not session.mod_identity.is_empty():
		_deck_popup.current_key = str(session.mod_loadout.get("selected_key", ""))
		_deck_popup.catalog_label = str(session.mod_identity.get("name", "MOD")).to_upper() + " DECKS"
		_deck_popup.entries_provider = _available_deck_entries
	else:
		if active != null:
			_deck_popup.current_key = SavedDeckPickerPopup.deck_key(active, active.card_ids.size() > 40)
	_deck_popup.entry_picked.connect(_on_deck_entry_picked)
	_deck_popup.dismissed.connect(_close_deck_popup)
	add_child(_deck_popup)
	if session != null and not session.mod_identity.is_empty():
		_deck_popup.configure_catalog(str(session.mod_identity.get("name", "MOD")).to_upper() + " DECKS", false, false)
		_deck_popup.set_search_context_menu_enabled(false)


func _on_deck_entry_picked(entry: Dictionary) -> void:
	if session != null and not session.mod_identity.is_empty():
		if not session.select_mod_deck_entry(entry):
			return
		_refresh_deck_profile()
		_refresh_action_state()
		_close_deck_popup()
		return
	_on_deck_picked(entry.get("deck") as DeckDefinition)


func _on_deck_picked(deck: DeckDefinition) -> void:
	if deck == null:
		return
	_picked_deck = deck
	if deck.card_ids.size() > 40:
		DeckMgr.set_active_xl_deck(deck.deck_name)
	else:
		DeckMgr.set_active_deck(deck.deck_name)
	_refresh_deck_profile()
	_refresh_action_state()
	_close_deck_popup()


func _close_deck_popup() -> void:
	if _deck_popup != null and is_instance_valid(_deck_popup):
		_deck_popup.queue_free()
	_deck_popup = null
	if _deck_profile_btn != null:
		_deck_profile_btn.grab_focus.call_deferred()

func _on_back_pressed() -> void:
	back_requested.emit()

func _on_item_selected(_index: int) -> void:
	_refresh_action_state()

func _on_item_activated(_index: int) -> void:
	# Double-click / Enter on a row joins it as a player.
	_on_join_pressed()

# ---------------------------------------------------------------------------
# Session callbacks
# ---------------------------------------------------------------------------

func _on_connection_succeeded() -> void:
	lobby_entered.emit()

func _on_connection_failed(reason: String) -> void:
	_status.text = "Connection failed: %s" % reason
	_set_actions_enabled(true)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Enables Host/Join/Spectate based on whether a deck and a selection exist; the active-deck
## requirement is surfaced once in the status line so the player knows why Host is greyed out.
func _refresh_action_state() -> void:
	var has_deck: bool = _active_deck() != null
	var has_selection: bool = not _server_list.get_selected_items().is_empty()
	_host_btn.disabled = not has_deck
	_join_btn.disabled = not (has_deck and has_selection)
	_spectate_btn.disabled = not has_selection
	if not has_deck:
		_status.text = "No active deck — build one in the Deck Builder before hosting or playing."

func _set_actions_enabled(enabled: bool) -> void:
	_host_btn.disabled = not enabled
	_join_btn.disabled = not enabled
	_spectate_btn.disabled = not enabled
	_refresh_btn.disabled = not enabled
	if enabled:
		_refresh_action_state()

func _active_deck() -> DeckDefinition:
	if session != null and not session.mod_identity.is_empty():
		return session.mod_loadout.get("display_deck") as DeckDefinition
	var allowed: Array[DeckDefinition] = _available_decks()
	var deck: DeckDefinition = _picked_deck if _picked_deck != null else DeckMgr.get_active_deck()
	if deck != null and allowed.any(func(candidate: DeckDefinition) -> bool:
		return candidate == deck):
		return deck
	return allowed[0] if not allowed.is_empty() else null


func _available_decks() -> Array[DeckDefinition]:
	var decks: Array[DeckDefinition] = SAVED_DECK_PICKER_SCRIPT.available_decks()
	decks.append_array(SAVED_DECK_PICKER_SCRIPT.available_decks(true))
	return decks


func _available_deck_entries() -> Array:
	if session != null and not session.mod_identity.is_empty():
		return (session.mod_loadout.get("deck_entries", []) as Array).duplicate()
	var entries: Array = []
	for deck: DeckDefinition in _available_decks():
		entries.append({"deck": deck, "xl": deck.card_ids.size() > 40,
			"key": SavedDeckPickerPopup.deck_key(deck, deck.card_ids.size() > 40)})
	return entries

## Wire payload derivations live on MultiplayerSession now, shared with the lobby's DECK SELECT
## popup so a deck picked mid-lobby produces exactly the payload hosting/joining with it would.
func _deck_ids(deck: DeckDefinition) -> Array:
	if session != null and not session.mod_identity.is_empty():
		return (session.mod_loadout.get("deck_ids", []) as Array).duplicate()
	return MultiplayerSession.deck_ids_of(deck)

## The deck's representative guild (its most common card faction), for board theming/identity.
func _deck_guild(deck: DeckDefinition) -> int:
	if session != null and not session.mod_identity.is_empty():
		return int(session.mod_loadout.get("mark", 6))
	return MultiplayerSession.deck_guild_of(deck)

func _player_name() -> String:
	var profile: Node = get_node_or_null("/root/ProfileMgr")
	if profile != null and profile.has_method("get_username"):
		var uname: String = String(profile.get_username())
		if uname != "":
			return uname
	return "Player"

## The local account's profile-picture card id (as a String for the wire), or "" if none. Sent in
## the handshake so the opponent and spectators can paint this player's identity square with the
## account avatar instead of the deck's faction face.
func _player_pic() -> String:
	if session != null and str(session.mod_identity.get("id", "")) in ["iconic_elements", "iconic_elements_s25"]:
		var deck := session.mod_loadout.get("display_deck") as DeckDefinition
		if deck != null:
			# Original identities intentionally are not registered in CardDatabase. Keep
			# the selected wire identity only when it belongs to this submitted deck.
			if deck.profile_card_id != &"" and deck.profile_card_id in deck.card_ids:
				return str(deck.profile_card_id)
			return str(deck.card_ids[0]) if not deck.card_ids.is_empty() else ""
		return ""
	var profile: Node = get_node_or_null("/root/ProfileMgr")
	if profile != null and profile.has_method("get_profile_picture"):
		return String(profile.get_profile_picture())
	return ""

func _player_board_background() -> String:
	var profile: Node = get_node_or_null("/root/ProfileMgr")
	if profile != null and profile.has_method("get_board_background"):
		return str(profile.get_board_background())
	return "none"
