extends Node

## Exercises ModLoader's modpack authoring API end to end: create, list, reject duplicates and
## illegal names, refuse the packs that must not be deletable, then delete and confirm the folder is
## gone. Run with a disposable profile through the shared runner:
##
##     python3 tools/run_tcg_contract_checks.py --checks modpacks
##
## Autoload _ready() runs after SceneTree._initialize(), so this is a SCENE rather than a --script
## tool (see tools/tcg_sim/README.md), and the work is deferred a frame so ModLoader has scanned.

const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")

const TEST_NAME: String = "Zz Verify Pack"
const TEST_ID: String = "zz_verify_pack"

var _fail: int = 0
var _checks: int = 0


func _ready() -> void:
	if not Guard.require_isolated("Modpack authoring"):
		AudioMgr.request_quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	print("=== modpack API verification ===")

	# Slugify: the rules a player-typed name goes through.
	_expect(ModLoader.slugify_mod_id("My Cool Pack!") == "my_cool_pack", "slugify folds spaces/punctuation")
	_expect(ModLoader.slugify_mod_id("  Spaced  Out  ") == "spaced_out", "slugify collapses runs and trims")
	_expect(ModLoader.slugify_mod_id("!!!") == "", "slugify rejects a name with nothing legal in it")
	_expect(ModLoader.slugify_mod_id("ALLCAPS") == "allcaps", "slugify lowercases")

	# Reserved / illegal targets.
	_expect(ModLoader.mod_id_taken(""), "empty id is taken")
	_expect(ModLoader.mod_id_taken(ModLoader.CUSTOM_MOD_ID), "the profile custom pack id is reserved")
	_expect(ModLoader.create_modpack("!!!") == "", "creating from an unslugifiable name fails")

	# Clean slate, in case a previous run died mid-way.
	if ModLoader.mod_id_taken(TEST_ID):
		ModLoader.delete_modpack(TEST_ID)

	# Create.
	var created: String = ModLoader.create_modpack(TEST_NAME)
	_expect(created == TEST_ID, "create_modpack returns the slugified id (got '%s')" % created)
	var dir: String = ModLoader.MODS_DIR + TEST_ID + "/"
	_expect(DirAccess.dir_exists_absolute(dir), "pack directory exists")
	_expect(FileAccess.file_exists(dir + "mod.json"), "mod.json written")

	# The manifest must carry ONLY known keys — the older editor-written manifests log a warning per
	# unknown key on every single load, which is the wart this API exists not to reproduce.
	var raw: String = FileAccess.get_file_as_string(dir + "mod.json")
	var parsed: Variant = JSON.parse_string(raw)
	_expect(parsed is Dictionary, "mod.json parses")
	if parsed is Dictionary:
		var manifest: Dictionary = parsed
		_expect(str(manifest.get("mod_id", "")) == TEST_ID, "manifest mod_id matches")
		var unknown: Array = []
		for key: String in manifest.keys():
			if not ModLoader.KNOWN_MANIFEST_KEYS.has(key):
				unknown.append(key)
		_expect(unknown.is_empty(), "manifest carries no unknown keys (found %s)" % str(unknown))

	# It should now be loaded, and offered as a save target.
	_expect(ModLoader.mod_id_taken(TEST_ID), "the new id now reads as taken")
	var writable_ids: Array = []
	for pack: Dictionary in ModLoader.get_writable_modpacks():
		writable_ids.append(str(pack["mod_id"]))
	_expect(writable_ids.has(TEST_ID), "new pack is offered as a save target")
	for pack2: Dictionary in ModLoader.get_writable_modpacks():
		_expect(str(pack2["mod_id"]) != ModLoader.CUSTOM_MOD_ID,
			"the profile custom pack is not listed as a writable pack")
		break

	# Duplicates rejected.
	_expect(ModLoader.create_modpack(TEST_NAME) == "", "creating a duplicate id fails")

	# Builtin packs must be undeletable — res:// is read-only in an exported build.
	for mod: Dictionary in ModLoader.get_loaded_mods():
		if bool(mod.get("builtin", false)):
			_expect(not ModLoader.delete_modpack(str(mod["mod_id"])), "builtin pack '%s' refuses deletion" % mod["mod_id"])
			break
	_expect(not ModLoader.delete_modpack(ModLoader.CUSTOM_MOD_ID), "the profile custom pack refuses deletion")

	# Delete, with content in it, so the recursive removal is actually exercised.
	var art: FileAccess = FileAccess.open(dir + "art/placeholder.txt", FileAccess.WRITE)
	if art != null:
		art.store_string("x")
		art.close()
	_expect(ModLoader.delete_modpack(TEST_ID), "delete_modpack succeeds")
	_expect(not DirAccess.dir_exists_absolute(dir), "pack directory is gone (incl. its art/ subfolder)")
	_expect(not ModLoader.mod_id_taken(TEST_ID), "the id is free again")

	await _check_ui_builds()
	_check_editor_builds()

	print("---")
	if _fail == 0:
		print("RESULT: PASS (%d checks)" % _checks)
	else:
		print("RESULT: FAIL — %d of %d checks failed" % [_fail, _checks])
	get_tree().quit(1 if _fail > 0 else 0)


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok    %s" % label)
	else:
		_fail += 1
		print("  FAIL  %s" % label)


