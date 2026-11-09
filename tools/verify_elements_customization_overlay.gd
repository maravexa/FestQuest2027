extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Overlay = preload("res://mods/iconic_elements/scripts/customization_overlay.gd")
const Editor = preload("res://mods/iconic_elements/scripts/card_settings_editor.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Template = preload("res://plugin_api/templates/reviewed_ruleset_provider.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	if not Guard.require_isolated("Elements customization overlays"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Overlay author", "res://icons_tcg/data/test/test_player_deck.tres")
	var scope := ProfileMgr.get_profile_dir()
	var source := Catalog.new()
	source.load_customizations()
	source.rebuild(CardDatabase.get_all_cards())
	var original := source.original_definitions()
	var live := Match.new()
	check(live.start(source.cards, [source.starter_deck(6), source.starter_deck(7)], [6, 7], 2027, 0), "live match starts before imported edits")
	var untouched_live: Dictionary = live.cards.duplicate(true)
	var changes := {"attack": 12, "cost": 4, "art_focus": {"focal_point": [0.25, 0.75], "zoom": 1.5},
		"ability_presentation": {"__attack__": {"sound_effect_id": "__none__", "tracer_particle_id": "custom_overlay_tracer", "beam_parameters": {"beam_core_visible": false, "beam_flow_velocity": 120.0}}}}
	check(source.save_card("etg_v_1603", changes) == OK, "author saves supported stats and scoped presentation")
	var exported: Dictionary = source.export_customization_overlay()
	check(int(exported.error) == OK, "export reads committed customization")
	if int(exported.error) != OK:
		finish(); return
	var text: String = exported.text
	var value: Dictionary = JSON.parse_string(text)
	check(value.format == Overlay.FORMAT and value.version == 1 and value.cards[0].id == "etg_v_1603", "export has stable explicit version/ruleset/card identity")
	check(int(Overlay.parse(text, original, Catalog.REVISION).error) == OK, "portable JSON round trip validates")
	var example := FileAccess.get_file_as_string("res://plugin_api/templates/iconic_elements_customizations.json")
	check(int(Overlay.parse(example, original, Catalog.REVISION).error) == OK, "published data template uses the executable contract")
	var concurrent := Catalog.new()
	concurrent.load_customizations()
	concurrent.rebuild(CardDatabase.get_all_cards())
	check(concurrent.save_card("etg_v_1115", {"attack": 3}) == OK, "second editor writes unrelated card")
	check(int(source.import_customization_overlay(text, scope).error) == OK, "import merges against current disk state")
	check(source.customizations.has("etg_v_1115") and source.customizations.etg_v_1603 == changes, "round trip preserves all supported fields and concurrent unlisted edits")
	check(source.original_definitions() == original and live.cards == untouched_live, "original templates and active matches remain unchanged")
	var fresh := Match.new()
	check(fresh.start(source.cards, [source.starter_deck(6), source.starter_deck(7)], [6, 7], 2027, 0) and int(fresh.cards.etg_v_1603.attack) == 12, "new native match adopts imported configuration")
	var path := source.customization_path()
	var before := FileAccess.get_file_as_bytes(path)
	var invalid: Array = []
	var bad := value.duplicate(true); bad.version = 99; invalid.append(bad)
	bad = value.duplicate(true); bad.ruleset = "core_tcg"; invalid.append(bad)
	bad = value.duplicate(true); bad.catalog_revision = "future"; invalid.append(bad)
	bad = value.duplicate(true); bad.script = "res://untrusted.gd"; invalid.append(bad)
	bad = value.duplicate(true); bad.cards.append(bad.cards[0].duplicate(true)); invalid.append(bad)
	bad = value.duplicate(true); bad.cards[0].id = "unknown"; invalid.append(bad)
	bad = value.duplicate(true); bad.cards[0].changes.cost = 0.5; invalid.append(bad)
	bad = value.duplicate(true); bad.cards[0].changes.art_focus.focal_point = ["0.5", 0.5]; invalid.append(bad)
	bad = value.duplicate(true); bad.cards[0].changes.resource = "res://untrusted.tres"; invalid.append(bad)
	for entry: Dictionary in invalid:
		check(int(source.import_customization_overlay(JSON.stringify(entry), scope).error) != OK and FileAccess.get_file_as_bytes(path) == before, "invalid/incompatible overlay rejects atomically without rewriting profile")
	check(int(source.import_customization_overlay(" ".repeat(Overlay.MAX_BYTES + 1), scope).error) != OK, "oversized input rejected")
	check(DirAccess.make_dir_recursive_absolute(path + ".tmp") == OK, "inject failed atomic replacement")
	check(int(source.import_customization_overlay(text, scope).error) != OK and FileAccess.get_file_as_bytes(path) == before, "write failure preserves preceding profile")
	check(DirAccess.remove_absolute(path + ".tmp") == OK, "release write failure")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"version":99,"cards":{}}'); file.close()
	var future_bytes := FileAccess.get_file_as_bytes(path)
	check(int(source.import_customization_overlay(text, scope).error) != OK and int(source.export_customization_overlay().error) != OK and FileAccess.get_file_as_bytes(path) == future_bytes, "future profile format preserved on import and export")
	file = FileAccess.open(path, FileAccess.WRITE); file.store_buffer(before); file.close()
	bad = value.duplicate(true); bad.cards[0].changes = {}
	check(int(source.import_customization_overlay(JSON.stringify(bad), scope).error) == OK and not source.customizations.has("etg_v_1603") and source.customizations.has("etg_v_1115"), "empty changes resets only explicitly listed card")
	var editor := Editor.new()
	editor.configure(source, "etg_v_1603")
	add_child(editor)
	await get_tree().process_frame
	editor.draft.attack = int(editor.draft.attack) + 1
	editor._open_mod_overlay()
	check(editor.find_child("CustomizationOverlayPanel", true, false) == null, "dirty card draft is protected before opening overlay workflow")
	editor.draft = editor._initial.duplicate(true)
	editor._open_mod_overlay()
	var panel: Control = editor.find_child("CustomizationOverlayPanel", true, false)
	check(panel != null and panel._text != null, "existing card editor opens shared Control overlay workflow")
	if panel != null:
		panel._text.text = text
		panel._request_import()
		var confirmation: StyledConfirmDialog
		for child: Node in panel.get_children():
			if child is StyledConfirmDialog: confirmation = child
		check(confirmation != null, "import requires concrete confirmation")
		if confirmation != null: confirmation.confirmed.emit()
		check(int(editor.draft.attack) == 12 and editor.draft == editor._initial, "confirmed import refreshes the existing card editor")
		panel._text.text = text
		panel._request_import()
		var stale: StyledConfirmDialog
		for child: Node in panel.get_children():
			if child is StyledConfirmDialog and not child.is_queued_for_deletion(): stale = child
		ProfileMgr.create_profile("Overlay other profile", "res://icons_tcg/data/test/test_player_deck.tres")
		if stale != null: stale.confirmed.emit()
		check(not FileAccess.file_exists(ProfileMgr.get_profile_path("iconic_elements_cards.json")), "pending import cannot write after profile switch")
	check(int(source.import_customization_overlay(text, scope).error) == ERR_UNAUTHORIZED, "catalogue API rejects stale profile import")
	editor.queue_free()
	await get_tree().process_frame
	var provider = Template.new()
	check(not provider.enabled and not provider.capabilities().values().any(func(v: bool) -> bool: return v), "reviewed provider scaffold is disabled and advertises no unimplemented features")
	check(TCGRulesetHost.register_trusted_provider(provider, [DevCheats.Game.ICONS_MINIONS], 999), "template registers only through explicit trusted host API")
	provider.enabled = true
	check(TCGRulesetHost.active_provider() == provider, "enabled reviewed template follows existing provider routing")
	TCGRulesetHost.unregister_trusted_provider(provider.ruleset_id())
	check(TCGRulesetHost.active_provider() != provider, "template unload restores preceding provider")
	finish()
func finish() -> void:
	print("ELEMENTS CUSTOMIZATION OVERLAY: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
