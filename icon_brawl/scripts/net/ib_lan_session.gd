extends Node
## Brawl uses the shared LAN discovery/browser and a separate real-time protocol.
## The host owns seat assignment, fixed-tick input, stocks and the round result.

signal changed
signal launch_requested(config: Dictionary)
signal interrupted(message: String)

const Roster = preload("res://icon_brawl/data/ib_fighter_roster.gd")
const InputStream = preload("res://icon_brawl/scripts/net/ib_lan_input.gd")
const PORT := 27137
const DISCOVERY_PORT := 27138
const DISCOVERY_SCRIPT := "res://icons_tcg/scripts/net/lan_discovery.gd"
const PROTOCOL := 4
const SERVICE_TAG := "FQ27-BRAWL-LAN-%d" % PROTOCOL
const MAX_PLAYERS := 4
const HOST := 1
const CONNECTION_MS := 8000
const STAGES := {
	&"ib_skybridge": preload("res://icon_brawl/data/stages/ib_skybridge.tres"),
	&"ib_flatform": preload("res://icon_brawl/data/stages/ib_flatform.tres"),
	&"ib_crucible": preload("res://icon_brawl/data/stages/ib_crucible.tres"),
}

enum State { CLOSED, HOSTING, CONNECTING, LOBBY, LOADING, PLAYING, FINISHED }

var state := State.CLOSED
var hosting := false
var local_card := ""
var message := ""
var lobby_cards: Array[String] = []
var _guests: Dictionary = {}
var _pending: Dictionary = {}
var _ready_guests: Dictionary = {}
var _seats: Array[int] = []
var _remote_inputs: Dictionary = {}
var _outgoing := InputStream.new()
var _api := SceneMultiplayer.new()
var _transport: ENetMultiplayerPeer
var _advertiser: Node
var _match: Control
var _stage_id := &"ib_skybridge"
var _quick := false
var _deadline := 0
var _cards: Dictionary = {}
var _port := PORT


func _ready() -> void:
	process_physics_priority = -100
	_api.server_relay = false
	get_tree().set_multiplayer(_api, get_path())
	_api.peer_connected.connect(_peer_connected)
	_api.peer_disconnected.connect(_peer_disconnected)
	_api.connected_to_server.connect(_connected)
	_api.connection_failed.connect(_connection_failed)
	_api.server_disconnected.connect(_connection_failed)
	if ResourceLoader.exists(DISCOVERY_SCRIPT):
		_advertiser = load(DISCOVERY_SCRIPT).new()
		configure_discovery(_advertiser)
		add_child(_advertiser)


func _exit_tree() -> void:
	_drop_transport()
	get_tree().set_multiplayer(null, get_path())


static func configure_discovery(discovery: Node) -> void:
	discovery.discovery_port = DISCOVERY_PORT
	discovery.service_tag = SERVICE_TAG


func _build_card_index() -> void:
	_cards.clear()
	for card: CardDefinition in Roster.core_icons():
		_cards[str(card.id)] = card


func host(card_id: String, stage_id: StringName, quick: bool, port := PORT) -> void:
	close()
	_build_card_index()
	if not _cards.has(card_id) or stage_id not in STAGES:
		_status("Select a built-in Season 25 fighter and stage.")
		return
	var enet := ENetMultiplayerPeer.new()
	var error := enet.create_server(port, MAX_PLAYERS - 1, 2)
	if error != OK:
		_status("Could not host on UDP %d · %s" % [port, error_string(error)])
		return
	_transport = enet
	_api.multiplayer_peer = _transport
	hosting = true
	local_card = card_id
	_stage_id = stage_id
	_quick = quick
	_port = port
	state = State.HOSTING
	lobby_cards = [local_card]
	if _advertiser != null:
		_advertiser.start_advertising(_beacon())
	_publish_lobby()


func join(address: String, card_id: String, port := PORT) -> void:
	close()
	_build_card_index()
	if not address.is_valid_ip_address() or not _cards.has(card_id) or port < 1 or port > 65535:
		_status("Select a built-in Season 25 fighter and a server or valid IP address.")
		return
	var enet := ENetMultiplayerPeer.new()
	var error := enet.create_client(address, port, 2)
	if error != OK:
		_status("Could not join · %s" % error_string(error))
		return
	_transport = enet
	_api.multiplayer_peer = _transport
	local_card = card_id
	_deadline = Time.get_ticks_msec() + CONNECTION_MS
	state = State.CONNECTING
	_status("Connecting…")


func close(next_message := "") -> void:
	_drop_transport()
	state = State.CLOSED
	hosting = false
	_guests.clear()
	_pending.clear()
	_seats.clear()
	_ready_guests.clear()
	_remote_inputs.clear()
	_match = null
	_deadline = 0
	lobby_cards.clear()
	_outgoing = InputStream.new()
	_status(next_message)


