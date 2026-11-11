## MultiplayerSession — the connection + lobby spine for Icons & Minions LAN play.
##
## One instance owns the whole multiplayer lifetime: the ENet peer, the lobby roster, the
## deck handshake, ready state, and the match-start broadcast. It is created by the TCG main
## controller when the player opens the Multiplayer browser and is reparented to `/root` under
## a FIXED node name (`SESSION_NODE_NAME`) so that every peer resolves the same RPC node path.
## High-level RPCs require identical node paths on all peers; anchoring at `/root/<name>` (the
## way an autoload would sit) guarantees that without adding a project-wide autoload.
##
## Roles:
##   - HOST: runs the ENet server (peer id 1), plays as player 1, AND is the authoritative
##     simulator once a match starts (see net_match_bridge.gd). Advertises on the LAN.
##   - PLAYER: the single joining opponent (player 2). Sends input to the host; renders the
##     authoritative board the host streams back.
##   - SPECTATOR: any number of watchers. Render the field only — never the hands.
##
## Authority model: the host (peer 1) is authoritative. Clients REGISTER (name, deck, role)
## with the host; the host owns the canonical roster and re-broadcasts it. Only the host may
## start the match. This file is the lobby/handshake layer; the in-match state sync lives in
## net_match_bridge.gd (scaffolded — see that file and docs/games/icons-tcg/networking.md).
class_name MultiplayerSession
extends Node

const BuildIdentity = preload("res://icons_tcg/scripts/net/build_identity.gd")

enum Role { NONE, HOST, PLAYER, SPECTATOR }

## ENet game port (distinct from LanDiscovery.DISCOVERY_PORT).
const GAME_PORT: int = 9510

## Bumped when the lobby/handshake wire format changes; mismatched peers are rejected.
## v2: the lobby DECK SELECT flow added _rpc_update_deck (0.5.7) — an older host has no such
## method, so a v1 peer must be refused rather than erroring the moment a deck is re-picked.
const PROTOCOL_VERSION: int = 3

## Capacity. A 1v1 match needs only host + player + a few spectators, but a LAN TOURNAMENT seats
## the leader (host) plus up to 32 contestants, so the cap is sized for the larger field.
const MAX_PEERS: int = 33

## True when this session is running a tournament (leader + many contestants) rather than a
## single 1v1 match. Set by the host before/at start; carried so UIs branch on it.
var tournament_mode: bool = false

## The screen that owns this session selects the ruleset before host/join. These settings
## survive leave() so retrying a connection cannot silently switch back to the standard game.
var mod_identity: Dictionary = {}
var mod_loadout: Dictionary = {}

## Fixed name this node takes when reparented to /root, so RPC paths match across peers.
const SESSION_NODE_NAME: StringName = &"MpSession"

# --- Lobby / connection signals (consumed by the browser + lobby UIs) ---

## The canonical lobby roster changed. Carries an Array of peer Dictionaries:
##   { "id": int, "name": String, "role": int(Role), "ready": bool, "is_local": bool }
signal lobby_changed(roster: Array)
signal version_confirmation_required(peer_id: int, player_name: String, build_version: String)
signal version_check_finished(peer_id: int)

var _pending_peers: Dictionary = {}
var _host_supports_build_info: bool = false
var _accepted_host_version: String = ""

## A join attempt (PLAYER/SPECTATOR) succeeded in connecting to the host.
signal connection_succeeded()

## A join attempt failed to reach the host (wrong address, host down, full, version mismatch).
signal connection_failed(reason: String)

## The host went away (or kicked us) after we had connected.
signal server_disconnected()

## The match is beginning. Carries the match config the host built (see _build_match_config()).
## Fires on every peer — host and clients alike — so all transition into the battle scene together.
signal match_starting(config: Dictionary)

## Host-only convenience: whether the single PLAYER slot is currently filled (gates "Start").
signal player_slot_changed(filled: bool)

## A LAN TOURNAMENT is beginning. Fires on every peer so all transition to the tournament screen
## (leader on the host, contestant/spectator elsewhere). Carries a small config dict.
signal tournament_starting(config: Dictionary)

var role: int = Role.NONE
var local_player_name: String = "Player"
var server_name: String = ""

var _peer: ENetMultiplayerPeer = null
var _signals_bound: bool = false

