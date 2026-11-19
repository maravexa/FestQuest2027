## Export-time catalogue eligibility, checked without editor-only export API instantiation.
extends Node

const Filter = preload("res://addons/asset_manifest/export_asset_filter.gd")
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var s25 := PackedStringArray(["tcg_only", "season_s25"])
	var both := PackedStringArray(["tcg_only", "season_s25", "season_s26"])
	var mini_3d := PackedStringArray(["icons_mini", "season_s25"])
	check("S25 TCG excludes later card and concept-art paths even without redundant globs", not Filter.includes_path("res://assets/card_art/s26/new.png", s25, "") and not Filter.includes_path("res://assets/card_art/s27/new.png", s25, "") and not Filter.includes_path("res://assets/concept_art/s26/new.png", s25, ""))
	check("S25 TCG preserves its art and unpartitioned shared images", Filter.includes_path("res://assets/card_art/s25/current.png", s25, "") and Filter.includes_path("res://shared/ui/icon.png", s25, ""))
	check("Explicit multiple seasons retain only tagged seasons", Filter.includes_path("res://assets/card_art/s26/new.png", both, "") and not Filter.includes_path("res://assets/card_art/s27/new.png", both, ""))
	check("No season tags keep the full catalogue", BuildProfile.seasons_for_export_features(PackedStringArray()) == BuildProfile.SEASON_SLUGS and Filter.includes_path("res://assets/card_art/s27/new.png", PackedStringArray(["tcg_only"]), ""))
	check("Preset exclusion globs handle stripped roots and whitespace", not Filter.includes_path("res://ff27/assets/characters/model.glb", s25, " ff27/assets/*, shared/3d/bodies/* ") and not Filter.includes_path("res://shared/3d/bodies/body.glb", s25, " ff27/assets/*, shared/3d/bodies/* "))
	check("Preset exclusion globs retain unrelated similarly named roots", Filter.includes_path("res://ff27/assets_extra/icon.png", s25, "ff27/assets/*"))
	check("Other products retain previous generic-catalogue behavior", Filter.includes_path("res://assets/card_art/s27/new.png", PackedStringArray(["season_s25"]), "assets/card_art/s27/*"))
	check("Existing Mini3D pruning remains active without preset globs", not Filter.includes_path("res://ff27/assets/props/chair.glb", mini_3d, "") and Filter.includes_path("res://ff27/assets/characters/hero.glb", mini_3d, ""))
	check("Mini3D season features exclude unavailable art and card paths independently of globs", not Filter.includes_path("res://assets/card_art/s26/new.png", mini_3d, "") and not Filter.includes_path("res://assets/concept_art/s27/new.png", mini_3d, "") and not Filter.includes_path("res://shared/data/cards/s26/new.tres", mini_3d, ""))
	check("Mini3D explicit multiple seasons and untagged exports retain available art", Filter.includes_path("res://assets/card_art/s26/new.png", PackedStringArray(["icons_mini", "season_s25", "season_s26"]), "") and Filter.includes_path("res://assets/card_art/s27/new.png", PackedStringArray(["icons_mini"]), ""))
	check("Mini3D actual exclusion globs can narrow retained product roots", not Filter.includes_path("res://empire_icon/assets/unit.glb", mini_3d, " res://empire_icon/assets/* ") and not Filter.includes_path("res://ff27/assets/characters/hero.glb", mini_3d, "ff27/assets/characters/*") and Filter.includes_path("res://empire_icon/assets_extra/unit.glb", mini_3d, "empire_icon/assets/*"))
	check("Mini2D behavior remains unchanged even with seasons and exclusion globs", Filter.includes_path("res://ff27/assets/props/chair.glb", PackedStringArray(["icons_mini", "mini_2d", "season_s25"]), "ff27/assets/*") and Filter.includes_path("res://assets/card_art/s27/new.png", PackedStringArray(["icons_mini", "mini_2d", "season_s25"]), "assets/card_art/s27/*"))

	var config := ConfigFile.new()
	check("Actual export presets load", config.load("res://export_presets.cfg") == OK)
	var source_paths := PackedStringArray()
	for row: Dictionary in ImageLibrary.scan_images(AssetCatalog.IMAGE_ROOTS):
		source_paths.append(str(row.path))
	for row: Dictionary in GlbLibrary.scan_models():
		source_paths.append(str(row.path))
	var presets: int = 0
	for section: String in config.get_sections():
		var features := str(config.get_value(section, "custom_features", "")).split(",", false)
		if not features.has("tcg_only"): continue
		presets += 1
		var name: String = str(config.get_value(section, "name", section))
		var exclude: String = str(config.get_value(section, "exclude_filter", ""))
		var kept: int = 0
		var removed: int = 0
		var s25_art: int = 0
		var unavailable: Array[String] = []
		for path: String in source_paths:
			if not Filter.includes_path(path, features, exclude):
				removed += 1
				continue
			kept += 1
			if path.begins_with("res://assets/card_art/s25/"): s25_art += 1
			# These actual TCG presets deliberately remove the other season art and 3D roots.
			for absent_root: String in ["res://assets/card_art/s26/", "res://assets/card_art/s27/", "res://assets/concept_art/s26/", "res://ff27/assets/", "res://shared/3d/bodies/", "res://empire_icon/assets/"]:
				if path.begins_with(absent_root): unavailable.append(path)
		check("%s source scan emits available S25 art with no excluded-root entries" % name, kept > 0 and s25_art > 0 and unavailable.is_empty())
		print("  %s: retained=%d removed=%d S25-art=%d" % [name, kept, removed, s25_art])
	check("At least one actual TCG preset was exercised", presets > 0)
	_verify_mini_3d_presets(config, source_paths)
	print("TCG ASSET MANIFEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _verify_mini_3d_presets(config: ConfigFile, source_paths: PackedStringArray) -> void:
	var presets := PackedStringArray()
	for section: String in config.get_sections():
		var features := str(config.get_value(section, "custom_features", "")).split(",", false)
		if not features.has("icons_mini") or features.has("mini_2d"): continue
		var name := str(config.get_value(section, "name", section))
		presets.append(name)
		var exclude := str(config.get_value(section, "exclude_filter", ""))
		var retained := {"art": 0, "empire": 0, "terrain": 0, "card_models": 0}
		var unavailable := PackedStringArray()
		var removed := 0
		for path: String in source_paths:
			if not Filter.includes_path(path, features, exclude):
				removed += 1
				continue
			if path.begins_with("res://assets/card_art/s25/"): retained.art += 1
			if path.begins_with("res://empire_icon/assets/"): retained.empire += 1
			if path.begins_with("res://ff27/assets/terrain/"): retained.terrain += 1
			if path.begins_with("res://ff27/assets/characters/") and path.ends_with(".glb"): retained.card_models += 1
			for absent_root: String in ["res://assets/card_art/s26/", "res://assets/card_art/s27/", "res://assets/concept_art/s26/", "res://assets/concept_art/s27/", "res://ff27/assets/gear/ModularOutfitsFantasy/", "res://ff27/assets/dungeon/", "res://ff27/assets/props/", "res://ff27/assets/building/"]:
				if path.begins_with(absent_root): unavailable.append(path)
		check("%s retains S25 art, Empire, terrain and card models without excluded entries" % name, retained.values().all(func(count: int) -> bool: return count > 0) and unavailable.is_empty())
		var unified := features.has(BuildProfile.MINI_UNIFIED_FEATURE)
		check("%s Elements content follows the selected product" % name, Filter.includes_path(
			"res://mods/iconic_elements/assets/example.png", features, exclude) == unified)
		check("%s excludes examples, private audio and tools" % name,
			not Filter.includes_path("res://mods/iconic_elements/private_source_audio/example.ogg", features, exclude)
			and not Filter.includes_path("res://mods/example_td/art/example.png", features, exclude)
			and not Filter.includes_path("res://tools/example.png", features, exclude))
		print("  %s: retained=%s removed=%d" % [name, str(retained), removed])
	for platform: String in ["Linux", "Windows", "Android"]:
		check("The unified and legacy 3D %s presets were exercised" % platform,
			presets.has("Icons Mini — " + platform) and presets.has("Icons Mini 3D — " + platform))
