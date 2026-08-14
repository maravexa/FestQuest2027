@tool
extends EditorExportPlugin

# Keep these in sync with CardDatabase (autoloads/02_card_database.gd). The source
# of truth is the autoload; duplicated here only because the export plugin has no
# autoload access. CARD_DIR is the recursive scan ROOT — cards live in season
# subfolders (s25/<guild>/, s26/<guild>/, s27/<corp>/), so the scan must recurse.
const CARD_DIR := "res://shared/data/cards/"
const MANIFEST_PATH := "res://shared/data/cards/card_manifest.json"

# The concept-art gallery (Icons TCG → Player Profile → Gallery) has the same packed-directory
# problem as the cards: a PCK lists *.png.import remaps rather than the source .png, so
# ConceptArtLibrary's live folder scan finds nothing in an exported build and reads this
# manifest instead. Keep in sync with
# ConceptArtLibrary (icons_tcg/scripts/concept_art_library.gd), which is the source of truth.
const CONCEPT_ART_DIR := "res://assets/concept_art/"
const CONCEPT_MANIFEST_PATH := "res://assets/concept_art/concept_art_manifest.json"

# The season folder slugs this export ships, resolved from its custom feature tags in
# _export_begin. Both scans skip any season folder absent from this list.
var _seasons := PackedStringArray()

func _get_name() -> String:
	return "CardManifestExporter"

# The seasons a set of export features declares, mirroring BuildProfile.shipped_seasons() — INCLUDING
# its "no season tag at all means every season" default, which is what keeps the full FestQuest
# presets shipping the whole catalogue without declaring anything.
#
# The rule is re-derived from `features` rather than read from BuildProfile because an export plugin
# runs inside the EDITOR: BuildProfile's own predicates would answer for the editor process, not for
# the preset being exported. The constants are still shared, so the slugs and the tag spelling cannot
# drift between the two.
func _shipped_seasons(features: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for slug: String in BuildProfile.SEASON_SLUGS:
		if features.has(BuildProfile.SEASON_FEATURE_PREFIX + slug):
			out.append(slug)
	return out if not out.is_empty() else BuildProfile.SEASON_SLUGS.duplicate()

# True when `dir_name`, sitting directly under a season-partitioned root, is a season this export
# does not ship. Folders that are not season slugs at all (a guild folder, a theme folder) always
# pass — only the season level is filtered.
func _is_excluded_season(dir_name: String) -> bool:
	return BuildProfile.SEASON_SLUGS.has(dir_name) and not _seasons.has(dir_name)

func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	# Fire heartbeat: printed BEFORE add_file() so we can tell "_export_begin ran"
	# apart from "add_file landed". Absence here (with the load heartbeat present)
	# means the export virtual itself isn't being called.
	print("[CardManifest] _export_begin fired — features=%s debug=%s" % [str(features), is_debug])
	_seasons = _shipped_seasons(features)
	print("[CardManifest] Shipping seasons: %s" % ", ".join(_seasons))
	var paths := PackedStringArray()
	_scan_card_paths(CARD_DIR, paths)
	paths.sort()  # deterministic order → stable, greppable manifest
	var payload := {
		"schema": 1,
		"card_dir": CARD_DIR,
		"count": paths.size(),
		"paths": paths,
	}
	var json := JSON.stringify(payload, "  ")
	add_file(MANIFEST_PATH, json.to_utf8_buffer(), false)
	print("[CardManifest] Injected %d card paths into %s" % [paths.size(), MANIFEST_PATH])

	_export_concept_art_manifest()

# Injects the concept-art path manifest. Unlike the card manifest this is NOT fatal when empty —
# the gallery simply shows its "no concept art yet" state — so a missing folder only warns.
func _export_concept_art_manifest() -> void:
	var art_paths := PackedStringArray()
	_scan_concept_art_paths(CONCEPT_ART_DIR, art_paths)
	art_paths.sort()
	var payload := {
		"schema": 1,
		"concept_art_dir": CONCEPT_ART_DIR,
		"count": art_paths.size(),
		"paths": art_paths,
	}
	add_file(CONCEPT_MANIFEST_PATH, JSON.stringify(payload, "  ").to_utf8_buffer(), false)
	print("[CardManifest] Injected %d concept-art paths into %s" % [art_paths.size(), CONCEPT_MANIFEST_PATH])

# Recursive scan mirroring ConceptArtLibrary._scan_into(). On disk at export time these are real
# .png files, so the .png filter is correct here. Sub-folders are allowed for grouping.
func _scan_concept_art_paths(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_warning("[CardManifest] Cannot open concept-art dir: %s" % dir_path)
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var full_path := dir_path.path_join(entry)
		if dir.current_is_dir():
			# assets/concept_art/<season>/… — skip a season this export does not ship.
			if dir_path == CONCEPT_ART_DIR and _is_excluded_season(entry):
				entry = dir.get_next()
				continue
			_scan_concept_art_paths(full_path, out)
		elif entry.get_extension().to_lower() == "png":
			out.append(full_path)
		entry = dir.get_next()
	dir.list_dir_end()

# Recursive scan mirroring CardDatabase._scan_directory(). On disk at export time
# these are real .tres files (the .tres.remap entries don't exist yet), so the
# .tres filter is correct here.
func _scan_card_paths(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("[CardManifest] Cannot open card dir: %s" % dir_path)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name == "." or name == "..":
			name = dir.get_next()
			continue
		var full_path := dir_path.path_join(name)
		if dir.current_is_dir():
			# shared/data/cards/<season>/<guild>/ — skip a season this export does not ship. Without
			# this the manifest would name cards the exclude_filter had already dropped, and
			# CardDatabase would emit one "manifest path failed to load" warning per missing card.
			if dir_path == CARD_DIR and _is_excluded_season(name):
				name = dir.get_next()
				continue
			_scan_card_paths(full_path, out)
		elif name.ends_with(".tres"):
			out.append(full_path)
		name = dir.get_next()
	dir.list_dir_end()
