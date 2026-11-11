extends RefCounted
## Authoritative replay input, not a presentation snapshot. Never dispatches progression.
const VERSION := 1
const MAX_COMMANDS := 20000
const MAX_BYTES := 8 * 1024 * 1024
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
static var _identity: Dictionary = {}

static func identity(backend: RefCounted) -> Dictionary:
	if not _identity.is_empty(): return _identity.duplicate(true)
	var library := ""
	if OS.has_feature("android") and OS.has_feature("arm64"):
		library = "libiconic_elements_native.android.arm64.so"
	elif OS.has_feature("linux") and OS.has_feature("x86_64"):
		library = "iconic_elements_native.linux.x86_64.so"
	elif OS.has_feature("windows") and OS.has_feature("x86_64"):
		library = "iconic_elements_native.windows.x86_64.dll"
	else:
		return {}
	var metadata: Dictionary = backend.request({"cmd": "metadata"})
	if not metadata.get("ok", false): return {}
	var digest := BuildIdentity.native_hash(library, str(metadata.get("rules_revision", "")))
	var catalog_digest := FileAccess.get_sha256(Catalog.DATA_PATH)
	var paths: Array = []
	for name: String in BuildIdentity.ELEMENTS_SOURCES:
		paths.append(BuildIdentity.ELEMENTS_ROOT + "scripts/" + name)
	var sources := BuildIdentity.source_hashes(paths)
	if digest.is_empty() or catalog_digest.is_empty() or sources.is_empty(): return {}
	_identity = {"adapter_sources": sources, "adapter": VERSION, "native_sha256": digest, "catalog_sha256": catalog_digest,
		"rules_revision": str(metadata.get("rules_revision", "")),
		"upstream_revision": str(metadata.get("upstream_revision", "")),
		"presentation_version": int(metadata.get("presentation_version", 0)), "set": str(metadata.get("set", ""))}
	return _identity.duplicate(true)