## The LAN beacon broadcaster (host only).
var discovery: LanDiscovery = null

## Host-side authoritative registry: peer_id(int) -> peer dict (see lobby_changed).
var _peers: Dictionary = {}

## Client-side mirror of the host's roster (Array of peer dicts).
var lobby_roster: Array = []

## Host-side late-join / rejoin state. While a match (1v1) or tournament is in progress the host
## keeps advertising "in progress", and any peer that connects mid-match is sent STRAIGHT into the
## live game (see _rpc_register) — they don't sit in the lobby waiting. This also covers a spectator
## that dropped and reconnects: they re-enter the same running match. Cleared on leave().
var _match_in_progress: bool = false
var _active_match_config: Dictionary = {}
## Host-authored, wire-safe match rules. Empty means the core default; the host lobby is the only
## writer and _build_match_config sends the same validated dictionary to every peer.
var match_rules: Dictionary = {}
var _tournament_in_progress: bool = false
var _active_tournament_config: Dictionary = {}

## The local player's handshake payload, captured at host/join time.
var _local_deck_ids: Array = []
var _local_guild: int = 0
## The local account's profile-picture card id (String), rides along in the handshake so the
## opponent / spectators can paint this player's identity square with the account avatar.
var _local_pic: String = ""
var _local_board_background: String = "none"

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	if discovery == null:
		discovery = LanDiscovery.new()
		discovery.name = "Discovery"
		add_child(discovery)
	_bind_multiplayer_signals()

## Connects the SceneTree's MultiplayerAPI signals once. Idempotent.
func _bind_multiplayer_signals() -> void:
	if _signals_bound:
		return
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_signals_bound = true

# ---------------------------------------------------------------------------
# Host / Join
# ---------------------------------------------------------------------------

## Starts hosting: opens the ENet server, registers self as HOST, and begins LAN advertising.
## Returns OK or a non-OK Error if the server port could not be opened.
func host_game(p_server_name: String, p_player_name: String, deck_ids: Array, guild: int,
		p_pic: String = "", p_board_background: String = "none") -> int:
	leave()
	role = Role.HOST
	server_name = p_server_name
	local_player_name = p_player_name
	_local_deck_ids = deck_ids.duplicate()
	_local_guild = guild
	_local_pic = p_pic
	_local_board_background = p_board_background

	_peer = ENetMultiplayerPeer.new()
	var err: int = _peer.create_server(GAME_PORT, MAX_PEERS)
	if err != OK:
		push_warning("MultiplayerSession: create_server failed (err %d)" % err)
		_peer = null
		role = Role.NONE
		return err
	multiplayer.multiplayer_peer = _peer

	# Host is always peer id 1 and the first roster entry.
	_peers = {
		1: _make_peer_entry(1, local_player_name, Role.HOST, _local_deck_ids, guild, _local_pic,
			_local_board_background),
	}
	_peers[1]["build_version"] = Constants.BUILD_VERSION
	_peers[1].merge(BuildIdentity.local_info(mod_identity))
	if not mod_identity.is_empty():
		_peers[1]["mod"] = mod_identity.duplicate(true)
	_start_advertising()
	_broadcast_lobby()
	_emit_player_slot()
	return OK

## Joins an advertised host as either PLAYER or SPECTATOR. Connection is asynchronous —
## `connection_succeeded` / `connection_failed` report the outcome. Returns OK if the client
## peer was created, else a non-OK Error.
func join_game(address: String, as_spectator: bool, p_player_name: String, deck_ids: Array, guild: int,
		p_pic: String = "", host_build: String = "", supports_build_info: bool = false,
		p_board_background: String = "none") -> int:
	leave()
	_host_supports_build_info = supports_build_info
	_accepted_host_version = host_build
	role = Role.SPECTATOR if as_spectator else Role.PLAYER
	local_player_name = p_player_name
	_local_deck_ids = deck_ids.duplicate()
	_local_guild = guild
	_local_pic = p_pic
	_local_board_background = p_board_background

	_peer = ENetMultiplayerPeer.new()
	var err: int = _peer.create_client(address, GAME_PORT)
	if err != OK:
		push_warning("MultiplayerSession: create_client failed (err %d)" % err)
		_peer = null
		role = Role.NONE
		return err
	multiplayer.multiplayer_peer = _peer
	return OK

