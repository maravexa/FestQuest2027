class_name BuildUndoHistory
extends RefCounted

## Generic two-stack undo/redo history for the build-mode controller.
##
## This owns only the data-structure bookkeeping: the undo / redo stacks, the depth
## limit, and the push / pop / drop orchestration. The domain-specific work — capturing
## a stroke snapshot, re-applying an entry to the terrain / placed objects, and freeing
## the detached nodes a dropped entry still owns — stays in BuildModeController, which
## supplies it here as callbacks. That keeps this manager oblivious to terrain, world
## nodes, and placement state.
##
## Entry shape is opaque to this class; see BuildModeController's undo/redo docs for the
## Dictionary layouts of the &"heights"/&"colors"/&"veg"/&"path"/&"territory"/&"place"/&"remove"
## kinds.

## Maximum number of undo entries retained. Older entries fall off the bottom of the
## stack (their detached nodes freed for real via `_drop_fn`).
const UNDO_LIMIT: int = 40

var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []

## `(entry: Dictionary, undoing: bool) -> bool` — applies one entry in the undo
## (`undoing` = true) or redo direction. Returns false when the entry is stale, so
## undo()/redo() skip to the next entry.
var _apply_fn: Callable
## `(entry: Dictionary) -> void` — frees any detached node a dropped entry still owns.
var _drop_fn: Callable


func _init(apply_fn: Callable, drop_fn: Callable) -> void:
	_apply_fn = apply_fn
	_drop_fn = drop_fn


## Records an edit on the undo stack. Any pending redo entries are dropped (their detached
## nodes freed for real) — a new edit forks history, exactly like a text editor.
func push(entry: Dictionary) -> void:
	_undo_stack.append(entry)
	if _undo_stack.size() > UNDO_LIMIT:
		_drop_fn.call(_undo_stack.pop_front())
	for stale: Dictionary in _redo_stack:
		_drop_fn.call(stale)
	_redo_stack.clear()


func undo() -> void:
	while not _undo_stack.is_empty():
		var entry: Dictionary = _undo_stack.pop_back()
		if bool(_apply_fn.call(entry, true)):
			_redo_stack.append(entry)
			return


func redo() -> void:
	while not _redo_stack.is_empty():
		var entry: Dictionary = _redo_stack.pop_back()
		if bool(_apply_fn.call(entry, false)):
			_undo_stack.append(entry)
			return


## Clears both stacks, freeing any detached nodes they still own. Called on a map swap —
## the entries reference the outgoing map's nodes and terrain.
func clear() -> void:
	for entry: Dictionary in _undo_stack:
		_drop_fn.call(entry)
	for entry: Dictionary in _redo_stack:
		_drop_fn.call(entry)
	_undo_stack.clear()
	_redo_stack.clear()
