extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0
var capture_dir := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")

func _ready() -> void:
	if not ProfileGuard.require_isolated("Elements collection"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Elements collection: " + message)

func ready_menu(menu: Control) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while not menu.get_meta("menu_ready", false) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(menu.get_meta("menu_ready", false), "mounted menu reaches readiness before interactions")

func frames(count: int = 5) -> void:
	for index in count:
		await get_tree().process_frame

func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(name + ".png"))

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	ProfileMgr.create_profile("Elements collection", "res://icons_tcg/data/test/test_player_deck.tres")
	var first_profile_id := ProfileMgr.get_profile_id()
	var cached_catalog := TCGModContext.elements_catalog()
	check(cached_catalog == TCGModContext.elements_catalog(), "starter gate and collection route reuse the active profile catalogue")
	var catalog := Catalog.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	var service := Collection.new()
	service.configure(catalog)
	check(service.error.is_empty() and service.saved_decks().is_empty() and service.needs_starter(), "initial profile awaits a starter choice")
	check(service.choose_starter(6) == OK and service.saved_decks().size() == 1, "confirmation grants one Original starter")
	check(service.saved_decks().all(func(deck: Dictionary) -> bool: return service.validate_deck(deck).is_empty()), "chosen starter is an owned legal 30–60 card deck")
	var id := "etg_v_1603"
	var before := service.owned_count(id)
	check(service.grant_cards([id]) == OK and service.owned_count(id) == before + 1, "reward grants original identity")
	check(service.grant_cards(["mg_fire_mage_mik"]) == ERR_INVALID_DATA, "core IDs cannot enter Elements ownership")
	var restored := Collection.new()
	restored.configure(catalog)
	check(restored.owned_count(id) == before + 1, "ownership survives profile reload")
	check(restored.grant_cards([id]) == OK and service.grant_cards([id]) == OK and service.owned_count(id) == before + 3, "independent reward and shop services preserve each other’s grants")
	var baseline: Array = catalog.starter_deck(6)
	var deck := service.active_deck()
	deck.id = "ie_test_deck"
	deck.name = "Fire and Water"
	deck.mark = 7
	deck.portrait_card_id = deck.cards.back()
	check(service.save_deck(deck) == OK and service.active_deck().mark == 7, "save custom deck with mark and any-card portrait")
	check(catalog.starter_deck(6) == baseline, "editing player decks preserves original lists")
	var illegal := deck.duplicate(true)
	illegal.cards = illegal.cards.slice(0, 29)
	check(not service.validate_deck(illegal).is_empty(), "reject fewer than thirty cards")
	illegal.cards.resize(61)
	illegal.cards.fill(id)
	check(not service.validate_deck(illegal).is_empty(), "reject more than sixty cards")
	check(service.set_identity(deck.id, 12, str(deck.cards[0])) == OK, "persist portrait and mark independently")
	restored.load_profile()
	check(restored.active_deck().mark == 12 and restored.active_deck().portrait_card_id == deck.cards[0], "identity survives reload")
	CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:funds", 1000, {}, str(ProfileMgr.get_profile_id()))
	var balance := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	check(service.purchase(id) == OK and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance - service.card_price(id), "shop uses isolated Electrum and mod ownership")
	CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:empty", -CurrencyMgr.get_currency(Collection.CURRENCY_ID), {}, str(ProfileMgr.get_profile_id()))
	before = service.owned_count(id)
	check(service.purchase(id) == ERR_UNAVAILABLE and service.owned_count(id) == before, "insufficient balance does not award a card")
	check(service.card_definition(id).id == StringName(id) and service.card_definition(id).get_meta("iconic_elements").id == id, "shared reward presentation preserves original gameplay identity")
	var reserved: String = service.active_deck().cards[0]
	var reserved_count := service.owned_count(reserved)
	var sell_balance := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	check(not service.sell_warning(reserved).is_empty() and service.sell(reserved) == OK
		and service.owned_count(reserved) == reserved_count - 1
		and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == sell_balance + service.sell_price(reserved),
		"reserved copies can be sold after the caller presents the saved-deck warning")
	check(service.saved_decks().any(func(saved: Dictionary) -> bool: return bool(saved.incomplete))
		and service.deck_entries().any(func(entry: Dictionary) -> bool:
			return int(entry.group_key) == Collection.INCOMPLETE_GROUP_KEY and entry.group_label == Collection.INCOMPLETE_GROUP_LABEL),
		"ownership-short saved decks move to the Incomplete Decks picker group")
	check(service.save_deck(service.active_deck()) == OK,
		"structurally legal incomplete lists remain saveable as target decks")
	check(service.grant_cards([reserved]) == OK
		and service.saved_decks().all(func(saved: Dictionary) -> bool: return saved.valid and not saved.incomplete),
		"reacquiring the missing copy automatically restores incomplete decks")
	verify_fidelity(service, catalog)
	var element_banners: Array = ProfileMgr.get_banners().filter(func(entry: Dictionary) -> bool: return str(entry.id).begins_with("iconic_element_"))
	check(element_banners.size() == 12, "shared profile registers one Iconic Elements banner per element")
	check(element_banners.all(func(entry: Dictionary) -> bool:
		return not str(entry.label).ends_with(" Collector")),
		"Iconic Elements profile banners use only the element name")
	check(element_banners.all(func(entry: Dictionary) -> bool:
		var element: int = str(entry.id).trim_prefix("iconic_element_").to_int()
		return entry.color == Adapter.element_color(element)),
		"all twelve shared banners retain their element colors")
	var profile_ui := preload("res://icons_tcg/scenes/player_profile.tscn").instantiate() as PlayerProfileController
	add_child(profile_ui)
	await frames()
	profile_ui._landing_banner_button.pressed.emit()
	await frames()
	var element_banner_buttons: Array[Button] = []
	for grid: GridContainer in profile_ui._banner_grids:
		for child: Node in grid.get_children():
			if child is Button and str(child.get_meta(&"banner_id", "")).begins_with("iconic_element_"):
				element_banner_buttons.append(child)
	check(element_banner_buttons.size() == 12,
		"shared banner popup lists all twelve enabled Iconic Elements banners")
	check(element_banner_buttons.all(func(button: Button) -> bool: return button.disabled),
		"unearned Iconic Elements banners remain visible in the locked section")
	profile_ui.queue_free()
	await frames()
	var picture_entries: Array = ProfileMgr.get_external_picture_entries().filter(func(entry: Dictionary) -> bool: return str(entry.pic_id).begins_with("external:iconic_elements:"))
	check(not picture_entries.is_empty() and picture_entries.all(func(entry: Dictionary) -> bool: return ProfileMgr.get_picture_source_texture(entry.pic_id) != null), "owned mod card art is available to the shared profile picture picker")
	var collectible_ids: Array = catalog.cards.keys().filter(func(card_id: String) -> bool: return not bool(catalog.cards[card_id].get("token", false)))
	check(service.grant_cards(collectible_ids) == OK, "collection fixture can acquire every non-token Original card")
	check(element_banners.all(func(entry: Dictionary) -> bool: return ProfileMgr.is_banner_unlocked(entry.id)), "owning every Bazaar family unlocks all twelve element banners")
	for suffix: String in ["entropy_collector", "entropy_curator", "death_collector", "death_curator", "gravity_collector", "gravity_curator", "earth_collector", "earth_curator", "life_collector", "life_curator", "fire_collector", "fire_curator", "water_collector", "water_curator", "light_collector", "light_curator", "air_collector", "air_curator", "time_collector", "time_curator", "darkness_collector", "darkness_curator", "aether_collector", "aether_curator", "shard_collector", "dragon_tamer", "nymphomaniac"]:
		check(AchievementMgr.is_unlocked(StringName("mod:iconic_elements:" + suffix)), "collection condition unlocks " + suffix)
	var core := preload("res://icons_tcg/scenes/deck_builder.tscn").instantiate() as DeckBuilderController
	add_child(core)
	await ready_menu(core)
	await frames()
	check(core._shell.get_script() == preload("res://icons_tcg/ui/deck_shop_shell.gd"), "core deck builder uses the same extracted shell")
	core._shell.controls_button.pressed.emit()
	check(core._controls_page.visible and not core._filters_page.visible, "shared controls page still drives the core controller")
	core._shell.filters_button.pressed.emit()
	core._right_wrap.set_expanded(true)
	check(core._deck_grid_browser._target_columns == 8, "shared deck expander preserves core eight-column behavior")
	core._right_wrap.set_expanded(false)
	await capture("core-deck")
	core.goto_tab(DeckBuilderController.Tab.SHOP)
	await capture("core-shop")
	core.queue_free()
	await frames()
	var view := CollectionView.new()
	view.configure(catalog, true)
	add_child(view)
	await ready_menu(view)
	await frames()
	view._open_particle_editor()
	await frames()
	var particle_editor := get_viewport().find_child("ParticleEditor", false, false)
	check(particle_editor != null and particle_editor.quick_color_texture_factory.is_valid()
		and particle_editor.card_preview_factory.is_valid(),
		"collection entry opens the shared particle editor with quanta-orb and field-card factories")
	if particle_editor != null:
		check(particle_editor._quick_buttons.size() == 12
			and particle_editor._quick_buttons.all(func(button: Button) -> bool:
				return button.icon != null and button.icon_alignment == HORIZONTAL_ALIGNMENT_CENTER),
			"all twelve supplied quanta orbs are centered in their quick-color cells")
		particle_editor.queue_free()
		await frames()
	check(view._shell.get_script() == preload("res://icons_tcg/ui/deck_shop_shell.gd") and view._inventory_browser is CardBrowserController and view._deck_browser == null, "mod Shop uses the shared shell and virtualized inventory while deferring Deck")
	check(view._deck_picker == null and view._detail is CardDetailCreaturePanel, "Shop constructs detail without the unused deck selector")
	check(view._buy_tab.visible and view._sell_tab.visible
		and view._buy_tab.get_theme_color("font_color") == MenuStyle.ACTIVE_TAB_GOLD,
		"shop opens with visible Buy and Sell tabs and Buy selected")
	check(view._buy_tab.size_flags_horizontal == Control.SIZE_EXPAND_FILL
		and view._sell_tab.size_flags_horizontal == Control.SIZE_EXPAND_FILL
		and (view._buy_tab.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == CollectionView.BUY_COLOR
		and (view._sell_tab.get_theme_stylebox("normal") as StyleBoxFlat).bg_color == CollectionView.SELL_COLOR,
		"Buy and Sell tabs expand across the panel with their green and red action colors")
	check(view._inventory_browser._sort_field == "guild", "shop defaults to grouping cards by element")
	var purchasable_ids: Array = catalog.cards.keys().filter(func(card_id: String) -> bool:
		return service.can_purchase(card_id))
	check(view._inventory_browser._grouped and view._inventory_browser._slots.size() == purchasable_ids.size(),
		"shop creates one tile per purchasable base-card identity")
	var shop_cards: Array = view._inventory_browser._visible_cards
	check(shop_cards.size() == purchasable_ids.size() and shop_cards.all(func(card: CardDefinition) -> bool:
		return (int(card.faction) == int(card.get_meta("iconic_elements").element)
			and service.can_purchase(str(card.id)))),
		"shop definitions are purchasable and carry their Original element as the shared grouping key")
	var compact_tile = view._inventory_browser._tiles[0]
	var compact_cost := compact_tile._cost as RichTextLabel
	check(compact_tile.compact_face and not compact_tile._rules.scroll_active
		and compact_tile._rules.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"tiny shop detail cards crop overflowing rules without nested scrolling")
	check(compact_cost.autowrap_mode == TextServer.AUTOWRAP_OFF,
		"tiny shop detail-card quanta costs stay on one line")
	var element_ordered := true
	for index: int in range(1, shop_cards.size()):
		var previous: CardDefinition = shop_cards[index - 1]
		var current: CardDefinition = shop_cards[index]
		if int(previous.faction) > int(current.faction) or (previous.faction == current.faction and previous.card_name.to_lower() > current.card_name.to_lower()):
			element_ordered = false
			break
	check(element_ordered, "shop groups elements in catalogue order and alphabetizes within each group")
	var portrait_id: String = view.working_deck.portrait_card_id
	view._switch_mode(false)
	await frames()
	check(view._deck_browser is CardBrowserController and view._deck_picker is DeckPickerButton,
		"entering Deck constructs the shared browser and selector")
	check(view._identity._portrait.texture == Adapter.detail_art(catalog.cards[portrait_id]), "pillar deck identity uses the mod-owned Original illustration")
	var portrait_tile: Button = view._identity._portrait_tile(StringName(portrait_id))
	check(portrait_tile.get_child(0).get_child(0).texture == view._identity._portrait.texture, "portrait picker and current identity show the same illustration")
	portrait_tile.free()
	view._switch_mode(true)
	await frames()
	check(view.card_ids.size() == purchasable_ids.size() and view.card_ids.all(func(card_id: String) -> bool:
		return service.can_purchase(card_id)) and view._type_buttons.size() == 5,
		"shop gates upgraded and otherwise unavailable cards")
	check(not view._upgraded_button.visible, "shop hides the inapplicable upgraded-card filter")
	check(not view._all_shop_cards_button.visible, "shop hides the complete-catalogue filter without Dev Tools")
	DevTools.set_dev_tools_enabled(true)
	check(view._all_shop_cards_button.visible
		and view._all_shop_cards_button.has_meta(MenuStyle.SEMANTIC_COLOR_META),
		"Dev Tools adds the shared green complete-catalogue filter to Shop")
	view._all_shop_cards_button.pressed.emit()
	check(view.card_ids.size() == catalog.cards.size()
		and view.card_ids.any(func(card_id: String) -> bool: return not service.can_purchase(card_id)),
		"developer Shop filter exposes every card without changing purchase eligibility")
	var unavailable_id: String = view.card_ids.filter(func(card_id: String) -> bool:
		return not service.can_purchase(card_id))[0]
	view._select_card(unavailable_id)
	check(not bool(view._buy.get_meta("enabled", true)) and view._buy_cost.text == "—",
		"complete catalogue keeps unavailable cards visibly unpurchasable")
	view._all_shop_cards_button.pressed.emit()
	DevTools.set_dev_tools_enabled(false)
	view._sell_tab.pressed.emit()
	var owned_total := 0
	for count: Variant in view.service.owned_cards().values():
		owned_total += int(count)
	check(not view._shop_buy_scope and not view._inventory_browser._grouped
		and view._inventory_browser._sort_field == "guild" and view._inventory_browser._slots.size() == owned_total,
		"Sell tab opens the element-sorted inventory with one tile per owned card instance")
	check(view._inventory_count.text == "(%d cards)" % owned_total,
		"Sell inventory count reports physical copies rather than grouped identities")
	check(view.card_ids.all(func(card_id: String) -> bool: return view.service.owned_count(card_id) > 0)
		and view._sell.is_visible_in_tree() and not view._buy.is_visible_in_tree(),
		"Sell scope contains owned cards and exposes its matching action")
	view._select_card(reserved)
	check(view.service.sellable_count(reserved) == view.service.owned_count(reserved)
		and view.service.sell_warning(reserved).is_empty(),
		"sell-scope fixture starts with one copy above its saved-deck requirement")
	view._sell_requested()
	check(view.service.sell_warning(reserved).is_empty() == false and bool(view._sell.get_meta("enabled", false)),
		"selling the excess copy leaves reserved copies sellable behind a warning")
	var before_confirmed_sale: int = view.service.owned_count(reserved)
	var blocked_click := InputEventMouseButton.new()
	blocked_click.button_index = MOUSE_BUTTON_LEFT
	blocked_click.pressed = true
	view._sell.gui_input.emit(blocked_click)
	var sale_notices := view.get_children().filter(func(node: Node) -> bool: return node is StyledConfirmDialog)
	check(sale_notices.size() == 1 and sale_notices[0]._ok_button.text == "CONFIRM"
		and view.service.owned_count(reserved) == before_confirmed_sale,
		"selling a saved-deck copy pauses on an explicit Confirm warning")
	if not sale_notices.is_empty():
		sale_notices[0]._ok_button.pressed.emit()
	await frames()
	check(view.service.owned_count(reserved) == before_confirmed_sale - 1
		and view.service.saved_decks().any(func(saved: Dictionary) -> bool: return bool(saved.incomplete))
		and view.service.deck_entries().any(func(entry: Dictionary) -> bool:
			return int(entry.group_key) == Collection.INCOMPLETE_GROUP_KEY),
		"Confirm commits the sale and retains affected lists in Incomplete Decks")
	view._buy_tab.pressed.emit()
	check(view._shop_buy_scope and view._inventory_browser._grouped
		and view._inventory_browser._sort_field == "guild" and view._buy.is_visible_in_tree(),
		"Buy tab restores the grouped Bazaar offer scope")
	check(view._stat_filter.item_count == 6 and view._element_buttons.size() == 13, "stat and element filters use Elements fields")
	var elements_grid: Node = view._element_buttons[1].get_parent()
	check(elements_grid is GridContainer and elements_grid.columns >= 1 and elements_grid.columns <= 12 and elements_grid.get_child_count() == 12, "twelve elements retain adaptive columns")
	var previous_window_size := get_window().size
	var previous_content_scale_size := get_window().content_scale_size
	get_window().size = Vector2i(1024, 600)
	get_window().content_scale_size = Vector2i(1024, 600)
	await frames()
	check(get_viewport().get_visible_rect().size == Vector2(1024, 600),
		"Elements filter fixture uses the supported 1024x600 logical viewport")
	check(view._inventory_browser._columns < 4 and view._inventory_browser._card_size.x >= 168.0
		and is_equal_approx(view._inventory_browser._card_size.y / view._inventory_browser._card_size.x, 340.0 / 240.0),
		"1024x600 catalogue sheds columns before fixed-ratio cards become unreadably narrow")
	for section: Dictionary in view._filter_accordion.sections:
		if section.title == "Types" and not section.open:
			section.header.pressed.emit()
	await frames()
	for button: Button in view._type_buttons:
		view._shell.filter_scroll.ensure_control_visible(button)
		await frames()
		check(button.is_visible_in_tree() and view._shell.filter_scroll.get_global_rect().encloses(button.get_global_rect()), "each Elements type filter is reachable through its sidebar scroller")
	check(not view._shell.filter_wrap.get_global_rect().intersects(view._shell.inventory_column.get_global_rect())
		and not view._shell.inventory_column.get_global_rect().intersects(view._shell.detail_wrap.get_global_rect()),
		"landscape filter, catalogue and detail regions remain separate siblings")
	await capture("filters-floor")
	get_window().size = Vector2i(600, 900)
	get_window().content_scale_size = Vector2i(600, 900)
	await frames()
	check(get_viewport().get_visible_rect().size == Vector2(600, 900),
		"Elements filter fixture applies its narrow logical viewport")
	check(view._shell._narrow_catalogue_layout and view._shell._compact_nav.visible, "narrow Elements exposes pane navigation")
	view._shell._compact_nav.get_child(2).pressed.emit()
	await frames()
	check(view._shell.detail_wrap.visible and not view._shell.inventory_column.visible, "narrow Details pane is separate from Cards")
	var narrow_viewport := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	# Portrait is a supplemental probe. Hidden controls retain old rectangles; test
	# each active scope after its real container layout instead of measuring hidden siblings.
	await verify_shop_scopes(view, "supplemental-portrait")
	check(view._detail._atk_ability_text.scroll_active
		and view._detail.get_global_rect().encloses(view._detail._atk_ability_text.get_global_rect()),
		"narrow detail keeps complete rules in its owned text scroller")
	await capture("filters-narrow")
	for extent: Vector2i in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,600), Vector2i(1024,768)]:
		get_window().size = extent
		get_window().content_scale_size = Vector2i(roundi(float(extent.x)/extent.y*1080),1080)
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
		await frames(15)
		await verify_shop_scopes(view, "%dx%d" % [extent.x,extent.y])
	get_window().size = previous_window_size
	get_window().content_scale_size = previous_content_scale_size
	await frames()
	check(view._element_buttons[0].get_parent() != elements_grid, "Chroma filter stays separate from the twelve elements")
	check(view._element_buttons.all(func(button: Button) -> bool: return button.custom_minimum_size.y >= 60 and button.get_theme_constant("icon_max_width") == 40), "element filter buttons provide sixty-pixel height and larger symbols")
	view._element_buttons[7].pressed.emit()
	view._filter_cards()
	check(not view.card_ids.is_empty() and view.card_ids.all(func(card_id: String) -> bool: return catalog.cards[card_id].element == 7), "element filter buttons apply their selection")
	view.set_filter("element", -1)
	view.set_filter("kind", "permanent")
	view._filter_cards()
	check(view.card_ids.size() > 0 and view.card_ids.all(func(card_id: String) -> bool: return catalog.cards[card_id].kind in ["permanent", "pillar"]), "permanent filter includes resource pillars")
	view.set_filter("kind", "")
	view.set_filter("element", 6)
	view._filter_cards()
	check(view.card_ids.all(func(card_id: String) -> bool: return catalog.cards[card_id].element == 6), "element filtering replaces factions")
	view.set_filter("element", -1)
	view._filter_cards()
	view._select_card(id)
	view._bar.activate_deck_button()
	check(not view.shop_mode and not view._buy.is_visible_in_tree() and view._inventory_browser._sort_field == "guild", "profile deck button switches in place with element-sorted inventory")
	check(not view._inventory_browser._grouped and not view._deck_browser._grouped and not view._group_button.visible,
		"deck building always shows individual inventory and deck copies")
	check(view._deck_browser._slots.size() == view.working_deck.cards.size(),
		"deck grid renders one tile for every card instance")
	view._upgraded_button.pressed.emit()
	check(view.card_ids.all(func(card_id: String) -> bool: return bool(catalog.cards[card_id].upgraded)),
		"upgraded filter also limits the deck-building inventory")
	view._upgraded_button.pressed.emit()
	view._rename_deck()
	var name_prompts := view.get_children().filter(func(node: Node) -> bool: return node is StyledPromptDialog)
	check(name_prompts.size() == 1, "touch-friendly rename action opens the shared text prompt")
	name_prompts[0]._line_edit.text = "Mobile Renamed Deck"
	name_prompts[0]._ok_button.pressed.emit()
	check(view.working_deck.name == "Mobile Renamed Deck" and view._dirty,
		"rename prompt edits the selected saved-deck draft")
	view._bar.activate_shop_button()
	check(view.shop_mode and view._buy.is_visible_in_tree() and view._inventory_browser._sort_field == "guild" and view._inventory_browser._grouped,
		"profile shop button switches in place with grouped element catalogue")
	await capture("shop")
	view._edit_button.pressed.emit()
	await frames()
	check(view._mod_editor is PanelContainer and view._mod_editor._shell != null,
		"shared shop gear opens the dedicated shop-shell card editor")
	view._mod_editor.closed.emit()
	await frames()
	view._switch_mode(false)
	view._identity._open_tray(false)
	await frames()
	check(view._identity._grid.get_child_count() == 12, "same header popup chooses twelve elements")
	await capture("deck-elements")
	view._identity._grid.get_child(5).pressed.emit()
	restored.load_profile()
	check(view.working_deck.mark == 6 and restored.active_deck().mark == 6, "element popup click persists its choice immediately")
	view._identity.close_tray()
	view._identity._open_tray(true)
	await frames()
	check(view._identity.icon_choices().size() == Collection.count_cards(view.working_deck.cards).size(), "portrait picker includes every card kind in deck")
	await capture("deck-portraits")
	var portrait_choice: StringName = view._identity.icon_choices()[1]
	view._identity._grid.get_child(1).pressed.emit()
	restored.load_profile()
	check(str(view.working_deck.portrait_card_id) == str(portrait_choice) and str(restored.active_deck().portrait_card_id) == str(portrait_choice), "portrait popup click persists non-creature artwork immediately")
	var active_id: String = restored.active_deck().id
	var active_entry: Dictionary = restored.deck_entries().filter(func(entry: Dictionary) -> bool: return entry.key == active_id)[0]
	check(str(active_entry.deck.profile_card_id) == str(portrait_choice), "shared deck grid retains the chosen mod portrait identity for any card type")
	view._identity.close_tray()
	view._deck_picker._open_picker()
	await frames()
	var pickers := view._deck_picker._layer.get_children().filter(func(node: Node) -> bool: return node is SavedDeckPickerPopup)
	check(pickers.size() == 1 and pickers[0]._grid._entries.size() == service.saved_decks().size(), "shared deck grid loads profile deck records")
	check(pickers.size() == 1 and pickers[0]._grid._entries.any(func(entry: Dictionary) -> bool:
		return entry.group_label == Collection.INCOMPLETE_GROUP_LABEL),
		"saved-deck picker exposes ownership-short lists under Incomplete Decks")
	check(not pickers[0]._grid._filter_toggle.visible, "EtG deck picker never exposes donor faction filters")
	await capture("saved-decks")
	pickers[0].queue_free()
	view.queue_free()
	await frames()
	var builder := CollectionView.new()
	builder.configure(catalog, false)
	add_child(builder)
	await ready_menu(builder)
	await frames()
	check(builder.card_ids.all(func(card_id: String) -> bool: return service.owned_count(card_id) > 0) and not builder._buy.is_visible_in_tree(), "deck builder filters to owned EtG cards")
	await capture("deck")
	var closed_on_profile := [false]
	builder.closed.connect(func() -> void: closed_on_profile[0] = true)
	ProfileMgr.create_profile("Second Elements", "res://icons_tcg/data/test/test_player_deck.tres")
	check(TCGModContext.elements_catalog() != cached_catalog, "cached catalogue never carries card edits across profiles")
	await frames()
	check(closed_on_profile[0], "profile creation closes the old collection view")
	var second_profile_id := ProfileMgr.get_profile_id()
	ProfileMgr.switch_profile(first_profile_id)
	closed_on_profile[0] = false
	ProfileMgr.switch_profile(second_profile_id)
	await frames()
	check(closed_on_profile[0], "profile switching closes the old collection view")
	closed_on_profile[0] = false
	ProfileMgr.profile_deleted.emit()
	await frames()
	check(closed_on_profile[0], "profile deletion closes the old collection view")
	builder.queue_free()
	await frames()
	check(service.grant_cards([id]) == ERR_UNAUTHORIZED, "stale service cannot write across profile switch")
	var second := Collection.new()
	second.configure(catalog)
	check(second.saved_decks().is_empty() and second.needs_starter(), "new profile does not inherit custom deck records or starter choice")
	var path := ProfileMgr.get_profile_path(Collection.FILE_NAME)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("malformed fixture")
	file.close()
	check(not second.load_profile() and second.grant_cards([id]) != OK and FileAccess.get_file_as_string(path) == "malformed fixture", "malformed saved collection is preserved")
	print("ICONIC ELEMENTS COLLECTION: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func verify_fidelity(service: RefCounted, catalog: RefCounted) -> void:
	var legal := {"name": "Family", "mark": 5, "cards": [], "portrait_card_id": ""}
	for _index: int in 24:
		legal.cards.append("etg_v_1500")
	for _index: int in 6:
		legal.cards.append("etg_v_1502")
	check(service.validate_deck(legal, false).is_empty(), "pillars exempt from six-copy cap")
	legal.cards[29] = "etg_v_3502"
	check(service.validate_deck(legal, false).is_empty(), "five base plus one upgraded card legal")
	legal.cards.append("etg_v_3502")
	check(not service.validate_deck(legal, false).is_empty(), "six-copy limit aggregates base and upgraded family")
	legal.cards[30] = "etg_v_1032"
	check(not service.validate_deck(legal, false).is_empty() and service.grant_cards(["etg_v_1032"]) == ERR_INVALID_DATA, "tokens cannot enter decks or be newly granted")
	check(service.card_price("etg_v_1500") == 6 and service.sell_price("etg_v_1500") == 4 and service.card_price("etg_v_1550") == 24 and service.sell_price("etg_v_1550") == 16, "wiki pillar and pendulum prices")
	check(service.card_price("etg_v_1502") == 26 and service.sell_price("etg_v_1502") == 18 and service.card_price("etg_v_1501") == 106 and service.sell_price("etg_v_1501") == 74, "independent wiki common and dragon prices")
	for blocked: String in ["etg_v_1509", "etg_v_3502", "etg_v_1032", "etg_v_1520", "etg_v_1016"]:
		check(not service.can_purchase(blocked) and service.purchase(blocked) == ERR_INVALID_PARAMETER, "rare/upgraded/token/mark card unavailable in Bazaar: " + blocked)
	check(not service.level_unlocked(6) and service.upgrade_card("etg_v_1600") == ERR_UNAVAILABLE, "False Gods and upgrades gated behind quests")
	var snapshot: Dictionary = service.prepare_grant([]).data
	var legacy := snapshot.duplicate(true)
	legacy.decks[0].cards.append("etg_v_1032")
	legacy.owned["etg_v_1032"] = 1
	Collection.ProfileJSON.write(ProfileMgr.get_profile_path(Collection.FILE_NAME), legacy)
	check(service.load_profile() and not service.saved_decks()[0].valid and service.owned_count("etg_v_1032") == 1, "invalid legacy deck and possessed token preserved for repair")
	Collection.ProfileJSON.write(ProfileMgr.get_profile_path(Collection.FILE_NAME), snapshot)
	service.load_profile()
	var code := preload("res://mods/iconic_elements/scripts/deck_code.gd")
	var exported := code.export_wiki(catalog.cards, service.active_deck().cards)
	var parsed := code.parse(catalog.cards, exported, 6)
	check(parsed.error.is_empty() and parsed.cards == service.active_deck().cards and parsed.mark == 6, "wiki code roundtrip preserves card identities and selected mark")
	check(not code.parse(catalog.cards, "!!!", 1).error.is_empty(), "invalid deck code rejected without changing deck")
	check(code.parse(catalog.cards, "5bs", 5).cards == ["etg_v_1500"], "independent Flash Emerald Pillar code maps to Original identity")
	_commit_match_progress(service, 0)
	check(service.quest_status().ready and service.claim_quest() == OK and service.quest_status().index == 1, "tutorial quest claimed once after level0 win")
	var smaller: Dictionary = service.active_deck()
	smaller.cards.pop_back()
	if smaller.portrait_card_id not in smaller.cards:
		smaller.portrait_card_id = smaller.cards[0]
	check(service.save_deck(smaller) == OK and service.claim_quest() == OK, "saving smaller deck completes deck-improvement quest")
	check(service.claim_quest() == OK, "completed real purchase and sale satisfy Bazaar quest")
	_commit_match_progress(service, 1)
	check(service.claim_quest() == OK, "level1 quest reward")
	_commit_match_progress(service, 2)
	check(service.claim_quest() == OK, "level2 quest reward")
	for _index: int in 15:
		_commit_match_progress(service, 3)
	check(int(service.progression_state().score) >= 500 and service.claim_quest() == OK, "score milestone quest ready after health/mastery wins")
	var weapons: Array = service.rare_weapon_ids()
	check(weapons.size() == 12 and service.claim_quest("etg_v_1500") == ERR_INVALID_PARAMETER, "rare quest only offers twelve elemental weapons")
	check(service.claim_quest(str(weapons[0])) == OK and service.level_unlocked(6) and service.quest_status().complete, "rare reward unlocks upgrades and False Gods")
	check(service.claim_quest(str(weapons[0])) == ERR_UNAVAILABLE, "rare quest cannot be reclaimed")
	CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:upgradefunds", 1500, {}, str(ProfileMgr.get_profile_id()))
	var base := "etg_v_1600"
	var before: int = service.owned_count(base)
	var upgraded: int = service.owned_count("etg_v_3600")
	var funds := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	check(service.upgrade_card(base) == OK and service.owned_count(base) == before - 1 and service.owned_count("etg_v_3600") == upgraded + 1 and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == funds - 1500, "upgrade converts exactly one owned copy for1500 Electrum")
	check(CurrencyMgr.get_currency_history(Collection.CURRENCY_ID).back().reason.begins_with("Upgrade:") and int(CurrencyMgr.get_currency_history(Collection.CURRENCY_ID).back().score_delta) == -1500, "real upgrade ledger records one priced conversion")
	check(service.saved_decks().all(func(deck: Dictionary) -> bool: return service.validate_deck(deck).is_empty()), "upgrading reserved pillar minimally repairs every saved deck")

func _commit_match_progress(service: RefCounted, level: int) -> void:
	var prepared: Dictionary = service.prepare_match_progress(true, level, 100, 100)
	check(prepared.error == OK, "prepare progression event")
	var status := CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:progress:" + Crypto.new().generate_random_bytes(8).hex_encode(), 0, {Collection.FILE_NAME: prepared.data}, str(ProfileMgr.get_profile_id()))
	check(status == OK and service.load_profile(), "persist progression atomically")

func verify_shop_scopes(view: Control, label: String) -> void:
	for pair: Array in [["buy",view._buy_tab,view._buy],["sell",view._sell_tab,view._sell],["upgrade",view._upgrade_tab,view._upgrade]]:
		pair[1].pressed.emit()
		await frames()
		var bounds := get_viewport().get_visible_rect()
		for tab: Button in [view._buy_tab,view._sell_tab,view._upgrade_tab]:
			check(tab.is_visible_in_tree() and bounds.encloses(tab.get_global_rect()), "shop scope tab reachable " + label + " " + tab.text)
		var action: Control = pair[2]
		check(action.is_visible_in_tree() and bounds.encloses(action.get_global_rect()) and action.size.y >= 48,
			"active shop action is reachable at its intended height " + label + " " + str(pair[0]))
		check([view._buy,view._sell,view._upgrade].filter(func(control: Control) -> bool: return control.is_visible_in_tree()).size() == 1,
			"only the selected shop action owns visible layout " + label + " " + str(pair[0]))
		await capture("shop-" + label + "-" + str(pair[0]))
	view._buy_tab.pressed.emit()
	await frames()