## Tears the session all the way down: stops advertising, closes the peer, clears the roster.
func leave() -> void:
	if discovery != null:
		discovery.stop()
	if _peer != null:
		_peer.close()
		_peer = null
	# Only clear the global peer if it is still ours (avoid stomping a re-created session).
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer = null
	for id: int in _pending_peers.keys():
		version_check_finished.emit(id)
	_pending_peers.clear()
	_host_supports_build_info = false
	_accepted_host_version = ""
	_peers.clear()
	lobby_roster.clear()
	role = Role.NONE
	server_name = ""
	_match_in_progress = false
	_active_match_config = {}
	_tournament_in_progress = false
	_active_tournament_config = {}

func _exit_tree() -> void:
	leave()

# ---------------------------------------------------------------------------
# Local lobby actions
# ---------------------------------------------------------------------------

## Toggles the local player's ready flag (host sets it directly; clients RPC the host).
func set_ready(ready: bool) -> void:
	if role == Role.HOST:
		if _peers.has(1):
			(_peers[1] as Dictionary)["ready"] = ready
			_broadcast_lobby()
	else:
		_rpc_set_ready.rpc_id(1, ready)

## Repoints the LOCAL peer's registered deck mid-lobby (the lobby's DECK SELECT popup). The host
## edits its own roster entry directly; a client relays the change so the host's authoritative
## entry — the one _build_match_config and the tournament entrant builder actually read — follows
## the pick. The local handshake payload is updated too, so a later reconnect re-registers with
## the same deck. The roster wire format is untouched (decks never ride the roster broadcast).
func set_local_deck(deck_ids: Array, guild: int, picture: String = "") -> void:
	_local_deck_ids = deck_ids.duplicate()
	_local_guild = guild
	if not picture.is_empty():
		_local_pic = picture
	if role == Role.HOST:
		if _peers.has(1):
			var entry: Dictionary = _peers[1]
			entry["deck_ids"] = _local_deck_ids.duplicate()
			entry["guild"] = guild
			entry["pic"] = _local_pic
	elif multiplayer.has_multiplayer_peer():
		_rpc_update_deck.rpc_id(1, _local_deck_ids, guild, _local_pic)


## Applies one local-only picker entry supplied by an alternate ruleset. The entry keeps Resources
## and textures out of the wire contract; only its explicit IDs, faction and portrait are registered.
func select_mod_deck_entry(entry: Dictionary, update_registration: bool = false) -> bool:
	if mod_identity.is_empty():
		return false
	var deck: DeckDefinition = entry.get("deck") as DeckDefinition
	var ids: Array = (entry.get("wire_deck_ids", []) as Array).duplicate()
	var guild: int = int(entry.get("wire_guild", entry.get("guild", 0)))
	if deck == null or ids.is_empty() or guild < (0 if mod_identity.get("id") == "iconic_elements_s25" else 1) or guild > 12:
		return false
	var picture := str(deck.profile_card_id)
	if picture.is_empty() or not picture in ids:
		picture = str(ids[0])
	mod_loadout["display_deck"] = deck
	mod_loadout["deck_ids"] = ids
	mod_loadout["mark"] = guild
	mod_loadout["name"] = deck.deck_name
	mod_loadout["selected_key"] = str(entry.get("key", deck.deck_name))
	if update_registration:
		set_local_deck(ids, guild, picture)
	return true


func set_match_rules(data: Dictionary) -> void:
	if role != Role.HOST:
		return
	match_rules = TCGMatchRules.from_dict(data).to_dict()

## Host-only: begins the match. Validates that the PLAYER slot is filled, builds the shared
## match config, broadcasts it to all clients, and emits `match_starting` locally so the host
## transitions too. No-op (with a warning) for non-hosts or with no opponent present.
func start_match() -> void:
	if role != Role.HOST:
		push_warning("MultiplayerSession: only the host can start the match")
		return
	if not has_player_slot_filled():
		push_warning("MultiplayerSession: cannot start — no PLAYER has joined")
		return
	var capability_problem: String = _connected_capability_error()
	if not capability_problem.is_empty():
		connection_failed.emit(capability_problem)
		return
	var config: Dictionary = _build_match_config()
	# Remember the live match so a spectator connecting (or reconnecting) mid-match is routed
	# straight into it from _rpc_register, and reflect "in progress" in the beacon so late browsers
	# see the server is busy.
	_match_in_progress = true
	_active_match_config = config
	_start_advertising(true)
	for id: int in get_viewer_peer_ids():
		_rpc_start_match.rpc_id(id, _viewer_match_config(config))
	match_starting.emit(config)

