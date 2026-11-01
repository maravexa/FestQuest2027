extends Node
## Mounted consumers and real asynchronous requests, using an isolated profile.
const Artwork = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const View = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const ShopTile = preload("res://mods/iconic_elements/scripts/shop_card.gd")
const Model = preload("res://icons_tcg/scripts/presentation/card_presentation_model.gd")
const Builder = preload("res://icons_tcg/scripts/deck_builder_controller.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const ART := "res://mods/iconic_elements/assets/card_art/"
var failures := 0
var checks := 0
var deliveries: Array[String] = []
var textures: Array[Texture2D] = []

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Card browser artwork: " + label)

func frames(count := 8) -> void:
	for _index: int in count:
		await get_tree().process_frame

func delivered(texture: Texture2D, label: String) -> void:
	deliveries.append(label)
	textures.append(texture)

func drain(service: Node) -> void:
	for _index: int in 240:
		if int(service.statistics().inflight) == 0 and int(service.statistics().queued) == 0:
			return
		await get_tree().process_frame
	check(false, "loader drains within bounded frames")

func _ready() -> void:
	if not Guard.require_isolated("Card browser artwork verification"):
		get_tree().quit(2)
		return
	run.call_deferred()

func run() -> void:
	print("Artwork check: queue, priority and eviction")
	ProfileMgr.create_profile("Card Browser Artwork", "res://icons_tcg/data/test/test_player_deck.tres")
	var loader := Artwork.new()
	add_child(loader)
	loader.max_inflight = 1
	loader.max_cache_entries = 2
	loader.max_cache_bytes = 3 * 1024 * 1024
	var first := {"path": ART + "ie_photon.png"}
	var second := {"path": ART + "ie_pegasus.png"}
	var third := {"path": ART + "ie_blessing.png"}
	var canceled: int = loader.subscribe(first, self, delivered.bind("canceled"))
	loader.cancel(canceled)
	check(loader.statistics().queued == 0, "canceling a queued request does not dispatch it")
	loader.max_queued = 1
	var queued: int = loader.subscribe(first, self, delivered.bind("queued"))
	check(loader.subscribe(second, self, delivered.bind("overflow")) == -1 and loader.statistics().queued == 1,
		"backpressure bounds the queue without recording a missing-image result")
	loader.cancel(queued)
	loader.max_queued = 256
	loader.subscribe(first, self, delivered.bind("alias-a"))
	loader.subscribe(first, self, delivered.bind("alias-b"))
	check(loader.statistics().queued == 1, "two cards sharing one source queue one decode")
	loader.subscribe(second, self, delivered.bind("visible"), 10)
	await drain(loader)
	check(deliveries == ["visible", "alias-a", "alias-b"], "visible artwork loads ahead of buffer artwork")
	check(textures.size() == 3 and textures[1] == textures[2] and textures[0] != null,
		"deduplicated consumers receive the same real texture")
	loader.subscribe(third, self, delivered.bind("third"))
	await drain(loader)
	check(loader.statistics().cached <= 2 and loader.statistics().bytes <= loader.max_cache_bytes,
		"scrolling across new artwork respects both cache limits")
	deliveries.clear()
	textures.clear()
	loader.invalidate_path(first.path)
	var started: int = loader.subscribe(first, self, delivered.bind("abandoned"))
	loader._process(0.0)
	check(loader.statistics().inflight == 1, "real load starts within the concurrency cap")
	loader.cancel(started)
	await drain(loader)
	check(deliveries.is_empty() and loader.statistics().subscriptions == 0,
		"an abandoned started load drains without delivering to its consumer")
	loader.subscribe({"path": first.path, "revision": "old"}, self, delivered.bind("old-revision"))
	loader._process(0.0)
	loader.invalidate_path(first.path)
	loader.subscribe({"path": first.path, "revision": "new"}, self, delivered.bind("new-revision"))
	await drain(loader)
	check(deliveries == ["new-revision"] and textures.back() != null,
		"invalidating an in-flight source drains it before delivering a new revision")
	print("Artwork check: user-image loading")
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var directory := "user://browser_artwork_fixture/"
	DirAccess.make_dir_recursive_absolute(directory)
	image.save_png(directory + "sample.png")
	ModLoader._load_mod_art(directory, "browser_fixture")
	check(ModLoader.get_mod_art_path(&"mod_browser_fixture_sample") == directory + "sample.png"
		and not ModLoader._mod_textures.has(&"mod_browser_fixture_sample"),
		"conventional mod discovery indexes user images without decoding them")
	loader.subscribe({"path": directory + "sample.png"}, self, delivered.bind("user-image"))
	await drain(loader)
	check(not textures.is_empty() and textures.back().get_width() == 16, "user images decode and finalize through the shared service")
	loader.queue_free()
	await frames(1)
	print("Artwork check: mounted mod catalogue")
	var catalog := Catalog.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection := Collection.new()
	collection.configure(catalog)
	collection.choose_starter(6)
	var shared_loader: Node = Artwork.shared()
	var before: int = shared_loader.statistics().cached
	var view := View.new()
	view.configure(catalog, true)
	check(shared_loader.statistics().cached == before and catalog.cards.size() == 478 and view._definitions.is_empty(),
		"complete mod metadata is available without eagerly constructing display models or artwork")
	var fixture_id:String=str(catalog.cards.keys()[0])
	var requested:CardDefinition=view._definition(fixture_id)
	check(requested!=null and view._definitions.size()==1 and shared_loader.statistics().cached==before,"only the requested display definition is materialized without decoding art")
	check(view._definitions.values().all(func(definition: CardDefinition) -> bool:
		return definition.art_battle == null and definition.art_thumbnail == null), "browser definitions do not pin decoded artwork")
	add_child(view)
	while not bool(view.get_meta("menu_ready",true)):await get_tree().process_frame
	await frames(30)
	check(view._deck_browser == null and view._deck_picker == null, "Shop defers its unused deck picker and grid")
	check(view._inventory_browser._source_row == null, "mod filters omit unused core filter construction")
	var tile: HandCard = view._inventory_browser._tiles[0]
	view._inventory_browser._park_tile(tile)
	check(tile.get_presentation() == null and tile._art_rect.texture == null,
		"parking a menu tile releases its art and model")
	# Test the actual browser generation guard: block dispatch, rebind an existing tile, then drain.
	print("Artwork check: stale tile delivery")
	shared_loader.max_inflight = 0
	var browser: CardBrowserController = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	browser.set_builtin_filters_enabled(false)
	browser.set_owns_hover_preview(false)
	browser.set_card_source([])
	browser.tile_factory = func() -> HandCard: return ShopTile.new()
	var current := {"id": "fixture", "name": "Fixture", "kind": "spell", "element": 8,
		"bundled_art_path": ART + "ie_sanctuary.png"}
	var adapter: GDScript = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
	browser.set_presentation_provider(func(_definition: CardDefinition) -> Variant: return adapter.presentation(current, false))
	add_child(browser)
	browser.size = Vector2(600, 500)
	browser.set_card_source([adapter.make_definition(current, false)])
	await frames()
	current.bundled_art_path = ART + "ie_hope_upgraded.png"
	browser.refresh_visibility()
	await frames()
	shared_loader.max_inflight = 4
	await drain(shared_loader)
	var rebound: HandCard = browser._tiles[0]
	check(rebound._detail._art_rect.texture == shared_loader.load_now({"path": current.bundled_art_path}),
		"same-ID rebinding cannot repaint the tile with stale artwork")
	browser.hide()
	check(browser._bound.is_empty() and rebound._detail._art_rect.texture == null,
		"hidden browsers suspend binding and release renderer artwork")
	browser.queue_free()
	await verify_lightweight_stale(shared_loader)
	view._switch_mode(false)
	await frames()
	check(view._deck_browser != null and view._deck_picker != null, "entering Deck builds deferred controls")
	view._switch_mode(true)
	await frames()
	check(view._deck_browser._bound.is_empty(), "returning to Shop parks hidden deck tiles")
	view.queue_free()
	await frames()
	print("Artwork check: lazy core panes")
	var core: DeckBuilderController = preload("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	core.start_tab = Builder.Tab.SHOP
	add_child(core)
	await frames()
	check(core._deck_grid_browser == null and core._editor_grid_browser == null and core._stats_panel == null,
		"core Shop lazily constructs other editor panes")
	core._set_active_tab(Builder.Tab.DECK_BUILDER)
	await frames()
	check(core._deck_grid_browser != null, "core Deck remains available after lazy Shop startup")
	core.queue_free()
	await frames()
	await drain(shared_loader)
	print("CARD BROWSER ARTWORK: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_lightweight_stale(shared_loader: Node) -> void:
	# Test the actual browser generation guard: block dispatch, rebind an existing tile, then drain.
	print("Artwork check: stale tile delivery")
	shared_loader.max_inflight = 0
	var browser: CardBrowserController = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	browser.set_builtin_filters_enabled(false)
	browser.set_owns_hover_preview(false)
	browser.set_card_source([])
	browser.tile_factory = func() -> HandCard: return preload("res://mods/iconic_elements/scripts/menu_card_view.gd").create(true)
	var current := {"id": "fixture", "name": "Fixture", "kind": "spell", "element": 8,
		"bundled_art_path": ART + "ie_sanctuary.png"}
	var adapter: GDScript = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
	browser.set_presentation_provider(func(_definition: CardDefinition) -> Variant: return adapter.presentation(current, false))
	add_child(browser)
	browser.size = Vector2(600, 500)
	browser.set_card_source([adapter.make_definition(current, false)])
	await frames()
	current.bundled_art_path = ART + "ie_hope_upgraded.png"
	browser.refresh_visibility()
	await frames()
	shared_loader.max_inflight = 4
	await drain(shared_loader)
	var rebound: HandCard = browser._tiles[0]
	check(rebound._art_rect.texture == shared_loader.load_now({"path": current.bundled_art_path}),
		"lightweight same-ID rebinding cannot repaint the tile with stale artwork")
	browser.hide()
	check(browser._bound.is_empty() and rebound._art_rect.texture == null,
		"lightweight hidden browsers suspend binding and release renderer artwork")
	browser.queue_free()
