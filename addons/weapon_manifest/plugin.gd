@tool
extends EditorPlugin

## Registers the weapon-manifest export plugin (mirrors addons/card_manifest). Injects a path manifest of
## all WeaponComponent / WeaponBlueprint / AmmoDefinition .tres into the PCK so the registries can load them
## in an exported build, where a directory scan only sees *.tres.remap stubs.

var _export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	_export_plugin = preload("res://addons/weapon_manifest/weapon_manifest_export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	print("[WeaponManifest] EditorPlugin loaded — export plugin registered")

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
