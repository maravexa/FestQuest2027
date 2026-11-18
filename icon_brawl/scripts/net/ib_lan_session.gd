extends Node
## One ENet peer per Brawl lobby, isolated from the project's other multiplayer trees.

signal changed
signal launch_requested(config: Dictionary)
signal interrupted(message: String)

const InputStream = preload("res://icon_brawl/scripts/net/ib_lan_input.gd")
const PORT := 27137
const PROTOCOL := 2
const STAGES := {
	&"ib_skybridge": preload("res://icon_brawl/data/stages/ib_skybridge.tres"),
	&"ib_flatform": preload("res://icon_brawl/data/stages/ib_flatform.tres"),
	&"ib_crucible": preload("res://icon_brawl/data/stages/ib_crucible.tres"),
}
const CONNECT_TIMEOUT_MS := 8000
const HOST := 1

enum State { CLOSED, HOSTING, CONNECTING, LOBBY, LOADING, PLAYING, FINISHED }

var state := State.CLOSED
var hosting := false
var peer_id := 0
var local_card := ""
var guest_card := ""
var message := ""
var remote_input := InputStream.new()
var _outgoing := InputStream.new()
var _api := SceneMultiplayer.new()
var _transport: ENetMultiplayerPeer
var _match: Control
var _stage_id := &"ib_skybridge"
var _quick := false
var _host_card := ""
var _attempt_expires := 0
var _lobby_expires := 0
var _last_lobby_message_ms := -1000
var _cards: Dictionary = {}


func _ready() -> void:
	process_physics_priority = -100
	get_tree().set_multiplayer(_api, get_path())
	_api.peer_connected.connect(_peer_connected)
	_api.peer_disconnected.connect(_peer_disconnected)
	_api.connected_to_server.connect(_connected)
	_api.connection_failed.connect(_connection_failed)
	_api.server_disconnected.connect(_connection_failed)


func _exit_tree() -> void:
	_drop_transport()
	get_tree().set_multiplayer(null, get_path())


static func core_card(card: CardDefinition) -> bool:
	return card != null and card.card_class == Constants.CardClass.ICON and card.season == Constants.Season.S25 \
		and card.resource_path.begins_with("res://shared/data/cards/s25/")


func _build_card_index() -> void:
	_cards.clear()
	for card: CardDefinition in CardDatabase.get_all_cards():
		if core_card(card):
			_cards[str(card.id)] = card


func host(card_id: String, stage_id: StringName, quick: bool, port := PORT) -> void:
	close()
	_build_card_index()
	if not _cards.has(card_id) or stage_id not in STAGES:
		_status("Select a built-in Season 25 fighter and stage.")
		return
	var enet := ENetMultiplayerPeer.new()
	var error := enet.create_server(port, 1, 2)
	if error != OK:
		_status("Could not host on UDP %d · %s" % [port, error_string(error)])
		return
	_transport = enet
	_api.multiplayer_peer = _transport
	hosting = true
	local_card = card_id
	_stage_id = stage_id
	_quick = quick
	state = State.HOSTING
	_status("Waiting for one guest · UDP %d" % port)


func join(address: String, card_id: String, port := PORT) -> void:
	close()
	_build_card_index()
	if not address.is_valid_ip_address() or not _cards.has(card_id):
		_status("Enter the host's IP address and select a built-in Season 25 fighter.")
		return
	var enet := ENetMultiplayerPeer.new()
	var error := enet.create_client(address, port, 2)
	if error != OK:
		_status("Could not join · %s" % error_string(error))
		return
	_transport = enet
	_api.multiplayer_peer = _transport
	local_card = card_id
	_attempt_expires = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	state = State.CONNECTING
	_status("Connecting…")


