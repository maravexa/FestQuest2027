@tool
extends EditorPlugin

var _export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	_export_plugin = preload("res://addons/asset_manifest/asset_manifest_export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	print("[AssetManifest] EditorPlugin loaded — export plugin registered")

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
