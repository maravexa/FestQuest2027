## probe_editor_controls — headless gate for the Card Editor / Deck Builder CONTROLS columns.
##
## Run: `godot --headless tools/probe_editor_controls.tscn`
##
## Both editors moved every button out of their top strips into a left CONTROLS column (the Card
## Editor's is a column of its own; the Deck Builder's is the second page of the existing filter
## column). Three things are worth a gate, because none of them is visible to the parse check:
##
##   1. The columns actually BUILD and are populated — a screen assembled entirely in code can lose
##      a whole panel to a silently-skipped branch.
##   2. The buttons are UNIFORM. "Same size, same text size, colours preserved" is the whole point of
##      the move, and it is exactly the property that rots the next time a button is added.
##   3. The DECK EDITOR / CARD EDITOR nav chips are reachable from EVERY deck-builder tab. They used
##      to be built inside the Deck Builder's control row, which the Deck Editor tab hides — so the
##      Deck Editor showed no navigation at all. That regression is invisible unless a test switches
##      tabs and looks.
extends Node

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", label, ("  — " + detail) if detail != "" else ""])


## Every Button in `node`'s subtree that is visible in the tree.
func _buttons_in(node: Node, out: Array) -> Array:
	for child: Node in node.get_children():
		var button: Button = child as Button
		if button != null:
			out.append(button)
		_buttons_in(child, out)
	return out


