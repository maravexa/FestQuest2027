extends Node
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Registry = preload("res://core/mod_registry.gd")
const Validation = preload("res://shared/util/mod_content_validation.gd")
const TDValidation = preload("res://icons_td/scripts/util/td_map_validation.gd")
var failures := 0

class Hook extends IModHook:
	var invalid := false
	var calls := 0
	var outcomes: Array[Dictionary] = []
	func get_mod_id() -> StringName: return &"contract_fixture"
	func get_hook_names() -> Array[StringName]: return [&"card_loaded", &"mini_game_result"]
	func on_hook(name: StringName, payload: Dictionary) -> Dictionary:
		calls += 1
		if name == &"card_loaded":
			payload.stats.attack = -1 if invalid else int(payload.stats.attack) + 2
		else:
			outcomes.append(payload.duplicate(true))
			payload.qualified = false
		return payload

class FixtureProvider extends TCGRulesetProvider:
	func ruleset_id() -> StringName: return &"reviewed_fixture"
	func theme_identity() -> StringName: return &"td_menu"
	func create_editor(_view: int, _preselect_card_id: StringName = &"") -> Control: return Control.new()

func check(value: bool, label: String) -> void:
	print(("  ok   " if value else "  FAIL ") + label)
	if not value: failures += 1

func _ready() -> void:
	if not ProfileGuard.require_isolated("Mod extension contracts"):
		get_tree().quit(2)
		return
	_test_pack_identity_ownership()
	var registry: Node = Registry.new()
	var hook := Hook.new()
	registry.register_mod(hook)
	var payload := {"api_version": 1, "mod_id": "contract_fixture", "card_id": "mod_contract_fixture_icon", "stats": {"hp": 2, "attack": 1, "defense": 0, "speed": 1}}
	var transformed: Dictionary = registry.fire(&"card_loaded", payload)
	check(transformed.stats.attack == 3 and payload.stats.attack == 1, "card hook changes supported numeric data without mutating input")
	hook.invalid = true
	check(registry.fire(&"card_loaded", payload).stats.attack == 1, "invalid hook result retains preceding accepted authored data")
	var outcome := {"api_version": 1, "game_id": "icons_td", "profile_id": "fixture", "run_id": "once", "outcome": "victory", "qualified": true, "metrics": {"wave": 1}}
	check(registry.observe(&"mini_game_result", outcome) and outcome.qualified, "committed result observer cannot transform authoritative outcomes")
	check(not registry.observe(&"mini_game_result", {"api_version": 1, "qualified": true}), "malformed observer payload rejects predictably")
	registry.free()

	# Actual production converter dispatch uses the registered hook, never a simulated dispatch site.
	hook.invalid = false
	ModRegistry.register_mod(hook)
	var converted: CardDefinition = ModLoader._convert_mod_card({"id": "icon", "base_health": 2, "base_damage": 1}, "contract_fixture")
	check(converted != null and converted.attack == 3, "production card converter dispatches card_loaded exactly once")
	ModRegistry.unregister_mod(hook.get_mod_id())
	var clean: CardDefinition = ModLoader._convert_mod_card({"id": "icon", "base_health": 2, "base_damage": 1}, "contract_fixture")
	check(clean.attack == 1, "removing hook restores seeded authored behavior without extra RNG draws")
	check(ModLoader._convert_mod_card({"id": "bad", "base_health": -1}, "contract_fixture") == null, "raw card bounds reject malformed imports before registration")

	var provider := FixtureProvider.new()
	check(TCGRulesetHost.register_trusted_provider(provider, [DevCheats.Game.ICONS_TD], 10), "second reviewed provider registers through explicit versioned interface")
	check(TCGRulesetHost.active_provider(DevCheats.Game.ICONS_TD) == provider and TCGRulesetHost.provider_for_identity({"id": "reviewed_fixture"}) == provider, "context and identity routing discover registered provider without shell switches")
	var editor := TCGRulesetHost.active_provider(DevCheats.Game.ICONS_TD).create_editor(0)
	check(editor != null and provider.theme_identity() == &"td_menu", "registered provider supplies existing shell editor and theme adapters")
	editor.free()
	TCGRulesetHost.unregister_trusted_provider(provider.ruleset_id())
	check(TCGRulesetHost.active_provider(DevCheats.Game.ICONS_TD) == TCGRulesetHost.core_provider(), "unregister restores core fallback")

	var td: TDMapDef = ModLoader._convert_td_level({"id": "map", "display_name": "Fixture", "cols": 4, "rows": 4, "path": [[0, 1], [1, 1], [2, 1], [3, 1]], "waves": [{"count": 2, "interval": 1.0, "hp_mult": 1.0}]}, "contract_fixture")
	check(td != null and TDValidation.errors(td).is_empty(), "valid imported TD map uses the editor validation owner")
	check(ModLoader._convert_td_level({"id": "bad", "cols": 4, "rows": 4, "path": [[0, 1], [3, 1]], "waves": [{"count": 1000000}]}, "contract_fixture") == null, "disconnected and extreme spawn maps are rejected")
	var bad_map := IAMapLibrary.default_map().duplicate(true)
	bad_map.ground_size.x = INF
	check(not Validation.errors("arena_map", bad_map).is_empty(), "shared arena editor/import validator rejects infinite geometry")
	var bad_stage := IBStageLibrary.stages()[0].duplicate(true)
	bad_stage.platforms.assign([Vector4(0, 0, -1, 1)])
	bad_stage.pass_through.assign([false])
	check(not Validation.errors("brawl_stage", bad_stage).is_empty(), "shared stage editor/import validator rejects negative platform extent")

	var special: CardDefinition = ModLoader._convert_mod_card({"id": "pulse", "card_class": "SPECIAL", "base_health": 1}, "contract_fixture")
	CardDatabase.register_mod_card(special, "contract_fixture")
	check(not TDRosterPolicy.supports(special) and not TDSpecialCatalog.support_error(special).is_empty(), "installed unsupported Special exposes a useful eligibility reason")
	check(TDSpecialCatalog.register_profile(special, {"kind": "damage", "damage": 3, "radius_cells": 1.5}, &"contract_fixture") and TDRosterPolicy.is_eligible(special, false), "registered MOD Special is selectable through the normal TD roster policy")
	check(TDSpecialCatalog.describe(special).damage == 3, "normal TD runtime receives registered effect profile")
	td.start_essence = 5000
	var icon := CardDefinition.new()
	icon.id = &"fixture_icon"
	icon.card_class = Constants.CardClass.ICON
	icon.attack_ability = CardAbility.new()
	var loadout: Array[CardDefinition] = [icon, special]
	var engine := TDEngine.new()
	engine.setup(td, loadout, 2468)
	engine.set_layout(Vector2(400, 400))
	check(engine.try_place_tower(Vector2i(0, 0), icon) and engine.try_unlock_special(special), "normal TD placement and unlock actions accept registered Special")
	engine.start_next_wave()
	var creep := CardDefinition.new()
	creep.hp = 20
	creep.defense = 0
	var enemy := TDEnemy.new(creep, engine.get_path_points(), 0.0, 1.0, engine.match_rng)
	engine.enemies.append(enemy)
	var before := enemy.inst.current_hp
	var rng_before := engine.match_rng.state
	check(engine.try_cast_special(special, enemy.world_pos) and enemy.inst.current_hp == before - 3 and engine.match_rng.state == rng_before,
		"registered Special commits real damage through existing runtime without extra neutral RNG draws")
	TDSpecialCatalog.unregister_mod(&"contract_fixture")
	CardDatabase.unregister_mod_cards("contract_fixture")
	check(not TDSpecialCatalog.supports(special), "unloading a pack removes its gameplay adapters")
	var folder := "user://mods/contract_import/"
	DirAccess.make_dir_recursive_absolute(folder)
	write_json(folder + "mod.json", {"mod_id": "contract_import", "name": "Contract Import", "version": "1", "games": ["icons_td", "icon_brawl"]})
	write_json(folder + "cards.json", [{"id": "pulse", "card_class": "SPECIAL", "base_health": 1}])
	write_json(folder + "td_specials.json", [{"card_id": "pulse", "profile": {"kind": "damage", "damage": 4}}])
	var core_icon: CardDefinition
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.card_class == Constants.CardClass.ICON and card.season == Constants.Season.S25:
			core_icon = card
			break
	write_json(folder + "brawl_moves.json", [{"id": "jab", "card_id": str(core_icon.id), "kind": 0, "damage_mult": 0.7}])
	ModLoader._load_mod(folder, "contract_import")
	var imported: CardDefinition = CardDatabase.get_card(&"mod_contract_import_pulse")
	check(imported != null and TDRosterPolicy.supports(imported) and TDSpecialCatalog.describe(imported).damage == 4,
		"ordinary JSON pack registers a usable TD Special through production loader")
	check(is_equal_approx(IBMoveLibrary.get_move(0, core_icon.id).damage_mult, 0.7), "ordinary JSON pack reaches normal Brawl move selection")
	ModLoader.unregister_mod("contract_import")
	check(not is_equal_approx(IBMoveLibrary.get_move(0, core_icon.id).damage_mult, 0.7), "unloading removes JSON Brawl move adapter")
	var valid_map := {"id": "valid", "display_name": "Valid", "cols": 4, "rows": 4, "path": [[0, 1], [1, 1], [2, 1], [3, 1]], "waves": [{"count": 2}]}
	var invalid_map: Dictionary = valid_map.duplicate(true)
	invalid_map.id = "invalid"
	invalid_map.waves[0].count = 1000000
	write_json(folder + "td_levels.json", [valid_map, invalid_map])
	check(ModLoader._load_mod_td_levels(folder, "contract_import") == 0 and TDLevelLibrary.get_map_def(&"mod_contract_import_valid") == null,
		"invalid TD batch registers none of its otherwise valid sibling maps")
	write_json(folder + "arena_maps.json", [{"id": "arena", "display_name": "Arena", "spawns": [[-10, 0, 0], [10, 0, 0]]}])
	check(ModLoader._load_mod_arena_maps(folder, "contract_import") == 1 and IAMapLibrary.get_map_def(&"mod_contract_import_arena") != null,
		"production Arena map import reaches the normal validated library")
	write_json(folder + "brawl_stages.json", [{"id": "stage", "display_name": "Stage", "platforms": [[0, 0, 8, 0.5]]}])
	check(ModLoader._load_mod_brawl_stages(folder, "contract_import") == 1 and IBStageLibrary.get_stage(&"mod_contract_import_stage").id == &"mod_contract_import_stage",
		"production Brawl stage import preserves omitted all-solid flag defaults")
	write_json(folder + "ei_buildings.json", [{"id": "spire", "display_name": "Spire", "footprint": 2, "hp": 200}])
	check(ModLoader._load_mod_ei_buildings(folder, "contract_import") == 1 and EILibrary.building_def(&"mod_contract_import_spire") != null,
		"production Empire building import reaches the normal validated library")
	check(not ModLoader.get_content_errors("contract_import").is_empty(), "rejected content keeps actionable errors for the Mods screen")
	ModLoader.unregister_mod("contract_import")
	# Ineligible game files are skipped while shared cards remain cross-game data.
	write_json(folder + "mod.json", {"mod_id": "contract_import", "name": "Contract Import", "version": "1", "games": ["icon_brawl"]})
	DirAccess.remove_absolute(folder + "td_levels.json")
	DirAccess.remove_absolute(folder + "arena_maps.json")
	DirAccess.remove_absolute(folder + "brawl_stages.json")
	DirAccess.remove_absolute(folder + "ei_buildings.json")
	ModLoader._load_mod(folder, "contract_import")
	imported = CardDatabase.get_card(&"mod_contract_import_pulse")
	check(imported != null and not TDSpecialCatalog.supports(imported), "manifest game targets bound game-specific loading while preserving shared cards")
	ModLoader.unregister_mod("contract_import")
	for filename: String in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder.path_join(filename))
	DirAccess.remove_absolute(folder)
	ProfileMgr.create_profile("Mod Observer Fixture", "res://icons_tcg/data/test/test_player_deck.tres")
	var observation_hook := Hook.new()
	ModRegistry.register_mod(observation_hook)
	var session := TDRunSession.new()
	session.begin(&"observer_practice_fixture", "quickplay")
	var settled := session.settle(false, 0, {"distinct_specials_cast": [&"mod_contract_fixture_pulse"]})
	check(settled.saved and observation_hook.outcomes.size() == 1 and observation_hook.outcomes[0].metrics.distinct_specials_cast[0] is String,
		"actual TD session normalizes Special StringName metrics before observer delivery")
	session.settle(true, 3, {"distinct_specials_cast": [&"changed"]})
	check(observation_hook.outcomes.size() == 1 and observation_hook.outcomes[0].outcome == "defeat",
		"repeated actual TD settlement preserves frozen outcome and dispatches observer once")
	ModRegistry.unregister_mod(observation_hook.get_mod_id())
	print("MOD EXTENSION CONTRACTS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func write_json(path: String, value: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value))
	file.close()

func _test_pack_identity_ownership() -> void:
	var root := "user://mods/ownership_fixture/"
	var packs := ["ownership", "ownership_child", "ownership_duplicate"]
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	for pack: String in packs:
		var folder := root.path_join(pack) + "/"
		DirAccess.make_dir_recursive_absolute(folder + "art")
		write_json(folder + "mod.json", {"mod_id": pack, "name": pack, "version": "1"})
	write_json(root + "ownership/cards.json", [{"id": "child_shared", "base_health": 7}])
	image.save_png(root + "ownership/art/child_shared.png")
	ModLoader._load_mod(root + "ownership/", "ownership")
	write_json(root + "ownership_child/cards.json", [{"id": "unique", "base_health": 8}])
	image.save_png(root + "ownership_child/art/unique.png")
	ModLoader._load_mod(root + "ownership_child/", "ownership_child")
	check(CardDatabase.get_card(&"mod_ownership_child_unique") != null, "overlapping pack names can coexist without renaming public IDs")
	ModLoader.unregister_mod("ownership")
	check(CardDatabase.get_card(&"mod_ownership_child_unique") != null and not ModLoader.get_mod_art_path(&"mod_ownership_child_unique").is_empty(), "unloading shorter pack retains longer pack cards and artwork")
	ModLoader._load_mod(root + "ownership/", "ownership")
	write_json(root + "ownership_child/cards.json", [{"id": "shared", "base_health": 99}, {"id": "sibling"}])
	image.save_png(root + "ownership_child/art/shared.png")
	ModLoader.reload_mod("ownership_child")
	check(CardDatabase.get_card(&"mod_ownership_child_shared").hp == 7 and CardDatabase.get_card(&"mod_ownership_child_sibling") == null, "colliding public ID rejects whole incoming card file and preserves existing source")
	check(ModLoader.get_mod_art_path(&"mod_ownership_child_shared") == root + "ownership/art/child_shared.png", "conflicting artwork cannot replace another pack's art")
	ModLoader.unregister_mod("ownership_child")
	check(CardDatabase.get_card(&"mod_ownership_child_shared").hp == 7, "unloading rejected pack cannot remove original owner")
	# Art-only content also owns its identity before any matching card is installed.
	image.save_png(root + "ownership/art/child_art_only.png")
	ModLoader._load_mod_art(root + "ownership/art/", "ownership")
	write_json(root + "ownership_child/cards.json", [{"id": "art_only"}])
	ModLoader._load_mod(root + "ownership_child/", "ownership_child")
	check(CardDatabase.get_card(&"mod_ownership_child_art_only") == null and ModLoader.get_mod_art_path(&"mod_ownership_child_art_only") == root + "ownership/art/child_art_only.png", "art-only owner prevents a later pack's colliding card import")
	write_json(root + "ownership_duplicate/cards.json", [{"id": "twice"}, {"id": "twice"}])
	ModLoader._load_mod(root + "ownership_duplicate/", "ownership_duplicate")
	check(CardDatabase.get_card(&"mod_ownership_duplicate_twice") == null, "duplicate row IDs reject the entire authored file")
	write_json(root + "ownership_duplicate/mod.json", {"mod_id": "ownership", "name": "Collision", "version": "1"})
	ModLoader._load_mod(root + "ownership_duplicate/", "ownership_duplicate")
	check(CardDatabase.get_card(&"mod_ownership_child_shared").hp == 7 and ModLoader._get_mod_by_id("ownership").path == root + "ownership/", "duplicate manifest identity retains first pack and its source path")
	for pack: String in packs:
		ModLoader.unregister_mod(pack)
		var folder := root.path_join(pack) + "/"
		for name: String in DirAccess.get_files_at(folder + "art"): DirAccess.remove_absolute(folder + "art/" + name)
		DirAccess.remove_absolute(folder + "art")
		for name: String in DirAccess.get_files_at(folder): DirAccess.remove_absolute(folder + name)
		DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(root)
