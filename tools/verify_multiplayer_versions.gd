## Real ENet loopback peers with separate SceneMultiplayer branches; no mocked RPC dispatch.
extends Node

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
	check(browser._format_row({"name": "Host", "build_os": "Windows", "build_arch": "x86_64", "build_version": Constants.BUILD_VERSION}).contains("Windows · amd64"), "server browser displays host platform")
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
	for version: String in ["0.6.0-Alpha", ""]:
		var client: MultiplayerSession = make_session("Different" if not version.is_empty() else "Legacy")
		var identity: String = "old_avatar" if version.is_empty() else JSON.stringify({
			"pic": "old_avatar", "build_version": version, "accepted_host_version": Constants.BUILD_VERSION,
			"build_os": "Android", "build_arch": "arm64"})
		client.join_game("127.0.0.1", false, "Guest", [], 0, identity)
		check(await wait_for(func() -> bool: return not prompts.is_empty()), "different/unknown build prompts host")
		if prompts.is_empty():
			continue
		var id: int = prompts.pop_front()
		check(host.role_of(id) == MultiplayerSession.Role.NONE, "unapproved peer has no gameplay role")
		check(not host.get_contestant_ids().has(id), "unapproved peer cannot enter tournament")
		host.resolve_version_check(id, true)
		check(await wait_for(func() -> bool: return not client.lobby_roster.is_empty()), "override admits peer")
		check(host.role_of(id) == MultiplayerSession.Role.SPECTATOR, "occupied seat remains occupied")
		check(host.peer_pic(id) == "old_avatar", "legacy and versioned avatar preserved")
		var guest_platform: String = ""
		for entry: Dictionary in client.lobby_roster:
			if int(entry["id"]) == id:
				guest_platform = MultiplayerSession.BuildIdentity.label(entry)
		check(guest_platform == ("Unknown OS · Unknown architecture" if version.is_empty() else "Android · arm64"), "guest receives each participant's reported platform")
		client.leave()
		await wait_for(func() -> bool: return host.role_of(id) == MultiplayerSession.Role.NONE)
	var declined: MultiplayerSession = make_session("Declined")
	var rejection: Array[String] = []
	declined.connection_failed.connect(func(reason: String) -> void: rejection.append(reason))
	declined.join_game("127.0.0.1", true, "Declined", [], 0)
	check(await wait_for(func() -> bool: return not prompts.is_empty()), "legacy spectator also prompts")
	if not prompts.is_empty():
		host.resolve_version_check(prompts.pop_front(), false)
		check(await wait_for(func() -> bool: return not rejection.is_empty()), "decline reliably reaches client")
		check(declined.role == MultiplayerSession.Role.NONE, "declined client leaves")
	var stale: MultiplayerSession = make_session("Stale")
	stale.connection_failed.connect(func(reason: String) -> void: rejection.append(reason))
	var before: int = rejection.size()
	stale.join_game("127.0.0.1", true, "Stale", [], 0, "", "old-host-build", true)
	check(await wait_for(func() -> bool: return rejection.size() > before), "stale advertisement cannot authorize another build")
	var late: MultiplayerSession = make_session("Late")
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
	# Optional previous-release script (class_name removed), for real RPC checksum compatibility.
	for arg: String in OS.get_cmdline_user_args():
		if not arg.begins_with("--legacy-session="):
			continue
		var legacy_script: GDScript = load(arg.trim_prefix("--legacy-session="))
		var legacy: Node = make_session("PreviousRelease", legacy_script)
		host.host_game("Version verification", "Host", [], 0)
		host.discovery.stop()
		legacy.join_game("127.0.0.1", false, "Old client", [], 0, "legacy_avatar")
		check(await wait_for(func() -> bool: return not prompts.is_empty()), "actual previous-release RPCs reach current host")
		if not prompts.is_empty():
			host.resolve_version_check(prompts.pop_front(), true)
			check(await wait_for(func() -> bool: return legacy.lobby_roster.size() == 2), "actual old client joins after host override")
		legacy.leave()
		host.leave()
		legacy.host_game("Old host", "Host", [], 0)
		legacy.discovery.stop()
		same.join_game("127.0.0.1", false, "New client", [], 0, "new_avatar")
		check(await wait_for(func() -> bool: return same.lobby_roster.size() == 2), "new client can join actual old host")
		check(legacy.peer_pic(same.multiplayer.get_unique_id()) == "new_avatar", "old host receives plain avatar")
		same.leave()
		legacy.leave()
	print("MULTIPLAYER VERSIONS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
