extends RefCounted
## Main-thread completed-tick captures; at most one detached storage job is in flight.
signal checkpoint_write_failed(message: String)
const Store = preload("res://shared/persistence/active_session_store.gd")
const Writer = preload("res://empire_icon/scripts/persistence/ei_owned_session_writer.gd")
const ContentIdentity = preload("res://empire_icon/scripts/persistence/ei_content_identity.gd")
const ContentPacket = preload("res://empire_icon/scripts/persistence/ei_content_packet.gd")
const CapturePacket = preload("res://empire_icon/scripts/persistence/ei_capture_packet.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const VERSION := 1
const AUTOSAVE_TICKS := 1800
var profile_id := ""
var session_id := ""
var revision := 0
var context: Dictionary = {}
var has_checkpoint := false
var retired := false
var last_error := ""
var _world: WeakRef
var _store: RefCounted
var _writer: RefCounted
var _last_tick := -1
var _closed := false
var _capture_packet := CapturePacket.new()
var _last_capture_used_packet := false
var last_autosave_timings_usec: Dictionary = {}

static func read_current() -> Dictionary:
	if not ProfileMgr.has_profile(): return {"error": OK, "found": false, "revision": 0}
	return Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon").load_session()

static func config_data(config: Dictionary) -> Dictionary:
	var data := config.duplicate()
	data.erase("recovery")
	var cards: Array = []
	for card: Variant in config.get("hero_deck", []):
		cards.append(str(card.id) if card is CardDefinition else str(card))
	data.hero_deck = cards
	var plain: Dictionary = Store.copy_plain(data)
	return plain.value if plain.ok else {}

static func valid_config(config: Dictionary) -> bool:
	if not config.get("map_id") is String and not config.get("map_id") is StringName: return false
	if EILibrary.get_map(StringName(config.map_id)).is_empty(): return false
	if not _integer(config.get("player_faction")) or not EILibrary.is_known_faction(int(config.player_faction)): return false
	if not config.get("enemy_factions") is Array or config.enemy_factions.is_empty() or config.enemy_factions.size() > 7: return false
	var seen := {str(int(config.player_faction)): true}
	for faction: Variant in config.enemy_factions:
		if not _integer(faction) or not EILibrary.is_known_faction(int(faction)) or seen.has(str(int(faction))): return false
		seen[str(int(faction))] = true
	if not config.get("ai_personalities") is Array or config.ai_personalities.size() != config.enemy_factions.size(): return false
	for personality: Variant in config.ai_personalities:
		if not _integer(personality) or int(personality) < 0 or int(personality) > 4: return false
	if not config.get("hero_deck") is Array or config.hero_deck.size() > 4: return false
	var card_ids: Dictionary = {}
	for card: Variant in config.hero_deck:
		if not card is String or card_ids.has(card): return false
		var definition: CardDefinition = CardDatabase.get_card(StringName(card))
		if definition == null or int(definition.faction) != int(config.player_faction) or definition.card_class != Constants.CardClass.ICON or definition.rarity not in [Constants.Rarity.RARE, Constants.Rarity.EXOTIC]: return false
		card_ids[card] = true
	return bool(Store.copy_plain(config).ok)

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value))

static func validate_loaded(loaded: Dictionary) -> Dictionary:
	if int(loaded.get("error", FAILED)) != OK: return {"ok": false, "error": str(loaded.get("message", "Empire recovery could not be read."))}
	if not bool(loaded.get("found", false)) or not loaded.get("session") is Dictionary: return {"ok": false, "error": "No Empire recovery is available."}
	var record: Dictionary = loaded.session
	var launch: Variant = record.get("context")
	if not launch is Dictionary or launch.get("version") != VERSION or not launch.get("content") is String or str(launch.get("content", "")).is_empty() or launch.get("content") != EIWorld.recovery_content_signature():
		return {"ok": false, "error": "Empire recovery uses unsupported or changed content. Its files have been preserved."}
	if not launch.get("config") is Dictionary or not valid_config(launch.config) or not launch.get("receipt") is Dictionary or not EmpireIconSaveManager.valid_session_receipt(launch.receipt):
		return {"ok": false, "error": "Empire recovery has an invalid launch or profile binding. Its files have been preserved."}
	if record.get("profile_id") != str(ProfileMgr.get_profile_id()) or record.get("session_id") != launch.receipt.run_id or launch.config.map_id != launch.receipt.content_id:
		return {"ok": false, "error": "Empire recovery belongs to a different profile or map."}
	if launch.has("terminal") and (not launch.terminal is Dictionary or launch.terminal.size() != 1 or not launch.terminal.get("won") is bool):
		return {"ok": false, "error": "Empire recovery has an invalid pending result."}
	if not record.get("payload") is Dictionary or not payload_matches_launch(record.payload, launch): return {"ok": false, "error": "Empire world does not match its frozen launch or result. Its files have been preserved."}
	return {"ok": true, "error": ""}