## Host-only: begins a LAN TOURNAMENT. Unlike start_match (which needs a single PLAYER seated),
## a tournament seats contestants dynamically per match — so it only needs at least one contestant
## connected. Flags the session as a tournament, advertises "in progress", and broadcasts the
## start to every peer (which mounts the leader/contestant tournament screens).
func start_tournament() -> void:
	if not mod_identity.is_empty():
		return
	if role != Role.HOST:
		push_warning("MultiplayerSession: only the host can start a tournament")
		return
	if get_contestant_ids().is_empty():
		push_warning("MultiplayerSession: cannot start tournament — no contestants connected")
		return
	var capability_problem: String = _connected_capability_error()
	if not capability_problem.is_empty():
		connection_failed.emit(capability_problem)
		return
	tournament_mode = true
	var config: Dictionary = {"protocol": PROTOCOL_VERSION, "seed": randi(),
		"capabilities": BuildIdentity.STANDARD_REQUIRED_CAPABILITIES.duplicate()}
	# Remember the live tournament so a peer connecting (or reconnecting) mid-tournament is routed
	# straight into the tournament screen from _rpc_register (it then pulls the current bracket/match
	# state, and the live match board, over the bridges).
	_tournament_in_progress = true
	_active_tournament_config = config
	_start_advertising(true)
	for id: int in get_viewer_peer_ids():
		_rpc_start_tournament.rpc_id(id, config)
	tournament_starting.emit(config)

## Host -> Clients. A tournament is starting; everyone transitions to the tournament screen.
@rpc("authority", "call_remote", "reliable")
func _rpc_start_tournament(config: Dictionary) -> void:
	if not mod_identity.is_empty():
		connection_failed.emit("This mod uses its own duel rules and does not support standard tournaments.")
		leave()
		return
	var capability_problem: String = BuildIdentity.capability_error(mod_identity, config)
	if not capability_problem.is_empty():
		connection_failed.emit(capability_problem)
		leave()
		return
	tournament_mode = true
	tournament_starting.emit(config)

## Host-side: the peer ids of every connected viewer (PLAYER + SPECTATORs), i.e. everyone the
## authoritative host must stream board snapshots to. Excludes the host itself (peer 1).
## Empty for non-hosts. Used by NetMatchBridge.broadcast_snapshots().
func get_viewer_peer_ids() -> Array:
	var ids: Array = []
	if role != Role.HOST:
		return ids
	for id: int in _peers:
		if id == 1:
			continue
		ids.append(id)
	return ids

## Host-side: the Role of a connected peer by id (Role.NONE if unknown). Lets the bridge build
## per-recipient snapshots (a PLAYER sees their own hand; a SPECTATOR sees neither hand).
func role_of(id: int) -> int:
	if _peers.has(id):
		return int((_peers[id] as Dictionary).get("role", Role.NONE))
	return Role.NONE

## True when exactly one connected peer holds the PLAYER role (host-side view).
func has_player_slot_filled() -> bool:
	for id: int in _peers:
		if int((_peers[id] as Dictionary).get("role", Role.NONE)) == Role.PLAYER:
			return true
	return false

# ---------------------------------------------------------------------------
# MultiplayerAPI callbacks
# ---------------------------------------------------------------------------

func _on_peer_connected(_id: int) -> void:
	# Host waits for the client's REGISTER RPC before adding it to the roster — that carries
	# the role/name/deck. A bare connection isn't yet a lobby member.
	pass

func _on_peer_disconnected(id: int) -> void:
	if role != Role.HOST:
		return
	if _pending_peers.erase(id):
		version_check_finished.emit(id)
	if _peers.erase(id):
		_broadcast_lobby()
		_emit_player_slot()

