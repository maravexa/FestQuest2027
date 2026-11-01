extends RefCounted
## One operation sees one validated authored revision. Never caches player drafts.
var _entries: Dictionary = {}
func get_deck(path: String) -> DeckDefinition:
	if not _entries.has(path):
		_entries[path] = preload("res://shared/ui/authored_deck_cache.gd").get_deck(path)
	return _entries[path]
func clear() -> void:
	_entries.clear()
