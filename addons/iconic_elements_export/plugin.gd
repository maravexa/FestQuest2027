@tool
extends EditorPlugin

var _export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	_export_plugin = preload("res://addons/iconic_elements_export/iconic_elements_export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	print("[IconicElementsExport] EditorPlugin loaded — native packaging registered")

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