## Client side: TCP/ENet handshake to the host completed — send our REGISTER payload.
func _on_connected_to_server() -> void:
	connection_succeeded.emit()
	# Keep the v2 RPC signatures intact; identity metadata carries required capabilities.
	var details: Dictionary = BuildIdentity.local_info(mod_identity)
	details.merge({"pic": _local_pic, "build_version": Constants.BUILD_VERSION,
		"accepted_host_version": _accepted_host_version,
		"board_background": _local_board_background})
	if not mod_identity.is_empty():
		details["mod"] = mod_identity.duplicate(true)
	var identity: String = JSON.stringify(details)
	_rpc_register.rpc_id(1, PROTOCOL_VERSION, local_player_name, role, _local_deck_ids, _local_guild, identity)

func _on_connection_failed() -> void:
	connection_failed.emit("Could not reach host")
	leave()

func _on_server_disconnected() -> void:
	server_disconnected.emit()
	leave()

# ---------------------------------------------------------------------------
# RPCs — handshake & lobby (host is authority)
# ---------------------------------------------------------------------------

## Client -> Host. Registers a joining peer. The host enforces the single-PLAYER rule:
## a second PLAYER is demoted to SPECTATOR. Version mismatches are rejected.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_register(version: int, player_name: String, requested_role: int, deck_ids: Array, guild: int, pic: String = "") -> void:
	if role != Role.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if version != PROTOCOL_VERSION:
		# Politely refuse: tell just this peer the match can't be joined, then drop it.
		_rpc_join_rejected.rpc_id(sender, "Protocol version mismatch (host v%d)" % PROTOCOL_VERSION)
		_peer.disconnect_peer(sender)
		return
	if _peers.has(sender) or _pending_peers.has(sender):
		return
	var identity: Dictionary = decode_identity(pic)
	if not BuildIdentity.same_mod({"mod": mod_identity}, identity):
		_rpc_join_rejected.rpc_id(sender, mod_mismatch_message(identity))
		return
	var capability_problem: String = BuildIdentity.capability_error(mod_identity, identity)
	if not capability_problem.is_empty():
		_rpc_join_rejected.rpc_id(sender, capability_problem)
		return
	var build: String = str(identity.get("build_version", ""))
	# A stale beacon must not silently authorize a different host build.
	if not build.is_empty() and str(identity.get("accepted_host_version", "")) != Constants.BUILD_VERSION:
		_rpc_join_rejected.rpc_id(sender, "Host build is %s. Refresh the server list and join again to review compatibility." % Constants.BUILD_VERSION)
		return
	var entry: Dictionary = _make_peer_entry(sender, player_name,
		Role.PLAYER if requested_role == Role.PLAYER else Role.SPECTATOR,
		deck_ids, guild, str(identity.get("pic", "")), str(identity.get("board_background", "none")))
	entry["build_version"] = build
	entry.merge(BuildIdentity.normalize(identity))
	if identity.get("capabilities") is Array:
		entry["capabilities"] = (identity["capabilities"] as Array).duplicate()
	if not mod_identity.is_empty():
		entry["mod"] = mod_identity.duplicate(true)
	_pending_peers[sender] = entry
	if build != Constants.BUILD_VERSION:
		version_confirmation_required.emit(sender, player_name, build)
	else:
		resolve_version_check(sender, true)

## Called only by the local host's compatibility prompt. Pending peers cannot occupy a seat,
## send gameplay actions, or enter a live match until the host accepts.
func resolve_version_check(sender: int, allow: bool) -> void:
	if role != Role.HOST or not _pending_peers.has(sender):
		return
	var entry: Dictionary = _pending_peers[sender]
	_pending_peers.erase(sender)
	version_check_finished.emit(sender)
	if not allow:
		_rpc_join_rejected.rpc_id(sender, "The host declined the build-version mismatch.")
		return
	var requested_role: int = int(entry["role"])
	var final_role: int = requested_role
	if requested_role == Role.PLAYER and (has_player_slot_filled() or _match_in_progress):
		final_role = Role.SPECTATOR
	entry["role"] = final_role
	_peers[sender] = entry
	if final_role != requested_role:
		_rpc_role_assigned.rpc_id(sender, final_role)
	_broadcast_lobby()
	_emit_player_slot()
	if _tournament_in_progress:
		_rpc_start_tournament.rpc_id(sender, _active_tournament_config)
	elif _match_in_progress:
		_rpc_start_match.rpc_id(sender, _viewer_match_config(_active_match_config))

