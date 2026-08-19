## MultiplayerBrowserController — the Counter-Strike-style LAN server browser for Icons &
## Minions. A scrollable server list fills the centre; the action row (Host / Join / Join as
## Spectator / Refresh / Back) sits beneath it.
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
var _status: Label = null
var _host_btn: Button = null
var _join_btn: Button = null
var _spectate_btn: Button = null
var _refresh_btn: Button = null
var _back_btn: Button = null

## Esc-to-back confirmation, driven from _unhandled_input.
var _back_prompt: BackPrompt = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()

	_discovery = LanDiscovery.new()
	_discovery.name = "BrowserDiscovery"
	add_child(_discovery)
	_discovery.servers_updated.connect(_on_servers_updated)

	# React to join outcomes routed through the session.
	if session != null:
		session.connection_succeeded.connect(_on_connection_succeeded)
		session.connection_failed.connect(_on_connection_failed)

	_start_scan()
	_refresh_action_state()

func _exit_tree() -> void:
	if _discovery != null:
		_discovery.stop()

# ---------------------------------------------------------------------------
# UI construction (built in code; the .tscn is just the scripted root)
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	margin.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "MULTIPLAYER — LAN", 56)
	column.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Local network games on this subnet"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.78))
	subtitle.add_theme_font_size_override("font_size", 20)
	column.add_child(subtitle)

	# Column headers above the list, so the server rows read like a table.
	var header: Label = Label.new()
	header.text = "  SERVER" + " ".repeat(40) + "PLAYERS    STATUS"
	header.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	header.add_theme_font_size_override("font_size", 16)
	column.add_child(header)

	_server_list = ItemList.new()
	_server_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_server_list.allow_reselect = true
	_server_list.add_theme_font_size_override("font_size", 20)
	var list_bg: StyleBoxFlat = StyleBoxFlat.new()
	list_bg.bg_color = Color(0.08, 0.08, 0.11, 0.95)
	list_bg.border_color = Color(0.3, 0.3, 0.4, 0.8)
	list_bg.set_border_width_all(1)
	list_bg.set_corner_radius_all(6)
	_server_list.add_theme_stylebox_override("panel", list_bg)
	_server_list.item_selected.connect(_on_item_selected)
	_server_list.item_activated.connect(_on_item_activated)
	column.add_child(_server_list)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color(0.8, 0.78, 0.5))
	_status.add_theme_font_size_override("font_size", 18)
	column.add_child(_status)

	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 14)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(actions)

	_host_btn = _make_button("HOST SERVER")
	_host_btn.pressed.connect(_on_host_pressed)
	actions.add_child(_host_btn)

	_join_btn = _make_button("JOIN GAME")
	_join_btn.pressed.connect(_on_join_pressed)
	actions.add_child(_join_btn)

	_spectate_btn = _make_button("JOIN AS SPECTATOR")
	_spectate_btn.pressed.connect(_on_spectate_pressed)
	actions.add_child(_spectate_btn)

	_refresh_btn = _make_button("REFRESH")
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	actions.add_child(_refresh_btn)

	_back_btn = _make_button("BACK")
	MenuStyle.style_back_button(_back_btn)
	_back_btn.pressed.connect(_on_back_pressed)
	actions.add_child(_back_btn)
	# Seed keyboard/controller focus so the screen is navigable without a mouse.
	_back_btn.grab_focus.call_deferred()

	_back_prompt = BackPrompt.attach(self, "Leave the server browser?",
		"Press Esc again to return to the main menu.",
		func() -> void: _on_back_pressed())


## Esc / pad-B leaves the browser, behind a double-tap confirmation. Driven from this root node so
## any overlay opened above gets the press first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before request(): confirming frees this screen, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_back_prompt.request()

func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 20, 200, 56)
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
	_servers = servers
	var selected: int = _server_list.get_selected_items()[0] if not _server_list.get_selected_items().is_empty() else -1
	var selected_addr: String = ""
	if selected >= 0 and selected < _servers.size():
		selected_addr = String((_servers[selected] as Dictionary).get("address", ""))

	_server_list.clear()
	for s: Dictionary in _servers:
		_server_list.add_item(_format_row(s))

	# Keep the user's selection pinned to the same server across refreshes.
	for i: int in range(_servers.size()):
		if String((_servers[i] as Dictionary).get("address", "")) == selected_addr and selected_addr != "":
			_server_list.select(i)
			break

	if _servers.is_empty():
		_status.text = "No games found. Host one, or wait for a server to appear…"
	else:
		_status.text = "%d game%s found." % [_servers.size(), "" if _servers.size() == 1 else "s"]
	_refresh_action_state()

func _format_row(s: Dictionary) -> String:
	var disp_name: String = String(s.get("name", "LAN Game"))
	var players: int = int(s.get("players", 1))
	var max_players: int = int(s.get("max_players", 2))
	var status: String = "In Progress" if bool(s.get("in_progress", false)) else "In Lobby"
	# Pad the name column so the players/status columns line up under the header.
	var name_col: String = disp_name.left(44)
	name_col = name_col + " ".repeat(maxi(0, 46 - name_col.length()))
	return "%s%d / %d      %s" % [name_col, players, max_players, status]

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func _on_host_pressed() -> void:
	var deck: DeckDefinition = _active_deck()
	if deck == null:
		return
	var player_name: String = _player_name()
	var srv_name: String = "%s's Game" % player_name
	var err: int = session.host_game(srv_name, player_name, _deck_ids(deck), _deck_guild(deck), _player_pic())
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
	var server: Dictionary = _servers[idx]
	var deck: DeckDefinition = _active_deck()
	# Spectators don't play, so they don't strictly need a deck — pass an empty one if missing.
	var deck_ids: Array = _deck_ids(deck) if deck != null else []
	var guild: int = _deck_guild(deck) if deck != null else 0
	if deck == null and not as_spectator:
		return
	var address: String = String(server.get("address", ""))
	_status.text = "Connecting to %s…" % String(server.get("name", address))
	_set_actions_enabled(false)
	var err: int = session.join_game(address, as_spectator, _player_name(), deck_ids, guild, _player_pic())
	if err != OK:
		_status.text = "Could not connect to %s." % address
		_set_actions_enabled(true)

func _on_refresh_pressed() -> void:
	_discovery.clear_servers()
	_start_scan()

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
	var deck: DeckDefinition = DeckMgr.get_active_deck()
	if deck != null:
		return deck
	var all_decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	return all_decks[0] if not all_decks.is_empty() else null

func _deck_ids(deck: DeckDefinition) -> Array:
	var ids: Array = []
	for cid: StringName in deck.card_ids:
		ids.append(String(cid))
	return ids

## The deck's representative guild (its most common card faction), for board theming/identity.
func _deck_guild(deck: DeckDefinition) -> int:
	var counts: Dictionary = {}
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card == null:
			continue
		counts[card.faction] = int(counts.get(card.faction, 0)) + 1
	var best: int = Constants.GuildFaction.IMPERIAL_LEGION
	var best_count: int = -1
	for guild: int in counts:
		if counts[guild] > best_count:
			best_count = counts[guild]
			best = guild
	return best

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
	var profile: Node = get_node_or_null("/root/ProfileMgr")
	if profile != null and profile.has_method("get_profile_picture"):
		return String(profile.get_profile_picture())
	return ""
