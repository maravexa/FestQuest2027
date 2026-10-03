## ConceptArtLibrary — enumerates the images shown by the Icons TCG Player Profile's Gallery tab.
##
## Concept art is reference/idea art that never becomes a card: no CardDefinition, no stats, no
## economy. It therefore lives OUTSIDE the season card-art tree, in its own folder
## (`assets/concept_art/`), but it IS split by season — one subfolder per season, mirroring the
## card-art naming (`assets/card_art/s26/…` → `assets/concept_art/s26/…`). Sub-folders BELOW the
## season folder are allowed purely for grouping; the scan recurses through them and the gallery
## renders one titled section per sub-folder (Season 25's art is filed by guild).
##
## Convention: every image is a PNG, 768×512 like card art where it
## started life as a card sketch. Drop a .png into a season folder and it appears on that season's
## tab — there is nothing to register. Two mistakes are reported rather than silently swallowed: a
## non-PNG image (convert it) and a PNG sitting loose at the root instead of in a season folder
## (file it). Neither shows in the gallery.
##
## Enumeration mirrors CardDatabase's editor/export split for the same reason: in the editor the
## folder is scanned live (so a freshly-dropped image shows up immediately), while an exported build
## reads the manifest injected by addons/card_manifest at export time — a packed directory lists
## *.png.import remaps rather than the source .png, so the live scan finds nothing there.
class_name ConceptArtLibrary
extends RefCounted

const CONCEPT_ART_DIR: String = "res://assets/concept_art/"
## Injected into the PCK at export time by addons/card_manifest. Keep in sync with
## manifest_export_plugin.gd (CONCEPT_ART_DIR + CONCEPT_MANIFEST_PATH).
const MANIFEST_PATH: String = "res://assets/concept_art/concept_art_manifest.json"

## The season folders the gallery lists, in tab order. Adding a season is additive: append its
## folder here with a display name below and create `assets/concept_art/<folder>/`. S27 is
## deliberately absent for now — there is no S27 concept art yet, and an empty tab is noise.
const SEASON_FOLDERS: PackedStringArray = ["s25", "s26"]
const SEASON_DISPLAY_NAMES: Dictionary = {
	"s25": "Season 25",
	"s26": "Season 26",
}

## Image formats that are NOT the PNG convention. Found in a season folder, they are reported once
## each so a stray .jpeg is noticed and converted rather than silently missing from the gallery.
const NON_PNG_IMAGE_EXTENSIONS: PackedStringArray = ["jpg", "jpeg", "webp", "bmp", "tga", "svg"]


## SEASON_FOLDERS narrowed to the seasons this BINARY ships (BuildProfile.shipped_seasons).
##
## SEASON_FOLDERS is the registry — every season that has a gallery tab in principle. This is the
## list to actually iterate: the Icons TCG micro build exports Season 25 alone, so its
## assets/concept_art/s26/ is not in the pack and its tab would be permanently empty. Unlike the
## card seasons this is purely cosmetic — concept art has no CardDefinition and no unlock — so the
## filter is the build axis only, with no profile or release-flag component.
static func shipped_season_folders() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for folder: String in SEASON_FOLDERS:
		if BuildProfile.ships_season_slug(folder):
			out.append(folder)
	return out


## Every concept-art image grouped by season folder:
##   { "s25": [ {path, title, group}, … ], "s26": [ … ] }
## Every registered season gets a key, empty array included — the gallery shows a season's tab
## whether or not it has art yet, so a missing or empty folder is a normal state, not an error.
## Entries within a season are sorted by path.
static func list_entries_by_season() -> Dictionary:
	var by_season: Dictionary = {}
	var editor: bool = OS.has_feature("editor")
	for folder: String in shipped_season_folders():
		var paths: PackedStringArray = _scan_season(folder) if editor else _manifest_paths_for(folder)
		var entries: Array[Dictionary] = []
		for path: String in paths:
			entries.append({
				"path": path,
				"title": title_for(path),
				"group": group_for(path, folder),
			})
		by_season[folder] = entries
	if editor:
		_warn_unfiled_images()
	return by_season


## Human-readable tab label for a season folder ("s26" → "Season 26"), falling back to the raw
## folder name for anything unregistered.
static func season_display_name(folder: String) -> String:
	return SEASON_DISPLAY_NAMES.get(folder, folder.to_upper())


