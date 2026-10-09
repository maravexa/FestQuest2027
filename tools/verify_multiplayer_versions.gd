## Real ENet loopback peers with separate SceneMultiplayer branches; no mocked RPC dispatch.
extends Node

class IdentityClient extends MultiplayerSession:
	var advertised_build: String = Constants.BUILD_VERSION
	var advertised_capabilities: Variant = BuildIdentity.STANDARD_REQUIRED_CAPABILITIES.duplicate()
	var omit_capabilities: bool = false
	func _on_connected_to_server() -> void:
		connection_succeeded.emit()
		var details: Dictionary = BuildIdentity.local_info()
		details["pic"] = _local_pic
		details["build_version"] = advertised_build
		details["accepted_host_version"] = Constants.BUILD_VERSION
		details["board_background"] = _local_board_background
		if omit_capabilities:
			details.erase("capabilities")
		else:
			details["capabilities"] = advertised_capabilities
		_rpc_register.rpc_id(1, PROTOCOL_VERSION, local_player_name, role,
			_local_deck_ids, _local_guild, JSON.stringify(details))

class DowngradeHost extends MultiplayerSession:
	func _build_roster() -> Array:
		var roster: Array = super._build_roster()
		for entry: Dictionary in roster:
			entry.erase("capabilities")
		return roster

var failures: int = 0
var prompts: Array[int] = []

func _ready() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	print(("PASS: " if condition else "FAIL: ") + message)
	if not condition:
		failures += 1

func make_session(branch_name: String, script: GDScript = null) -> Node:
	var branch := Node.new()
	branch.name = branch_name
	add_child(branch)
	get_tree().set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var session: Node = MultiplayerSession.new() if script == null else script.new()
	session.name = "MpSession"
	branch.add_child(session)
	return session

func wait_for(predicate: Callable) -> bool:
	for attempt: int in 150:
		if predicate.call():
			return true
		await get_tree().create_timer(0.01).timeout
	return false

