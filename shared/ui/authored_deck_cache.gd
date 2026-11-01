## Bounded reuse of read-only authored deck templates, never player drafts.
extends RefCounted
const CAPACITY: int = 512
static var _entries: Dictionary = {}
static var _clock: int = 0

static func get_deck(path: String) -> DeckDefinition:
	# Hash source contents so same-second, same-size editor saves invalidate too.
	# Packed exports expose a remap; their target is immutable during a process.
	var probe: String = path if FileAccess.file_exists(path) else path + ".remap"
	if not FileAccess.file_exists(probe):
		_entries.erase(path)
		return null
	var revision: String = FileAccess.get_sha256(probe)
	_clock += 1
	if _entries.has(path) and _entries[path].revision == revision:
		_entries[path].used = _clock
		return _entries[path].deck as DeckDefinition
	var deck: DeckDefinition = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as DeckDefinition
	if deck == null:
		_entries.erase(path)
		return null
	_entries[path] = {"revision": revision, "deck": deck, "used": _clock}
	if _entries.size() > CAPACITY:
		var oldest: String = ""
		var oldest_use: int = _clock + 1
		for key: String in _entries:
			if int(_entries[key].used) < oldest_use:
				oldest = key
				oldest_use = int(_entries[key].used)
		_entries.erase(oldest)
	return deck
