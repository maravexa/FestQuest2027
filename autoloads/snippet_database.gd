## SnippetDatabase — loads every CodeSnippet .tres at startup and provides a read-only
## query API. Mirrors CardDatabase: the single source of structured snippet schema data.
## Owned snippet counts live in ScriptForge, not here.
extends Node

const SNIPPET_DIR := "res://data/snippets/"

var _snippets: Dictionary = {}  # StringName snippet_id → CodeSnippet


func _ready() -> void:
	_load_all()


func _load_all() -> void:
	_scan_directory(SNIPPET_DIR)
	if _snippets.is_empty():
		push_warning("SnippetDatabase: no code snippets loaded from %s" % SNIPPET_DIR)


func _scan_directory(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		push_warning("SnippetDatabase: cannot open directory '%s'" % path)
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var full_path: String = path.path_join(entry)
		if dir.current_is_dir():
			_scan_directory(full_path)
		elif entry.ends_with(".tres") or entry.ends_with(".tres.remap"):
			# In exported builds the on-disk name is *.tres.remap; ResourceLoader follows
			# the remap when handed the *.tres path, so strip the suffix before loading.
			var load_path: String = full_path.trim_suffix(".remap")
			var res: Resource = ResourceLoader.load(load_path)
			_register(res, load_path)
		entry = dir.get_next()
	dir.list_dir_end()


func _register(res: Resource, source_path: String) -> void:
	if not (res is CodeSnippet):
		return
	var snip: CodeSnippet = res as CodeSnippet
	if snip.snippet_id == &"":
		push_warning("SnippetDatabase: snippet with empty id at '%s'" % source_path)
		return
	_snippets[snip.snippet_id] = snip


# ── Query API ────────────────────────────────────────────────────────────────

## The CodeSnippet for an id, or null if unknown.
func get_snippet(snippet_id: StringName) -> CodeSnippet:
	return _snippets.get(snippet_id, null)


func has_snippet(snippet_id: StringName) -> bool:
	return _snippets.has(snippet_id)


## All snippets of a given class (FIRMWARE / FUNCTION / OPERATOR).
func get_by_class(snippet_class: CodeSnippet.SnippetClass) -> Array[CodeSnippet]:
	var out: Array[CodeSnippet] = []
	for snip: CodeSnippet in _snippets.values():
		if snip.snippet_class == snippet_class:
			out.append(snip)
	return out


func get_all() -> Array[CodeSnippet]:
	var out: Array[CodeSnippet] = []
	for snip: CodeSnippet in _snippets.values():
		out.append(snip)
	return out