## World rows and receipt must describe the same match, even before candidate adoption.
static func payload_matches_launch(payload: Dictionary, launch: Dictionary, pending_terminal: bool = false) -> bool:
	var config: Dictionary = launch.config
	if payload.get("content") != launch.content or payload.get("player") != config.player_faction or not Store.plain_equal(payload.get("enemies"), config.enemy_factions): return false
	if not Codec._plain_leaf(payload.get("map")): return false
	var map_data: Variant = Codec._unpack(payload.map)
	if not map_data is Dictionary or map_data.get("id") != config.map_id: return false
	if not payload.get("factions") is Array or not payload.get("ai") is Array: return false
	var found_player := false
	for row: Variant in payload.factions:
		if not row is Dictionary or not row.get("fields") is Dictionary: return false
		if row.fields.get("faction") != config.player_faction: continue
		if found_player or row.fields.get("is_player") != true or not Store.plain_equal(row.get("deck"), config.hero_deck): return false
		found_player = true
	if not found_player or payload.ai.size() != config.enemy_factions.size(): return false
	var personalities: Dictionary = {}
	for row: Variant in payload.ai:
		if not row is Dictionary or not row.get("fields") is Dictionary or not _integer(row.get("faction")) or personalities.has(str(int(row.faction))): return false
		personalities[str(int(row.faction))] = row.fields.get("personality")
	for i: int in config.enemy_factions.size():
		if personalities.get(str(int(config.enemy_factions[i]))) != config.ai_personalities[i]: return false
	if not payload.get("over") is bool or not _integer(payload.get("outcome")): return false
	if not pending_terminal:
		if launch.has("terminal"):
			if not payload.over or int(payload.outcome) != (1 if bool(launch.terminal.won) else 0): return false
		elif payload.over or int(payload.outcome) != -1: return false
	return true

static func loaded_is_current(loaded: Dictionary) -> bool:
	var current: Dictionary = read_current()
	return int(current.get("error", FAILED)) == OK and bool(current.get("found", false)) and int(current.get("revision", -1)) == int(loaded.get("revision", -2)) and Store.plain_equal(current.get("session", {}), loaded.get("session", {}))

func attach(world: Node, config: Dictionary, receipt: Dictionary, loaded: Dictionary = {}) -> bool:
	profile_id = str(ProfileMgr.get_profile_id())
	_world = weakref(world)
	_store = Store.new(profile_id, ProfileMgr.get_profile_dir(), "empire_icon")
	_writer = Writer.new(profile_id, ProfileMgr.get_profile_dir(), "empire_icon")
	if not loaded.is_empty():
		var valid := validate_loaded(loaded)
		if not valid.ok: return _fail(str(valid.error))
		if not loaded_is_current(loaded): return _fail("Empire recovery changed while loading; reopen Play to retry.")
		revision = int(loaded.revision)
		context = loaded.session.context.duplicate(true)
		session_id = str(loaded.session.session_id)
		has_checkpoint = true
		_capture_packet.prime(world, loaded.session.payload)
	else:
		var current: Dictionary = _store.load_session()
		if int(current.error) != OK: return _fail(str(current.get("message", "Empire recovery could not be read.")))
		if bool(current.found): return _fail("Resume or explicitly discard the existing Empire match first.")
		revision = int(current.revision)
		context = {"version": VERSION, "content": EIWorld.recovery_content_signature(), "config": config_data(config), "receipt": receipt.duplicate(true)}
		if str(context.content).is_empty() or not valid_config(context.config) or not EmpireIconSaveManager.valid_session_receipt(receipt): return _fail("Invalid Empire launch configuration.")
		session_id = str(receipt.run_id)
	_last_tick = int(world.tick_index)
	return true

func _current() -> bool:
	return not _closed and not retired and ProfileMgr.has_profile() and str(ProfileMgr.get_profile_id()) == profile_id

func _fail(message: String) -> bool:
	last_error = message
	checkpoint_write_failed.emit(message)
	return false

func _accept(result: Dictionary) -> bool:
	if int(result.get("error", FAILED)) != OK: return _fail(str(result.get("message", "Empire checkpoint could not be saved.")))
	revision = int(result.revision)
	has_checkpoint = true
	last_error = ""
	return true

func drain() -> bool:
	return _accept(_writer.finish()) if _writer != null and _writer.has_work() else true