func _run() -> void:
	var discovery := LanDiscovery.new()
	var beacon: String = discovery._build_beacon({"name": "test"})
	discovery._ingest_beacon(beacon.to_utf8_buffer(), "127.0.0.1")
	check(discovery._server_list()[0]["build_version"] == Constants.BUILD_VERSION, "beacon advertises build")
	var local_platform: Dictionary = MultiplayerSession.BuildIdentity.local_info()
	check(not str(local_platform["build_os"]).is_empty() and not str(local_platform["build_arch"]).is_empty(), "running binary has OS and architecture")
	check(discovery._server_list()[0]["build_os"] == local_platform["build_os"] and discovery._server_list()[0]["build_arch"] == local_platform["build_arch"], "beacon advertises host platform")
	check(MultiplayerSession.BuildIdentity.capability_error({}, discovery._server_list()[0]).is_empty(), "beacon advertises all required standard capabilities")
	var unknown_caps: Dictionary = {"capabilities": MultiplayerSession.BuildIdentity.STANDARD_REQUIRED_CAPABILITIES.duplicate() + ["future.additive.v9"]}
	check(MultiplayerSession.BuildIdentity.capability_error({}, unknown_caps).is_empty(), "unknown well-formed capabilities are additive")
	check(not MultiplayerSession.BuildIdentity.capability_error({}, {}).is_empty()
		and not MultiplayerSession.BuildIdentity.capability_error({}, {"capabilities": "bad"}).is_empty(),
		"missing and malformed standard capabilities fail closed")
	check(MultiplayerSession.BuildIdentity.capability_error({"id": "iconic_elements"}, {}).is_empty(),
		"alternate native rulesets do not require standard TCG capabilities")
	var android_beacon: Dictionary = JSON.parse_string(beacon)
	android_beacon.merge({"build_os": "Android", "build_arch": "aarch64"}, true)
	check(discovery._ingest_beacon(JSON.stringify(android_beacon).to_utf8_buffer(), "127.0.0.1"), "platform-only beacon changes refresh browser")
	check(MultiplayerSession.BuildIdentity.label(discovery._server_list()[0]) == "Android · arm64", "browser platform is normalized")
	android_beacon.erase("build_os")
	android_beacon.erase("build_arch")
	discovery._ingest_beacon(JSON.stringify(android_beacon).to_utf8_buffer(), "127.0.0.1")
	check(MultiplayerSession.BuildIdentity.label(discovery._server_list()[0]) == "Unknown OS · Unknown architecture", "old beacons do not inherit guessed platform")
	for example: Dictionary in [{"build_os": "Windows", "build_arch": "x86_64", "label": "Windows · amd64"},
			{"build_os": "macOS", "build_arch": "arm64", "label": "macOS · arm64"},
			{"build_os": "Linux", "build_arch": "amd64", "label": "Linux · amd64"}]:
		check(MultiplayerSession.BuildIdentity.label(example) == example["label"], "platform label: %s" % example["label"])
	check(MultiplayerSession.BuildIdentity.label({"build_os": ["Linux"], "build_arch": {"fake": true}}) == "Unknown OS · Unknown architecture", "malformed platform metadata is harmless")
	var browser := MultiplayerBrowserController.new()
	var browser_session := MultiplayerSession.new()
	browser.session = browser_session
	check(not browser._server_compatibility_error({}).is_empty(),
		"browser preflight rejects a standard beacon without capabilities")
	check(browser._server_compatibility_error(unknown_caps).is_empty(),
		"browser preflight accepts required plus unknown additive capabilities")
	browser_session.mod_identity = {"id": "iconic_elements", "name": "Iconic Elements", "version": "test"}
	check(browser._server_compatibility_error({"mod": browser_session.mod_identity}).is_empty(),
		"browser preflight leaves alternate ruleset capability policy to mod identity")
	check(browser._format_row({"name": "Host", "build_os": "Windows", "build_arch": "x86_64", "build_version": Constants.BUILD_VERSION}).contains("Windows · amd64"), "server browser displays host platform")
	browser_session.free()
	browser.free()
	var lobby := MultiplayerLobbyController.new()
	var row: Control = lobby._make_roster_row({"name": "Guest", "build_os": "macOS", "build_arch": "arm64", "build_version": Constants.BUILD_VERSION})
	var displayed: bool = false
	for child: Node in row.get_children():
		if child is Label and child.text.contains("macOS · arm64"):
			displayed = true
	check(displayed, "lobby participant row displays OS and architecture")
	row.free()
	lobby.free()
	check(MultiplayerSession.decode_identity("avatar_card")["pic"] == "avatar_card", "legacy avatars preserved")
	var launch_guard := MultiplayerSession.new()
	launch_guard.role = MultiplayerSession.Role.HOST
	launch_guard._peers = {
		1: {"id": 1, "role": MultiplayerSession.Role.HOST,
			"capabilities": MultiplayerSession.BuildIdentity.STANDARD_REQUIRED_CAPABILITIES.duplicate()},
		2: {"id": 2, "role": MultiplayerSession.Role.PLAYER},
	}
	var guarded_starts: Array[Dictionary] = []
	var guarded_failures: Array[String] = []
	launch_guard.match_starting.connect(func(config: Dictionary) -> void: guarded_starts.append(config))
	launch_guard.connection_failed.connect(func(reason: String) -> void: guarded_failures.append(reason))
	launch_guard.start_match()
	check(guarded_starts.is_empty() and not guarded_failures.is_empty(),
		"host launch rechecks every standard peer capability")
	launch_guard.free()
	var mod_session := MultiplayerSession.new()
	mod_session.mod_identity = {"id": "iconic_elements", "name": "Iconic Elements", "version": "test"}
	mod_session._peers = {1: {"id": 1, "role": MultiplayerSession.Role.HOST},
		2: {"id": 2, "role": MultiplayerSession.Role.PLAYER}}
	check(not mod_session._build_match_config().has("capabilities"),
		"alternate native ruleset launch omits standard capabilities")
	mod_session.free()
	discovery.free()
	var host: MultiplayerSession = make_session("Host")
	if host.host_game("Version verification", "Host", [], 0) != OK:
		check(false, "test port 9510 available")
		get_tree().quit(1)
		return
	host.discovery.stop()
	host.version_confirmation_required.connect(func(id: int, _name: String, _build: String) -> void: prompts.append(id))
	var same: MultiplayerSession = make_session("Same")
	same.join_game("127.0.0.1", false, "Same", [], 0, "avatar_card", Constants.BUILD_VERSION, true)
	check(await wait_for(func() -> bool: return same.lobby_roster.size() == 2), "matching builds join over ENet")
	check(prompts.is_empty(), "matching builds need no override")
	check(host.peer_pic(same.multiplayer.get_unique_id()) == "avatar_card", "version envelope preserves avatar")
	check(same.lobby_roster[0].get("build_version") == Constants.BUILD_VERSION, "roster labels server build")
	check(same.lobby_roster[0].get("build_os") == local_platform["build_os"] and same.lobby_roster[0].get("build_arch") == local_platform["build_arch"], "real ENet roster carries host platform")
	check(host.lobby_roster[1].get("build_os") == local_platform["build_os"] and host.lobby_roster[1].get("build_arch") == local_platform["build_arch"], "real ENet registration carries guest platform")
	var different: IdentityClient = make_session("Different", IdentityClient) as IdentityClient
	different.advertised_build = "0.6.0-Alpha"
	different.join_game("127.0.0.1", true, "Different", [], 0)
	check(await wait_for(func() -> bool: return not prompts.is_empty()), "capable different build still prompts host")
	if not prompts.is_empty():
		var different_id: int = prompts.pop_front()
		host.resolve_version_check(different_id, true)
		check(await wait_for(func() -> bool: return not different.lobby_roster.is_empty()), "build override admits capability-compatible peer")
	different.leave()
	var rejection: Array[String] = []
	for mode: String in ["missing", "malformed", "downgrade"]:
		var incompatible: IdentityClient = make_session("Capability_" + mode, IdentityClient) as IdentityClient
		incompatible.connection_failed.connect(func(reason: String) -> void: rejection.append(reason))
		if mode == "missing":
			incompatible.omit_capabilities = true
		elif mode == "malformed":
			incompatible.advertised_capabilities = "bad"
		else:
			incompatible.advertised_capabilities = MultiplayerSession.BuildIdentity.STANDARD_REQUIRED_CAPABILITIES.slice(1)
		var rejection_before: int = rejection.size()
		incompatible.join_game("127.0.0.1", true, mode, [], 0)
		check(await wait_for(func() -> bool: return rejection.size() > rejection_before),
			"%s capability identity is rejected over real ENet" % mode)
		check(prompts.is_empty(), "%s capability failure has no user override" % mode)
	var stale: MultiplayerSession = make_session("Stale")
	stale.connection_failed.connect(func(reason: String) -> void: rejection.append(reason))
	var before: int = rejection.size()
	stale.join_game("127.0.0.1", true, "Stale", [], 0, "", "old-host-build", true)
	check(await wait_for(func() -> bool: return rejection.size() > before), "stale advertisement cannot authorize another build")
	var late: IdentityClient = make_session("Late", IdentityClient) as IdentityClient
	late.advertised_build = "0.6.0-Late"
	var starts: Array[Dictionary] = []
	late.match_starting.connect(func(config: Dictionary) -> void: starts.append(config))
	late.join_game("127.0.0.1", false, "Late guest", [], 0)
	check(await wait_for(func() -> bool: return not prompts.is_empty()), "late guest awaits compatibility consent")
	host.start_match()
	await get_tree().create_timer(0.1).timeout
	check(starts.is_empty(), "starting a match excludes pending peers")
	if not prompts.is_empty():
		host.resolve_version_check(prompts.pop_front(), true)
		check(await wait_for(func() -> bool: return starts.size() == 1), "approved late guest receives live match")
		check(late.role == MultiplayerSession.Role.SPECTATOR, "late guest is a spectator")
	for branch: Node in get_children():
		var session: MultiplayerSession = branch.get_node_or_null("MpSession")
		if session != null:
			session.leave()
	var old_host: DowngradeHost = make_session("DowngradeHost", DowngradeHost) as DowngradeHost
	check(old_host.host_game("Old host", "Host", [], 0) == OK, "downgrade host starts for reverse check")
	old_host.discovery.stop()
	var current_client: MultiplayerSession = make_session("CurrentAgainstOld")
	var reverse_rejection: Array[String] = []
	current_client.connection_failed.connect(func(reason: String) -> void: reverse_rejection.append(reason))
	current_client.join_game("127.0.0.1", false, "Current", [], 0, "avatar",
		Constants.BUILD_VERSION, true)
	check(await wait_for(func() -> bool: return not reverse_rejection.is_empty()),
		"current client rejects downgrade host roster over real ENet")
	current_client.leave()
	old_host.leave()
	# Optional previous-release script (class_name removed), for real RPC checksum compatibility.
	for arg: String in OS.get_cmdline_user_args():
		if not arg.begins_with("--legacy-session="):
			continue
		var legacy_script: GDScript = load(arg.trim_prefix("--legacy-session="))
		var legacy: Node = make_session("PreviousRelease", legacy_script)
		host.host_game("Version verification", "Host", [], 0)
		host.discovery.stop()
		legacy.join_game("127.0.0.1", false, "Old client", [], 0, "legacy_avatar")
		var legacy_id: int = legacy.multiplayer.get_unique_id()
		await get_tree().create_timer(0.2).timeout
		check(prompts.is_empty() and host.role_of(legacy_id) == MultiplayerSession.Role.NONE,
			"actual old client missing capabilities cannot reach build override")
		legacy.leave()
		host.leave()
		legacy.host_game("Old host", "Host", [], 0)
		legacy.discovery.stop()
		same.join_game("127.0.0.1", false, "New client", [], 0, "new_avatar")
		check(await wait_for(func() -> bool: return same.role == MultiplayerSession.Role.NONE),
			"new client rejects actual old host roster missing capabilities")
		same.leave()
		legacy.leave()
	print("MULTIPLAYER VERSIONS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
