extends Node
const Hierarchy = preload("res://shared/util/mod_hierarchy.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Layers = preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Overlay = preload("res://mods/iconic_elements/scripts/customization_overlay.gd")
class ReviewedFixture extends TCGRulesetProvider:
	func ruleset_id() -> StringName: return &"fixture_game"
	func display_identity() -> Dictionary: return {"name":"Reviewed Fixture"}

var failures := 0
var checks := 0
func check(value: bool, label: String) -> void:
	checks += 1
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func write(path: String, value: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value)); file.close()
func pack(id: String, kind: String, parent: String, cards: Array = []) -> String:
	var dir := "user://mods/" + id + "/"
	write(dir + "mod.json", {"mod_id": id, "name": id, "version": "1", "games": [parent], "extension": {"version": 1, "kind": kind, "parent": parent}})
	if not cards.is_empty(): write(dir + "cards.json", cards)
	ModLoader.reload_mod(id, dir)
	return dir
func ids(scope: StringName) -> Array:
	return ModLoader.get_mods_for_game(scope).map(func(mod: Dictionary): return str(mod.mod_id))
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Hierarchy A", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile_a := str(ProfileMgr.get_profile_id())
	check("iconic_elements" in ids(&"icons_mini") and "iconic_elements" not in ids(&"iconic_elements"), "launcher lists Elements; Elements excludes itself")
	check(not Hierarchy.errors({"mod_id":"unsafe-parent","games":["icons_and_minions"],"extension":{"version":1,"kind":"minigame","parent":"icons_and_minions"}}).is_empty(),"new hierarchical identity must remain usable as a safe child parent")
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/mod.json"))
	check(not Hierarchy.errors({"mod_id":"wrong_target","games":["icons_td"],"extension":{"version":1,"kind":"tuning","parent":"iconic_elements"}}).is_empty(),"hierarchy cannot mislabel a different content target")
	check(Hierarchy.errors(shipped).is_empty() and shipped.content_contract.available == ["original", "s25"] and shipped.content_contract.planned_unlockable == ["s26"], "faithful Original base and completed S25 available; S26 remains future content")
	for folder: String in DirAccess.get_directories_at("res://plugin_api/templates/mods"):
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://plugin_api/templates/mods/" + folder + "/mod.json"))
		check(Hierarchy.errors(manifest).is_empty() and ModLoader._validate_manifest(manifest, folder), "published data template validates: " + folder)
	for extension: Variant in [{}, {"version":2,"kind":"tuning","parent":"icons_td"}, {"version":1,"kind":"minigame","parent":"fixture_game"}, {"version":1,"kind":"tuning","parent":"self"}, {"version":1,"kind":"overworld","parent":"icons_td"}, {"version":1,"kind":"tuning","parent":"../bad"}]:
		check(not Hierarchy.errors({"mod_id":"self","extension":extension}).is_empty(), "invalid or unsafe hierarchy rejects")
	pack("child_first", "tuning", "fixture_game", [{"id":"unit","name":"Owned Unit"}])
	check(not ModLoader.is_mod_enabled("child_first") and CardDatabase.get_card(&"mod_child_first_unit") == null, "missing parent blocks all child registration")
	pack("fixture_game", "minigame", "icons_and_minions")
	check(ModLoader.is_mod_enabled("child_first") and CardDatabase.get_card(&"mod_child_first_unit") != null, "late parent restores pending child and owned content")
	check("fixture_game" in ids(&"icons_mini") and ids(&"fixture_game") == ["child_first"], "hierarchy scopes isolate minigame and its tuning list")
	var launcher := preload("res://icons_mini/scripts/mini_main_controller.gd").new()
	launcher._reload_games()
	check(launcher._games.filter(func(info: Dictionary): return info.game_id==&"fixture_game").is_empty(),"data manifest alone cannot register executable minigame")
	check(TCGRulesetHost.register_trusted_provider(ReviewedFixture.new(),[DevCheats.Game.ICONS_MINIONS]),"reviewed third-party provider explicitly registers")
	launcher._reload_games()
	var launch_info: Array = launcher._games.filter(func(info: Dictionary): return info.game_id==&"fixture_game")
	check(launch_info.size()==1 and launch_info[0].display_name=="Reviewed Fixture" and launcher._launch_selection(&"fixture_game")=={"plugin_id":&"icons_and_minions","ruleset_id":&"fixture_game"},"launcher exposes reviewed non-Elements provider through declared parent")

	ModLoader.set_mod_enabled("fixture_game", false)
	check(not ModLoader.is_mod_enabled("child_first") and not ModLoader._disabled_ids.has("child_first") and CardDatabase.get_card(&"mod_child_first_unit") == null, "parent disable unregisters child without changing its preference")
	check(launcher._launch_selection(&"fixture_game").is_empty(),"disabled minigame cannot launch through retained tile")
	ModLoader.set_mod_enabled("fixture_game", true)
	check(ModLoader.is_mod_enabled("child_first") and CardDatabase.get_card(&"mod_child_first_unit") != null, "parent re-enable restores child")
	pack("invalid_chain", "tuning", "child_first")
	check(not ModLoader.is_mod_enabled("invalid_chain"), "tuning-to-tuning chain stays unavailable")
	var created := ModLoader.create_modpack("Scoped Elements Pack", &"iconic_elements")
	check(created == "scoped_elements_pack" and created in ids(&"iconic_elements") and created not in ids(&"icons_and_minions"), "scoped authoring creates only a child of the owning ruleset")
	var catalog := Catalog.new(); catalog.load_customizations(); Layers.rebuild(catalog, [])
	var card_id: String = catalog.cards.keys()[0]
	var original: int = int(catalog.cards[card_id].cost)
	var changed: int = 1 if original != 1 else 2
	var first_dir := pack("aa_elements_tune", "tuning", "iconic_elements")
	var encoded := Overlay.encode({card_id:{"cost":changed,"impact_particle_id":"__none__"}}, catalog.original_definitions(), Catalog.REVISION)
	write(first_dir + "elements_overlay.json", JSON.parse_string(encoded.text))
	ModLoader.reload_mod("aa_elements_tune")
	var applied := Layers.rebuild(catalog, [])
	check(int(catalog.cards[card_id].cost) == changed and applied.owners[card_id].cost == "aa_elements_tune" and catalog.original_definitions()[card_id].cost == original, "owned overlay changes effective card but preserves Original data")
	var live := Match.new()
	var deck: Array = []
	for index in 30: deck.append("etg_v_1002")
	check(live.start(catalog.cards, [deck,deck], [6,1], 4343, 0), "real native engine accepts effective installed tuning")
	var recovery: Dictionary = live.export_recovery()
	check(recovery.get("ok",false), "effective tuning is frozen into authoritative recovery")
	var provider := TCGRulesetHost._optional_provider()
	var cached: RefCounted = provider.catalog()
	var frozen: Dictionary = catalog.cards.duplicate(true)
	var second_dir := pack("zz_elements_conflict", "tuning", "iconic_elements")
	write(second_dir + "elements_overlay.json", JSON.parse_string(Overlay.encode({card_id:{"cost":3,"attack":7}}, catalog.original_definitions(), Catalog.REVISION).text))
	ModLoader.reload_mod("zz_elements_conflict")
	applied = Layers.rebuild(catalog, [])
	check(applied.diagnostics.has("zz_elements_conflict") and catalog.cards[card_id].attack == frozen[card_id].attack, "field collision rejects the whole later overlay")
	check(catalog.save_card(card_id,{"cost":4}) == OK, "profile editing remains supported")
	Layers.apply(catalog)
	check(int(catalog.cards[card_id].cost) == 4 and int(JSON.parse_string(FileAccess.get_file_as_string(first_dir+"elements_overlay.json")).cards[0].changes.cost) == changed, "profile edits override pack without writing installed data")
	ModLoader.set_mod_enabled("aa_elements_tune", false)
	ModLoader.set_mod_enabled("zz_elements_conflict", false)
	Layers.rebuild(catalog, [])
	check(int(catalog.cards[card_id].cost) == 4 and int(frozen[card_id].cost) == changed and int(live.cards[card_id].cost) == changed, "unload preserves profile edit and owned live native graph")
	check(provider.catalog() != cached and int(cached.cards[card_id].cost) == changed, "provider cache observes mod revision without mutating old catalogue")
	var restored := Match.new()
	check(restored.restore_recovery(recovery.payload).get("ok",false) and int(restored.cards[card_id].cost)==changed, "recovery uses frozen tuning after installed pack unload")
	var invalid_dir := pack("invalid_native_data", "tuning", "iconic_elements")
	write(invalid_dir+"cards.json", [{"id":"forbidden"}])
	ModLoader.reload_mod("invalid_native_data")
	check(not ModLoader.is_mod_enabled("invalid_native_data") and CardDatabase.get_card(&"mod_invalid_native_data_forbidden")==null, "native tuning rejects unsupported generic data before registration")
	check(ModLoader.create_modpack("Missing Parent Pack", &"missing_parent")=="" and not DirAccess.dir_exists_absolute("user://mods/missing_parent_pack"), "invalid authoring creates no orphan directory")
	ModLoader.set_mod_enabled("child_first", false)
	ProfileMgr.create_profile("Hierarchy B", "res://icons_tcg/data/test/test_player_deck.tres")
	check(ModLoader.is_mod_enabled("child_first"), "new profile has independent child preference")
	var other := Catalog.new(); other.load_customizations(); Layers.rebuild(other, [])
	check(int(other.customizations.get(card_id,{}).get("cost",-1)) != 4, "profile switch cannot inherit another profile edit")
	check(ProfileMgr.switch_profile(profile_a) and not ModLoader.is_mod_enabled("child_first"), "switch restores original profile preference")
	check(catalog.save_card(card_id,{"cost":5}) == OK, "returning profile can edit its own catalogue")
	var ui := UnifiedMods.new(); ui.game_id = &"iconic_elements"; ui.game_context = DevCheats.Game.ICONIC_ELEMENTS; add_child(ui)
	await get_tree().process_frame
	var shown: Array = ui._mod_indicators.map(func(pair: Array):return str(pair[0]))
	check("aa_elements_tune" in shown and "iconic_elements" not in shown and "fixture_game" not in shown, "production Elements Mods screen lists only tuning children")
	ui.free()
	var target:=ModLoader.create_modpack("Writable Elements Overlay",&"iconic_elements")
	var owned_scope:=str(ProfileMgr.get_profile_dir())
	var portable:=Overlay.encode({card_id:{"attack":5}},catalog.original_definitions(),Catalog.REVISION)
	check(Layers.save_pack(catalog,target,portable.text,owned_scope).error==OK,"validated profile overlay saves to a scoped tuning pack")
	var target_path:="user://mods/"+target+"/elements_overlay.json"
	var target_bytes:=FileAccess.get_file_as_string(target_path)
	check(Layers.save_pack(catalog,"fixture_game",portable.text,owned_scope).error!=OK and Layers.save_pack(catalog,target,portable.text,"stale-profile").error!=OK,"pack save rejects foreign parent and stale profile destination")
	write(target_path,{"version":99})
	check(Layers.save_pack(catalog,target,portable.text,owned_scope).error!=OK and FileAccess.get_file_as_string(target_path)==JSON.stringify({"version":99}),"pack save preserves unknown existing format")
	var restored_file:=FileAccess.open(target_path,FileAccess.WRITE);restored_file.store_string(target_bytes);restored_file.close()
	var inspector:=ModpackEditor.new();inspector.setup(target,"user://mods/"+target+"/",target);add_child(inspector);await get_tree().process_frame
	var native_header:=false
	for child: Node in inspector._body.get_children():
		if child is Label and child.text.begins_with("ELEMENTS TUNING"):native_header=true
	check(native_header,"production pack inspector identifies native tuning data without treating it as TCG cards")
	inspector.free()
	var panel:=preload("res://mods/iconic_elements/scripts/customization_overlay_panel.gd").new();panel.configure(catalog);add_child(panel);await get_tree().process_frame
	panel._text.text=portable.text;panel._save_pack();await get_tree().process_frame
	var picker: ModpackPicker
	for child: Node in panel.get_children():
		if child is ModpackPicker:picker=child
	check(picker!=null and picker.scope==&"iconic_elements" and not picker.include_profile_pack,"real overlay save offers only native tuning destinations")
	if picker!=null:picker.chosen.emit(target,"ignored-untrusted-caller-path")
	await get_tree().process_frame
	check(FileAccess.get_file_as_string(target_path)==target_bytes,"picker writes the loader-owned path rather than the callback path")
	panel.free()
	TCGRulesetHost.unregister_trusted_provider(&"fixture_game")
	check(launcher._launch_selection(&"fixture_game").is_empty(),"unregistered executable provider cannot fall back to core rules")
	launcher.free()
	ModLoader.unregister_mod("fixture_game")
	check(not ModLoader.is_mod_enabled("child_first"), "removing a parent blocks its child")
	print("MOD HIERARCHY: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures==0 else 1)
