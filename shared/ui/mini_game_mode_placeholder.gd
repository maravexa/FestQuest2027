extends PanelContainer
## Informational mode route. No match, progression or network owner is constructed.
var game_name := ""
var mode := "CAMPAIGN"
var theme_context: StringName = &"tcg_menu"

static func open_for(host: Control, title: String, requested_mode: String, context: StringName) -> Control:
	var screen: Control = load("res://shared/ui/mini_game_mode_placeholder.gd").new()
	screen.game_name = title
	screen.mode = requested_mode
	screen.theme_context = context
	host.add_child(screen)
	preload("res://shared/ui/overlay_host.gd").own(screen)
	return screen

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_themed_background(self, UIThemeMgr.get_theme(theme_context))
	var shell := preload("res://shared/ui/mini_game_menu_shell.gd").new()
	add_child(shell)
	var heading := Label.new()
	heading.text = mode
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(heading, UITextStandard.Role.DISPLAY, {"context": theme_context, "base_size": 64})
	shell.body.add_child(heading)
	var body := Label.new()
	body.text = ("LAN multiplayer is not available in %s yet." if mode == "MULTIPLAYER" else "A campaign is not available in %s yet. Play a solo match through Quickplay.") % game_name
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(body, UITextStandard.Role.BODY, {"context": theme_context, "base_size": 28})
	shell.body.add_child(body)
	var bar := ProfileBar.new()
	bar.exit_action = queue_free
	add_child(bar)
	var back := MenuActionButton.make("BACK", queue_free, {"context": theme_context, "min_height": 64})
	shell.actions.add_child(back)
	back.grab_focus.call_deferred()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
