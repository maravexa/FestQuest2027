## LanDiscovery — UDP broadcast advertise/listen for the Icons & Minions LAN browser.
##
## Two roles, one class:
##   - ADVERTISE (a host): periodically broadcasts a small JSON beacon on the LAN so other
##     players' browsers can find this server. Send-only — it never binds the discovery port.
##   - LISTEN (a browser): binds the discovery port, collects beacons, and exposes a live,
##     de-duplicated, time-pruned list of servers via `servers_updated`.
##
## The connect address for a discovered server is the IP the beacon arrived FROM
## (`get_packet_ip()`), not anything inside the payload — so a host never has to know or
## advertise its own address. The payload carries only descriptive fields (name, ENet game
## port, player counts, in-progress flag) plus a protocol tag used to ignore foreign packets.
##
## Same-machine note: only ONE listener can bind the discovery port per machine, so two
## browsers on the same box can't both scan. Hosting + browsing on one machine is fine (the
## advertiser is send-only). This is a LAN-foundation limitation, acceptable for cross-machine
## play which is the target.
class_name LanDiscovery
extends Node

## Emitted (listen mode) whenever the known-server set changes — a new beacon, an updated
## beacon, or a stale entry pruned. Carries an Array of server Dictionaries, each:
##   { "address": String, "name": String, "port": int, "players": int,
##     "max_players": int, "in_progress": bool }
signal servers_updated(servers: Array)

## UDP port the beacons are broadcast to / listened on. Distinct from the ENet game port.
const DISCOVERY_PORT: int = 9511

## Payload tag. Bumped if the beacon shape changes so old/foreign packets are ignored.
const PROTOCOL_TAG: String = "FQ27-IM-LAN-1"

## Seconds between broadcast beacons (advertise mode).
const BROADCAST_INTERVAL: float = 1.0

## A server is dropped from the browser list if no beacon arrives within this window.
const SERVER_TIMEOUT: float = 4.0

enum Mode { IDLE, ADVERTISE, LISTEN }

var _mode: int = Mode.IDLE
var _udp: PacketPeerUDP = null

## Advertise: the current beacon JSON string, rebuilt whenever info changes.
var _beacon: String = ""
var _broadcast_accum: float = 0.0

## Listen: address(String) -> { ...info, "_last_seen": float (msec) }.
var _servers: Dictionary = {}

func _ready() -> void:
	set_process(false)

# ---------------------------------------------------------------------------
# Advertise (host)
# ---------------------------------------------------------------------------

## Begins broadcasting a beacon describing this server. `info` keys: name, port,
## players, max_players, in_progress. Safe to call repeatedly; restarts cleanly.
func start_advertising(info: Dictionary) -> void:
	stop()
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	_udp.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	_beacon = _build_beacon(info)
	_broadcast_accum = BROADCAST_INTERVAL  # send one immediately on first frame
	_mode = Mode.ADVERTISE
	set_process(true)

## Updates the advertised beacon in place (e.g. player count changed, match started)
## without tearing down the socket. No-op outside advertise mode.
func update_advertising(info: Dictionary) -> void:
	if _mode != Mode.ADVERTISE:
		return
	_beacon = _build_beacon(info)

func _build_beacon(info: Dictionary) -> String:
	var payload: Dictionary = {
		"tag": PROTOCOL_TAG,
		"name": String(info.get("name", "LAN Game")),
		"port": int(info.get("port", 0)),
		"players": int(info.get("players", 1)),
		"max_players": int(info.get("max_players", 2)),
		"in_progress": bool(info.get("in_progress", false)),
	}
	return JSON.stringify(payload)

# ---------------------------------------------------------------------------
# Listen (browser)
# ---------------------------------------------------------------------------

## Begins listening for beacons on the LAN. Clears any previously seen servers.
## Returns OK, or a non-OK Error if the discovery port could not be bound.
func start_listening() -> int:
	stop()
	_udp = PacketPeerUDP.new()
	var err: int = _udp.bind(DISCOVERY_PORT, "*")
	if err != OK:
		push_warning("LanDiscovery: could not bind discovery port %d (err %d)" % [DISCOVERY_PORT, err])
		_udp = null
		return err
	_servers.clear()
	_mode = Mode.LISTEN
	set_process(true)
	return OK

## Forgets all currently-known servers and emits an empty update (browser "Refresh").
func clear_servers() -> void:
	_servers.clear()
	servers_updated.emit([])

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

## Stops whichever mode is active and releases the socket.
func stop() -> void:
	set_process(false)
	if _udp != null:
		_udp.close()
		_udp = null
	_mode = Mode.IDLE
	_beacon = ""
	_broadcast_accum = 0.0

func _exit_tree() -> void:
	stop()

func _process(delta: float) -> void:
	match _mode:
		Mode.ADVERTISE:
			_process_advertise(delta)
		Mode.LISTEN:
			_process_listen()

func _process_advertise(delta: float) -> void:
	_broadcast_accum += delta
	if _broadcast_accum < BROADCAST_INTERVAL:
		return
	_broadcast_accum = 0.0
	if _udp != null and not _beacon.is_empty():
		_udp.put_packet(_beacon.to_utf8_buffer())

func _process_listen() -> void:
	if _udp == null:
		return
	var changed: bool = false
	while _udp.get_available_packet_count() > 0:
		var bytes: PackedByteArray = _udp.get_packet()
		var from_ip: String = _udp.get_packet_ip()
		if _ingest_beacon(bytes, from_ip):
			changed = true
	if _prune_stale():
		changed = true
	if changed:
		servers_updated.emit(_server_list())

## Parses one beacon; stores/updates it keyed by sender IP. Returns true if the set changed.
func _ingest_beacon(bytes: PackedByteArray, from_ip: String) -> bool:
	var text: String = bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	if String(data.get("tag", "")) != PROTOCOL_TAG:
		return false
	var entry: Dictionary = {
		"address": from_ip,
		"name": String(data.get("name", "LAN Game")),
		"port": int(data.get("port", 0)),
		"players": int(data.get("players", 1)),
		"max_players": int(data.get("max_players", 2)),
		"in_progress": bool(data.get("in_progress", false)),
		"_last_seen": float(Time.get_ticks_msec()),
	}
	var prev: Variant = _servers.get(from_ip)
	_servers[from_ip] = entry
	# A brand-new server, or any descriptive field change, is a visible update.
	if prev == null:
		return true
	return not _same_info(prev as Dictionary, entry)

func _prune_stale() -> bool:
	var now: float = float(Time.get_ticks_msec())
	var removed: bool = false
	for addr: String in _servers.keys():
		var seen: float = float((_servers[addr] as Dictionary).get("_last_seen", 0.0))
		if now - seen > SERVER_TIMEOUT * 1000.0:
			_servers.erase(addr)
			removed = true
	return removed

## Compares two beacon entries ignoring the timestamp.
func _same_info(a: Dictionary, b: Dictionary) -> bool:
	for key: String in ["address", "name", "port", "players", "max_players", "in_progress"]:
		if a.get(key) != b.get(key):
			return false
	return true

## The known servers as a clean Array (timestamp field stripped), newest-name order preserved.
func _server_list() -> Array:
	var out: Array = []
	for addr: String in _servers.keys():
		var e: Dictionary = (_servers[addr] as Dictionary).duplicate()
		e.erase("_last_seen")
		out.append(e)
	return out
