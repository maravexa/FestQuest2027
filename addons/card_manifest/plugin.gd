@tool
extends EditorPlugin

var _export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	_export_plugin = preload("res://addons/card_manifest/manifest_export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	# Load heartbeat: this MUST appear in the editor Output on startup. If it does
	# not, the plugin is not active in this editor session (enable it via
	# Project Settings -> Plugins and restart) and _export_begin can never fire.
	print("[CardManifest] EditorPlugin loaded — export plugin registered")

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
