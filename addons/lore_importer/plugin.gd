## lore_importer/plugin.gd — editor plugin that runs the lore import pipeline
## automatically when the editor starts or when the plugin is enabled.
## Triggers an EditorFileSystem scan only when files were actually updated.
@tool
extends EditorPlugin

func _enter_tree() -> void:
	var importer: RefCounted = load("res://tools/lore_importer.gd").new()
	var result: Dictionary = importer.run()
	if result.updated > 0 or result.sets_rebuilt > 0 or result.wiki_updated > 0:
		print("[LoreImporter] %d shards updated, %d sets rebuilt, %d skipped"
				% [result.updated, result.sets_rebuilt, result.skipped])
		EditorInterface.get_resource_filesystem().scan()
	else:
		print("[LoreImporter] All lore files up to date (%d skipped)" % result.skipped)


func _exit_tree() -> void:
	pass
