extends Control
## Reuses the standard LAN browser, lobby, profile bar and compatibility prompts while keeping
## alternate rules, converted loadouts and battle simulation within this mod.
const BridgeScript = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
const CatalogScript = preload("res://mods/iconic_elements/scripts/catalog.gd")
const RewardScript = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const CollectionScript = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const BrowserScene = preload("res://icons_tcg/scenes/multiplayer_browser.tscn")
const LobbyScene = preload("res://icons_tcg/scenes/multiplayer_lobby.tscn")
signal closed

var deck_identity: Dictionary = {}
var catalog: RefCounted
var session: MultiplayerSession
var bridge: Node
var battle: Control
var browser: MultiplayerBrowserController
var lobby: MultiplayerLobbyController
var _mark: int = 6
var _deck: Array = []
var _screen: Control
var _failure: String = ""
var _closing: bool = false
var post_game: PostGameController
var _reward_flow: RefCounted
var _result_pending := false
var collection: RefCounted

func configure(source_catalog: RefCounted, mark: int = 6, deck: Array = []) -> void:
	# A guest receives the host's definitions for this session only. Keep the editor's catalog
	# separate so connecting never changes local mappings or persistent overrides.
	catalog = CatalogScript.new()
	catalog.cards = source_catalog.cards.duplicate(true)
	_mark = clampi(mark, 1, 12)
	_deck = deck.duplicate() if not deck.is_empty() else source_catalog.starter_deck(_mark)
	collection = CollectionScript.new()
	collection.configure(catalog)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Profile signals also refresh child ProfileBars. Keep their tree available until dispatch ends.
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _finish.call_deferred())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _finish.call_deferred())
	ProfileMgr.profile_deleted.connect(func() -> void: _finish.call_deferred())
	var loader := get_node_or_null("/root/ModLoader")
	if loader != null:
		loader.mod_enabled_changed.connect(func(id: StringName, enabled: bool) -> void:
			if str(id) == "iconic_elements" and not enabled:
				_finish.call_deferred())
	if not BuildProfile.has_lan_multiplayer():
		_finish.call_deferred()
		return
	if get_tree().root.get_node_or_null(NodePath(str(MultiplayerSession.SESSION_NODE_NAME))) != null:
		_failure = "Another multiplayer session is still open. Close it before entering IconicElements PVP."
		_show_message("MULTIPLAYER BUSY", _failure, _finish)
		return
	session = MultiplayerSession.new()
	session.name = MultiplayerSession.SESSION_NODE_NAME
	session.mod_identity = _ruleset_identity()
	var active: Dictionary = deck_identity.duplicate(true)
	active["cards"] = _deck.duplicate()
	active["mark"] = _mark
	active["valid"] = true
	if str(active.get("id", "")).is_empty():
		active["id"] = "session"
	if str(active.get("name", "")).is_empty():
		active["name"] = _default_deck_name()
	var selected: Dictionary = collection.deck_picker_entry(active)
	var available: Array = _deck_entries().filter(func(entry: Dictionary) -> bool:
		return bool(entry.get("playable", false)))
	if not available.any(func(entry: Dictionary) -> bool: return str(entry.key) == str(selected.key)):
		available.append(selected)
	session.mod_loadout = {"display_deck": selected.deck, "deck_ids": _deck.duplicate(),
		"mark": _mark, "name": selected.deck.deck_name, "selected_key": str(selected.key),
		"deck_entries": available}
	get_tree().root.add_child.call_deferred(session)
	session.match_starting.connect(_on_match_starting)
	session.version_confirmation_required.connect(_on_version_confirmation)
	session.connection_failed.connect(func(reason: String) -> void: _failure = reason)
	session.server_disconnected.connect(_on_host_disconnected)
	_show_browser.call_deferred()

func _ruleset_identity() -> Dictionary:
	return BridgeScript.RULESET.duplicate(true)

func _new_bridge() -> Node:
	return BridgeScript.new()

func _default_deck_name() -> String:
	return "%s Original deck" % CatalogScript.ELEMENTS[_mark]

func _deck_entries() -> Array:
	return collection.deck_entries()

func _battle_script() -> GDScript:
	return load("res://mods/iconic_elements/scripts/battle_view.gd")

func _replace_screen(next: Control) -> void:
	if is_instance_valid(_screen):
		_screen.hide()
		remove_child(_screen)
		_screen.queue_free()
	_screen = next
	add_child(next)

func _show_browser() -> void:
	if _closing:
		return
	browser = BrowserScene.instantiate()
	browser.session = session
	browser.back_requested.connect(_finish)
	browser.lobby_entered.connect(_show_lobby)
	_replace_screen(browser)
	if not _failure.is_empty():
		browser._status.text = _failure
		_failure = ""

func _show_lobby() -> void:
	lobby = LobbyScene.instantiate()
	lobby.session = session
	lobby.back_requested.connect(_leave_lobby)
	_replace_screen(lobby)
	browser = null

func _leave_lobby() -> void:
	if is_instance_valid(session):
		session.leave()
	_show_browser.call_deferred()

