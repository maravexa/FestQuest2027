## ProfileArchive — portable export/import of a player profile, for moving a save between devices.
##
## Behind Player Profile → Settings → Profile Manager → EXPORT / IMPORT. Writes a single
## self-contained `.iconsprofile` file (a ZIP, so it carries the custom-card art as-is rather than
## base64-bloating it — rename it to .zip to inspect one by hand).
##
## Archive layout:
##
##   manifest.json          schema + app id + username + build version + export timestamp
##   marker.json            the profile's identity + cosmetics (username, picture, banner, board
##                          colours). Since multi-profile these also live inside the directory as
##                          profile.json, so this entry is redundant for archives written by this
##                          build — but it is what SCHEMA 1 archives from the single-profile era
##                          carry (their marker lived in the SHARED _active.json, outside the
##                          directory), and it stays authoritative on import so those still restore.
##   profile/…              every file under user://profiles/<id>/, paths kept relative
##                          (collection.json, decks.json, profile.json, …, _custom_cards/art/*.png)
##
## What is deliberately NOT included: keybinds, video settings, themes, and installed mods. Those
## are per-DEVICE, not per-profile — carrying them across would stomp the target machine's setup.
##
## Split of responsibility with ProfileMgr: this class owns the file format (zip, manifest,
## validation) and never touches live game state; ProfileMgr owns the profile state and performs the
## actual swap-into-place (adopt_restored_profile). Import therefore extracts to a STAGING directory
## first and hands that to ProfileMgr, so a corrupt or half-read archive can never leave the
## player's existing profile destroyed — see ProfileMgr.adopt_restored_profile for the swap.
class_name ProfileArchive

## File extension of an exported profile (a ZIP underneath).
const EXTENSION: String = "iconsprofile"

## FileDialog filter line shared by the export and import pickers.
const FILE_FILTER: String = "*.iconsprofile ; Icons & Minions Profile"

## Marks an archive as ours. Import refuses anything without it, so an unrelated .zip renamed to
## .iconsprofile is rejected with a message rather than half-restored.
const APP_ID: String = "icons_and_minions_profile"

## Archive format version. Bump when the layout below changes; import accepts anything <= this.
const SCHEMA_VERSION: int = 1

const MANIFEST_ENTRY: String = "manifest.json"
const MARKER_ENTRY: String = "marker.json"
const PROFILE_PREFIX: String = "profile/"

## Where import unpacks before the swap. Sits beside the profiles root rather than inside it so a
## leftover staging directory from a crashed import is never mistaken for a profile.
const STAGING_DIR: String = "user://_profile_import_staging/"

# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

## Suggested filename for the save dialog: the username plus the date, both sanitised to something
## every filesystem accepts.
static func default_filename(username: String) -> String:
	var stamp: String = Time.get_date_string_from_system()
	var safe: String = ""
	for c: String in username:
		safe += c if (c.to_lower() >= "a" and c.to_lower() <= "z") or (c >= "0" and c <= "9") else "_"
	if safe.strip_edges() == "":
		safe = "profile"
	return "%s_%s.%s" % [safe, stamp, EXTENSION]


