## SnippetDatabase — loads every CodeSnippet .tres at startup and provides a read-only
## query API. Mirrors CardDatabase: the single source of structured snippet schema data.
## Owned snippet counts live in ScriptForge, not here.
extends Node

const SNIPPET_DIR := "res://data/snippets/"

var _snippets: Dictionary = {}  # StringName snippet_id → CodeSnippet


func _ready() -> void:
	_load_all()


func _load_all() -> void:
	# ResourceLibrary handles the recursive walk and the exported-build *.tres.remap form.
	for path: String in ResourceLibrary.list_resource_paths(SNIPPET_DIR, true):
		_register(ResourceLoader.load(path), path)
	if _snippets.is_empty():
		push_warning("SnippetDatabase: no code snippets loaded from %s" % SNIPPET_DIR)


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
