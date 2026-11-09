extends "res://plugin_api/templates/reviewed_ruleset_provider.gd"
## Reviewed test-only shell adapter. No alternate engine, profile mutation or executable discovery.
const Workspace = preload("res://shared/ui/editor_workspace.gd")
var identity: StringName = &"reviewed_lifecycle_fixture"
var behavior := "valid"
var external: Control
var last_screen: WeakRef

class Screen extends Control:
	signal closed
	var close_ready := false
	var workspace: Control
	var saves := 0
	func _ready() -> void:
		workspace = Workspace.new()
		add_child(workspace)
		workspace.set_sections(["Fixture"])
		var field := LineEdit.new()
		field.text = "Reviewed shell fixture"
		workspace.form.add_child(field)
		workspace.save_requested.connect(func() -> void: saves += 1)
		workspace.back_requested.connect(func() -> void: closed.emit())
		if close_ready: closed.emit()

class ArgumentScreen extends Control:
	signal closed(reason: String)

func _init() -> void:
	Engine.set_meta("reviewed_lifecycle_instances", int(Engine.get_meta("reviewed_lifecycle_instances", 0)) + 1)

func ruleset_id() -> StringName: return identity
func capabilities() -> Dictionary:
	var result := super.capabilities()
	result.campaign = true
	result.deck_editor = true
	return result
func owns_match_config(config: Dictionary) -> bool: return config.get("reviewed_fixture", false) == true
func create_route(_mode: String, _config: Dictionary = {}) -> Control: return _screen()
func create_editor(_view: int, _preselect_card_id: StringName = &"") -> Control: return _screen()
func _screen() -> Control:
	var screen: Control
	match behavior:
		"plain": screen = Control.new()
		"argument": screen = ArgumentScreen.new()
		"parented": screen = external
		_:
			screen = Screen.new()
			screen.close_ready = behavior == "ready-close"
			if behavior == "queued": screen.queue_free()
	last_screen = weakref(screen)
	return screen
