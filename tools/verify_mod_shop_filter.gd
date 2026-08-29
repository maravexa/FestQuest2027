extends Node

## Proves the shop picks up a card saved into a named modpack, and that the Source filter separates
## it from the shipped catalogue. Run headless:
##
##     godot --headless tools/verify_mod_shop_filter.tscn
##
## This is the regression guard for a bug where every editor did `unregister_mod()` + `_load_mod()`
## by hand and emitted NOTHING, so a card saved into a pack was live in CardDatabase but no open
## browser ever heard about it: the shop kept a stale catalogue and never rebuilt its Source row, so
## the pack's filter button did not exist until the game restarted. See ModLoader.reload_mod.

const PACK_NAME: String = "Zz Shop Filter Pack"
const PACK_ID: String = "zz_shop_filter_pack"
const CARD_RAW_ID: String = "zz_probe_card"

var _fail: int = 0
var _checks: int = 0
var _browser: CardBrowserController = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== mod card -> shop filter verification ===")
	if ModLoader.mod_id_taken(PACK_ID):
		ModLoader.delete_modpack(PACK_ID)

	# A browser standing in for the shop: open it BEFORE the pack exists, which is the situation the
	# bug happened in (the shop is already on screen when the editor saves).
	_browser = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	add_child(_browser)
	await get_tree().process_frame
	_browser.set_source_filter("core")
	await get_tree().process_frame

	var core_before: int = _visible_count()
	_expect(core_before > 0, "catalogue has core cards to begin with (%d)" % core_before)
	_expect(not _visible_ids().has(_full_id()), "the probe card is not in the catalogue yet")

	# Create the pack and write a card into it, exactly as the Card Editor's Save Mod does.
	_expect(ModLoader.create_modpack(PACK_NAME) == PACK_ID, "pack created")
	var dir: String = ModLoader.MODS_DIR + PACK_ID + "/"
	_write_probe_card(dir)

	# THE FIX UNDER TEST: a single-pack reload that notifies.
	ModLoader.reload_mod(PACK_ID, dir)
	await get_tree().process_frame
	await get_tree().process_frame

	# The card must now exist in the database...
	_expect(CardDatabase.get_card(StringName(_full_id())) != null,
		"the card is registered in CardDatabase as '%s'" % _full_id())

	# ...but must NOT be visible while the filter is on core.
	var core_ids: Array = _visible_ids()
	_expect(not core_ids.has(_full_id()), "core filter still HIDES the mod card (opt-in)")
	_expect(core_ids.size() == core_before, "core card count is unchanged (%d)" % core_ids.size())

	# Switching to Mods reveals it.
	_browser.set_source_filter("modded")
	await get_tree().process_frame
	_expect(_visible_ids().has(_full_id()), "the Mods filter SHOWS the mod card")

	# And so does that specific pack's own filter — the button whose absence was the reported bug.
	_browser.set_source_filter("mod:" + PACK_ID)
	await get_tree().process_frame
	var pack_ids: Array = _visible_ids()
	_expect(pack_ids.has(_full_id()), "the pack's own filter shows its card")
	_expect(pack_ids.size() == 1, "the pack's filter shows ONLY its card (%d shown)" % pack_ids.size())

	ModLoader.delete_modpack(PACK_ID)
	await get_tree().process_frame

	print("---")
	if _fail == 0:
		print("RESULT: PASS (%d checks)" % _checks)
	else:
		print("RESULT: FAIL — %d of %d checks failed" % [_fail, _checks])
	get_tree().quit(1 if _fail > 0 else 0)


## The id ModLoader gives a pack's card: "mod_<mod_id>_<authored id>".
func _full_id() -> String:
	return "mod_%s_%s" % [PACK_ID, CARD_RAW_ID]


## Writes a minimal but valid cards.json into the pack, standing in for the Card Editor's write.
func _write_probe_card(dir: String) -> void:
	var card: Dictionary = {
		"id": CARD_RAW_ID,
		"name": "Zz Probe Card",
		"card_class": "MINION",
		"rarity": "COMMON",
		"guild": "IMPERIAL_LEGION",
		"living_type": "LIVING",
		"hp": 3, "attack": 2, "shield": 0, "speed": 1,
		"spawn_cost": 1,
	}
	var file: FileAccess = FileAccess.open(dir + "cards.json", FileAccess.WRITE)
	file.store_string(JSON.stringify([card], "\t"))
	file.close()


## The card ids the browser is currently showing. Reads the browser's own `_visible_cards` — the
## post-filter list — directly. It is private by convention and there is no public accessor; adding
## one purely for this check would widen production API that nothing else needs, so the test reaches
## in instead. If that field is ever renamed, this is the caller to update.
func _visible_ids() -> Array:
	var out: Array = []
	for card: CardDefinition in _browser._visible_cards:
		out.append(String(card.id))
	return out


func _visible_count() -> int:
	return _visible_ids().size()


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok    %s" % label)
	else:
		_fail += 1
		print("  FAIL  %s" % label)