func _on_match_starting(config: Dictionary) -> void:
	if is_instance_valid(bridge):
		return
	bridge = _new_bridge()
	bridge.name = BridgeScript.NODE_NAME
	if not bridge.configure(session, catalog, config):
		_failure = bridge.error
		bridge.free()
		bridge = null
		_leave_lobby()
		return
	bridge.state_changed.connect(_on_state_changed)
	bridge.presentation_released.connect(func() -> void:
		if is_instance_valid(battle):
			battle.refresh())
	bridge.action_rejected.connect(_on_action_rejected)
	bridge.sync_failed.connect(func(reason: String) -> void: _show_message("INCOMPATIBLE CARDS", reason, _finish))
	get_tree().root.add_child(bridge)
	if session.role == MultiplayerSession.Role.HOST:
		_mount_battle()

func _on_state_changed() -> void:
	if is_instance_valid(post_game) or _result_pending:
		return
	if not is_instance_valid(battle):
		_mount_battle()
	else:
		battle.refresh()
	_acknowledge_presentation(bridge.engine.revision)
	if is_instance_valid(bridge) and bridge.engine.winner >= 0:
		_result_pending = true
		_show_results.call_deferred()

func _acknowledge_presentation(revision: int) -> void:
	if not is_instance_valid(battle):
		return
	await battle.wait_for_presentations()
	if is_instance_valid(bridge):
		bridge.presentation_finished(revision)

func _mount_battle() -> void:
	if not is_instance_valid(bridge) or bridge.engine.players.size() != 2:
		return
	var battle_script: GDScript = _battle_script()
	battle = battle_script.new()
	battle.configure(catalog, bridge.engine, bridge.local_side, true)
	battle.action_gate = bridge.presentation_pending
	battle.action_requested.connect(bridge.submit_action)
	battle.exit_requested.connect(_finish)
	_replace_screen(battle)
	browser = null
	lobby = null
	if bridge.engine.winner >= 0 and not _result_pending:
		_result_pending = true
		_show_results.call_deferred()

func _show_results() -> void:
	if _closing or is_instance_valid(post_game) or not is_instance_valid(bridge) or bridge.engine.winner < 0:
		return
	_reward_flow = RewardScript.new()
	_reward_flow.configure(bridge.engine, bridge.local_side, 0, true)
	if is_instance_valid(battle):
		await battle.wait_for_presentations()
		if _closing or not is_instance_valid(battle):
			return
		battle.hide()
		battle.process_mode = Node.PROCESS_MODE_DISABLED
	post_game = _reward_flow.present(self)
	if post_game != null:
		post_game.back_requested.connect(_finish)

func _on_action_rejected(reason: String) -> void:
	if is_instance_valid(battle):
		battle._notice(reason, "error")

func _on_host_disconnected() -> void:
	if _closing:
		return
	if is_instance_valid(post_game):
		return
	if not is_instance_valid(battle):
		_failure = "The host closed the session."
		return
	# A decided result survives later disconnection. Losing an active host does not manufacture
	# a victory for either player.
	battle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var message: String = "The host closed the session. This match has no result."
	if is_instance_valid(bridge) and bridge.engine.winner >= 0:
		message = "The host closed the session. The completed match result is unchanged."
	_show_message("HOST DISCONNECTED", message, _finish)

func _on_version_confirmation(peer_id: int, player_name: String, build_version: String) -> void:
	var dialog := StyledConfirmDialog.new()
	add_child(dialog)
	dialog.setup("VERSION MISMATCH", "%s wants to join.\n\n%s" % [player_name,
		MultiplayerSession.compatibility_warning(Constants.BUILD_VERSION, build_version)], "Accept", "Decline")
	session.version_check_finished.connect(func(completed_peer: int) -> void:
		if completed_peer == peer_id and is_instance_valid(dialog):
			dialog.queue_free())
	dialog.confirmed.connect(func() -> void:
		if is_instance_valid(session):
			session.resolve_version_check(peer_id, true)
		dialog.queue_free())
	dialog.canceled.connect(func() -> void:
		if is_instance_valid(session):
			session.resolve_version_check(peer_id, false)
		dialog.queue_free())
	dialog.popup()

func _show_message(title: String, message: String, done: Callable) -> void:
	var dialog := StyledConfirmDialog.new()
	add_child(dialog)
	dialog.setup(title, message, "Return", "Close")
	var finish := func() -> void:
		dialog.queue_free()
		done.call()
	dialog.confirmed.connect(finish)
	dialog.canceled.connect(finish)
	dialog.popup()

func _finish() -> void:
	if _closing:
		return
	_closing = true
	_cleanup()
	closed.emit()

func _cleanup() -> void:
	if _reward_flow != null:
		_reward_flow.cancel()
	if is_instance_valid(bridge):
		bridge.queue_free()
		bridge = null
	if is_instance_valid(session):
		session.leave()
		session.queue_free()
		session = null

func _exit_tree() -> void:
	_cleanup()