func _run() -> void:
	print("--- probe_editor_controls ---")
	DevTools.set_card_editor_enabled(true)
	DevTools.set_deck_editor_enabled(true)
	await _probe_card_editor()
	await _probe_deck_builder()
	await _probe_shop_filters()
	await _probe_controls_tab_autohide()
	print("--- probe_editor_controls: %d/%d passed ---" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


## The SHOP's catalogue filters: mod cards are on the shelf, the Source row lists only packs that
## target THIS game, the Mods chip keeps the row's grey fill, and the season titles report which
## season is filtered (the feedback whose absence read as "the season filter isn't working").
func _probe_shop_filters() -> void:
	var builder: Control = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	get_tree().root.add_child(builder)
	await get_tree().process_frame
	await get_tree().process_frame
	builder._set_active_tab(builder.Tab.SHOP)
	await get_tree().process_frame
	var browser: Control = builder._inventory_browser

	# --- mod cards are sellable -------------------------------------------------------------
	var mod_cards: int = 0
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.season == Constants.Season.MOD:
			mod_cards += 1
	_check(browser._filter_source == "all", "the shop opens on ALL sources, not core-only",
		browser._filter_source)
	if mod_cards > 0:
		var listed: int = 0
		for card: CardDefinition in browser._visible_cards:
			if card.season == Constants.Season.MOD:
				listed += 1
		_check(listed > 0, "mod cards are listed in the shop", "%d of %d in the DB" % [listed, mod_cards])
		# …and buyable: their rarity prices them, but no campaign tier can lock them (Season.MOD has
		# no bounty board, so the tier gate would have locked every non-Common modded card forever).
		var all_unlocked: bool = true
		for card: CardDefinition in browser._visible_cards:
			if card.season == Constants.Season.MOD and not builder._is_card_unlocked(card):
				all_unlocked = false
		_check(all_unlocked, "listed mod cards are unlocked (installing the pack IS the unlock)")

	# --- the Source row lists only packs for THIS game ---------------------------------------
	var foreign: Array = []
	for option: String in browser._source_options:
		if not option.begins_with("mod:"):
			continue
		var mid: String = option.substr(4)
		for mod: Dictionary in ModLoader.get_loaded_mods():
			if str(mod.get("mod_id", "")) != mid:
				continue
			var games: Variant = mod.get("games", [])
			if games is Array and not (games as Array).is_empty() \
					and not (games as Array).has("icons_and_minions"):
				foreign.append(mid)
	_check(foreign.is_empty(), "no other-game packs in the Source filters", str(foreign))

	# --- the Mods chip keeps the row's grey fill ---------------------------------------------
	var mods_chip: Button = null
	for child: Node in browser._source_row.get_children():
		var button: Button = child as Button
		if button != null and button.text == "MODS":
			mods_chip = button
	_check(mods_chip != null, "the Source row has a MODS chip")
	if mods_chip != null:
		_check(mods_chip.get_theme_color("font_color").is_equal_approx(MenuStyle.MOD_ORANGE),
			"the MODS chip's text is mod orange")
		var box: StyleBoxFlat = mods_chip.get_theme_stylebox("normal") as StyleBoxFlat
		_check(box != null and box.border_color.is_equal_approx(MenuStyle.MOD_ORANGE),
			"the MODS chip's border is mod orange")
		# Grey, not orange: r/g/b close together and dark — the contrast the row shares.
		var fill: Color = box.bg_color
		_check(absf(fill.r - fill.b) < 0.12 and fill.r < 0.4,
			"the MODS chip keeps the row's dark grey fill", str(fill))
		# …and still keeps it once the row is highlighted (the lit state is derived from the fill,
		# not from the border, for a semantically-bordered chip).
		browser._set_source_filter("modded")
		await get_tree().process_frame
		var lit: StyleBoxFlat = mods_chip.get_theme_stylebox("normal") as StyleBoxFlat
		_check(lit != null and absf(lit.bg_color.r - lit.bg_color.b) < 0.14 and lit.bg_color.r < 0.55,
			"the MODS chip stays grey when selected", str(lit.bg_color if lit != null else Color.BLACK))

	# --- the season filter reports itself ------------------------------------------------------
	browser._set_season_filter(-1)
	await get_tree().process_frame
	var s25_title: Button = browser._season_titles.get(Constants.Season.S25)
	_check(s25_title != null, "the season titles are tracked for highlighting")
	if s25_title != null:
		var dim: Color = s25_title.get_theme_color("font_color")
		browser._set_season_filter(Constants.Season.S25)
		await get_tree().process_frame
		var lit_color: Color = s25_title.get_theme_color("font_color")
		_check(not lit_color.is_equal_approx(dim) and lit_color.is_equal_approx(Color.WHITE),
			"picking a season lights its title", "%s -> %s" % [str(dim), str(lit_color)])
		# And the filter really is applied — the grid narrows to that season.
		var off_season: int = 0
		for card: CardDefinition in browser._visible_cards:
			if card.season != Constants.Season.S25:
				off_season += 1
		_check(off_season == 0, "the season filter actually filters the grid",
			"%d off-season cards visible" % off_season)
	builder.queue_free()
	await get_tree().process_frame


## The CONTROLS tab hides itself when its page has nothing to show — the SHOP tab with the DevTools
## editor toggles off, where neither control row applies and the nav chips are hidden.
func _probe_controls_tab_autohide() -> void:
	DevTools.set_card_editor_enabled(false)
	DevTools.set_deck_editor_enabled(false)
	var builder: Control = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	get_tree().root.add_child(builder)
	await get_tree().process_frame
	await get_tree().process_frame

	builder._set_active_tab(builder.Tab.SHOP)
	await get_tree().process_frame
	_check(not builder._controls_tab_btn.visible,
		"SHOP with dev tools off hides the CONTROLS tab")
	_check(builder._side_page == builder.SidePage.FILTERS,
		"…and the column falls back to FILTERS")

	builder._set_active_tab(builder.Tab.DECK_BUILDER)
	await get_tree().process_frame
	_check(builder._controls_tab_btn.visible,
		"the Deck Builder tab shows the CONTROLS tab (its deck controls live there)")
	builder.queue_free()
	await get_tree().process_frame
	DevTools.set_card_editor_enabled(true)
	DevTools.set_deck_editor_enabled(true)


func _probe_card_editor() -> void:
	var editor: Control = load("res://icons_tcg/scenes/card_editor.tscn").instantiate()
	get_tree().root.add_child(editor)
	await get_tree().process_frame
	await get_tree().process_frame

	# The controls column is the FIRST child of the body row, left of the card preview.
	var body: HBoxContainer = editor._main_content
	_check(body != null and body.get_child_count() >= 3,
		"card editor body has controls | preview | form",
		"children %d" % (body.get_child_count() if body != null else -1))
	if body == null or body.get_child_count() < 3:
		editor.queue_free()
		return
	var controls: Control = body.get_child(0) as Control
	_check(controls is PanelContainer, "controls column is the leftmost panel")
	_check(body.get_child(1) == editor._preview_host, "card preview sits second, right of the controls")

	# Every action lives in the column now — nothing left behind in the editor panel.
	var named: Dictionary = {
		"Load card": editor._load_card_btn, "Summary": editor._summary_btn,
		"Save to Core": editor._save_core_btn, "Save Mod": editor._save_btn,
		"Reload": editor._reload_button, "Clear All": editor._clear_button,
		"+ New": editor._new_btn, "Delete": editor._delete_btn,
	}
	for label: String in named:
		var button: Button = named[label]
		_check(button != null and controls.is_ancestor_of(button),
			"'%s' is in the controls column" % label)
	_check(editor._nav_bar != null and controls.is_ancestor_of(editor._nav_bar),
		"the DECK EDITOR / CARD EDITOR chips are in the controls column")
	_check(editor._editor_panel != null and editor._editor_panel.get_child_count() == 1,
		"the editor panel is the form alone (top/action bars gone)",
		"children %d" % (editor._editor_panel.get_child_count() if editor._editor_panel != null else -1))

	# Uniformity: one width, one height, one font size across every visible control button.
	var buttons: Array = []
	for button: Variant in _buttons_in(controls, []):
		var b: Button = button as Button
		if b != null and b.visible and b.size.x > 0.0:
			buttons.append(b)
	_check(buttons.size() >= 8, "controls column holds the full button set", "found %d" % buttons.size())
	var widths: Dictionary = {}
	var heights: Dictionary = {}
	var fonts: Dictionary = {}
	for b: Variant in buttons:
		var button: Button = b as Button
		widths[roundi(button.size.x)] = true
		heights[roundi(button.size.y)] = true
		fonts[button.get_theme_font_size("font_size")] = true
	_check(widths.size() == 1, "every control button is the same width", str(widths.keys()))
	_check(heights.size() == 1, "every control button is the same height", str(heights.keys()))
	_check(fonts.size() == 1, "every control button shares one font size", str(fonts.keys()))

	# Colours are PRESERVED, not flattened: Save Mod wears mod orange, Clear All / Delete stay red,
	# and the nav chips stay dev-tool green.
	_check(editor._save_btn.get_theme_color("font_color").is_equal_approx(MenuStyle.MOD_ORANGE),
		"Save Mod wears the mod orange badge")
	var clear_bg: StyleBoxFlat = editor._clear_button.get_theme_stylebox("normal") as StyleBoxFlat
	_check(clear_bg != null and clear_bg.bg_color.r > clear_bg.bg_color.g * 1.5,
		"Clear All keeps its destructive red")

	# Loading a cached core Resource must create editor-owned ability copies. Before this gate, GEAR
	# and SPECIAL abilities were assigned into the preview by reference; editing or merely loading the
	# next card could therefore rewrite a previously loaded card for the rest of the session.
	var source_gear: CardDefinition = CardDatabase.get_card(&"bc_flaming_knives")
	var source_ability: CardAbility = source_gear.gear_ability
	var source_name: String = source_ability.ability_name
	editor.select_core_card(source_gear.id)
	await get_tree().process_frame
	_check(editor._preview_definition.gear_ability != source_ability,
		"core-card abilities are detached from the CardDatabase resource")
	editor._atk_data.ability_name_input.text = "EDITOR_ALIAS_SENTINEL"
	await get_tree().process_frame
	_check(source_ability.ability_name == source_name,
		"editing the preview cannot mutate a previously loaded core card",
		"source became '%s'" % source_ability.ability_name)

	# PIP_MELEE reuses the ability's Element picker and adds an explicit stack_count control. Both
	# must load from core data, write to editor-owned state, and survive the custom-card JSON codec.
	editor.select_core_card(&"gg_barkeep")
	await get_tree().process_frame
	var pip_data: Dictionary = editor._def_data
	_check(editor._preview_definition.defense_ability.keyword == &"PIP_MELEE",
		"Barkeep loads PIP_MELEE into the DEF editor")
	_check(pip_data.stack_count_row.visible, "PIP_MELEE reveals its pip-count control")
	_check(pip_data.element_label.text == "Pip Element:",
		"PIP_MELEE identifies the shared element picker as Pip Element")
	_check(pip_data.element.get_selected_id() == Constants.ElementType.FROST,
		"PIP_MELEE element control loads FROST")
	_check(int(pip_data.stack_count.value) == 1,
		"PIP_MELEE pip-count control loads exactly one")
	pip_data.stack_count.value = 2
	editor._apply_ability(false, pip_data)
	var edited_pip: CardAbility = editor._preview_definition.defense_ability
	_check(edited_pip.stack_count == 2, "pip-count control writes CardAbility.stack_count")
	var pip_json: Dictionary = CustomCardCodec.ability_to_json(edited_pip)
	var decoded_pip: CardAbility = CustomCardCodec.ability_from_json(pip_json)
	_check(int(pip_json.get("stack_count", -1)) == 2 and decoded_pip.stack_count == 2,
		"custom-card JSON round-trips the authored pip count")
	var none_index: int = -1
	for i: int in range(editor._atk_data.element.get_item_count()):
		if editor._atk_data.element.get_item_id(i) == Constants.ElementType.NONE:
			none_index = i
			break
	_check(none_index >= 0, "ability Element picker includes NONE")
	var no_element := CardAbility.new()
	no_element.element = Constants.ElementType.NONE
	var no_element_json: Dictionary = CustomCardCodec.ability_to_json(no_element)
	var decoded_no_element: CardAbility = CustomCardCodec.ability_from_json(no_element_json)
	_check(no_element_json.get("element") == "NONE" \
			and decoded_no_element.element == Constants.ElementType.NONE,
		"custom-card JSON round-trips the NONE element")

	editor.select_core_card(&"tf_armored_wolf")
	await get_tree().process_frame
	_check(int(editor._passive_data.kw_value.value) == 2, "Scraphunter exposes +2 OverSHD kill reward")
	editor._passive_data.kw_value.value = 3
	editor._apply_passive_ability()
	var edited_wolf: CardAbility = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.passive_ability))
	_check(edited_wolf.keyword == &"OVERSHIELD_ON_KILL" and edited_wolf.keyword_value == 3, "Scraphunter amount is editable and serializable")
	edited_wolf.description = "" # Test generated text independently of authored card copy.
	_check(AbilityText.describe(edited_wolf).contains("+3 OverSHD"), "Scraphunter rules text follows edited amount")

	editor.select_core_card(&"tf_special_natures_mending")
	await get_tree().process_frame
	_check(int(editor._atk_data.hp_mod.spin.value) == 1, "Nature's Mending exposes its +1 overheal amount")
	editor._atk_data.hp_mod.spin.value = 3
	editor._apply_ability(true, editor._atk_data)
	var edited_mending: CardAbility = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.special_ability))
	_check(edited_mending.health_modifier == 3, "Mending HP edits survive JSON round-trip")

	editor.select_core_card(&"mg_luna_starpaw")
	await get_tree().process_frame
	var hex_data: Dictionary = editor._atk_data
	_check(hex_data.stack_count_row.visible and int(hex_data.stack_count.value) == 1,
		"Hex Bite exposes its normal pip count without a keyword")
	_check(int(hex_data.ele_chance.value) == 150 and not hex_data.ele_chance.editable,
		"editor shows the resolved Icon standard rather than an ignored authored value")
	hex_data.use_proc_standard.button_pressed = false
	hex_data.ele_chance.value = 250
	hex_data.stack_count.value = 2
	editor._select_named_choice(hex_data.tracer_particle, &"iconic_elements_spark_bolt")
	editor._select_named_choice(hex_data.impact_particle, &"iconic_elements_spark_scatter")
	editor._select_named_choice(hex_data.sound_effect, &"attack_magic")
	editor._apply_ability(true, hex_data)
	var authored: CardAbility = editor._preview_definition.attack_ability
	_check(editor._preview_definition.proc_chance_for(authored) == 250 and authored.stack_count == 2,
		"editor overrides Icon standard above 100%")
	var decoded: CardAbility = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(authored))
	_check(not decoded.use_proc_standard and decoded.elemental_chance == 250 and decoded.stack_count == 2
		and decoded.tracer_particle_id == &"iconic_elements_spark_bolt"
		and decoded.impact_particle_id == &"iconic_elements_spark_scatter"
		and decoded.sound_effect_id == &"attack_magic",
		"particle tracer, impact, sound, chance and pip count survive the editor JSON round-trip")
	editor.select_core_card(&"mg_flame_elemental")
	await get_tree().process_frame
	_check(editor._def_data.kw_value_row.visible and int(editor._def_data.kw_value.value) == 1,
		"elemental ward exposes retaliation damage")
	editor._def_data.kw_value.value = 3
	editor._apply_ability(false, editor._def_data)
	decoded = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.defense_ability))
	_check(decoded.keyword_value == 3 and decoded.stack_count == 1 and decoded.element == Constants.ElementType.FIRE,
		"elemental retaliation damage, element and stack survive editor JSON round-trip")
	editor.select_core_card(&"mg_flame_staff")
	await get_tree().process_frame
	_check(int(editor._atk_data.elemental_chance_bonus.value) == 150,
		"staff editor exposes its +150% elemental chance")
	editor._atk_data.elemental_chance_bonus.value = 200
	editor._apply_ability(true, editor._atk_data)
	decoded = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.gear_ability))
	_check(decoded.elemental_chance_bonus == 200, "staff bonus edits survive JSON round-trip")
	editor.select_core_card(&"mg_rainbow_corset")
	await get_tree().process_frame
	_check(editor._atk_data.elemental_stack_immunity.button_pressed, "Corset immunity is exposed in editor")
	decoded = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.gear_ability))
	_check(decoded.elemental_stack_immunity, "enabled immunity survives JSON round-trip")
	editor._atk_data.elemental_stack_immunity.button_pressed = false
	editor._apply_ability(true, editor._atk_data)
	decoded = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.gear_ability))
	_check(not decoded.elemental_stack_immunity, "immunity can be disabled and saved")
	editor.select_core_card(&"mg_special_firestorm")
	await get_tree().process_frame
	_check(editor._atk_data.elemental_chance_bonus_row.visible, "specials expose elemental chance bonus")
	_check(int(editor._atk_data.elemental_chance_bonus.value) == 100, "Firestorm loads matching chance bonus")
	editor._atk_data.elemental_chance_bonus.value = 150
	editor._apply_ability(true, editor._atk_data)
	decoded = CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(editor._preview_definition.special_ability))
	_check(decoded.elemental_chance_bonus == 150, "special chance bonus edits survive JSON round-trip")
	_check(AbilityText.proc_pips(Constants.ElementType.HEX, 150).contains("●◐"),
		"150% displays one solid and one left-filled half circle")
	_check(AbilityText.proc_pips(Constants.ElementType.HEX, 200).contains("●●"),
		"200% displays two solid circles")

	# Keyword magnitudes are registry-driven. Magic Circle used to be a hard-coded +2 with no row
	# in this panel; it now loads at +1, can be changed here, and reaches the serialized ability.
	editor.select_core_card(&"mg_heal_mage_misha")
	await get_tree().process_frame
	var magic_data: Dictionary = editor._passive_data
	_check(editor._preview_definition.passive_ability.keyword == &"ATTACK_PER_MAGE",
		"Magic Circle loads ATTACK_PER_MAGE into the passive editor")
	_check(magic_data.kw_value_row.visible and int(magic_data.kw_value.value) == 1,
		"ATTACK_PER_MAGE exposes its value control at the +1 runtime default")
	_check(magic_data.kw_value_label.text == "DMG per Mage Icon:",
		"ATTACK_PER_MAGE uses a designer-facing value label", magic_data.kw_value_label.text)
	magic_data.kw_value.value = 4
	editor._apply_passive_ability()
	var tuned_magic: CardAbility = editor._preview_definition.passive_ability
	_check(tuned_magic.keyword_value == 4,
		"the Magic Circle value control writes CardAbility.keyword_value")
	var magic_json: Dictionary = CustomCardCodec.ability_to_json(tuned_magic)
	_check(int(magic_json.get("keyword_value", -1)) == 4,
		"custom-card JSON preserves the tuned Magic Circle value")

	# Changing keywords must seed the new keyword's own default instead of leaking the old number.
	editor._select_keyword_in_dropdown(magic_data.keyword, "PARRY")
	editor._reset_keyword_param_to_default(magic_data)
	_check(int(magic_data.kw_value.value) == 100,
		"switching to PARRY seeds its 100% default")
	editor._select_keyword_in_dropdown(magic_data.keyword, "ATTACK_PER_MAGE")
	editor._reset_keyword_param_to_default(magic_data)
	_check(int(magic_data.kw_value.value) == 1,
		"switching back to ATTACK_PER_MAGE seeds +1 instead of retaining 100")

	for keyword: StringName in [&"SP_GAIN", &"BOUNTY_HUNTER", &"RECOIL", &"REPAIR",
			&"COMPANION", &"FORMATION", &"INSPIRE", &"VALOR", &"ATTACK_PER_CASTER",
			&"ATTACK_PER_MAGE", &"HEAL_ON_DMG", &"BLOODLUST", &"HERDSTRIKE",
			&"REGENERATE_ADJACENT", &"MENDING", &"OVERSHIELD_ON_DEATH", &"LIFESTEAL",
			&"SP_DRAIN", &"FERAL_GUARDIAN", &"FERAL_VENGEANCE", &"OVERSHIELD_ON_GEAR_BREAK",
			&"LOOT", &"UNDEAD_BANE", &"BEAST_BANE", &"SPLASH", &"ANTIDOTE",
			&"DOUBLE_ABILITY", &"PICKPOCKET", &"AMPLIFY", &"AMPLIFY_PER_TURN",
			&"RESIST_LAST_ELEMENT", &"DUELIST", &"LAUNCHER", &"MAX_HEAL", &"BROADCAST",
			&"AMPLIFY_X2", &"DISABLE_GEAR"]:
		_check(Constants.keyword_is_parametric(keyword),
			"%s is value-tunable in every ability editor" % keyword)

	# The panel is registry-driven, so exercise every parameterized keyword rather than maintaining
	# a second UI allow-list that can drift when a keyword is added or audited later.
	var broken_param_rows: Array[String] = []
	for keyword: StringName in Constants.parametric_keywords():
		editor._select_keyword_in_dropdown(magic_data.keyword, str(keyword))
		editor._reset_keyword_param_to_default(magic_data)
		editor._update_keyword_param_row(magic_data)
		var expected_suffix: String = "%" if Constants.keyword_param(keyword) == &"pct" else ""
		if not magic_data.kw_value_row.visible \
				or int(magic_data.kw_value.value) != Constants.keyword_default(keyword) \
				or magic_data.kw_value.suffix != expected_suffix:
			broken_param_rows.append(str(keyword))
	_check(broken_param_rows.is_empty(),
		"every parameterized keyword exposes its default and unit in the dynamic editor",
		str(broken_param_rows))

	var adrenaline_cards: Array[StringName] = []
	for card: CardDefinition in CardDatabase.get_all_cards():
		# Include common misspellings too: the stale editor session that exposed the aliasing bug
		# rewrote Scraphopper as "Adenaline", which an exact-name inventory silently missed.
		if card.attack_ability != null \
				and card.attack_ability.ability_name.to_lower().contains("drenaline"):
			adrenaline_cards.append(card.id)
	adrenaline_cards.sort()
	_check(adrenaline_cards == [&"tf_beast_herder_arty", &"tf_scraphopper"],
		"only Beast Herder Arty and Scraphopper carry authored Adrenaline attacks",
		str(adrenaline_cards))
	editor.queue_free()
	await get_tree().process_frame