func close(next_message := "") -> void:
	_drop_transport()
	state = State.CLOSED
	hosting = false
	peer_id = 0
	guest_card = ""
	_host_card = ""
	_match = null
	_attempt_expires = 0
	_lobby_expires = 0
	_last_lobby_message_ms = -1000
	remote_input = InputStream.new()
	_outgoing = InputStream.new()
	_status(next_message)


func _drop_transport() -> void:
	var peer := _transport
	_transport = null
	_api.multiplayer_peer = null
	if peer != null:
		peer.close()


func _status(value: String) -> void:
	message = value
	changed.emit()


func _peer_connected(id: int) -> void:
	if not hosting or state != State.HOSTING or id == HOST:
		return
	peer_id = id
	_limit_timeout(id)
	_lobby_expires = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS


func _connected() -> void:
	if hosting or state != State.CONNECTING:
		return
	peer_id = HOST
	_limit_timeout(HOST)
	_offer.rpc_id(HOST, PROTOCOL, local_card)


func _limit_timeout(id: int) -> void:
	var connection := _transport.get_peer(id)
	if connection != null:
		connection.set_timeout(12, 2000, 6000)


func _peer_disconnected(id: int) -> void:
	if _transport == null or id != peer_id:
		return
	if hosting and state in [State.HOSTING, State.LOBBY]:
		peer_id = 0
		guest_card = ""
		_lobby_expires = 0
		_last_lobby_message_ms = -1000
		state = State.HOSTING
		_status("Guest left. Waiting for a new guest.")
		return
	_connection_failed()


func _connection_failed() -> void:
	if _transport == null:
		return
	var during_match := state == State.LOADING or state == State.PLAYING
	var reason := "LAN connection lost." if during_match else "Disconnected from the LAN lobby."
	close(reason)
	if during_match:
		interrupted.emit(reason)


func fighter_name(id: String) -> String:
	var card: CardDefinition = _cards.get(id)
	return card.card_name if card != null else ""


@rpc("any_peer", "call_remote", "reliable")
func _offer(version: int, card_id: String) -> void:
	if not hosting or state != State.HOSTING or _api.get_remote_sender_id() != peer_id or peer_id <= HOST:
		return
	var now := Time.get_ticks_msec()
	if now - _last_lobby_message_ms < 200:
		return
	_last_lobby_message_ms = now
	if version != PROTOCOL or card_id.length() > 80 or not _cards.has(card_id):
		_refuse.rpc_id(peer_id, "The host requires a matching Brawl build and a built-in Season 25 fighter.")
		return
	guest_card = card_id
	state = State.LOBBY
	_lobby_expires = 0
	_admit.rpc_id(peer_id, PROTOCOL, local_card)
	_status("Guest ready · %s" % fighter_name(guest_card))


@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	if not hosting and state == State.CONNECTING:
		close(reason.left(160))


@rpc("authority", "call_remote", "reliable")
func _admit(version: int, host_card: String) -> void:
	if hosting or state != State.CONNECTING:
		return
	if version != PROTOCOL or host_card.length() > 80 or not _cards.has(host_card):
		close("The host is using a different Brawl build or fighter catalogue.")
		return
	state = State.LOBBY
	_host_card = host_card
	_attempt_expires = 0
	_status("Joined %s · Waiting for the host to start." % fighter_name(host_card))


func start() -> void:
	if not hosting or state != State.LOBBY:
		return
	state = State.LOADING
	_lobby_expires = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	launch_requested.emit(_config(local_card, guest_card, 0))
	if is_instance_valid(_match):
		_prepare.rpc_id(peer_id, local_card, guest_card, String(_stage_id), _quick, _stage_signature(_stage_id))