static func decode_identity(payload: String) -> Dictionary:
	if payload.begins_with("{"):
		var parsed: Variant = JSON.parse_string(payload)
		if parsed is Dictionary:
			return parsed
	return {"pic": payload, "build_version": ""}

static func build_label(version: String) -> String:
	return version if not version.is_empty() else "Unknown (older build)"

static func compatibility_warning(host_build: String, client_build: String) -> String:
	return "Server build: %s\nClient build: %s\n\nDifferent or unknown game versions may use different engine and keyword rules, causing unintended gameplay effects or disconnects. Continue anyway?" % [
		build_label(host_build), build_label(client_build)]

## Client -> Host. Updates a peer's ready flag.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_ready(ready: bool) -> void:
	if role != Role.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if _peers.has(sender):
		(_peers[sender] as Dictionary)["ready"] = ready
		_broadcast_lobby()

## Client -> Host. A lobby peer picked a different saved deck (DECK SELECT); update the roster
## entry the match config / tournament entrants are built from. Role and ready state stay
## untouched — this deliberately does NOT re-run _rpc_register's seat logic, because a re-register
## from the seated PLAYER would demote them to SPECTATOR (their own presence already fills the
## seat has_player_slot_filled() checks). No roster broadcast: decks never ride the roster.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_update_deck(deck_ids: Array, guild: int, picture: String = "") -> void:
	if role != Role.HOST:
		return
	if not mod_identity.is_empty() and (deck_ids.is_empty() or not picture in deck_ids):
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peers.has(sender):
		return
	var entry: Dictionary = _peers[sender]
	entry["deck_ids"] = deck_ids.duplicate()
	entry["guild"] = guild
	entry["pic"] = picture

## Host -> Clients. The canonical roster, rebuilt and pushed on every change.
@rpc("authority", "call_remote", "reliable")
func _rpc_lobby(roster: Array) -> void:
	for entry: Dictionary in roster:
		if int(entry.get("id", 0)) == 1:
			if not BuildIdentity.same_mod({"mod": mod_identity}, entry):
				connection_failed.emit(mod_mismatch_message(entry))
				leave()
				return
			var capability_problem: String = BuildIdentity.capability_error(mod_identity, entry)
			if not capability_problem.is_empty():
				connection_failed.emit(capability_problem)
				leave()
				return
	lobby_roster = _localize_roster(roster)
	# Keep our own role in sync with the host's view. In a tournament the leader promotes a
	# contestant SPECTATOR -> PLAYER for their match (and back), and the roster is the channel
	# that change rides — so a client reads its current role straight off its own entry.
	for entry: Dictionary in lobby_roster:
		if bool(entry.get("is_local", false)):
			role = int(entry.get("role", role))
			break
	lobby_changed.emit(lobby_roster)

## Host -> one Client. The host changed our requested role (e.g. PLAYER -> SPECTATOR).
@rpc("authority", "call_remote", "reliable")
func _rpc_role_assigned(assigned_role: int) -> void:
	role = assigned_role

## Host -> one Client. Join refused before entering the lobby.
@rpc("authority", "call_remote", "reliable")
func _rpc_join_rejected(reason: String) -> void:
	connection_failed.emit(reason)
	leave()

## Host -> Clients. The match is starting; everyone transitions into the battle scene.
@rpc("authority", "call_remote", "reliable")
func _rpc_start_match(config: Dictionary) -> void:
	if not BuildIdentity.same_mod({"mod": mod_identity}, config):
		connection_failed.emit(mod_mismatch_message(config))
		leave()
		return
	var capability_problem: String = BuildIdentity.capability_error(mod_identity, config)
	if not capability_problem.is_empty():
		connection_failed.emit(capability_problem)
		leave()
		return
	match_starting.emit(config)

# ---------------------------------------------------------------------------
# Host-side helpers
# ---------------------------------------------------------------------------

## Pushes the current roster to all clients and emits it locally (host UI).
func _broadcast_lobby() -> void:
	var roster: Array = _build_roster()
	lobby_roster = _localize_roster(roster)
	if role == Role.HOST and multiplayer.has_multiplayer_peer():
		for id: int in get_viewer_peer_ids():
			_rpc_lobby.rpc_id(id, roster)
	lobby_changed.emit(lobby_roster)