func _probe_deck_builder() -> void:
	var builder: Control = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	get_tree().root.add_child(builder)
	await get_tree().process_frame
	await get_tree().process_frame

	_check(builder._filters_page != null and builder._controls_page != null,
		"left column has both a FILTERS and a CONTROLS page")
	_check(builder._filters_tab_btn != null and builder._controls_tab_btn != null,
		"left column has its two page tabs")
	if builder._controls_page == null:
		builder.queue_free()
		return

	# FILTERS opens first (the catalogue is what the screen is for); CONTROLS is one click away.
	_check(builder._filters_page.visible and not builder._controls_page.visible,
		"the column opens on FILTERS")
	builder._set_side_page(builder.SidePage.CONTROLS)
	await get_tree().process_frame
	_check(builder._controls_page.visible and not builder._filters_page.visible,
		"the CONTROLS tab switches pages")

	# The moved rows, and the nav chips that are now above BOTH of them.
	_check(builder._deck_controls_row != null
			and builder._controls_page.is_ancestor_of(builder._deck_controls_row),
		"the Deck Builder controls moved into the CONTROLS page")
	_check(builder._editor_controls_row != null
			and builder._controls_page.is_ancestor_of(builder._editor_controls_row),
		"the Deck Editor controls moved into the CONTROLS page")
	_check(builder._nav_bar != null and builder._controls_page.is_ancestor_of(builder._nav_bar),
		"the DECK EDITOR / CARD EDITOR chips are in the CONTROLS page")

	# THE REGRESSION: the chips must survive a switch to the Deck Editor tab, which hides the Deck
	# Builder's control row they used to live inside.
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	await get_tree().process_frame
	_check(not builder._deck_controls_row.visible, "Deck Editor tab hides the builder's controls")
	_check(builder._editor_controls_row.visible, "Deck Editor tab shows the editor's controls")
	_check(builder._nav_bar != null and builder._nav_bar.is_visible_in_tree(),
		"the nav chips stay visible on the Deck Editor tab")
	var chips: Array = builder._nav_bar.get_buttons()
	var chips_shown: int = 0
	for chip: Variant in chips:
		if (chip as Button).is_visible_in_tree():
			chips_shown += 1
	_check(chips_shown == 2, "both DECK EDITOR and CARD EDITOR chips are shown",
		"shown %d of %d" % [chips_shown, chips.size()])

	# Every visual picker row must point at the DeckDefinition whose name it displays. The picker
	# interleaves OptionButton separator rows with real decks, so maintaining a hand-built parallel
	# array is vulnerable to an index shift that saves edits into a neighbouring rarity folder.
	var redfang_paths: Array[String] = []
	for entry: Dictionary in builder._editor_picker_entries:
		var resource_path: String = str(entry.get("path", ""))
		if resource_path.begins_with("res://shared/data/decks/s26/exotic/redfang_armada/"):
			redfang_paths.append(resource_path)
	_check(redfang_paths.size() == 3, "Deck Editor includes all three nested Redfang Exotic decks", str(redfang_paths))
	var mismatched_picker_rows: Array[String] = []
	for index: int in range(builder._deck_picker.item_count):
		if index >= builder._editor_picker_entries.size():
			mismatched_picker_rows.append("%d: missing path entry" % index)
			continue
		var path: String = builder._editor_picker_entries[index].get("path", "")
		if path.is_empty():
			continue
		var deck: DeckDefinition = load(path) as DeckDefinition
		var shown: String = builder._deck_picker.get_item_text(index).strip_edges() \
			.trim_prefix("[GENERATED]  ")
		if deck == null or shown != deck.deck_name:
			mismatched_picker_rows.append("%d: '%s' -> %s" % [index, shown, path])
	_check(mismatched_picker_rows.is_empty(),
		"every Deck Editor picker row maps to the deck name it displays",
		str(mismatched_picker_rows))
	_check(builder._deck_picker.item_count == builder._editor_picker_entries.size(),
		"Deck Editor picker rows and save paths stay index-parallel",
		"%d rows / %d paths" % [builder._deck_picker.item_count,
			builder._editor_picker_entries.size()])

	# The S25 campaign synchronizer owns every lower tier plus Tournament. Direct edits there used
	# to appear to work, then lose Icons as the next sync restored the tier budget. The editor must
	# reject the mutation and point at the matching Exotic source, while Exotic remains editable.
	var generated_path: String = "res://shared/data/decks/common/mages_guild_arcane_academy.tres"
	builder._load_editor_deck_from_path(generated_path)
	var generated_before: Array[StringName] = builder._editor_deck_card_ids.duplicate()
	builder._add_card_to_editor_deck(CardDatabase.get_card(&"mg_arch_mage_mara"))
	_check(builder._editor_deck_card_ids == generated_before,
		"generated S25 campaign decks reject direct composition edits")
	_check(builder._editor_status_label.text.contains("EXOTIC"),
		"generated-deck guard points to the authored Exotic source",
		builder._editor_status_label.text)
	var exotic_path: String = "res://shared/data/decks/exotic/mages_guild_arcane_academy.tres"
	builder._load_editor_deck_from_path(exotic_path)
	var exotic_before: int = builder._editor_deck_card_ids.size()
	builder._add_card_to_editor_deck(CardDatabase.get_card(&"mg_arch_mage_mara"))
	_check(builder._editor_deck_card_ids.size() == exotic_before + 1,
		"authored Exotic decks remain composition-editable")
	# Undo the in-memory probe only; no save handler is called and no resource is mutated.
	builder._editor_deck_card_ids.resize(exotic_before)
	builder._refresh_editor_deck_grid()

	# And back on the Deck Builder tab the builder's own row returns.
	builder._set_active_tab(builder.Tab.DECK_BUILDER)
	await get_tree().process_frame
	_check(builder._deck_controls_row.visible and not builder._editor_controls_row.visible,
		"Deck Builder tab swaps the rows back")
	builder.queue_free()
	await get_tree().process_frame