## Writes a profile to `dest_path`. Returns {ok: bool, message: String} — the message is
## shown to the player either way, so it says what happened rather than naming an error code.
##
## `profile_id` selects WHICH profile: pass an id from ProfileMgr.list_profiles() to archive a
## profile the player is not currently playing, or "" for the active one. Export never activates or
## otherwise disturbs the profile it reads.
static func export_archive(dest_path: String, profile_id: String = "") -> Dictionary:
	var profile: Node = _profile_mgr()
	if profile == null:
		return _fail("Profile manager unavailable.")
	var target_id: String = profile_id if profile_id != "" else str(profile.get_profile_id())
	if target_id == "" or not DirAccess.dir_exists_absolute(profile.dir_for_id(target_id)):
		return _fail("No profile to export.")
	var info: Dictionary = profile.describe_profile(target_id)
	if info.is_empty():
		return _fail("That profile could not be read.")

	var profile_dir: String = profile.dir_for_id(target_id)
	var files: Array[String] = []
	_collect_files(profile_dir, "", files)
	# Match history stays home: the replay blobs are bulky viewing data, and the history index
	# would advertise replays the target machine does not have. The same spirit as leaving
	# keybinds/video/themes out of the archive (those live outside the profile dir; this is the
	# one per-profile store that opts out) — see MatchHistoryMgr. (A loop, not Array.filter():
	# filter() returns an UNTYPED Array, which cannot be assigned back to files.)
	var kept: Array[String] = []
	for rel: String in files:
		if rel != "match_history.json" and not rel.begins_with("match_history/"):
			kept.append(rel)
	files = kept

	var packer: ZIPPacker = ZIPPacker.new()
	var err: Error = packer.open(dest_path)
	if err != OK:
		return _fail("Could not write to that location (error %d)." % err)

	var manifest: Dictionary = {
		"schema": SCHEMA_VERSION,
		"app": APP_ID,
		"username": str(info["username"]),
		"build_version": Constants.BUILD_VERSION,
		"exported_at": Time.get_datetime_string_from_system(true),
		"file_count": files.size(),
	}
	var wrote_all: bool = _write_entry(packer, MANIFEST_ENTRY, JSON.stringify(manifest, "\t").to_utf8_buffer())
	wrote_all = _write_entry(packer, MARKER_ENTRY,
		JSON.stringify(profile.get_marker_snapshot_for(target_id), "\t").to_utf8_buffer()) and wrote_all

	for rel: String in files:
		var data: PackedByteArray = FileAccess.get_file_as_bytes(profile_dir + rel)
		# An unreadable file would silently export as empty, which is worse than failing loudly:
		# the player would carry a truncated backup and only find out when restoring it.
		if data.is_empty() and FileAccess.get_open_error() != OK:
			packer.close()
			return _fail("Could not read '%s' from the profile." % rel)
		wrote_all = _write_entry(packer, PROFILE_PREFIX + rel, data) and wrote_all

	packer.close()
	if not wrote_all:
		return _fail("The archive could not be written completely.")
	return {
		"ok": true,
		"message": "Exported %d file%s to %s" % [files.size(), "" if files.size() == 1 else "s", dest_path.get_file()],
	}

# ---------------------------------------------------------------------------
# Import
# ---------------------------------------------------------------------------

## Reads and validates an archive's manifest WITHOUT changing anything, so the caller can describe
## the pending import in a confirmation prompt. Returns {ok, message, username, build_version,
## exported_at, file_count}.
static func read_manifest(src_path: String) -> Dictionary:
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(src_path) != OK:
		return _fail("That file could not be opened as a profile archive.")
	if not reader.file_exists(MANIFEST_ENTRY):
		reader.close()
		return _fail("That file is not an Icons & Minions profile (no manifest).")
	var parsed: Variant = JSON.parse_string(reader.read_file(MANIFEST_ENTRY).get_string_from_utf8())
	reader.close()
	if not (parsed is Dictionary):
		return _fail("The profile's manifest is corrupt.")

	var manifest: Dictionary = parsed as Dictionary
	if str(manifest.get("app", "")) != APP_ID:
		return _fail("That archive belongs to a different application.")
	var schema: int = int(manifest.get("schema", 0))
	if schema <= 0 or schema > SCHEMA_VERSION:
		return _fail("That profile was saved by a newer version of the game (format %d)." % schema)
	var username: String = str(manifest.get("username", "")).strip_edges()
	if username == "":
		return _fail("That profile has no username recorded.")

	return {
		"ok": true,
		"message": "",
		"username": username,
		"build_version": str(manifest.get("build_version", "unknown")),
		"exported_at": str(manifest.get("exported_at", "")),
		"file_count": int(manifest.get("file_count", 0)),
	}


