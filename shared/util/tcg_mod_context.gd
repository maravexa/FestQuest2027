class_name TCGModContext
extends RefCounted
## Optional TCG routes resolve mod code only when the pack is available and enabled.

const ELEMENTS_ID := "iconic_elements"
const ELEMENTS_ROOT := "res://mods/iconic_elements/"
static var _starter_canceled_profile := ""
# The Original catalogue is expensive to construct: enrichment asks the native engine for all
# 478 descriptions.  A Deck/Shop launch first checks starter eligibility and then builds the
# collection view, so without a profile-scoped cache it did that synchronous work twice before
# the screen could draw.  The catalogue owns per-profile card edits, hence it must never cross a
# profile boundary; saved edits update the cached object in place through Catalog.save_card().
static var _elements_catalog: RefCounted
static var _elements_catalog_scope := ""
static var _elements_profile_service: RefCounted
static var _elements_profile_scope := ""

static func elements_enabled(game_context: int = DevCheats.Game.ICONS_MINIONS) -> bool:
	if game_context not in [DevCheats.Game.ICONS_MINIONS, DevCheats.Game.ICONIC_ELEMENTS]:
		return false
	if not BuildProfile.has_mods_menu() or not ResourceLoader.exists(ELEMENTS_ROOT + "scenes/main_menu.tscn"):
		return false
	var tree := Engine.get_main_loop() as SceneTree
	var loader := tree.root.get_node_or_null("ModLoader") if tree != null else null
	return loader != null and loader.is_mod_enabled(ELEMENTS_ID)

static func effective_game(game_context: int) -> int:
	return DevCheats.Game.ICONIC_ELEMENTS if elements_enabled(game_context) else game_context

static func elements_catalog() -> RefCounted:
	var scope := ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	if _elements_catalog != null and _elements_catalog_scope == scope:
		return _elements_catalog
	var script := load(ELEMENTS_ROOT + "scripts/catalog.gd") as GDScript
	var catalog: RefCounted = script.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	# Do not retain a failed construction: a transient extension/catalogue failure must be
	# retried when the player reopens the route.
	if catalog.error.is_empty() and not catalog.cards.is_empty():
		_elements_catalog = catalog
		_elements_catalog_scope = scope
	return catalog

## Makes the mod's earned pictures and banners available to the shared profile even when the
## current screen is a core TCG menu. The retained service is profile-scoped because its callbacks
## resolve the active profile's collection file.
static func ensure_elements_profile_cosmetics() -> void:
	if not ProfileMgr.has_profile() or not elements_enabled():
		return
	var scope := ProfileMgr.get_profile_dir()
	if _elements_profile_service != null and _elements_profile_scope == scope:
		# ProfileMgr owns the provider registry. Re-advertise the retained service whenever a shared
		# profile surface asks for cosmetics so enabling the mod or rebuilding that surface cannot
		# leave its twelve locked element banners absent from the roster.
		if _elements_profile_service.has_method("register_profile_providers"):
			_elements_profile_service.register_profile_providers()
		return
	var catalog := elements_catalog()
	if catalog == null or not catalog.error.is_empty() or catalog.cards.is_empty():
		return
	var service: RefCounted = load(ELEMENTS_ROOT + "scripts/collection_service.gd").new()
	service.configure(catalog)
	if service.error.is_empty():
		_elements_profile_service = service
		_elements_profile_scope = scope

## Returns true only when the caller may enter immediately. Otherwise resumes after confirmation.
static func ensure_elements_starter(parent: Node, resume: Callable = Callable(), canceled: Callable = Callable()) -> bool:
	if not ProfileMgr.has_profile() or not elements_enabled():
		if canceled.is_valid():
			canceled.call_deferred()
		return false
	var catalog := elements_catalog()
	if not catalog.error.is_empty() or catalog.cards.is_empty():
		var message: String = catalog.error if not catalog.error.is_empty() else "Original Elements cards are unavailable in this build."
		load(ELEMENTS_ROOT + "scripts/popup.gd").information(parent, "ICONIC ELEMENTS", message)
		return false
	var service: RefCounted = load(ELEMENTS_ROOT + "scripts/collection_service.gd").new()
	service.configure(catalog)
	if not service.error.is_empty():
		load(ELEMENTS_ROOT + "scripts/popup.gd").information(parent, "ELEMENTS COLLECTION", service.error)
		return false
	if not service.needs_starter():
		return true
	for existing: Node in parent.get_tree().get_nodes_in_group("iconic_elements_starter"):
		if not existing.is_queued_for_deletion():
			if existing.profile_scope != ProfileMgr.get_profile_dir():
				existing.profile_invalidated.emit()
				continue
			_register_starter_continuations(existing, resume, canceled)
			return false
	var layer := CanvasLayer.new()
	layer.layer = 200
	layer.name = "ElementsStarterLayer"
	parent.add_child(layer)
	var picker: Control = load(ELEMENTS_ROOT + "scripts/starter_picker.gd").new()
	picker.configure(catalog, service)
	var scope := ProfileMgr.get_profile_dir()
	_starter_canceled_profile = ""
	picker.add_to_group("iconic_elements_starter")
	_register_starter_continuations(picker, resume, canceled)
	picker.starter_chosen.connect(func(_element: int) -> void:
		_complete_starter(picker, layer, "starter_resume"))
	picker.canceled.connect(func() -> void:
		if scope == ProfileMgr.get_profile_dir():
			_starter_canceled_profile = scope
		_complete_starter(picker, layer, "starter_cancel"))
	picker.profile_invalidated.connect(func() -> void:
		# Each entry rechecks its gate before resuming on the newly active profile.
		_complete_starter(picker, layer, "starter_resume"))
	layer.add_child(picker)
	return false

static func _register_starter_continuations(picker: Node, resume: Callable, canceled: Callable) -> void:
	for entry: Array in [["starter_resume", resume], ["starter_cancel", canceled]]:
		var continuation: Callable = entry[1]
		var callbacks: Array = picker.get_meta(entry[0], [])
		if continuation.is_valid() and continuation not in callbacks:
			callbacks.append(continuation)
			picker.set_meta(entry[0], callbacks)

static func _complete_starter(picker: Node, layer: CanvasLayer, continuation_key: String) -> void:
	if picker.get_meta("starter_finished", false):
		return
	picker.set_meta("starter_finished", true)
	picker.remove_from_group("iconic_elements_starter")
	layer.queue_free()
	for continuation: Callable in picker.get_meta(continuation_key, []):
		if continuation.is_valid():
			continuation.call_deferred()

## Returning from a canceled direct mod scene must not immediately reopen the same prompt.
static func offer_elements_starter(parent: Node, intentional_entry: bool = false) -> void:
	if intentional_entry:
		_starter_canceled_profile = ""
	if _starter_canceled_profile != ProfileMgr.get_profile_dir():
		ensure_elements_starter(parent)

## Empty means the host's existing Doubloon currency. Alternate rules supply namespaced metadata.
static func currency_id(game_context: int = DevCheats.Game.ICONS_MINIONS) -> String:
	if not elements_enabled(game_context):
		return ""
	const ID := "iconic_elements:electrum"
	CurrencyMgr.register_currency(ID, {"name": "Electrum", "symbol_overlay": "e"})
	return ID