func _drop_transport() -> void:
	if is_instance_valid(_advertiser):
		_advertiser.stop()
	var peer := _transport
	_transport = null
	_api.multiplayer_peer = null
	if peer != null:
		peer.close()


func _status(value: String) -> void:
	message = value
	changed.emit()


func _beacon() -> Dictionary:
	return {"name": "%s · Icon Brawl" % ProfileMgr.get_username(), "port": _port,
		"players": lobby_cards.size(), "max_players": MAX_PLAYERS,
		"in_progress": state in [State.LOADING, State.PLAYING, State.FINISHED]}


func _publish_lobby() -> void:
	lobby_cards = [local_card]
	for card: String in _guests.values():
		lobby_cards.append(card)
	state = State.HOSTING if _guests.is_empty() else State.LOBBY
	for id: int in _guests:
		_receive_lobby.rpc_id(id, lobby_cards)
	if _advertiser != null:
		_advertiser.update_advertising(_beacon())
	_status("Waiting for at least one guest." if _guests.is_empty() else "%d / %d fighters ready" % [lobby_cards.size(), MAX_PLAYERS])


func _peer_connected(id: int) -> void:
	if not hosting or id == HOST:
		return
	if state not in [State.HOSTING, State.LOBBY]:
		_transport.disconnect_peer(id)
		return
	_limit_timeout(id)
	_pending[id] = Time.get_ticks_msec() + CONNECTION_MS


func _connected() -> void:
	if not hosting and state == State.CONNECTING:
		_limit_timeout(HOST)
		_offer.rpc_id(HOST, PROTOCOL, local_card)


func _limit_timeout(id: int) -> void:
	var connection := _transport.get_peer(id)
	if connection != null:
		connection.set_timeout(12, 2000, 6000)


func _peer_disconnected(id: int) -> void:
	if _transport == null or not hosting:
		return
	_pending.erase(id)
	if not _guests.erase(id):
		return
	match state:
		State.HOSTING, State.LOBBY:
			_publish_lobby()
		State.LOADING:
			_abort_round("A guest disconnected before the round started.")
		State.PLAYING:
			if _seats.size() == 2:
				_abort_round("The guest disconnected.")
			elif is_instance_valid(_match):
				_match.lan_drop_seat(_seats.find(id))


func _connection_failed() -> void:
	if _transport == null:
		return
	if state in [State.LOADING, State.PLAYING]:
		_abort_round("The host disconnected.")
	else:
		close("Disconnected from the LAN lobby.")


func _abort_round(reason: String) -> void:
	close(reason)
	interrupted.emit(reason)


func fighter_name(id: String) -> String:
	var card: CardDefinition = _cards.get(id)
	return card.card_name if card != null else ""


@rpc("any_peer", "call_remote", "reliable")
func _offer(version: int, card_id: String) -> void:
	var id := _api.get_remote_sender_id()
	if not hosting or state not in [State.HOSTING, State.LOBBY] or not _pending.has(id):
		return
	if version != PROTOCOL or card_id.length() > 80 or not _cards.has(card_id):
		_refuse.rpc_id(id, "The host requires a matching Brawl build and a built-in Season 25 fighter.")
		return
	_pending.erase(id)
	_guests[id] = card_id
	_admit.rpc_id(id, PROTOCOL)
	_publish_lobby()


@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	if not hosting and state == State.CONNECTING:
		close(reason.left(160))


@rpc("authority", "call_remote", "reliable")
func _admit(version: int) -> void:
	if hosting or state != State.CONNECTING:
		return
	if version != PROTOCOL:
		close("The host is using a different Brawl protocol.")
		return
	state = State.LOBBY
	_deadline = 0
	_status("Joined · Waiting for the host to start.")


@rpc("authority", "call_remote", "reliable")
func _receive_lobby(cards: Array[String]) -> void:
	if not hosting and state == State.LOBBY and _valid_cards(cards):
		lobby_cards = cards.duplicate()
		_status("Joined · Waiting for the host to start.")


func start() -> void:
	if not hosting or state != State.LOBBY or _guests.is_empty():
		return
	_seats = [HOST]
	for id: int in _guests:
		_seats.append(id)
		_remote_inputs[id] = InputStream.new()
	state = State.LOADING
	if _advertiser != null:
		_advertiser.update_advertising(_beacon())
	_deadline = Time.get_ticks_msec() + CONNECTION_MS
	launch_requested.emit(_config(0))
	if not is_instance_valid(_match):
		_abort_round("The host could not load the round.")
		return
	for seat: int in range(1, _seats.size()):
		_prepare.rpc_id(_seats[seat], lobby_cards, seat, String(_stage_id), _quick, _stage_signature(_stage_id))


