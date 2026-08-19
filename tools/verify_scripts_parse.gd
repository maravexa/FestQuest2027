## verify_scripts_parse.gd — force-loads every GDScript in the project and reports the ones that
## fail to parse.
##
##     godot --headless tools/verify_scripts_parse.tscn
##
## WHY THIS EXISTS: `godot --headless --editor --quit` does NOT report every parse error, despite
## being the obvious candidate for the job. Measured on this project (Godot 4.7.1): a script
## referencing an undeclared identifier, and a script calling a static function that no longer
## exists, both pass the editor import pass silently and only fail when something actually loads
## them. A whole CyberGIRL refactor once compiled "clean" that way while nine scenes were broken.
##
## Run this after any broad refactor. It is the cheap gate that the editor pass is not.
##
## ONE ORDERING CAVEAT: a newly added `class_name` is not in the global class list until the editor
## has imported once, so scripts referencing it report "Identifier not declared" here until you run
## `godot --headless --editor --quit` a single time. Run the import first, then this.
extends Node

## Directories that are not part of the game build.
const SKIP_DIRS: PackedStringArray = ["res://.godot", "res://build", "res://shared/migrate"]

## Scripts already broken when this check was written (2026-08), all by API drift the editor import
## pass never surfaced. They are reported but do not fail the run, so the gate is usable today while
## the debt stays visible. Fix one -> delete its line; the check then guards it like everything else.
##   bracket_selector.gd        BracketProgress.get_progress() / .create_for() no longer exist
##   character_phase0_demo.gd   assemble() arg 2 is Node3D, a SubViewport is passed
##   tcg_test_match.gd          TCGCardInstance.from_definition() renamed create_from_definition()
##   veg_promotion_test.gd      API drift in the vegetation promotion test
const KNOWN_BROKEN: PackedStringArray = [
	"res://icons_tcg/scripts/bracket_selector.gd",
	"res://plugin_api/character/demo/character_phase0_demo.gd",
	"res://icons_tcg/scenes/tcg_test_match.gd",
	"res://ff27/dev/veg_promotion_test.gd",
]

var _checked: int = 0
var _failed: Array[String] = []
var _known: Array[String] = []


func _ready() -> void:
	_walk("res://")
	print("")
	for path: String in _known:
		print("KNOWN BROKEN (pre-existing, not failing the run): %s" % path)
	for path: String in _failed:
		print("FAILED TO PARSE: %s" % path)
	print("%d scripts checked, %d new failures, %d known-broken"
		% [_checked, _failed.size(), _known.size()])
	print("RESULT: %s" % ("PASS" if _failed.is_empty() else "FAIL"))
	get_tree().quit(1 if not _failed.is_empty() else 0)


func _walk(dir_path: String) -> void:
	for skip: String in SKIP_DIRS:
		if dir_path.begins_with(skip):
			return
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full: String = dir_path.path_join(entry) if dir_path != "res://" else "res://" + entry
		if dir.current_is_dir():
			_walk(full)
		elif entry.ends_with(".gd"):
			_check(full)
		entry = dir.get_next()
	dir.list_dir_end()


func _check(path: String) -> void:
	_checked += 1
	# A script whose body fails to parse loads as null (and prints its own Parse Error above).
	var script: Resource = load(path)
	if script == null or not (script is GDScript):
		_record(path)
		return
	# `load` returns the script even when a *method body* references something undeclared; forcing
	# the class to resolve is what surfaces that. can_instantiate() is cheap and does not run
	# _init, so it is safe on every script including tool and editor ones.
	var gd: GDScript = script as GDScript
	if not gd.has_source_code():
		return
	if not gd.can_instantiate() and gd.get_instance_base_type() == StringName():
		_record(path)


func _record(path: String) -> void:
	if KNOWN_BROKEN.has(path):
		_known.append(path)
	else:
		_failed.append(path)
