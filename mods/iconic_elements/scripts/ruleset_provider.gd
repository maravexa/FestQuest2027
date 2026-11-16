extends TCGRulesetProvider
## Host adapter only. Native rules remain in match.gd and its native backend.

const ID := &"iconic_elements"
const ROOT := "res://mods/iconic_elements/"
const CURRENCY_ID := "iconic_elements:electrum"
static var _starter_canceled_profile := ""
var _catalog: RefCounted
var _catalog_scope := ""
var _catalog_mod_revision := -1
var _profile_service: RefCounted
var _profile_scope := ""
var _profile_mod_revision := -1
var _native_available := -1

func ruleset_id() -> StringName: return ID

func is_active(game_context: int = DevCheats.Game.ICONS_MINIONS) -> bool:
	if game_context not in [DevCheats.Game.ICONS_MINIONS, DevCheats.Game.ICONIC_ELEMENTS]: return false
	if not BuildProfile.has_mods_menu() or not ResourceLoader.exists(ROOT + "scenes/main_menu.tscn"): return false
	var tree := Engine.get_main_loop() as SceneTree
	var loader := tree.root.get_node_or_null("ModLoader") if tree != null else null
	return loader != null and loader.is_mod_enabled(str(ID))

func display_identity() -> Dictionary:
	var colors: Array = []
	var adapter := load(ROOT + "scripts/card_adapter.gd") as GDScript
	if adapter != null:
		var source: Array = adapter.get_script_constant_map().get("COLORS", [])
		for element in range(1, mini(13, source.size())): colors.append(source[element])
	return {"name": "Iconic Elements", "title_words": ["ICONIC", "", "ELEMENTS"], "title_palette": colors}

func capabilities() -> Dictionary:
	if _native_available < 0:
		var backend: RefCounted = load(ROOT + "scripts/backend.gd").new()
		_native_available = 1 if backend.is_available() else 0
	return {"campaign": true, "quickplay": true, "multiplayer": BuildProfile.has_lan_multiplayer(),
		"collection": true, "deck_editor": true, "shop": true, "onboarding": true,
		"native_backend": _native_available == 1}
func settings_identity() -> StringName: return ID
func theme_identity() -> StringName: return ID
func preset_identity() -> StringName: return &"iconic_elements_original"
func console_game(_game_context: int) -> int: return DevCheats.Game.ICONIC_ELEMENTS
func currency_id() -> String:
	CurrencyMgr.register_currency(CURRENCY_ID, {"name": "Electrum", "symbol_overlay": "e"})
	return CURRENCY_ID

func catalog() -> RefCounted:
	var scope := ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	var revision: int = Engine.get_main_loop().root.get_node("ModLoader").content_revision
	if _catalog != null and _catalog_scope == scope and _catalog_mod_revision == revision: return _catalog
	var result: RefCounted = load(ROOT + "scripts/catalog.gd").new()
	result.load_customizations()
	preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").rebuild(result, CardDatabase.get_all_cards())
	if result.error.is_empty() and not result.cards.is_empty():
		_catalog = result
		_catalog_scope = scope
		_catalog_mod_revision = revision
	return result

func ensure_profile_cosmetics() -> void:
	if not ProfileMgr.has_profile() or not is_active(): return
	var scope := ProfileMgr.get_profile_dir()
	var revision: int=Engine.get_main_loop().root.get_node("ModLoader").content_revision
	if _profile_service != null and _profile_scope == scope and _profile_mod_revision==revision:
		_profile_service.register_profile_providers()
		return
	var current := catalog()
	if current == null or not current.error.is_empty() or current.cards.is_empty(): return
	var service: RefCounted = load(ROOT + "scripts/collection_service.gd").new()
	service.configure(current)
	if service.error.is_empty():
		_profile_service = service
		_profile_scope = scope
		_profile_mod_revision=revision

func ensure_entry(parent: Node, resume: Callable = Callable(), canceled: Callable = Callable()) -> bool:
	if not ProfileMgr.has_profile() or not is_active():
		if canceled.is_valid(): canceled.call_deferred()
		return false
	var current := catalog()
	if not current.error.is_empty() or current.cards.is_empty():
		var message: String = current.error if not current.error.is_empty() else "Original Elements cards are unavailable in this build."
		load(ROOT + "scripts/popup.gd").information(parent, "ICONIC ELEMENTS", message)
		return false
	var service: RefCounted = load(ROOT + "scripts/collection_service.gd").new()
	service.configure(current)
	if not service.error.is_empty():
		load(ROOT + "scripts/popup.gd").information(parent, "ELEMENTS COLLECTION", service.error)
		return false
	if not service.needs_starter(): return true
	for existing: Node in parent.get_tree().get_nodes_in_group("iconic_elements_starter"):
		if not existing.is_queued_for_deletion():
			if existing.profile_scope != ProfileMgr.get_profile_dir():
				existing.profile_invalidated.emit()
				continue
			_register_continuations(existing, resume, canceled)
			return false
	var layer := CanvasLayer.new()
	layer.layer = 200
	layer.name = "ElementsStarterLayer"
	parent.add_child(layer)
	var picker: Control = load(ROOT + "scripts/starter_picker.gd").new()
	picker.configure(current, service)
	var scope := ProfileMgr.get_profile_dir()
	_starter_canceled_profile = ""
	picker.add_to_group("iconic_elements_starter")
	_register_continuations(picker, resume, canceled)
	picker.starter_chosen.connect(func(_element: int) -> void: _complete_starter(picker, layer, "starter_resume"))
	picker.canceled.connect(func() -> void:
		if scope == ProfileMgr.get_profile_dir(): _starter_canceled_profile = scope
		_complete_starter(picker, layer, "starter_cancel"))
	picker.profile_invalidated.connect(func() -> void: _complete_starter(picker, layer, "starter_resume"))
	layer.add_child(picker)
	return false

