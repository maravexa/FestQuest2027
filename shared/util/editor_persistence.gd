## EditorPersistence — the shared Save-to-Core / Save-to-Mod file plumbing for the dev editors.
##
## Every editor that authors a Resource (ShipBuilderEditor's ShipBlueprint, BlacksmithEditor's
## WeaponBlueprint, ClothingEditor's OutfitItem / OutfitDefinition, …) hand-rolled the same three lines:
## build a `res://shared/data/<subdir>/<id>.tres` path, `DirAccess.make_dir_recursive_absolute()` the dir,
## then `ResourceSaver.save()` and inspect the Error. This centralises that so the path convention lives in
## ONE place.
##
## Path convention (inferred from the editors' existing Save-to-Core dirs — ships/blueprints,
## weapons/blueprints, outfits/items, …):
##   • Core → `res://shared/data/<subdir>/<id>.tres`   (committable game content)
##   • Mod  → `user://mods/<subdir>/<id>.tres`         (per-install writable content)
##
## `subdir` is the same slash-joined path each editor used after `res://shared/data/` (e.g.
## `"ships/blueprints"`), and `id` is the sanitised resource id (no extension). Returns the Godot `Error`
## from ResourceSaver so callers keep their own status messaging; a failure also emits a push_warning here.
class_name EditorPersistence
extends RefCounted

## Root of committable core content (mirrors every editor's CORE_*_DIR constant prefix).
const CORE_ROOT: String = "res://shared/data"
## Root of per-install writable mod content (mirrors ModLoader.MODS_DIR).
const MOD_ROOT: String = "user://mods"


# ── Path builders ──────────────────────────────────────────────────────────────────────────────────────

## The `res://shared/data/<subdir>/<id>.tres` path a Save-to-Core would write (for status messages).
static func core_path(subdir: String, id: String) -> String:
	return CORE_ROOT.path_join(subdir).path_join(id + ".tres")


## The `user://mods/<subdir>/<id>.tres` path a Save-to-Mod would write (for status messages).
static func mod_path(subdir: String, id: String) -> String:
	return MOD_ROOT.path_join(subdir).path_join(id + ".tres")


# ── Save ───────────────────────────────────────────────────────────────────────────────────────────────

## Saves `res` as a core .tres under `res://shared/data/<subdir>/<id>.tres`, creating the directory as
## needed. Returns the ResourceSaver Error (OK on success).
static func save_core(res: Resource, subdir: String, id: String) -> Error:
	return _save(res, CORE_ROOT.path_join(subdir), id)


## Saves `res` as a mod .tres under `user://mods/<subdir>/<id>.tres`, creating the directory as needed.
## Returns the ResourceSaver Error (OK on success).
static func save_mod(res: Resource, subdir: String, id: String) -> Error:
	return _save(res, MOD_ROOT.path_join(subdir), id)


## Shared save: guard the resource, ensure `dir` exists, then ResourceSaver.save to `<dir>/<id>.tres`.
static func _save(res: Resource, dir: String, id: String) -> Error:
	if res == null:
		push_warning("EditorPersistence: refusing to save a null resource to %s." % dir)
		return ERR_INVALID_PARAMETER
	DirAccess.make_dir_recursive_absolute(dir)
	var path: String = dir.path_join(id + ".tres")
	var err: Error = ResourceSaver.save(res, path)
	if err != OK:
		push_warning("EditorPersistence: save failed (error %d) for %s. Files may be read-only." % [err, path])
	return err