func poll() -> void:
	if _closed: return
	if _writer != null and _writer.has_work() and _writer.is_ready(): _accept(_writer.finish())
	if not _current() or context.has("terminal"): return
	var world: Node = _world.get_ref()
	if not is_instance_valid(world) or not world.simulation_enabled or int(world.tick_index) - _last_tick < AUTOSAVE_TICKS: return
	if _writer.has_work() or not last_error.is_empty(): return
	var began := Time.get_ticks_usec()
	# Fast packets are exact-source adapters. Unknown schemas/subclasses keep
	# the ordinary capture path rather than silently omitting future fields.
	if CapturePacket.supports(world):
		var receipt: Dictionary = EmpireIconSaveManager.snapshot_run_receipt(context.receipt)
		if receipt.is_empty():
			_fail("Empire attempt identity is unavailable.")
			return
		var content_began := Time.get_ticks_usec()
		var content: Dictionary = ContentPacket.capture()
		var content_usec := Time.get_ticks_usec() - content_began
		if content.supported:
			var capture_began := Time.get_ticks_usec()
			var captured: Dictionary = _capture_packet.capture(world)
			var capture_usec := Time.get_ticks_usec() - capture_began
			if captured.supported:
				if not payload_matches_launch(captured.header, context):
					_fail("Empire world cannot be captured with its frozen launch identity.")
					return
				context.receipt = receipt
				var submit_began := Time.get_ticks_usec()
				var result: int = _writer.submit_checkpoint_packet(session_id, captured.bytes, content.bytes, context, revision)
				last_autosave_timings_usec = {"packet": true, "content_capture": content_usec, "world_capture": capture_usec, "submit": Time.get_ticks_usec() - submit_began, "total": Time.get_ticks_usec() - began}
				if result == OK: _last_tick = int(captured.header.tick)
				else: _fail("Empire automatic checkpoint could not start.")
				return
	var payload := _capture()
	if payload.is_empty(): return
	var result: int = _writer.submit_captured_receipt(session_id, payload, context, revision)
	last_autosave_timings_usec = {"packet": false, "total": Time.get_ticks_usec() - began}
	if result == OK: _last_tick = int(world.tick_index)
	else: _fail("Empire automatic checkpoint could not start.")

func _capture() -> Dictionary:
	_last_capture_used_packet = false
	if not _current():
		_fail("Switch back to the Empire match's profile before saving.")
		return {}
	if context.content != ContentIdentity.content_signature():
		_fail("Empire content changed during this match; the previous checkpoint is preserved.")
		return {}
	var receipt: Dictionary = EmpireIconSaveManager.snapshot_run_receipt(context.receipt)
	if receipt.is_empty():
		_fail("Empire attempt identity is unavailable.")
		return {}
	context.receipt = receipt
	var world: Node = _world.get_ref()
	if not is_instance_valid(world): return {}
	var state: Dictionary = {}
	# Reuse the guarded exact-source world adapter after its first canonical prime.
	# Unsupported schemas retain the codec; a supported malformed packet fails closed.
	if has_checkpoint:
		var captured: Dictionary = _capture_packet.capture(world)
		if captured.get("supported", false):
			var resolved: Dictionary = CapturePacket.resolve(captured.bytes)
			if not resolved.ok:
				_fail("Empire could not capture this checkpoint; the previous recovery was preserved.")
				return {}
			state = resolved.payload
			_last_capture_used_packet = true
	if state.is_empty(): state = world.capture_state()
	if state.is_empty() or not payload_matches_launch(state, context, true):
		_fail("Empire world cannot be captured with its frozen launch identity.")
		return {}
	return state

func checkpoint() -> bool:
	if not drain(): return false
	if not _current(): return _fail("Switch back to the Empire match's profile before saving.")
	if context.has("terminal"): return true
	var payload := _capture()
	if payload.is_empty() or not payload_matches_launch(payload, context): return _fail("Empire active checkpoint has an unexpected terminal result.")
	var saved := _accept(_writer.commit_captured_receipt(session_id, payload, context, revision))
	if saved:
		_last_tick = int(_world.get_ref().tick_index)
		# Packet capture already refreshed every guarded metadata/value lane.
		if not _last_capture_used_packet: _capture_packet.prime(_world.get_ref(), payload)
	return saved

## Persist outcome and frozen qualification before progression is allowed to change.
func prepare_terminal(won: bool) -> bool:
	if not drain() or not _current(): return _fail("Switch back to the Empire match's profile before settling.")
	if context.has("terminal"): return bool(context.terminal.won) == won
	var payload := _capture()
	if payload.is_empty(): return false
	var candidate := context.duplicate(true)
	candidate.terminal = {"won": won}
	if not payload_matches_launch(payload, candidate): return _fail("Empire terminal world and result disagree.")
	if not _accept(_store.commit_receipt(session_id, payload, candidate, revision)): return false
	context = candidate
	return true

func settle_terminal() -> Dictionary:
	if not _current() or not context.has("terminal"): return {"saved": false, "error": "Empire result has no current durable checkpoint.", "qualified": false}
	var adopted: Dictionary = EmpireIconSaveManager.adopt_session_receipt(context.receipt, context.terminal)
	if not adopted.ok: return {"saved": false, "error": adopted.error, "qualified": false}
	var result: Dictionary = EmpireIconSaveManager.settle_run(context.receipt, bool(context.terminal.won))
	if not bool(result.saved): return result
	if not retire(): return {"saved": false, "error": "Progress is saved; closing Empire recovery must be retried. " + last_error, "qualified": result.qualified}
	return result

func retire() -> bool:
	if not drain(): return false
	if retired: return true
	if not _current(): return false
	if not _accept(_store.retire(session_id, revision)): return false
	retired = true
	return true

func close() -> void:
	# Teardown only drains already detached work; it never captures a foreign profile.
	drain()
	_closed = true

static func discard(loaded: Dictionary) -> Dictionary:
	var valid := validate_loaded(loaded)
	if not valid.ok: return {"error": ERR_INVALID_DATA, "message": valid.error}
	return Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon").retire(str(loaded.session.session_id), int(loaded.revision))