func offer_onboarding(parent: Node, intentional_entry: bool = false) -> void:
	if intentional_entry: _starter_canceled_profile = ""
	if _starter_canceled_profile != ProfileMgr.get_profile_dir(): ensure_entry(parent)

func create_route(mode: String, config: Dictionary = {}) -> Control:
	if mode == "multiplayer":
		var library: RefCounted = load(ROOT + "scripts/collection_service.gd").new()
		library.configure(catalog())
		var deck: Dictionary = library.active_deck()
		var controller: Control = load(ROOT + "scripts/multiplayer_controller.gd").new()
		controller.configure(catalog(), int(deck.get("mark", 6)), deck.get("cards", []))
		controller.deck_identity = deck
		return controller
	var menu: Control = load(ROOT + "scenes/main_menu.tscn").instantiate()
	menu.launch_mode = mode
	menu.quickplay_config = config
	return menu

func configure_selector(selector: Control) -> Array:
	selector.set_script(load(ROOT + "scripts/quickplay_select.gd"))
	return [Constants.Season.MOD]
func owns_match_config(config: Dictionary) -> bool: return StringName(str(config.get("mod_id", ""))) == ID
func create_editor(view: int, _preselect_card_id: StringName = &"") -> Control:
	var editor: Control = load(ROOT + "scripts/collection_view.gd").new()
	editor.configure(catalog(), view == EditorNavBar.View.SHOP or view == EditorNavBar.View.CARD_EDITOR)
	return editor

func _register_continuations(picker: Node, resume: Callable, canceled: Callable) -> void:
	for entry: Array in [["starter_resume", resume], ["starter_cancel", canceled]]:
		var continuation: Callable = entry[1]
		var callbacks: Array = picker.get_meta(entry[0], [])
		if continuation.is_valid() and continuation not in callbacks:
			callbacks.append(continuation)
			picker.set_meta(entry[0], callbacks)

func _complete_starter(picker: Node, layer: CanvasLayer, key: String) -> void:
	if picker.get_meta("starter_finished", false): return
	picker.set_meta("starter_finished", true)
	picker.remove_from_group("iconic_elements_starter")
	layer.queue_free()
	for continuation: Callable in picker.get_meta(key, []):
		if continuation.is_valid(): continuation.call_deferred()

func create_currency_tracker() -> Control:
	preload("res://mods/iconic_elements/scripts/semantic_av.gd").play_menu_click()
	var current := catalog()
	var service: RefCounted = load(ROOT + "scripts/collection_service.gd").new(); service.configure(current)
	if not service.load_profile(): return null
	var progress: Dictionary = service.progression_state()
	var tracker: Control = load(ROOT + "scripts/score_tracker.gd").new()
	tracker.initial_currency = true
	tracker.configure(load(ROOT + "scripts/progression_policy.gd").chart_entries(progress), int(progress.get("score", 0)), current)
	return tracker

## Launcher reads committed metadata only: no catalogue/native loading or account repair.
func launcher_progress() -> String:
	if not ProfileMgr.has_profile(): return "Cards unlocked: 0 · Score: 0 · Wins: 0 · Matches: 0"
	var result: Dictionary = preload("res://shared/util/profile_json.gd").read(ProfileMgr.get_profile_path("iconic_elements_collection.json"))
	if int(result.error) != OK: return "Progress unavailable"
	var state: Dictionary = result.data
	var owned: Dictionary = state.get("owned", {}) if state.get("owned", {}) is Dictionary else {}
	var progress: Dictionary = state.get("progression", {}) if state.get("progression", {}) is Dictionary else {}
	var wins := 0
	var counts: Dictionary = progress.get("wins", {}) if progress.get("wins", {}) is Dictionary else {}
	for value in counts.values():
		if value is int or value is float: wins += int(value)
	var unlocked := 0
	for value in owned.values():
		if (value is int or value is float) and int(value) > 0: unlocked += 1
	return "Cards unlocked: %d · Score: %d · Wins: %d · Matches: %d" % [unlocked,int(progress.get("score",0)),wins,int(progress.get("match_count",0))]
