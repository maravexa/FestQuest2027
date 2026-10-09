extends Node
## Mounted work/output contract for unchanged Iconic Elements collection detail refreshes.

const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const FactionTheme = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const REPEATS := 200
var failures := 0


func check(ok: bool, message: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + message)
	if not ok:
		failures += 1


func frames(count: int = 4) -> void:
	for _index: int in count:
		await get_tree().process_frame


func _ready() -> void:
	if not ProfileGuard.require_isolated("Iconic Elements refresh work"):
		get_tree().quit(2)
		return
	ProfileMgr.create_profile("Elements refresh", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	var service := Collection.new()
	service.configure(catalog)
	if service.needs_starter():
		service.choose_starter(6)
	var view := CollectionView.new()
	view.configure(catalog, true)
	add_child(view)
	await frames()

	var id := "etg_v_1603"
	view._select_card(id)
	var expected := _snapshot(view._detail.get_presentation())
	var first_model: Variant = view._detail.get_presentation()
	view._select_card(id)
	var final_model: Variant = view._detail.get_presentation()
	check(final_model == first_model,
		"unchanged mounted selections retain one presentation model")
	check(_snapshot(final_model) == expected,
		"coalescing preserves the complete visible presentation output")

	var changed: Dictionary = catalog.cards[id].duplicate(true)
	changed.name = "Refresh Sentinel"
	catalog.cards[id] = changed
	view._select_card(id)
	check(view._detail.get_presentation() != final_model
		and view._detail.get_presentation().title == "Refresh Sentinel",
		"a changed complete card payload invalidates and refreshes the detail")
	var changed_model: Variant = view._detail.get_presentation()
	view._select_card(id)
	check(view._detail.get_presentation() == changed_model,
		"the refreshed payload also coalesces once unchanged")

	var theme: Dictionary = FactionTheme.load_profile()
	theme.enabled = true
	theme.elements["6"].enabled = true
	theme.elements["6"].primary = "123456"
	check(FactionTheme.save_profile(theme, view._profile_scope) == OK,
		"fixture changes a visible faction-theme input")
	view._select_card(id)
	check(view._detail.get_presentation() != changed_model,
		"a faction-theme change invalidates the mounted detail")
	var themed_output := _snapshot(view._detail.get_presentation())
	var themed_model: Variant = view._detail.get_presentation()
	var price: int = service.card_price(id)
	check(not view._buy.get_meta("enabled", false)
		and CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID,
			"refresh-work-affordability", price, {}, ProfileMgr.get_profile_id()) == OK,
		"fixture changes live economy state while the selected detail is unchanged")
	view._select_card(id)
	check(view._detail.get_presentation() == themed_model
		and view._buy.get_meta("enabled", false),
		"unchanged detail coalesces while purchase eligibility still refreshes")

	# Both diagnostics below use the same changed card, enabled theme, and balance.
	var started := Time.get_ticks_usec()
	for _index: int in REPEATS:
		view._select_card(id)
	var mounted_usec := Time.get_ticks_usec() - started
	check(_snapshot(view._detail.get_presentation()) == themed_output,
		"coalesced measurement preserves the themed visible output")

	started = Time.get_ticks_usec()
	for _index: int in REPEATS:
		# Force the pre-coalescing mounted path as a like-for-like reference workload.
		view._detail_presentation_key = ""
		view._select_card(id)
	var reference_usec := Time.get_ticks_usec() - started
	check(_snapshot(view._detail.get_presentation()) == themed_output,
		"forced reference rebuild preserves the coalesced output")
	print("  measurement mounted_coalesced_%d=%dus mounted_forced_rebuild_%d=%dus" % [
		REPEATS, mounted_usec, REPEATS, reference_usec])
	print("ICONIC ELEMENTS REFRESH WORK: %s (%d failures)" % [
		"PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _snapshot(model: Variant) -> String:
	return JSON.stringify({
		"stable_id": str(model.stable_id),
		"title": model.title,
		"costs": model.costs,
		"stats": model.stat_rows,
		"abilities": model.ability_sections,
		"badges": model.badges,
		"hidden": model.hidden,
		"capabilities": model.capabilities,
		"payload": model.payload,
	})