@rpc("authority", "call_remote", "reliable")
func _prepare(host_card: String, my_card: String, stage_id: String, quick: bool, stage_signature: String) -> void:
	if hosting or state != State.LOBBY:
		return
	if host_card != _host_card or my_card != local_card or stage_id.length() > 16 or StringName(stage_id) not in STAGES:
		close("The host offered an incompatible fighter or stage.")
		return
	if stage_signature != _stage_signature(StringName(stage_id)):
		close("The host offered an incompatible fighter or stage.")
		return
	_stage_id = StringName(stage_id)
	_quick = quick
	state = State.LOADING
	_lobby_expires = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	launch_requested.emit(_config(host_card, my_card, 1))
	if is_instance_valid(_match):
		_ready_to_play.rpc_id(HOST)


func _config(host_card: String, joining_card: String, seat: int) -> Dictionary:
	return {
		"fighter_id": host_card, "opponent_id": joining_card, "stage_id": _stage_id,
		"stocks": 1 if _quick else 3, "time_limit": 60 if _quick else 180,
		"lan_session": self, "lan_seat": seat,
	}


static func _stage_signature(id: StringName) -> String:
	var stage: IBStageDef = STAGES[id]
	return var_to_bytes([stage.platforms, stage.pass_through, stage.blast_min, stage.blast_max, stage.respawn_center]).hex_encode().sha256_text()


func attach_match(value: Control) -> void:
	_match = value


@rpc("any_peer", "call_remote", "reliable")
func _ready_to_play() -> void:
	if hosting and state == State.LOADING and _api.get_remote_sender_id() == peer_id and is_instance_valid(_match):
		_play.rpc_id(peer_id)
		_begin_play()


@rpc("authority", "call_remote", "reliable")
func _play() -> void:
	if not hosting and state == State.LOADING and is_instance_valid(_match):
		_begin_play()


func _begin_play() -> void:
	state = State.PLAYING
	_lobby_expires = 0
	_match.lan_begin()


func _physics_process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if state == State.CONNECTING and now > _attempt_expires:
		close("Could not reach the host. Check the IP address and Wi-Fi connection.")
	elif _lobby_expires > 0 and now > _lobby_expires:
		if state == State.LOADING:
			_connection_failed()
		elif hosting and state == State.HOSTING and peer_id > HOST:
			_transport.disconnect_peer(peer_id)
			_peer_disconnected(peer_id)
	if state == State.PLAYING and not hosting and is_instance_valid(_match):
		_receive_input.rpc_id(HOST, _outgoing.encode(_match.lan_accepts_local_input()))


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _receive_input(packet: PackedInt32Array) -> void:
	if hosting and state == State.PLAYING and _api.get_remote_sender_id() == peer_id:
		remote_input.accept(packet, Time.get_ticks_msec(), Engine.get_physics_frames())


func send_snapshot(snapshot: Array) -> void:
	if hosting and state == State.PLAYING:
		_receive_snapshot.rpc_id(peer_id, snapshot)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_snapshot(snapshot: Array) -> void:
	if not hosting and state == State.PLAYING and is_instance_valid(_match):
		_match.lan_apply_snapshot(snapshot)


func send_feedback(kind: int, position: Vector3, element: int, counter: bool, cues: Dictionary) -> void:
	if hosting and state == State.PLAYING:
		_feedback.rpc_id(peer_id, kind, position, element, counter, cues)


@rpc("authority", "call_remote", "reliable", 2)
func _feedback(kind: int, position: Vector3, element: int, counter: bool, cues: Dictionary) -> void:
	if not hosting and state == State.PLAYING and is_instance_valid(_match):
		_match.lan_present_feedback(kind, position, element, counter, cues)


func finish(winner: int, reason: String, snapshot: Array) -> void:
	if hosting and state == State.PLAYING:
		_finish.rpc_id(peer_id, winner, reason, snapshot)
		state = State.FINISHED


@rpc("authority", "call_remote", "reliable")
func _finish(winner: int, reason: String, snapshot: Array) -> void:
	if not hosting and state == State.PLAYING and is_instance_valid(_match):
		state = State.FINISHED
		_match.lan_apply_snapshot(snapshot, true)
		_match.lan_finish(winner, reason.left(80))