## Instantiates the three new UI pieces and puts them on screen. Parsing proves nothing about a
## _build_ui() that reaches a null node or a missing MenuStyle helper — this is the cheap check that
## the Mods screen, the picker and the name prompt actually construct.
func _check_ui_builds() -> void:
	var mods := UnifiedMods.new()
	# Anchored and given the authored viewport BEFORE measuring: added bare, the screen lays out at a
	# degenerate size and every width/height/font read off it is meaningless (a 40px CREATE button and
	# a 22px font, versus 528px and 50px once it has a real rect).
	mods.set_anchors_preset(Control.PRESET_FULL_RECT)
	mods.game_id = &"icons_and_minions"
	add_child(mods)
	get_viewport().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(is_instance_valid(mods), "UnifiedMods builds")

	var picker := ModpackPicker.new()
	picker.setup("Save Somewhere", "cards.json")
	add_child(picker)
	picker.popup()
	_expect(picker.visible, "ModpackPicker builds and opens")

	var prompt := StyledPromptDialog.new()
	prompt.setup("New Modpack", "Name it", "Create", "My Modpack")
	prompt.validator = func(text: String) -> String:
		return "" if text != "" else "Enter a name."
	add_child(prompt)
	prompt.popup()
	_expect(prompt.visible, "StyledPromptDialog builds and opens")

	# The Mods action row: CREATE on the left half, EDIT and DELETE splitting the right, and all
	# three the same height as the mod rows above them.
	var actions: Dictionary = {}
	var rows: Array[Button] = []
	_collect_buttons(mods, actions, rows)
	_expect(actions.has("CREATE") and actions.has("EDIT") and actions.has("DELETE"),
		"CREATE / EDIT / DELETE are all present")
	if actions.size() == 3 and not rows.is_empty():
		var create: Button = actions["CREATE"]
		var edit: Button = actions["EDIT"]
		var del: Button = actions["DELETE"]
		_expect(absf(create.size.x - (edit.size.x + del.size.x)) <= 24.0,
			"CREATE takes the left half (%d vs %d)" % [int(create.size.x), int(edit.size.x + del.size.x)])
		_expect(absf(edit.size.x - del.size.x) <= 2.0, "EDIT and DELETE split the right half evenly")
		var row_h: float = rows[0].size.y
		for b: Button in [create, edit, del]:
			_expect(absf(b.size.y - row_h) <= 1.0, "'%s' matches the list button height (%d)" % [b.text, int(row_h)])
			_expect(b is MenuActionButton, "'%s' uses the shared semantic action owner" % b.text)
			if b is MenuActionButton:
				var action := b as MenuActionButton
				var expected := UITextStandard.size_for(action.text_role, action, 1.0, action.base_font_size)
				var themed: UITextStyle = UIThemeMgr.get_text_style(action.theme_context, UITextStandard.ROLE_STYLE_KEYS[action.text_role])
				if themed != null and themed.font_size > 0: expected = themed.font_size
				_expect(b.get_theme_font_size("font_size") == expected,
					"'%s' retains responsive role text instead of legacy full-menu fitting" % b.text)
				var style := b.get_theme_stylebox("normal")
				var text_width := b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x
				_expect(text_width <= b.size.x - style.content_margin_left - style.content_margin_right + 1,
					"'%s' action label fits its preserved component width" % b.text)