## The gallery caption for an image path: the file stem, de-underscored and title-cased
## ("ca_prof_kat1.png" → "Ca Prof Kat 1").
static func title_for(path: String) -> String:
	var stem: String = path.get_file().get_basename()
	if stem.begins_with("ra_"):
		return "Redfang Armada — " + stem.trim_prefix("ra_").capitalize()
	return stem.capitalize()


## The GROUP a concept-art image belongs to: the name of the sub-folder directly under its season
## folder, or "" for an image sitting loose in the season folder itself.
##
## Season 25's art is filed by guild (`s25/imperial_legion/…`), mirroring the card data's own
## layout, and the gallery renders one titled section per group. Nothing registers a group — it is
## whatever folders exist, so filing art under a new sub-folder is all it takes to add a section.
static func group_for(path: String, season_folder: String) -> String:
	var prefix: String = CONCEPT_ART_DIR + season_folder + "/"
	if not path.begins_with(prefix):
		return ""
	var rest: String = path.substr(prefix.length())
	var slash: int = rest.find("/")
	return rest.substr(0, slash) if slash > 0 else ""


## Human-readable section heading for a group folder ("imperial_legion" → "Imperial Legion").
## Godot's capitalize() already turns snake_case into title case, so guild folders need no table.
static func group_display_name(group: String) -> String:
	return "Redfang Armada" if group == "ra" else group.capitalize()


# ---------------------------------------------------------------------------
# Editor path — live recursive directory scan
# ---------------------------------------------------------------------------

## Scans one season's folder. A missing folder is NOT a warning — a season with no concept art yet
## simply has no directory, and its tab renders the empty state.
static func _scan_season(folder: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var season_dir: String = CONCEPT_ART_DIR + folder + "/"
	if not DirAccess.dir_exists_absolute(season_dir):
		return out
	_scan_into(season_dir, out)
	out.sort()  # deterministic gallery order
	return out


static func _scan_into(dir_path: String, out: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		push_warning("ConceptArtLibrary: cannot open directory '%s'" % dir_path)
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var full_path: String = dir_path.path_join(entry)
		if dir.current_is_dir():
			_scan_into(full_path, out)
		else:
			var ext: String = entry.get_extension().to_lower()
			if ext == "png":
				out.append(full_path)
			elif ext in NON_PNG_IMAGE_EXTENSIONS:
				push_warning("ConceptArtLibrary: '%s' is not a PNG — convert it to PNG for it to appear in the gallery." % full_path)
		entry = dir.get_next()
	dir.list_dir_end()


## Reports PNGs dropped at the root of assets/concept_art/ rather than into a season folder. They
## belong to no season, so the gallery cannot show them — say so instead of losing them silently.
static func _warn_unfiled_images() -> void:
	var dir: DirAccess = DirAccess.open(CONCEPT_ART_DIR)
	if dir == null:
		push_warning("ConceptArtLibrary: concept-art folder missing at %s" % CONCEPT_ART_DIR)
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != ".." and not dir.current_is_dir() \
				and entry.get_extension().to_lower() == "png":
			push_warning(("ConceptArtLibrary: '%s' sits at the root of %s with no season — move it into "
				+ "a season folder (%s) for it to appear in the gallery.") % [
				entry, CONCEPT_ART_DIR, ", ".join(SEASON_FOLDERS)])
		entry = dir.get_next()
	dir.list_dir_end()


# ---------------------------------------------------------------------------
# Export path — the manifest injected into the PCK
# ---------------------------------------------------------------------------

## The manifest's paths that live under `folder`'s season directory, sorted. The manifest is a flat
## list of every concept-art PNG, so the season split is a prefix filter here.
static func _manifest_paths_for(folder: String) -> PackedStringArray:
	var prefix: String = CONCEPT_ART_DIR + folder + "/"
	var out: PackedStringArray = PackedStringArray()
	for path: String in _read_manifest():
		if path.begins_with(prefix):
			out.append(path)
	out.sort()
	return out


static func _read_manifest() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("ConceptArtLibrary: manifest missing at %s — the concept-art gallery will be empty in this build. Was the Card Manifest plugin enabled at export time?" % MANIFEST_PATH)
		return out
	var file: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		push_warning("ConceptArtLibrary: cannot read manifest at %s" % MANIFEST_PATH)
		return out
	var data: Variant = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY or not (data as Dictionary).has("paths"):
		push_warning("ConceptArtLibrary: manifest malformed at %s" % MANIFEST_PATH)
		return out
	for path: Variant in (data as Dictionary)["paths"]:
		out.append(str(path))
	return out
