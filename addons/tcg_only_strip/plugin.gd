@tool
extends EditorPlugin

## Registers TCGOnlyStripExportPlugin, which drops CardDefinition's 3D model reference from the
## portable Icons TCG standalone export. See tcg_only_strip_export_plugin.gd for the why.

var _export_plugin: EditorExportPlugin

func _enter_tree() -> void:
	_export_plugin = preload("res://addons/tcg_only_strip/tcg_only_strip_export_plugin.gd").new()
	add_export_plugin(_export_plugin)
	# Load heartbeat, matching the Card Manifest plugin: if this line is absent from the editor
	# Output at startup, the plugin is not active in this session (enable it under Project Settings
	# → Plugins and restart) and its export virtuals can never fire.
	print("[TCGOnlyStrip] EditorPlugin loaded — export plugin registered")

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