## Splits the Mods screen's buttons into the three actions and the scrolled mod rows.
func _collect_buttons(n: Node, actions: Dictionary, rows: Array[Button]) -> void:
	if n is Button:
		var b: Button = n
		if b.text in ["CREATE", "EDIT", "DELETE"]:
			actions[b.text] = b
		elif b.text == "DEV TOOLS":
			rows.append(b)
	for c: Node in n.get_children():
		_collect_buttons(c, actions, rows)


## Builds ModpackEditor against a pack with real content and confirms it produced a cards section
## backed by a real card grid (not a text list) plus a section for the other content type.
func _check_editor_builds() -> void:
	var pack_id: String = "zz_editor_probe"
	if ModLoader.mod_id_taken(pack_id):
		ModLoader.delete_modpack(pack_id)
	_expect(ModLoader.create_modpack("Zz Editor Probe") == pack_id, "probe pack for the editor created")
	var dir: String = ModLoader.MODS_DIR + pack_id + "/"
	var cards: FileAccess = FileAccess.open(dir + "cards.json", FileAccess.WRITE)
	cards.store_string(JSON.stringify([{
		"id": "probe_a", "name": "Probe A", "card_class": "MINION", "rarity": "COMMON",
		"guild": "IMPERIAL_LEGION", "living_type": "LIVING",
		"hp": 3, "attack": 2, "shield": 0, "speed": 1, "spawn_cost": 1,
	}], "\t"))
	cards.close()
	var chars: FileAccess = FileAccess.open(dir + "characters.json", FileAccess.WRITE)
	chars.store_string(JSON.stringify([{"id": "probe_char", "display_name": "Probe Character",
		"base_id": "makehuman"}], "\t"))
	chars.close()
	ModLoader.reload_mod(pack_id, dir)

	var editor := ModpackEditor.new()
	editor.setup(pack_id, dir, "Zz Editor Probe")
	add_child(editor)
	var headers: Array[String] = []
	var grids: Array[Node] = []
	_collect_editor(editor, headers, grids)
	_expect(headers.has("CARDS  (1)"), "editor shows a CARDS section with the pack's one card")
	_expect(headers.has("CHARACTERS  (1)"), "editor shows a CHARACTERS section")
	_expect(grids.size() == 1, "the cards section is a real card grid, scoped to this pack")

	# --- per-row RENAME / DELETE actually mutate the pack on disk and re-register it ---
	# Rename writes the display name and leaves the id alone, so the registered content id (and the
	# art file named after it) survive.
	editor._apply_rename("characters.json", 0, "display_name", "Renamed Character")
	var chars_after: Array = editor._json_entries("characters.json")
	_expect(chars_after.size() == 1 and str(chars_after[0].get("display_name", "")) == "Renamed Character",
		"rename writes the display name")
	_expect(str(chars_after[0].get("id", "")) == "probe_char", "rename leaves the id untouched")

	# A card delete drops the entry AND its art, and unregisters the card.
	var art: FileAccess = FileAccess.open(dir + "art/probe_a.png", FileAccess.WRITE)
	if art != null:
		art.store_string("not-a-real-png")
		art.close()
	_expect(CardDatabase.get_card(&"mod_zz_editor_probe_probe_a") != null, "probe card is registered before delete")
	editor._apply_delete_entry("cards.json", 0)
	_expect(editor._json_entries("cards.json").is_empty(), "delete drops the entry from cards.json")
	_expect(not FileAccess.file_exists(dir + "art/probe_a.png"), "deleting a card removes its art too")
	_expect(CardDatabase.get_card(&"mod_zz_editor_probe_probe_a") == null,
		"the deleted card is unregistered — the reload took effect")

	# Out-of-range indices are refused rather than corrupting the file.
	editor._apply_delete_entry("characters.json", 99)
	_expect(editor._json_entries("characters.json").size() == 1, "an out-of-range delete is a no-op")

	editor.queue_free()
	ModLoader.delete_modpack(pack_id)


func _collect_editor(n: Node, headers: Array[String], grids: Array[Node]) -> void:
	if n is Label:
		var t: String = (n as Label).text
		if t.contains("(") and t == t.to_upper():
			headers.append(t)
	elif n.get_script() != null and str(n.get_script().resource_path).ends_with("card_browser_controller.gd"):
		grids.append(n)
	for c: Node in n.get_children():
		_collect_editor(c, headers, grids)
