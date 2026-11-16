@tool
extends EditorPlugin

## Registers LowresArtExportPlugin, which shrinks the card / concept art for the web build.
## See lowres_art_export_plugin.gd for the why.

var _export_plugin: EditorExportPlugin
var _dedup_plugin: EditorExportPlugin

func _enter_tree() -> void:
	_export_plugin = preload("res://addons/lowres_art/lowres_art_export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	_dedup_plugin = preload("res://addons/lowres_art/texture_dedup_export_plugin.gd").new()
	add_export_plugin(_dedup_plugin)
	# Load heartbeat, matching the Card Manifest and TCG Strip plugins: if this line is absent from
	# the editor Output at startup, the plugin is not active in this session (enable it under
	# Project Settings → Plugins and restart) and its export virtuals can never fire.
	print("[LowresArt] EditorPlugin loaded — export plugin registered")

func _exit_tree() -> void:
	remove_export_plugin(_dedup_plugin)
	_dedup_plugin = null
	remove_export_plugin(_export_plugin)
	_export_plugin = null