## JSON round trips produce floats. Canonicalize integral JSON numbers for stable digests and APIs.
static func plain(value: Variant) -> Variant:
	if value is Dictionary:
		var result := {}
		for key: Variant in value: result[str(key)] = plain(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value: result.append(plain(item))
		return result
	if value is float and is_finite(value) and value == floor(value) and abs(value) <= 9007199254740991.0: return int(value)
	if value is StringName: return str(value)
	return value

static func digest(value: Variant) -> String:
	return JSON.stringify(plain(value), "", true).sha256_text()

static func bounded(value: Variant, depth := 0) -> bool:
	if depth > 16: return false
	if value == null or value is bool or value is int: return true
	if value is float: return is_finite(value) and abs(value) <= 9007199254740991.0
	if value is String: return value.length() <= 65536
	if value is Array:
		if value.size() > MAX_COMMANDS: return false
		for item: Variant in value:
			if not bounded(item, depth + 1): return false
		return true
	if value is Dictionary:
		if value.size() > 1024: return false
		for key: Variant in value:
			if not key is String or key.length() > 128 or not bounded(value[key], depth + 1): return false
		return true
	return false

static func resolved(command: Dictionary, response: Dictionary) -> Dictionary:
	if command.get("cmd") != "ai": return plain(command)
	var action: Variant = response.get("action", {})
	if not action is Dictionary: return {}
	var result := {"cmd": "action", "type": str(action.get("type", "")), "side": int(action.get("side", -1))}
	match result.type:
		"cast":
			result.source_uid = int(action.get("source_uid", -1))
			result.target_uid = int(action.get("target_uid", 0))
		"end_turn": result.discard_uid = int(action.get("discard_uid", 0))
		"concede": pass
		_: return {}
	return plain(result)

## Small mutable header for incremental durable journals. Setup is copied only when requested.
static func export_header(match_state: RefCounted, include_base: bool = true) -> Dictionary:
	if match_state._backend == null or match_state._recovery_setup.is_empty(): return failure("This match has no authoritative recovery input.")
	if not match_state._recovery_error.is_empty(): return failure(match_state._recovery_error)
	var compatibility := identity(match_state._backend)
	if compatibility.is_empty(): return failure("Native build identity is unavailable; recovery was not saved.")
	var presentation: Array = []
	for player: Dictionary in match_state.players:
		presentation.append({"name": str(player.get("name", "Player")), "portrait_card_id": str(player.get("portrait_card_id", "")), "deck_name": str(player.get("deck_name", ""))})
	var state := {"level_id": match_state.level_id, "timer_seconds": match_state.timer_seconds,
		"timer_duration": match_state.timer_duration, "players": presentation,
		"sandbox_used": match_state.get_meta("iconic_elements_sandbox_used", false)}
	if not bounded(state): return failure("Invalid recovery header.")
	var result := {"ok": true, "state": state, "command_count": match_state._recovery_journal.size(), "match_id": match_state.match_id}
	if include_base:
		var base := {"version": VERSION, "identity": compatibility, "setup": match_state._recovery_setup.duplicate(true),
			"initial_digest": match_state._recovery_initial_digest, "match_id": match_state.match_id}
		if not bounded(base) or JSON.stringify(base).to_utf8_buffer().size() > MAX_BYTES: return failure("Recovery setup exceeds the supported limit.")
		result["base"] = base
	return result

static func export_commands(match_state: RefCounted, first: int, count: int) -> Dictionary:
	if first < 0 or count < 0 or count > 32 or first > match_state._recovery_journal.size(): return failure("Invalid recovery command range.")
	if not match_state._recovery_error.is_empty(): return failure(match_state._recovery_error)
	var commands: Array = match_state._recovery_journal.slice(first, mini(first + count, match_state._recovery_journal.size())).duplicate(true)
	if not bounded(commands): return failure("Invalid recovery command data.")
	return {"ok": true, "commands": commands}

static func export_match(match_state: RefCounted) -> Dictionary:
	var header := export_header(match_state)
	if not bool(header.get("ok", false)): return header
	var payload: Dictionary = header.base
	payload.merge(header.state)
	payload["journal"] = match_state._recovery_journal.duplicate(true)
	if not bounded(payload) or JSON.stringify(payload).to_utf8_buffer().size() > MAX_BYTES: return failure("Recovery exceeds the supported size limit.")
	payload["checksum"] = digest(payload)
	return {"ok": true, "payload": payload}

static func failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

## Replay is entirely detached. A failed/corrupt/incompatible payload cannot replace a live engine.
static func compatible_identity(saved:Variant,current:Dictionary)->bool:
	if not saved is Dictionary:return false
	if saved==current:return true
	var old:Dictionary=saved.duplicate(true);var installed:Dictionary=current.duplicate(true)
	var old_sources:Variant=old.get("adapter_sources");var installed_sources:Variant=installed.get("adapter_sources")
	if not old_sources is Dictionary or not installed_sources is Dictionary:return false
	old.erase("adapter_sources");installed.erase("adapter_sources")
	if old!=installed:return false
	# Only exact independently checked source pairs are installed product policy.
	var policy=preload("res://icons_tcg/scripts/persistence/tcg_recovery_compatibility.gd")
	return policy.current(digest(old_sources))==policy.current(digest(installed_sources))

static func _prepare_restore(target: RefCounted, raw: Dictionary) -> Dictionary:
	if not bounded(raw) or JSON.stringify(raw).length() > MAX_BYTES: return failure("Malformed or oversized recovery data.")
	var payload: Dictionary = plain(raw)
	var checksum: Variant = payload.get("checksum", "")
	payload.erase("checksum")
	if not checksum is String or checksum != digest(payload): return failure("Recovery checksum does not match.")
	if payload.get("version") != VERSION or not payload.get("setup") is Dictionary or not payload.get("journal") is Array: return failure("Unsupported recovery format.")
	var candidate: RefCounted = target.get_script().new()
	var backend: RefCounted = Backend.new()
	if not compatible_identity(payload.get("identity"),identity(backend)) or not backend.is_available(): return failure("Recovery belongs to a different or unavailable native build.")
	var setup: Dictionary = payload.setup
	if not setup.get("decks") is Array or not setup.get("marks") is Array or not setup.get("pets") is Array or not setup.get("customizations") is Dictionary or not setup.get("seed") is int or not setup.get("starting_side") is int: return failure("Malformed recovery setup.")
	if setup.seed < 0 or setup.seed > 4294967295 or setup.starting_side not in [-1, 0, 1]: return failure("Invalid recovery seed or opening side.")
	var catalog := Catalog.new()
	if not catalog.error.is_empty(): return failure(catalog.error)
	var originals: Dictionary = catalog.original_definitions()
	for id: Variant in setup.customizations:
		if not originals.has(id) or not Customization.valid(setup.customizations[id]): return failure("Invalid frozen card customization.")
	catalog.customizations = setup.customizations.duplicate(true)
	catalog.rebuild([])
	if not catalog.error.is_empty(): return failure(catalog.error)
	candidate._recovery_replaying = true
	if not candidate.start(catalog.cards, setup.decks, setup.marks, setup.seed, setup.starting_side, setup.pets): return failure("Recovery setup rejected: " + candidate.error)
	if candidate._recovery_initial_digest != payload.get("initial_digest"): return failure("Recovery opening state differs from the saved state.")
	return {"ok": true, "candidate": candidate, "payload": payload}

static func _replay_entry(candidate: RefCounted, raw: Variant) -> Dictionary:
	var entry: Variant = plain(raw)
	if not entry is Dictionary or not entry.get("command") is Dictionary or not entry.get("digest") is String: return failure("Malformed recovery command.")
	var command: Dictionary = entry.command
	var accepted := false
	var sandbox := false
	match command.get("cmd"):
		"action", "disconnect": accepted = candidate._commit(command)
		"sandbox":
			accepted = candidate.sandbox_edit(command)
			sandbox = true
		"configure":
			if command.get("side") != 1: return failure("Unsupported challenge configuration.")
			for key: String in ["hp", "mark_power", "draw_power", "deck_power"]:
				if not command.get(key) is int: return failure("Malformed challenge configuration.")
			if not command.get("low_hand_draw") is bool: return failure("Malformed challenge configuration.")
			var before: int = candidate._recovery_journal.size()
			candidate.configure_level(command)
			accepted = candidate._recovery_journal.size() == before + 1
		_: return failure("Unsupported recovery command.")
	if not accepted: return failure("Recovery command rejected: " + candidate.error)
	if candidate._recovery_journal[-1].digest != entry.digest: return failure("Recovery diverged from a saved command result.")
	return {"ok": true, "sandbox": sandbox}

static func restore_match(target: RefCounted, raw: Dictionary) -> Dictionary:
	var prepared := _prepare_restore(target, raw)
	if not bool(prepared.get("ok", false)): return prepared
	var sandbox := false
	for entry: Variant in prepared.payload.journal:
		var result := _replay_entry(prepared.candidate, entry)
		if not bool(result.get("ok", false)): return result
		sandbox = sandbox or result.sandbox
	return _finish_restore(target, prepared.candidate, prepared.payload, sandbox)

## Main-thread cooperative replay. A native command is atomic and cannot be preempted.
## The candidate remains detached through yields; cancellation never publishes partial state.
static func restore_match_async(target: RefCounted, raw: Dictionary, guard: Callable = Callable()) -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return failure("Recovery requires an active scene tree.")
	if guard.is_valid() and not guard.call(): return failure("Recovery was canceled; saved match preserved.")
	await tree.process_frame
	if guard.is_valid() and not guard.call(): return failure("Recovery was canceled; saved match preserved.")
	var prepared := _prepare_restore(target, raw)
	if not bool(prepared.get("ok", false)): return prepared
	var sandbox := false
	var started := Time.get_ticks_usec()
	var commands := 0
	for entry: Variant in prepared.payload.journal:
		if guard.is_valid() and not guard.call(): return failure("Recovery was canceled; saved match preserved.")
		var result := _replay_entry(prepared.candidate, entry)
		if not bool(result.get("ok", false)): return result
		sandbox = sandbox or result.sandbox
		commands += 1
		if commands >= 8 or Time.get_ticks_usec() - started >= 8000:
			await tree.process_frame
			commands = 0
			started = Time.get_ticks_usec()
	if guard.is_valid() and not guard.call(): return failure("Recovery was canceled; saved match preserved.")
	return _finish_restore(target, prepared.candidate, prepared.payload, sandbox)

static func _finish_restore(target: RefCounted, candidate: RefCounted, payload: Dictionary, saw_sandbox: bool) -> Dictionary:
	if not payload.get("sandbox_used") is bool or payload.sandbox_used != saw_sandbox: return failure("Recovery sandbox eligibility is inconsistent.")
	if not payload.get("players") is Array or payload.players.size() != 2 or not payload.get("match_id") is String or payload.match_id.is_empty() or payload.match_id.length() > 128 or not payload.get("level_id") is int: return failure("Malformed recovery identity.")
	for key: String in ["timer_seconds", "timer_duration"]:
		if not (payload.get(key) is int or payload.get(key) is float) or not is_finite(float(payload[key])): return failure("Malformed recovery clock.")
	if payload.timer_duration < 0 or payload.timer_seconds < -1: return failure("Invalid recovery clock.")
	for side in 2:
		if not payload.players[side] is Dictionary: return failure("Malformed player presentation.")
		for key: String in ["name", "portrait_card_id", "deck_name"]:
			if not payload.players[side].get(key) is String: return failure("Malformed player presentation.")
			candidate.players[side][key] = payload.players[side][key]
	candidate.match_id = payload.match_id
	candidate.level_id = payload.level_id
	candidate.timer_seconds = payload.timer_seconds
	candidate.timer_duration = payload.timer_duration
	candidate._recovery_replaying = false
	# Explicit allowlist excludes signals and script references; publication happens only now.
	for key: String in ["cards", "players", "turn", "opening_side", "winner", "phase", "log", "log_offset", "log_refs", "revision", "level_id", "turn_number", "match_id", "started_at_ticks_msec", "events", "event_sequence", "timer_seconds", "timer_duration", "state_hash", "_backend", "_recovery_setup", "_recovery_journal", "_recovery_initial_digest", "_recovery_error", "_recovery_bytes"]:
		target.set(key, candidate.get(key))
	target._damage_forecast_revision = -1
	target._damage_forecasts.clear()
	target._event_unit_states.clear()
	target._event_revision = -1
	target.error = ""
	target.set_meta("iconic_elements_sandbox_used", saw_sandbox)
	return {"ok": true}
