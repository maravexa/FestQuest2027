extends Node
## Provider, route and profile boundary checks. Requires disposable user storage.

const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
var checks := 0
var failures := 0

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Ruleset host checks require an isolated TCG_CONTRACT_USER_ROOT.")
		get_tree().quit(2)
		return
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Ruleset host: " + label)

func run() -> void:
	ProfileMgr.create_profile("Ruleset Host", "res://icons_tcg/data/test/test_player_deck.tres")
	ModLoader.set_mod_enabled("iconic_elements", true)
	var provider := TCGRulesetHost.active_provider()
	check(provider.ruleset_id() == &"iconic_elements", "enabled pack selects optional provider")
	check(provider.settings_identity() == &"iconic_elements" and provider.theme_identity() == &"iconic_elements"
		and provider.preset_identity() == &"iconic_elements_original", "provider publishes stable settings/theme/preset identities")
	var capabilities := provider.capabilities()
	check(capabilities.get("campaign") and capabilities.get("quickplay") and capabilities.get("collection")
		and capabilities.get("deck_editor") and capabilities.get("shop") and capabilities.get("onboarding"),
		"provider publishes host capabilities")
	check(provider.currency_id() == Collection.CURRENCY_ID and TCGModContext.currency_id() == Collection.CURRENCY_ID,
		"compatibility facade and host resolve isolated currency")
	check(bool(capabilities.get("native_backend", false)), "bundled provider has a usable native backend")
	var catalog: RefCounted = provider.catalog()
	check(catalog.error.is_empty() and not catalog.cards.is_empty(), "bundled provider has a usable native catalogue")
	if not catalog.error.is_empty() or catalog.cards.is_empty():
		get_tree().quit(1)
		return
	var service := Collection.new()
	service.configure(catalog)
	check(service.choose_starter(6) == OK, "fixture establishes provider onboarding")
	var campaign := provider.create_route("campaign")
	check(campaign != null and campaign.launch_mode == "campaign", "provider creates campaign route")
	campaign.free()
	var selector: Control = load("res://icons_tcg/scenes/guild_select.tscn").instantiate()
	check(provider.configure_selector(selector) == [Constants.Season.MOD]
		and selector.get_script().resource_path.ends_with("quickplay_select.gd"), "provider configures quickplay route")
	selector.free()
	var editor := provider.create_editor(EditorNavBar.View.DECK_BUILDER)
	check(editor != null and editor.get_script().resource_path.ends_with("collection_view.gd"), "provider creates collection/deck editor")
	editor.free()
	ProfileMgr._external_picture_providers.clear()
	check(TCGRulesetHost.active_provider(DevCheats.Game.ICONS_TD) == TCGRulesetHost.core_provider(), "non-TCG chrome keeps its own active provider")
	TCGModContext.ensure_elements_profile_cosmetics()
	check(ProfileMgr._external_picture_providers.has("iconic_elements"), "compatibility cosmetic owner registers from non-TCG chrome")
	var first_catalog := catalog
	ProfileMgr.create_profile("Ruleset Host Switch", "res://icons_tcg/data/test/test_player_deck.tres")
	check(provider.catalog() != first_catalog, "provider catalogue cache follows profile switching")
	ModLoader.set_mod_enabled("iconic_elements", false)
	var core := TCGRulesetHost.active_provider()
	check(core == TCGRulesetHost.core_provider() and core.ruleset_id() == &"core_tcg", "disabled pack restores core provider")
	check(core.currency_id().is_empty() and core.settings_identity() == &"icons_tcg"
		and core.preset_identity() == &"core_default", "core retains native currency/settings/preset identities")
	check(TCGRulesetHost.provider_for_identity({"id": "unknown"}) == core, "unknown wire identity cannot activate optional rules")
	var canceled := [false]
	check(not TCGModContext.ensure_elements_starter(self, Callable(self, "_mark_canceled").bind(canceled), Callable(self, "_mark_canceled").bind(canceled)),
		"disabled compatibility onboarding refuses entry")
	await get_tree().process_frame
	check(canceled[0], "disabled compatibility onboarding preserves deferred cancellation")
	print("Ruleset host: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func _mark_canceled(flag: Array) -> void:
	flag[0] = true
