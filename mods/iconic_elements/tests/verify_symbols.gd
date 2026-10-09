extends Node
const Symbols = preload("res://shared/ui/element_symbols.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Square = preload("res://mods/iconic_elements/scripts/card_view.gd")
const Tile = preload("res://mods/iconic_elements/scripts/hand_card.gd")
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
var checks := 0
var failures := 0

func _ready() -> void:
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Element symbols: " + message)

func flat(texture: Texture2D, color: Color) -> bool:
	if texture == null:
		return false
	var image := texture.get_image()
	for y in image.get_height():
		for x in image.get_width():
			if not image.get_pixel(x, y).is_equal_approx(color):
				return false
	return true

func run() -> void:
	check(Symbols.symbol_name("openetg", 6) == Symbols.symbol_name("icons_tcg", Constants.ElementType.FIRE), "shared fallback mappings still align across games")
	check(Adapter.element_icon(6) != Symbols.texture("openetg", 6), "the mod uses its supplied CC0 Mark art instead of the shared fallback silhouette")
	check(Symbols.contrasting_ink(Color.BLACK) == Color.WHITE and Symbols.contrasting_ink(Color.WHITE) == Color.BLACK, "light and dark backgrounds choose contrasting ink")
	check(Adapter.pip_path(0).is_empty() and Adapter.pip_texture(0) == null and Adapter.quanta_bbcode(3, 0) == "3" and Adapter.quanta_circles_bbcode(3, 0) == "3 Chroma", "Chroma uses numeric compact costs and text in rules, without a symbol")
	check(Adapter.quanta_circles_bbcode(5, 6).count("[img=") == 5, "small rules costs retain individual quanta symbols")
	check(Adapter.quanta_circles_bbcode(6, 6).count("[img=") == 1 and "6" in Adapter.quanta_circles_bbcode(6, 6), "rules costs of six or more use a number and one quanta symbol")
	check(not Adapter.ability_caption({"kind": "creature", "cast_cost": 0, "cast_element": 6, "skills": {"cast": "firebolt"}}).begins_with("0"), "free activated abilities omit a zero-cost prefix")
	for element in range(1, 13):
		check(Adapter.pip_texture(element) != null and Adapter.element_icon(element) != null, "quanta and symbol load for element %d" % element)
		var pip_image := Adapter.pip_texture(element).get_image()
		check(pip_image.get_pixel(0, 0).a == 0, "quanta circle preserves transparent corners")
		if element > 0:
			check(pip_image.get_size() == Vector2i(128, 128) and Adapter.pip_path(element).contains("/assets/marks/"), "element %d uses the supplied 128px Mark asset" % element)
	for element in range(10):
		var pip := ElementPip.new()
		pip.setup(Constants.ELEMENT_COLORS[element], element)
		check(pip.symbol != null, "core pip has a matching element silhouette")
		pip.setup(Color.RED)
		check(pip.symbol == null, "untyped pip remains color-only")
		pip.free()
	check(Symbols.texture("icons_tcg", Constants.ElementType.NONE) == null, "no affinity does not render an element badge")
	var catalog := Catalog.new()
	var core_count := CardDatabase.get_all_cards().size()
	catalog.rebuild(CardDatabase.get_all_cards())
	var illustrated_resources := 0
	var flat_resources := 0
	var marks := 0
	for card: Dictionary in catalog.cards.values():
		if card.kind == "pillar" or "pillar" in card.get("flags", []):
			if str(card.name).begins_with("Mark of "):
				marks += 1
				var mark_art := Adapter.card_art(card)
				check(mark_art != null and mark_art.get_size() == Vector2(256, 256) and not flat(mark_art, Adapter.element_color(card.element)), "%s uses enlarged supplied CC0 artwork" % card.name)
				continue
			if str(card.get("bundled_art_path", "")).is_empty():
				flat_resources += 1
				check(flat(Adapter.card_art(card), Adapter.element_color(card.element)), "%s keeps flat fallback artwork" % card.name)
			else:
				illustrated_resources += 1
				check(Adapter.card_art(card) != null and Adapter.card_art(card).get_size().x > 8, "%s uses bundled resource artwork" % card.name)
	check(illustrated_resources == 50 and marks == 24 and flat_resources == 0, "all non-Mark resources use bundled artwork")
	var chroma_cards: Array = catalog.cards.values().filter(func(card: Dictionary) -> bool: return int(card.element) == 0)
	check(chroma_cards.size() == 16 and chroma_cards.all(func(card: Dictionary) -> bool:
		return not str(card.get("bundled_art_path", "")).is_empty() and Adapter.card_art(card) != null),
		"all Chroma cards use bundled artwork")
	check(catalog.cards.etg_v_1033.bundled_art_path.ends_with("ie_relic.png") and catalog.cards.etg_v_3033.bundled_art_path.ends_with("ie_relic_upgraded.png"),
		"base and upgraded Relic retain their distinct illustrations")
	var pillar: Dictionary = catalog.cards.etg_v_1600.duplicate(true)
	pillar.art_source_id = "mg_fire_mage_mik"
	check(Adapter.card_art(pillar) != null and Adapter.card_art(pillar).get_size().x > 8, "bundled resource art takes precedence over donor illustrations")
	pillar.element = 7
	check(Adapter.card_art(pillar) != null and Adapter.card_art(pillar).get_size().x > 8, "bundled resource artwork survives element edits")
	var instance := Adapter.make_instance(pillar)
	var tile := Tile.new()
	tile.size = Vector2(190, 270)
	add_child(tile)
	tile.setup(instance, 0)
	var square := Square.new()
	square.configure(pillar)
	square.size = Vector2(86, 86)
	add_child(square)
	var detail := Detail.new()
	detail.size = Vector2(420, 600)
	add_child(detail)
	detail.update_card(instance)
	await get_tree().process_frame
	check(tile._art_rect.texture is AtlasTexture
		and (tile._art_rect.texture as AtlasTexture).atlas == Adapter.card_art(pillar),
		"shared hand tile uses a focused crop of bundled pillar art")
	check(square._art.texture is AtlasTexture
		and (square._art.texture as AtlasTexture).atlas == Adapter.card_art(pillar),
		"field square uses a focused crop of bundled pillar art")
	check(detail._art_rect.texture == Adapter.detail_art(pillar), "detailed preview uses bundled pillar art")
	check(not tile._spawn_cost_label.visible and tile._quanta_value.text.is_empty(), "zero-cost hand tile has no cost")
	var creature: Dictionary = catalog.cards.etg_v_2101
	tile.setup(Adapter.make_instance(creature), 0)
	tile._apply_content_scale()
	for frame in 3:
		await get_tree().process_frame
	check(tile._spawn_cost_label.self_modulate.a == 0 and tile._quanta_value.text.contains("/marks/Darkness.png") and tile._gear_type_label.self_modulate.a == 0, "shared tile resize preserves one quanta/ability rendering without duplicate parent glyphs")
	check(tile._quanta_value.get_line_count() == 1 and tile._quanta_value.get_content_width() <= tile._quanta_value.size.x + 1, "printed number and symbol fit on one line inside the shared cost cell")
	check(Adapter.card_art(creature) != null and Adapter.card_art(creature).get_size().x > 8, "creature keeps its mapped illustration")
	var hidden := creature.duplicate(true)
	hidden.hidden = true
	hidden.poison = 3
	hidden.charges = 4
	var back := Square.new()
	back.configure(hidden)
	back.size = Vector2(86, 86)
	add_child(back)
	check(back._title.text.is_empty() and back._art.texture == null and back._cost.text.is_empty() and back._ability.text.is_empty() and back._stats.text.is_empty() and back._status.text.is_empty() and back._stack_count.text.is_empty() and back.tooltip_text.is_empty(), "hidden face is blank even when its source contained card data")
	tile.setup(Adapter.make_instance(hidden), 0)
	check(tile._name_label.text.is_empty() and tile._type_label.text.is_empty() and tile._art_rect.texture == null, "shared hidden tile has no name, element or fallback symbol")
	check(Adapter.rules_text(hidden).is_empty() and Adapter.make_instance(hidden).definition.card_name.is_empty(), "hidden descriptions expose no placeholder prose")
	var revealed := Square.new()
	revealed.configure(creature)
	add_child(revealed)
	check(revealed._title.text == creature.name and revealed._art.texture != null, "revealed cards still show their real face")
	check(CardDatabase.get_all_cards().size() == core_count, "presentation does not register mod cards into the core database")
	for node: Node in [tile, square, detail, back, revealed]:
		node.queue_free()
	await get_tree().process_frame
	print("ICONIC ELEMENTS SYMBOLS: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