@rpc("authority", "call_remote", "reliable")
func _prepare(cards: Array[String], seat: int, stage_id: String, quick: bool, signature: String) -> void:
	if hosting or state != State.LOBBY:
		return
	if not _valid_cards(cards) or seat < 1 or seat >= cards.size() or cards[seat] != local_card \
		or stage_id.length() > 16 or StringName(stage_id) not in STAGES or signature != _stage_signature(StringName(stage_id)):
		close("The host offered an incompatible roster or stage.")
		return
	lobby_cards = cards.duplicate()
	_stage_id = StringName(stage_id)
	_quick = quick
	state = State.LOADING
	_deadline = Time.get_ticks_msec() + CONNECTION_MS
	launch_requested.emit(_config(seat))
	if is_instance_valid(_match):
		_ready_to_play.rpc_id(HOST)


func _valid_cards(cards: Array[String]) -> bool:
	if cards.size() < 2 or cards.size() > MAX_PLAYERS:
		return false
	for id: String in cards:
		if id.length() > 80 or not _cards.has(id):
			return false
	return true


func _config(seat: int) -> Dictionary:
	return {
		"lan_cards": lobby_cards.duplicate(), "stage_id": _stage_id,
		"stocks": 1 if _quick else 3, "time_limit": 60 if _quick else 180,
		"lan_session": self, "lan_seat": seat,
	}


static func _stage_signature(id: StringName) -> String:
	var stage: IBStageDef = STAGES[id]
	return var_to_bytes([stage.platforms, stage.pass_through, stage.blast_min, stage.blast_max, stage.respawn_center]).hex_encode().sha256_text()


func attach_match(value: Control) -> void:
	_match = value


func input_for_seat(seat: int) -> IBPlayerInput:
	return _remote_inputs.get(_seats[seat]) if hosting and seat > 0 and seat < _seats.size() else null


@rpc("any_peer", "call_remote", "reliable")
func _ready_to_play() -> void:
	var id := _api.get_remote_sender_id()
	if not hosting or state != State.LOADING or not _guests.has(id) or not is_instance_valid(_match):
		return
	_ready_guests[id] = true
	if _ready_guests.size() == _guests.size():
		for guest: int in _guests:
			_play.rpc_id(guest)
		_begin_play()


@rpc("authority", "call_remote", "reliable")
func _play() -> void:
	if not hosting and state == State.LOADING and is_instance_valid(_match):
		_begin_play()


func _begin_play() -> void:
	state = State.PLAYING
	_deadline = 0
	_match.lan_begin()


func _physics_process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _deadline > 0 and now > _deadline:
		if state == State.CONNECTING:
			close("Could not reach the host. Check the network and try again.")
		elif state == State.LOADING:
			_abort_round("A player did not load the round in time.")
	if hosting:
		for id: int in _pending.keys():
			if now >= int(_pending[id]):
				_pending.erase(id)
				_transport.disconnect_peer(id)
	elif state == State.PLAYING and is_instance_valid(_match):
		_receive_input.rpc_id(HOST, _outgoing.encode(_match.lan_accepts_local_input()))


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _receive_input(packet: PackedInt32Array) -> void:
	var id := _api.get_remote_sender_id()
	if hosting and state == State.PLAYING and _guests.has(id):
		_remote_inputs[id].accept(packet, Time.get_ticks_msec(), Engine.get_physics_frames())


func send_snapshot(snapshot: Array) -> void:
	if hosting and state == State.PLAYING:
		for id: int in _guests:
			_receive_snapshot.rpc_id(id, snapshot)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_snapshot(snapshot: Array) -> void:
	if not hosting and state == State.PLAYING and is_instance_valid(_match):
		_match.lan_apply_snapshot(snapshot)


func send_feedback(kind: int, position: Vector3, element: int, counter: bool, cues: Dictionary) -> void:
	if hosting and state == State.PLAYING:
		for id: int in _guests:
			_feedback.rpc_id(id, kind, position, element, counter, cues)


@rpc("authority", "call_remote", "reliable", 2)
func _feedback(kind: int, position: Vector3, element: int, counter: bool, cues: Dictionary) -> void:
	if not hosting and state == State.PLAYING and is_instance_valid(_match):
		_match.lan_present_feedback(kind, position, element, counter, cues)


func finish(winner: int, reason: String, snapshot: Array) -> void:
	if hosting and state == State.PLAYING:
		for id: int in _guests:
			_finish.rpc_id(id, winner, reason, snapshot)
		state = State.FINISHED


@rpc("authority", "call_remote", "reliable")
func _finish(winner: int, reason: String, snapshot: Array) -> void:
	if not hosting and state == State.PLAYING and is_instance_valid(_match):
		state = State.FINISHED
		_match.lan_apply_snapshot(snapshot, true)
		_match.lan_finish(winner, reason.left(80))
