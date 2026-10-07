extends GuildSelectController
## Uses the shared Quickplay scene and its two deck grids with an EtG-only catalogue.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const ModPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
var catalog: RefCounted
var collection: RefCounted
var _original_decks: Dictionary = {}

func _ready() -> void:
	catalog = TCGModContext.elements_catalog()
	collection = Collection.new()
	collection.configure(catalog)
	if not TCGModContext.ensure_elements_starter(self, _finish_ready, _cancel_starter):
		return
	_finish_ready()

func _finish_ready() -> void:
	if not TCGModContext.ensure_elements_starter(self, _finish_ready, _cancel_starter):
		return
	collection.load_profile()
	season_filter = [Constants.Season.MOD]
	super._ready()
	_rules_btn.text = "HOW TO PLAY"
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _reload_elements())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _reload_elements())
	ProfileMgr.profile_deleted.connect(_reload_elements)

func _reload_elements() -> void:
	if not TCGModContext.ensure_elements_starter(self, _reload_elements, _cancel_starter):
		return
	catalog = TCGModContext.elements_catalog()
	collection.configure(catalog)
	_queue_catalog_refresh()

func _cancel_starter() -> void:
	back_requested.emit()

func _populate_picker(is_player: bool, picker: VBoxContainer) -> void:
	collection.load_profile()
	_original_decks.clear()
	var sources: Array = catalog.deck_definitions()
	sources.append_array(collection.saved_decks())
	var entries: Array = []
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	var guilds: Dictionary = _player_guilds if is_player else _ai_guilds
	decks.clear()
	guilds.clear()
	for source: Dictionary in sources:
		if not source.get("valid", false):
			continue
		var key := str(source.id)
		var display := DeckDefinition.new()
		display.deck_name = source.name
		display.set_meta("use_local_portrait", true)
		display.set_meta("allow_any_portrait", true)
		for id: String in source.cards:
			display.card_ids.append(StringName(id))
		display.profile_card_id = StringName(str(source.get("portrait_card_id", "")))
		_original_decks[key] = source.duplicate(true)
		decks[key] = display
		guilds[key] = int(source.mark)
		entries.append({"key": key, "deck": display, "guild": int(source.mark), "group_key": int(source.mark), "group_label": Catalog.ELEMENTS[int(source.mark)], "accent": Adapter.element_text_color(int(source.mark)), "label": str(source.name) + (" (Saved)" if source.get("group", "") == "player" else "")})
	picker.catalog_label = "EtG"
	picker.set_entries(entries)
	if picker.is_node_ready():
		picker._filter_toggle.hide()
	else:
		picker.ready.connect(func() -> void:
			picker._filter_toggle.hide()
			picker._search.context_menu_enabled = false)

func _register_picker_tiles(is_player: bool, picker: VBoxContainer) -> void:
	var buttons: Dictionary = _player_buttons if is_player else _ai_buttons
	for key: String in buttons.keys():
		if not _is_random_key(key):
			buttons.erase(key)
	for tile: Button in picker._deck_tiles:
		var entry: Dictionary = tile.get_meta("entry")
		_register_button(str(entry.key), entry.deck, int(entry.guild), tile, is_player)
	_refresh_button_states(buttons, _player_guilds if is_player else _ai_guilds, _player_selection if is_player else _ai_selection)

func _random_key(_season: int) -> String:
	return "%s:%d" % [RANDOM_KEY, Constants.Season.MOD]

func _first_available_deck_key(is_player: bool) -> String:
	var decks: Dictionary = _player_decks if is_player else _ai_decks
	var active: Dictionary = collection.active_deck()
	if is_player and decks.has(str(active.get("id", ""))):
		return str(active.id)
	return str(decks.keys()[0]) if not decks.is_empty() else _random_key(Constants.Season.MOD)

func _refresh_button_states(buttons: Dictionary, guilds: Dictionary, selected: String) -> void:
	for key: String in buttons:
		var button: Button = buttons[key]
		button.set_pressed_no_signal(key == selected)
		if not _is_random_key(key):
			var accent := Adapter.element_text_color(int(guilds.get(key, 0)))
			button.add_theme_stylebox_override("normal", _guild_stylebox(Color.BLACK, Color.WHITE if key == selected else accent, 3 if key == selected else 2))

func _paint_selection_label(label: Label, prefix: String, key: String, _is_player: bool) -> void:
	if label == null:
		return
	var deck: Dictionary = _original_decks.get(key, {})
	label.text = "%s: %s" % [prefix, str(deck.get("name", "RANDOM"))]
	label.add_theme_color_override("font_color", Adapter.element_text_color(int(deck.get("mark", 0))))

func _resolve_elements(key: String, exclude: String = "") -> Dictionary:
	if not _is_random_key(key):
		return _original_decks.get(key, {}).duplicate(true)
	var choices: Array = _original_decks.keys().filter(func(id: String) -> bool: return id != exclude)
	return _original_decks[choices.pick_random()].duplicate(true) if not choices.is_empty() else {}

func _on_start_pressed() -> void:
	var player := _resolve_elements(_player_selection)
	var opponent := _resolve_elements(_ai_selection, str(player.get("id", "")))
	if player.is_empty() or opponent.is_empty():
		_warning_label.text = "Choose two available EtG decks."
		_warning_label.show()
		return
	start_match_requested.emit({"mod_id": "iconic_elements", "season_filter": [Constants.Season.MOD], "player_definition": player, "opponent_definition": opponent})

func _open_match_rules() -> void:
	ModPopup.information(self, "HOW TO PLAY", "[b]Original Elements[/b]\nEach player starts with 100 HP and seven cards. Your deck's element produces one quanta each turn. Play resources to build quanta, then creatures, weapons, shields, spells and permanents.\n\nClick playable cards or available abilities; select highlighted targets. END TURN resolves automatic attacks and resource generation. Discard first when your hand is full.\n\nReduce your opponent to zero HP or exhaust their deck. Quickplay uses only EtG decks and Original rules.")
