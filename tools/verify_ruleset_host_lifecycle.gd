extends Node
## Independent reviewed-provider shell contract, using real menu and ProfileBar owners.
const PATH := "res://tools/fixtures/reviewed_lifecycle_provider.gd"
const ID := &"reviewed_lifecycle_fixture"
var failures := 0
var checks := 0

class WrongAPI extends TCGRulesetProvider:
	func ruleset_id() -> StringName: return &"wrong_api_fixture"
	func api_version() -> int: return 999

func check(label: String, value: bool) -> void:
	checks += 1
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func frames(count: int = 3) -> void:
	for _frame in count: await get_tree().process_frame

func run() -> void:
	ProfileMgr.create_profile("Provider lifecycle", "res://icons_tcg/data/test/test_player_deck.tres")
	var launch := TCGRulesetHost.launch_identity
	TCGRulesetHost.launch_identity = &""
	var preceding := TCGRulesetHost.active_provider()
	var had_counter := Engine.has_meta("reviewed_lifecycle_instances")
	var counter: Variant = Engine.get_meta("reviewed_lifecycle_instances", 0)
	Engine.set_meta("reviewed_lifecycle_instances", 0)
	check("trusted path registers without constructing provider", TCGRulesetHost.register_trusted_path(ID, PATH, [DevCheats.Game.ICONS_MINIONS], 10000) and int(Engine.get_meta("reviewed_lifecycle_instances")) == 0)
	var provider: TCGRulesetProvider = TCGRulesetHost.provider_for_identity({"id": ID})
	check("identity resolution lazily constructs reviewed template once", provider.ruleset_id() == ID and int(Engine.get_meta("reviewed_lifecycle_instances")) == 1)
	check("disabled template preserves preceding provider", TCGRulesetHost.active_provider() == preceding)
	provider.enabled = true
	check("enabled reviewed provider wins its allowed context", TCGRulesetHost.active_provider() == provider)
	var other_context := TCGRulesetHost.active_provider(DevCheats.Game.ICONIC_ELEMENTS)
	check("registration context does not leak", other_context != provider)
	var peer: TCGRulesetProvider = load(PATH).new()
	peer.identity = &"reviewed_lifecycle_peer"
	peer.enabled = true
	check("equal priority preserves earlier registration", TCGRulesetHost.register_trusted_provider(peer, [DevCheats.Game.ICONS_MINIONS], 10000) and TCGRulesetHost.active_provider() == provider)
	TCGRulesetHost.unregister_trusted_provider(peer.ruleset_id())
	check("higher priority wins without replacing identity", TCGRulesetHost.register_trusted_provider(peer, [DevCheats.Game.ICONS_MINIONS], 10001) and TCGRulesetHost.active_provider() == peer)
	check("duplicate identity and unsupported API reject", not TCGRulesetHost.register_trusted_provider(peer, [DevCheats.Game.ICONS_MINIONS], 99999) and not TCGRulesetHost.register_trusted_provider(WrongAPI.new(), [DevCheats.Game.ICONS_MINIONS]))
	check("core identity cannot be replaced", not TCGRulesetHost.register_trusted_provider(TCGRulesetProvider.new(), [DevCheats.Game.ICONS_MINIONS]))
	peer.enabled = false
	check("disabling winner restores earlier enabled provider", TCGRulesetHost.active_provider() == provider)
	TCGRulesetHost.unregister_trusted_provider(peer.ruleset_id())
	var menu: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await frames()
	menu._open_provider_screen("campaign", {}, provider)
	var route: Control = menu._elements_instance
	check("actual main host mounts shared-workspace route", route != null and route.get_parent() == menu and route.workspace.form != null and not menu._menu_container.visible)
	if route != null:
		route.workspace.save_requested.emit()
		check("shared editor workflow reaches provider adapter", route.saves == 1)
		route.workspace.back_requested.emit()
		await frames()
		check("route close restores menu and releases screen", menu._elements_instance == null and menu._menu_container.visible and provider.last_screen.get_ref() == null)
	for behavior: String in ["plain", "argument", "queued"]:
		provider.behavior = behavior
		menu._open_provider_screen("campaign", {}, provider)
		await frames()
		check("malformed route rejected safely: " + behavior, menu._elements_instance == null and menu._menu_container.visible and provider.last_screen.get_ref() == null)
	var external := Control.new()
	add_child(external)
	provider.external = external
	provider.behavior = "parented"
	menu._open_provider_screen("campaign", {}, provider)
	check("parented factory result remains externally owned", external.get_parent() == self and not external.is_queued_for_deletion() and menu._elements_instance == null)
	provider.behavior = "plain"
	var selector := Control.new()
	menu.add_child(selector)
	menu._guild_select_instance = selector
	menu._on_guild_select_start({"reviewed_fixture": true})
	check("rejected quickplay preserves current selector", selector.visible and selector.process_mode == Node.PROCESS_MODE_INHERIT and menu._elements_instance == null)
	menu._guild_select_instance = null
	selector.queue_free()
	provider.behavior = "ready-close"
	menu._open_provider_screen("campaign", {}, provider)
	await frames()
	check("ready-time route close safely restores menu", menu._elements_instance == null and menu._menu_container.visible)
	provider.behavior = "valid"
	menu._open_provider_screen("campaign", {}, provider)
	var old: Control = menu._elements_instance
	old.closed.emit()
	menu._close_elements_screen()
	old.free()  # Exercise a queued close whose original screen has already been destroyed.
	menu._open_provider_screen("campaign", {}, provider)
	var replacement: Control = menu._elements_instance
	await frames()
	check("stale deferred route close cannot close replacement", menu._elements_instance == replacement and is_instance_valid(replacement))
	menu._close_elements_screen()
	await frames()
	var bar: ProfileBar = menu._profile_bar
	await bar.open_editor(EditorNavBar.View.DECK_BUILDER)
	var editor: Control = bar._editor_overlay
	check("actual ProfileBar mounts reviewed workspace editor", editor != null and editor.get_parent() == bar and editor.workspace.form != null)
	if editor != null:
		editor.closed.emit()
		await frames()
		check("editor close clears host and frees screen", bar._editor_overlay == null and provider.last_screen.get_ref() == null)
	for behavior: String in ["plain", "argument", "queued", "parented"]:
		provider.behavior = behavior
		await bar.open_editor(EditorNavBar.View.DECK_BUILDER)
		await frames()
		check("malformed editor clears loading overlay: " + behavior, bar._editor_overlay == null and menu._menu_container.visible)
	check("rejected editor preserves externally owned result", external.get_parent() == self and not external.is_queued_for_deletion())
	provider.behavior = "ready-close"
	await bar.open_editor(EditorNavBar.View.DECK_BUILDER)
	await frames()
	check("ready-time editor close is observed", bar._editor_overlay == null and provider.last_screen.get_ref() == null)
	provider.behavior = "valid"
	await bar.open_editor(EditorNavBar.View.DECK_BUILDER)
	var old_editor: Control = bar._editor_overlay
	var old_editor_id := old_editor.get_instance_id()
	old_editor.closed.emit()
	# Reenter synchronously: open_editor replaces old with its loading owner before yielding.
	var replacing := [false]
	_replace_editor(bar, replacing)
	old_editor.free()
	await frames(6)
	check("stale deferred editor close cannot remove replacement", replacing[0] and bar._editor_overlay != null and bar._editor_overlay.get_instance_id() != old_editor_id)
	bar._close_editor()
	menu.queue_free()
	external.queue_free()
	await frames()
	TCGRulesetHost.unregister_trusted_provider(ID)
	check("unregister restores previous host routing", TCGRulesetHost.active_provider() == preceding and TCGRulesetHost.provider_for_identity({"id": ID}) == TCGRulesetHost.core_provider())
	TCGRulesetHost.launch_identity = launch
	if had_counter: Engine.set_meta("reviewed_lifecycle_instances", counter)
	else: Engine.remove_meta("reviewed_lifecycle_instances")
	print("RULESET HOST LIFECYCLE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _replace_editor(bar: ProfileBar, complete: Array) -> void:
	await bar.open_editor(EditorNavBar.View.DECK_BUILDER)
	complete[0] = true