## Builds the wire roster (no per-recipient `is_local` flag — that's added on receipt).
func _build_roster() -> Array:
	var roster: Array = []
	# Host first, then others by ascending peer id for a stable display order.
	var ids: Array = _peers.keys()
	ids.sort()
	for id: int in ids:
		var p: Dictionary = _peers[id]
		var entry: Dictionary = {
			"id": int(p.get("id", id)),
			"name": String(p.get("name", "Player")),
			"role": int(p.get("role", Role.SPECTATOR)),
			"ready": bool(p.get("ready", false)),
			"build_version": str(p.get("build_version", "")),
			"build_os": str(p.get("build_os", "")),
			"build_arch": str(p.get("build_arch", "")),
		}
		if p.get("capabilities") is Array:
			entry["capabilities"] = (p["capabilities"] as Array).duplicate()
		if not mod_identity.is_empty():
			entry["mod"] = mod_identity.duplicate(true)
		roster.append(entry)
	return roster

## Stamps each roster entry with whether it is the local peer (by unique id).
func _localize_roster(roster: Array) -> Array:
	var local_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1
	var out: Array = []
	for entry: Dictionary in roster:
		var e: Dictionary = entry.duplicate()
		e["is_local"] = int(e.get("id", -1)) == local_id
		out.append(e)
	return out

func _emit_player_slot() -> void:
	if role == Role.HOST:
		player_slot_changed.emit(has_player_slot_filled())

func _make_peer_entry(id: int, player_name: String, peer_role: int, deck_ids: Array, guild: int,
		pic: String = "", board_background: String = "none") -> Dictionary:
	return {
		"id": id,
		"name": player_name,
		"role": peer_role,
		"ready": false,
		"deck_ids": deck_ids.duplicate(),
		"guild": guild,
		"pic": pic,
		"board_background": board_background,
	}

func _start_advertising(in_progress: bool = false) -> void:
	if discovery == null:
		return
	var info: Dictionary = {
		"name": server_name,
		"port": GAME_PORT,
		"players": _count_connected(),
		"max_players": 2,
		"in_progress": in_progress,
	}
	if not mod_identity.is_empty():
		info["mod"] = mod_identity.duplicate(true)
	if in_progress:
		discovery.update_advertising(info)
	else:
		discovery.start_advertising(info)

## Counts players occupying a play seat (host + the one PLAYER); spectators don't count.
func _count_connected() -> int:
	var n: int = 0
	for id: int in _peers:
		var r: int = int((_peers[id] as Dictionary).get("role", Role.SPECTATOR))
		if r == Role.HOST or r == Role.PLAYER:
			n += 1
	return n

## Assembles the config both sides use to spin up the match. The host owns this — it knows
## both decks (its own + the registered PLAYER's). The `seed` is included so the follow-up
## sync work can make the shuffle/coin-flip deterministic across peers (see net_match_bridge).
func _build_match_config() -> Dictionary:
	var opponent: Dictionary = _find_player_peer()
	var rules_data: Dictionary = match_rules if not match_rules.is_empty() else TCGMatchRules.standard().to_dict()
	var config: Dictionary = {
		"protocol": PROTOCOL_VERSION,
		"capabilities": BuildIdentity.STANDARD_REQUIRED_CAPABILITIES.duplicate(),
		"seed": randi(),
		"board_theme": "parchment",
		"host_name": local_player_name,
		"host_deck_ids": _local_deck_ids.duplicate(),
		"host_guild": _local_guild,
		"host_pic": _local_pic,
		"host_board_background": _local_board_background,
		"client_name": String(opponent.get("name", "Opponent")),
		"client_deck_ids": (opponent.get("deck_ids", []) as Array).duplicate(),
		"client_guild": int(opponent.get("guild", 0)),
		"client_pic": String(opponent.get("pic", "")),
		"client_board_background": String(opponent.get("board_background", "none")),
		"match_rules": rules_data.duplicate(true),
	}
	if not mod_identity.is_empty():
		config.erase("capabilities")
		config["mod"] = mod_identity.duplicate(true)
		config["host_peer_id"] = 1
		config["client_peer_id"] = int(opponent.get("id", 0))
	return config

func _connected_capability_error() -> String:
	for id: int in _peers:
		var problem: String = BuildIdentity.capability_error(mod_identity, _peers[id])
		if not problem.is_empty():
			return problem
	return ""

