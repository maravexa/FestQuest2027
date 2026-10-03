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
	check("S25 TCG excludes later card and concept-art paths even without redundant globs", not Filter.includes_path("res://assets/card_art/s26/new.png", s25, "") and not Filter.includes_path("res://assets/card_art/s27/new.png", s25, "") and not Filter.includes_path("res://assets/concept_art/s26/new.png", s25, ""))
	check("S25 TCG preserves its art and unpartitioned shared images", Filter.includes_path("res://assets/card_art/s25/current.png", s25, "") and Filter.includes_path("res://shared/ui/icon.png", s25, ""))
	check("Explicit multiple seasons retain only tagged seasons", Filter.includes_path("res://assets/card_art/s26/new.png", both, "") and not Filter.includes_path("res://assets/card_art/s27/new.png", both, ""))
	check("No season tags keep the full catalogue", BuildProfile.seasons_for_export_features(PackedStringArray()) == BuildProfile.SEASON_SLUGS and Filter.includes_path("res://assets/card_art/s27/new.png", PackedStringArray(["tcg_only"]), ""))
	check("Preset exclusion globs handle stripped roots and whitespace", not Filter.includes_path("res://ff27/assets/characters/model.glb", s25, " ff27/assets/*, shared/3d/bodies/* ") and not Filter.includes_path("res://shared/3d/bodies/body.glb", s25, " ff27/assets/*, shared/3d/bodies/* "))
	check("Preset exclusion globs retain unrelated similarly named roots", Filter.includes_path("res://ff27/assets_extra/icon.png", s25, "ff27/assets/*"))
	check("Other products retain previous generic-catalogue behavior", Filter.includes_path("res://assets/card_art/s27/new.png", PackedStringArray(["season_s25"]), "assets/card_art/s27/*"))
	check("Existing Mini3D pruning remains active", not Filter.includes_path("res://ff27/assets/props/chair.glb", PackedStringArray(["icons_mini", "season_s25"]), "") and Filter.includes_path("res://ff27/assets/characters/hero.glb", PackedStringArray(["icons_mini", "season_s25"]), ""))
	check("Mini2D behavior is unchanged by the bounded TCG fix", Filter.includes_path("res://ff27/assets/props/chair.glb", PackedStringArray(["icons_mini", "mini_2d"]), ""))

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
	print("TCG ASSET MANIFEST: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
