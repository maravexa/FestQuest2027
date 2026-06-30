@tool
extends EditorExportPlugin

## Injects res://shared/data/weapons/weapon_manifest.json into the PCK at export, listing every
## WeaponComponent / WeaponBlueprint / AmmoDefinition .tres path. The registries read it in exported builds
## (where DirAccess only sees *.tres.remap). Mirrors addons/card_manifest. Keep the DIR/MANIFEST_PATH
## constants in sync with WeaponComponentRegistry / WeaponBlueprintRegistry / AmmoRegistry.

const COMPONENTS_DIR := "res://shared/data/weapons/components/"
const BLUEPRINTS_DIR := "res://shared/data/weapons/blueprints/"
const AMMO_DIR := "res://shared/data/weapons/ammo/"
const MANIFEST_PATH := "res://shared/data/weapons/weapon_manifest.json"

func _get_name() -> String:
	return "WeaponManifestExporter"

func _export_begin(features: PackedStringArray, is_debug: bool, _path: String, _flags: int) -> void:
	print("[WeaponManifest] _export_begin fired — features=%s debug=%s" % [str(features), is_debug])
	var components := PackedStringArray()
	var blueprints := PackedStringArray()
	var ammo := PackedStringArray()
	_scan(COMPONENTS_DIR, components)
	_scan(BLUEPRINTS_DIR, blueprints)
	_scan(AMMO_DIR, ammo)
	components.sort()   # deterministic order → stable, greppable manifest
	blueprints.sort()
	ammo.sort()
	var payload := {
		"schema": 1,
		"components": components,
		"blueprints": blueprints,
		"ammo": ammo,
	}
	add_file(MANIFEST_PATH, JSON.stringify(payload, "  ").to_utf8_buffer(), false)
	print("[WeaponManifest] Injected components=%d blueprints=%d ammo=%d into %s" \
		% [components.size(), blueprints.size(), ammo.size(), MANIFEST_PATH])

## Flat scan of one weapon data dir for .tres (at export time these are real files; .tres.remap doesn't
## exist yet). A missing dir (e.g. ammo/ before content) is fine — it contributes an empty section.
func _scan(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".tres"):
			out.append(dir_path.path_join(entry))
		entry = dir.get_next()
	dir.list_dir_end()