## Restores `src_path` onto this device and makes it active.
##
## `replace_profile_id` decides where it lands: "" (the default) ADDS it as a new profile beside the
## ones already here, overwriting nothing; an id from ProfileMgr.list_profiles() restores OVER that
## profile, replacing its files. The caller asks the player which one they meant whenever the
## archive's username is already in use — see ProfileManagerScreen._on_import_path_chosen.
##
## Validates and unpacks to STAGING_DIR in full before anything live is touched; the swap itself
## (and its own rollback) belongs to ProfileMgr.adopt_restored_profile.
static func import_archive(src_path: String, replace_profile_id: String = "") -> Dictionary:
	var manifest: Dictionary = read_manifest(src_path)
	if not bool(manifest.get("ok", false)):
		return manifest

	var profile: Node = _profile_mgr()
	if profile == null:
		return _fail("Profile manager unavailable.")

	var reader: ZIPReader = ZIPReader.new()
	if reader.open(src_path) != OK:
		return _fail("That file could not be opened as a profile archive.")

	var marker: Dictionary = {}
	if reader.file_exists(MARKER_ENTRY):
		var parsed: Variant = JSON.parse_string(reader.read_file(MARKER_ENTRY).get_string_from_utf8())
		if parsed is Dictionary:
			marker = parsed as Dictionary

	# Clear any staging left by a previous crashed import before unpacking into it.
	_remove_dir_recursive(STAGING_DIR)
	DirAccess.make_dir_recursive_absolute(STAGING_DIR)

	var extracted: int = 0
	for entry: String in reader.get_files():
		if not entry.begins_with(PROFILE_PREFIX):
			continue
		var rel: String = entry.substr(PROFILE_PREFIX.length())
		# ZIPPacker emits a DIRECTORY entry for every parent path it had to create (so an archive
		# containing profile/_custom_cards/art/x.png also lists profile/_custom_cards/art/). Those
		# carry nothing and must be skipped — opening one as a file fails and would abort the whole
		# import. The staging tree's directories are created per-file just below instead.
		if rel == "" or rel.ends_with("/"):
			continue
		# Reject path traversal outright. A crafted archive could otherwise write outside the
		# staging directory — and the player is importing a file handed to them by someone else.
		if rel.begins_with("/") or rel.contains("..") or rel.is_absolute_path():
			continue
		var dest: String = STAGING_DIR + rel
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var out: FileAccess = FileAccess.open(dest, FileAccess.WRITE)
		if out == null:
			reader.close()
			_remove_dir_recursive(STAGING_DIR)
			return _fail("Could not unpack '%s'." % rel)
		out.store_buffer(reader.read_file(entry))
		out.close()
		extracted += 1
	reader.close()

	if extracted == 0:
		_remove_dir_recursive(STAGING_DIR)
		return _fail("That profile archive is empty.")
	# The manifest records how many files the export wrote. Fewer here means the archive was
	# truncated or tampered with, and restoring a partial profile would look like data loss with no
	# explanation — refuse instead, while the player's existing profile is still untouched.
	var expected: int = int(manifest.get("file_count", 0))
	if expected > 0 and extracted < expected:
		_remove_dir_recursive(STAGING_DIR)
		return _fail("That profile archive is incomplete (%d of %d files)." % [extracted, expected])

	var username: String = str(manifest["username"])
	if not profile.adopt_restored_profile(username, marker, STAGING_DIR, replace_profile_id):
		_remove_dir_recursive(STAGING_DIR)
		return _fail("The profile could not be restored; your existing profiles are unchanged.")

	_remove_dir_recursive(STAGING_DIR)
	return {
		"ok": true,
		"message": "Restored '%s' (%d files)." % [username, extracted],
		"username": username,
	}

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

static func _profile_mgr() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null:
		return null
	return (loop as SceneTree).root.get_node_or_null("ProfileMgr")


## Appends one entry to the archive. Returns false if any step failed, so the caller can report a
## partial write rather than handing back a silently truncated backup.
static func _write_entry(packer: ZIPPacker, path: String, data: PackedByteArray) -> bool:
	if packer.start_file(path) != OK:
		return false
	var ok: bool = packer.write_file(data) == OK
	return packer.close_file() == OK and ok


## Recursively lists every file under `base + sub`, appending paths RELATIVE to `base`.
static func _collect_files(base: String, sub: String, out: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(base + sub)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var rel: String = sub + entry
			if dir.current_is_dir():
				_collect_files(base, rel + "/", out)
			else:
				out.append(rel)
		entry = dir.get_next()
	dir.list_dir_end()


## Recursively deletes a directory and everything inside it. A missing directory is a no-op.
static func _remove_dir_recursive(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			if dir.current_is_dir():
				_remove_dir_recursive(path.path_join(entry) + "/")
			else:
				DirAccess.remove_absolute(path.path_join(entry))
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "message": message}
