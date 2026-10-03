## verify_deckxl.gd — headless checks for DeckXL: the doubled deck rules, the XL save gate's
## blocker list, and the multi-guild MINION PILLAR readouts.
##
## A SCENE (verify_deckxl.tscn), not a `--script` tool: it needs the autoloads live (CardDatabase,
## DeckMgr) and it exercises Control widgets that only build inside a tree.
##   godot --headless tools/verify_deckxl.tscn
extends Node

var _failures: int = 0

func _ready() -> void:
	await get_tree().process_frame
	_check_deck_rules()
	_check_pillar_strip()
	_check_pillar_bars()
	await _check_deck_builder()
	await _check_filter_sync()
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)

func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])

## Builds a card-id list: `spec` is [[card_id, copies], ...].
func _ids(spec: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Array in spec:
		for _i: int in range(int(entry[1])):
			out.append(StringName(entry[0]))
	return out

func _deck(spec: Array) -> DeckDefinition:
	var deck := DeckDefinition.new()
	deck.card_ids = _ids(spec)
	return deck

func _check_deck_rules() -> void:
	print("\n-- deck rules --")
	var db: Node = get_node("/root/CardDatabase")

	# 20 copies of a COMMON minion is legal at XL (10 doubled), illegal at STANDARD.
	var twenty: DeckDefinition = _deck([["mg_novice_flame_mage", 20]])
	var xl_errors: Array = twenty.validate(Constants.DeckMode.XL, db)["errors"]
	var std_errors: Array = twenty.validate(Constants.DeckMode.STANDARD, db)["errors"]
	_ok("XL allows 20 copies of a Common minion",
		not _has_error(xl_errors, "copies"), str(xl_errors))
	_ok("Standard rejects 20 copies of a Common minion", _has_error(std_errors, "copies"))

	# Pure Standard pillars use ten ODD copies; XL truly doubles that cap so any two legal
	# Standard decks can be combined without a copy-count violation.
	var ten_odd: DeckDefinition = _deck([["mg_flame_elemental", 10]])
	var eleven_odd: DeckDefinition = _deck([["mg_flame_elemental", 11]])
	var twenty_odd: DeckDefinition = _deck([["mg_flame_elemental", 20]])
	var twenty_one_odd: DeckDefinition = _deck([["mg_flame_elemental", 21]])
	_ok("Standard allows 10 copies of an Odd minion",
		not _has_error(ten_odd.validate(Constants.DeckMode.STANDARD, db)["errors"], "copies"))
	_ok("Standard rejects 11 copies of an Odd minion",
		_has_error(eleven_odd.validate(Constants.DeckMode.STANDARD, db)["errors"], "copies"))
	_ok("XL allows 20 copies of an Odd minion",
		not _has_error(twenty_odd.validate(Constants.DeckMode.XL, db)["errors"], "copies"))
	_ok("XL rejects 21 copies of an Odd minion",
		_has_error(twenty_one_odd.validate(Constants.DeckMode.XL, db)["errors"], "copies"))

	# The singleton Standard Icon cap doubles too: combining a deck with itself is legal XL.
	var two_icons: DeckDefinition = _deck([["mg_arch_mage_mara", 2]])
	var three_icons: DeckDefinition = _deck([["mg_arch_mage_mara", 3]])
	_ok("Standard rejects 2 copies of an Icon",
		_has_error(two_icons.validate(Constants.DeckMode.STANDARD, db)["errors"], "copies"))
	_ok("XL allows 2 copies of an Icon",
		not _has_error(two_icons.validate(Constants.DeckMode.XL, db)["errors"], "copies"))
	_ok("XL rejects 3 copies of an Icon",
		_has_error(three_icons.validate(Constants.DeckMode.XL, db)["errors"], "copies"))

	# Six guilds is legal XL — a rainbow build is one of DeckXL's five styles.
	var rainbow: DeckDefinition = _deck([
		["mg_novice_flame_mage", 1], ["il_legion_recruit", 1], ["tf_deer_herd", 1],
		["bc_jester", 1], ["gg_griller_apprentice", 1], ["sl_pirate_grunt", 1]])
	_ok("XL allows a six-guild deck",
		not _has_error(rainbow.validate(Constants.DeckMode.XL, db)["errors"], "guilds"),
		str(rainbow.validate(Constants.DeckMode.XL, db)["errors"]))
	_ok("Standard still allows only one guild",
		_has_error(rainbow.validate(Constants.DeckMode.STANDARD, db)["errors"], "guilds"))

	# A shipped XL deck of each build style is legal under the mode it ships for.
	for path: String in [
			"res://shared/data/decks/xl/pillarmax/mg_flame.tres",
			"res://shared/data/decks/xl/duo/il_soldier__tf_bruiser.tres",
			"res://shared/data/decks/xl/rainbow/aura_stampede.tres"]:
		var deck: DeckDefinition = load(path) as DeckDefinition
		if deck == null:
			_ok("load %s" % path.get_file(), false, "missing")
			continue
		var result: Dictionary = deck.validate(Constants.DeckMode.XL, db)
		_ok("%s is legal XL (%d cards)" % [path.get_file(), deck.card_ids.size()],
			bool(result["valid"]), str(result["errors"]))

func _has_error(errors: Array, needle: String) -> bool:
	for error: String in errors:
		if error.findn(needle) >= 0:
			return true
	return false

## Counts the pillar cells the strip built, and how many lines they were laid out on.
func _strip_shape(card_ids: Array) -> Dictionary:
	var strip := DeckPillarStrip.new()
	add_child(strip)
	strip.update_from_ids(card_ids)
	var section: VBoxContainer = null
	for child: Node in strip.get_child(0).get_children():
		if child is VBoxContainer:
			section = child as VBoxContainer
	var lines: int = 0
	var cells: int = 0
	var widest: int = 0
	var factions: Dictionary = {}
	if section != null:
		lines = section.get_child_count()
		for line: Node in section.get_children():
			var in_line: int = 0
			for cell: Node in line.get_children():
				if cell is PanelContainer:
					cells += 1
					in_line += 1
					var box: StyleBoxFlat = (cell as PanelContainer).get_theme_stylebox("panel")
					factions[box.bg_color] = true
			widest = maxi(widest, in_line)
	strip.queue_free()
	return {"lines": lines, "cells": cells, "widest": widest, "colors": factions.size()}

func _check_pillar_strip() -> void:
	print("\n-- DeckPillarStrip minion pillars --")

	# Mono, one pillar in play: the guild's other two pillars stay as blanks (3 slots).
	var mono_one: Dictionary = _strip_shape(_ids([["mg_novice_flame_mage", 10]]))
	_ok("mono 1-pillar deck keeps blanks (3 cells)", int(mono_one["cells"]) == 3, str(mono_one))

	# Mono, all three pillars: three cells, one guild colour.
	var mono_trio: Dictionary = _strip_shape(_ids([
		["mg_novice_flame_mage", 6], ["mg_novice_frost_mage", 6], ["mg_novice_storm_mage", 6]]))
	_ok("mono 3-pillar deck shows 3 cells", int(mono_trio["cells"]) == 3, str(mono_trio))
	_ok("mono deck uses one faction colour", int(mono_trio["colors"]) == 1, str(mono_trio))

	# Duo (2 guilds, 1 pillar each): 2 in play, so one blank is kept to reach 3 slots.
	var duo: Dictionary = _strip_shape(_ids([["il_legion_recruit", 8], ["tf_scraphopper", 8]]))
	_ok("duo 2-pillar deck keeps a blank (3 cells)", int(duo["cells"]) == 3, str(duo))
	_ok("duo deck shows 2 faction colours", int(duo["colors"]) == 2, str(duo))

	# Six guilds, one pillar each: 6 in play, every blank dropped, wrapped 5 per line.
	var rainbow: Dictionary = _strip_shape(_ids([
		["mg_novice_flame_mage", 4], ["il_legion_recruit", 4], ["tf_deer_herd", 4],
		["bc_jester", 4], ["gg_griller_apprentice", 4], ["sl_pirate_grunt", 4]]))
	_ok("rainbow deck drops blanks (6 cells)", int(rainbow["cells"]) == 6, str(rainbow))
	_ok("rainbow deck wraps onto 2 lines", int(rainbow["lines"]) == 2, str(rainbow))
	_ok("no line exceeds 5 pillars", int(rainbow["widest"]) <= 5, str(rainbow))
	_ok("rainbow deck shows 6 faction colours", int(rainbow["colors"]) == 6, str(rainbow))

	# Widest case: every guild's every pillar, wrapped 5 to a line. The expected counts are DERIVED
	# from Constants.MINION_PILLARS rather than written out, because the table grows with each
	# season — it was 18 pillars while only S25 was authored and is 39 with S26's seven guilds. A
	# hardcoded 18 turned this into a test that failed on new content instead of on a real defect.
	var spec: Array = []
	var pillar_count: int = 0
	for faction: int in Constants.MINION_PILLARS:
		for pillar_name: Variant in Constants.MINION_PILLARS[faction]:
			spec.append([String(Constants.MINION_PILLARS[faction][pillar_name][0]), 2])
			pillar_count += 1
	var expected_lines: int = int(ceil(float(pillar_count) / 5.0))
	var all_pillars: Dictionary = _strip_shape(_ids(spec))
	_ok("every-pillar deck shows %d cells" % pillar_count,
		int(all_pillars["cells"]) == pillar_count, str(all_pillars))
	_ok("every-pillar deck wraps onto %d lines" % expected_lines,
		int(all_pillars["lines"]) == expected_lines, str(all_pillars))
	_ok("every-pillar deck keeps <= 5 per line", int(all_pillars["widest"]) <= 5, str(all_pillars))

	# Empty deck still reads as a strip.
	var empty: Dictionary = _strip_shape([])
	_ok("empty deck shows 3 blank slots", int(empty["cells"]) == 3, str(empty))

func _check_pillar_bars() -> void:
	print("\n-- MinionPillarBars --")
	var db: Node = get_node("/root/CardDatabase")

	var bars := MinionPillarBars.new()
	bars.fixed_order = true
	add_child(bars)
	bars.update_from_ids(_ids([["il_legion_recruit", 8], ["tf_scraphopper", 8]]), db)
	_ok("duo deck keeps 3 fixed-order rows", bars.get_child_count() == 3,
		str(bars.get_child_count()))
	bars.queue_free()

	var wide := MinionPillarBars.new()
	wide.fixed_order = true
	add_child(wide)
	wide.update_from_ids(_ids([
		["mg_novice_flame_mage", 4], ["il_legion_recruit", 4], ["tf_deer_herd", 4],
		["bc_jester", 4], ["gg_griller_apprentice", 4], ["sl_pirate_grunt", 4]]), db)
	_ok("rainbow deck drops blanks (6 rows)", wide.get_child_count() == 6,
		str(wide.get_child_count()))
	wide.queue_free()

## Drives the real Deck Builder: the XL dropdown's two sections, the combine action, and the save
## gate. DeckMgr is seeded through deserialize() so the checks need no profile on disk.
func _check_deck_builder() -> void:
	print("\n-- Deck Builder (XL) --")
	var deck_mgr: Node = get_node("/root/DeckMgr")
	var mono: Array = []
	var standard_source: DeckDefinition = load(
		"res://shared/data/decks/exotic/mages_guild_elemental_storm.tres") as DeckDefinition
	for card_id: StringName in standard_source.card_ids:
		mono.append(String(card_id))
	# Make ownership explicit; this probe must not depend on a developer's real collection.
	var collection: Node = get_node("/root/CardCollectionMgr")
	var old_owned: Dictionary = collection.owned_cards.duplicate()
	for card_id: StringName in standard_source.card_ids:
		collection.owned_cards[card_id] = {"count": 80, "source": "verify", "date_acquired": ""}
	deck_mgr.deserialize({
		"player_decks": [
			{"deck_name": "Flame Forty", "card_ids": mono},
			{"deck_name": "Second Forty", "card_ids": mono},
		],
		"active_deck": "Flame Forty",
		"xl_decks": [], "active_xl_deck": "",
	})

	var builder: Control = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	add_child(builder)
	await get_tree().process_frame
	builder._set_xl_mode(true)

	# Section 2 exists and every dropdown item lines up with its (name, kind) bookkeeping.
	var dropdown: DeckPickerButton = builder._saved_decks_dropdown
	_ok("dropdown items match the parallel arrays",
		dropdown.item_count == builder._saved_deck_names.size() + 1
			and dropdown.item_count == builder._saved_deck_kinds.size() + 1,
		"%d items, %d names, %d kinds" % [dropdown.item_count,
			builder._saved_deck_names.size(), builder._saved_deck_kinds.size()])
	var add_entries: int = builder._saved_deck_kinds.count(builder.ENTRY_ADD)
	_ok("both standard decks are offered as additions", add_entries == 2, str(add_entries))
	_ok("the section heading is disabled",
		builder._saved_deck_kinds.has(builder.ENTRY_HEADING)
			and dropdown.is_item_disabled(builder._saved_deck_kinds.find(builder.ENTRY_HEADING) + 1))

	# The builder opens with the ACTIVE deck already loaded (40 cards here), which is a fine place
	# to start combining from — but these checks count what each add contributes, so start empty.
	builder._deck_card_ids.clear()
	builder._refresh_deck_grid()

	# Combining two 40s makes an 80, and the gate opens exactly when it is legal.
	var first_add: int = builder._saved_deck_kinds.find(builder.ENTRY_ADD) + 1
	builder._on_saved_deck_chosen(first_add)
	_ok("adding one standard deck gives 40 cards", builder._deck_card_ids.size() == 40,
		str(builder._deck_card_ids.size()))
	_ok("save is gated at 40 cards in XL mode",
		_has_error(builder._deck_save_blockers(), "exactly 80")
			and builder._save_button.modulate != Color.WHITE
			and builder._save_button.tooltip_text.begins_with("Cannot save yet"))
	builder._on_saved_deck_chosen(first_add)
	_ok("adding the SAME deck again gives 80 (a PILLARMAX)",
		builder._deck_card_ids.size() == 80, str(builder._deck_card_ids.size()))
	_ok("dropdown reset to the placeholder so a repeat add fires", dropdown.selected == 0)

	# Every limit is a true double, so combining the same legal Standard deck twice is legal XL.
	var blockers: Array[String] = builder._deck_save_blockers()
	_ok("the doubled Standard deck has no XL blockers", blockers.is_empty(), str(blockers))
	_ok("save button opens for the doubled Standard deck",
		builder._save_button.modulate == Color.WHITE, builder._save_button.tooltip_text)

	# Overfill: adding a third deck must be allowed, and must say the deck is over.
	builder._on_saved_deck_chosen(first_add)
	_ok("working deck may overfill past the limit", builder._deck_card_ids.size() == 120,
		str(builder._deck_card_ids.size()))
	_ok("gate reports the size", _has_error(builder._deck_save_blockers(), "exactly 80"),
		str(builder._deck_save_blockers()))

	# A legal XL deck opens the gate.
	builder._deck_card_ids.clear()
	var legal: DeckDefinition = load("res://shared/data/decks/xl/pillarmax/mg_flame.tres")
	builder._deck_card_ids = legal.card_ids.duplicate()
	builder._deck_name_edit.text = "Legal XL"
	# Ownership is a real save-gate condition, so the deck has to be owned for this check. The grant
	# is made with autosave SUSPENDED — the same flag CardCollectionMgr's own bulk grants use — so
	# running this suite on a machine with a live profile can never write 80 cards into the player's
	# real collection. The mutation lives and dies with this process.
	var was_suspended: bool = collection._suspend_autosave
	collection._suspend_autosave = true
	for cid: StringName in builder._deck_card_ids:
		collection.add_card(cid, "verify")
	collection._suspend_autosave = was_suspended
	builder._refresh_deck_grid()
	_ok("a legal, owned 80-card XL deck opens the gate", not builder._save_button.disabled,
		str(builder._deck_save_blockers()))
	collection.owned_cards = old_owned
	builder.queue_free()

## The catalogue filter bar's SYNC toggle: where it appears, the 4-column toggle row, and whether
## the deck panel actually follows the catalogue's filters.
func _check_filter_sync() -> void:
	print("\n-- Filter SYNC --")
	var builder: Control = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	add_child(builder)
	await get_tree().process_frame

	var catalogue: CardBrowserController = builder._inventory_browser
	_ok("SYNC is offered on the Deck Builder", catalogue._sync_toggle.visible)
	# Each toggle must be a fixed QUARTER of its line — measured, because the failure mode is a
	# container quietly sharing the width out between however many toggles happen to be visible.
	await get_tree().process_frame
	await get_tree().process_frame
	var row: Control = catalogue._sync_toggle.get_parent()
	var expected: float = (row.size.x - 3.0 * catalogue.TOGGLE_ROW_SEPARATION) * 0.25
	var widths: Array = []
	var all_quarter: bool = expected > 0.0
	for toggle: Button in [catalogue._group_toggle, catalogue._unlocked_toggle,
			catalogue._sync_toggle]:
		widths.append(toggle.size.x)
		if absf(toggle.size.x - expected) > 1.0:
			all_quarter = false
	_ok("each toggle is a fixed quarter of the line", all_quarter,
		"row %.0f, expected %.1f each, got %s" % [row.size.x, expected, str(widths)])
	_ok("the three toggles leave the fourth column empty",
		catalogue._group_toggle.size.x * 4.0 <= row.size.x + 4.0,
		"%.1f x4 vs row %.0f" % [catalogue._group_toggle.size.x, row.size.x])
	_ok("UNLOCKED is hidden where nothing locks", not catalogue._unlocked_toggle.visible)

	# A deck with a known rarity mix to slice.
	builder._deck_card_ids = (load("res://shared/data/decks/xl/pillarmax/mg_flame.tres")
		as DeckDefinition).card_ids.duplicate()
	builder._refresh_deck_grid()
	var deck_panel: CardBrowserController = builder._deck_grid_browser
	var unfiltered: int = deck_panel._visible_cards.size()
	_ok("deck panel starts unfiltered", unfiltered > 0, str(unfiltered))

	# SYNC off: a catalogue filter must NOT touch the deck panel.
	catalogue._set_rarity_filter(Constants.Rarity.ODD)
	_ok("with SYNC off the deck panel ignores catalogue filters",
		deck_panel._visible_cards.size() == unfiltered and deck_panel._filter_rarity == -1)

	# SYNC on: the deck panel adopts the live filter immediately.
	catalogue._toggle_filter_sync()
	_ok("SYNC on mirrors the rarity filter",
		deck_panel._filter_rarity == Constants.Rarity.ODD, str(deck_panel._filter_rarity))
	var odd_only: bool = deck_panel._visible_cards.size() > 0
	for card: CardDefinition in deck_panel._visible_cards:
		if card.rarity != Constants.Rarity.ODD:
			odd_only = false
	_ok("deck panel now shows only Odd cards", odd_only,
		"%d of %d cards" % [deck_panel._visible_cards.size(), unfiltered])
	_ok("the slice is narrower than the whole deck",
		deck_panel._visible_cards.size() < unfiltered)

	# A further filter change while SYNC is on is pushed too.
	catalogue._set_type_filter(Constants.CardClass.MINION)
	_ok("later filter changes keep syncing",
		deck_panel._filter_type == Constants.CardClass.MINION, str(deck_panel._filter_type))

	# SYNC off: the deck panel goes back to the whole deck.
	catalogue._toggle_filter_sync()
	_ok("SYNC off restores the whole deck",
		deck_panel._visible_cards.size() == unfiltered and deck_panel._filter_rarity == -1,
		"%d vs %d" % [deck_panel._visible_cards.size(), unfiltered])

	# The Deck Editor is the other page with a deck panel, and gets the same treatment.
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	builder._editor_deck_card_ids = (load("res://shared/data/decks/xl/pillarmax/mg_flame.tres")
		as DeckDefinition).card_ids.duplicate()
	builder._refresh_editor_deck_grid()
	_ok("SYNC is offered on the Deck Editor too", catalogue._sync_toggle.visible)
	catalogue._toggle_filter_sync()
	catalogue._set_rarity_filter(Constants.Rarity.COMMON)
	_ok("the editor's deck panel follows the catalogue",
		builder._editor_grid_browser._filter_rarity == Constants.Rarity.COMMON,
		str(builder._editor_grid_browser._filter_rarity))
	_ok("the builder's deck panel was left alone", deck_panel._filter_rarity == -1,
		str(deck_panel._filter_rarity))
	catalogue._toggle_filter_sync()
	builder._set_active_tab(builder.Tab.DECK_BUILDER)
	catalogue._set_rarity_filter(Constants.Rarity.ODD)

	# Leaving for a page without SYNC must not strand a filtered deck panel.
	catalogue._toggle_filter_sync()
	builder._set_active_tab(builder.Tab.SHOP)
	_ok("SYNC is hidden on the Shop", not catalogue._sync_toggle.visible)
	_ok("leaving the tab clears the mirrored filters",
		deck_panel._filter_rarity == -1 and deck_panel._filter_type == -1)
	builder.queue_free()