## The alternate engine sends only recipient snapshots; shuffle state and both deck lists
## remain on the host. Standard-game match config retains its existing wire contract.
func _viewer_match_config(config: Dictionary) -> Dictionary:
	var view: Dictionary = config.duplicate(true)
	if not mod_identity.is_empty():
		for key: String in ["seed", "host_deck_ids", "client_deck_ids", "match_rules"]:
			view.erase(key)
	return view

func mod_mismatch_message(other: Dictionary) -> String:
	var remote: Dictionary = BuildIdentity.mod_info(other)
	var expected: String = str(mod_identity.get("name", "Icons & Minions"))
	var actual: String = str(remote.get("name", "Icons & Minions"))
	return "Different game rules: this screen uses %s (%s), the other peer uses %s (%s). Open the matching game and mod version before joining." % [expected,
		str(mod_identity.get("version", "standard")), actual, str(remote.get("version", "standard"))]

func _find_player_peer() -> Dictionary:
	for id: int in _peers:
		var p: Dictionary = _peers[id]
		if int(p.get("role", Role.NONE)) == Role.PLAYER:
			return p
	return {}

# ---------------------------------------------------------------------------
# Tournament leader helpers (host authority)
# ---------------------------------------------------------------------------

## Host-only: every connected contestant (all non-host peers, whatever their current role). The
## leader seeds the bracket from these, then assigns two of them to play each match.
func get_contestant_ids() -> Array:
	var ids: Array = []
	if role != Role.HOST:
		return ids
	for id: int in _peers:
		if id != 1:
			ids.append(id)
	ids.sort()
	return ids

## Host-only: a connected peer's handshake fields by id (for building bracket entrants / match
## configs). Empty/defaults when unknown.
func peer_name(id: int) -> String:
	return String((_peers.get(id, {}) as Dictionary).get("name", "Contestant"))

func local_deck_ids() -> Array:
	return _local_deck_ids.duplicate()

func peer_deck_ids(id: int) -> Array:
	return ((_peers.get(id, {}) as Dictionary).get("deck_ids", []) as Array).duplicate()

func peer_guild(id: int) -> int:
	return int((_peers.get(id, {}) as Dictionary).get("guild", 0))

func peer_pic(id: int) -> String:
	return String((_peers.get(id, {}) as Dictionary).get("pic", ""))

func peer_board_background(id: int) -> String:
	return String((_peers.get(id, {}) as Dictionary).get("board_background", "none"))

## Host-only: seats exactly two contestants as the active PLAYERs for the current match and
## returns everyone else to SPECTATOR. Broadcasting the roster carries the role change to each
## client (see _rpc_lobby), lighting up the play UI for the two seated peers and spectator mode
## for the rest. Pass (0, 0) to clear the active pairing (all contestants back to spectator).
func assign_match_players(id_a: int, id_b: int) -> void:
	if role != Role.HOST:
		return
	for id: int in _peers:
		if id == 1:
			continue
		var seated: bool = id == id_a or id == id_b
		(_peers[id] as Dictionary)["role"] = Role.PLAYER if seated else Role.SPECTATOR
	_broadcast_lobby()

## Host-only: clears the active pairing — every contestant back to spectator.
func clear_active_players() -> void:
	assign_match_players(0, 0)

# ---------------------------------------------------------------------------
# Static helpers
# ---------------------------------------------------------------------------

## A DeckDefinition's card ids as the wire-friendly Array of Strings the handshake carries.
## Shared by the browser (host/join time) and the lobby's DECK SELECT so the two derive the
## payload identically.
static func deck_ids_of(deck: DeckDefinition) -> Array:
	var ids: Array = []
	if deck == null:
		return ids
	for cid: StringName in deck.card_ids:
		ids.append(String(cid))
	return ids

## The deck's representative guild (its most common card faction), for board theming/identity.
static func deck_guild_of(deck: DeckDefinition) -> int:
	var counts: Dictionary = {}
	if deck != null:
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

## Human-readable label for a Role value (UI).
static func role_label(r: int) -> String:
	match r:
		Role.HOST:
			return "Host"
		Role.PLAYER:
			return "Player"
		Role.SPECTATOR:
			return "Spectator"
		_:
			return "—"
