## Device-aware Icon Arena help, reachable from the menu and the shared pause descriptor.
extends PanelContainer

static func open_for(host: Node) -> Control:
	var help := load("res://icon_arena/scripts/ui/ia_help_menu.gd").new() as Control
	help.z_index = 1000
	host.get_viewport().add_child(help)
	preload("res://shared/ui/overlay_host.gd").own(help, true, host)
	return help

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	MenuStyle.apply_black_background(self)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	var title := Label.new()
	title.text = "Icon Arena Help"
	UITextStandard.attach(title, UITextStandard.Role.HEADER, {"base_size": 30, "context": &"arena_play"})
	column.add_child(title)
	var body := RichTextLabel.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.bbcode_enabled = true
	body.text = "[b]Deathmatch[/b]\nFirst to 10 kills wins. After five minutes the sole score leader wins; ties and scoreless rounds are defeats. Select an owned Season 25 operative, map and perspective in Quick Play. Opponents move, aim and shoot. Walk over the opening weapon orb or death drops to replace the matching weapon slot; Q swaps attack and defense weapons. Pawns respawn after three seconds; this countdown freezes while paused. Capture the Flag and Control are unfinished prototypes.\n\n[b]Controls[/b]\nKeyboard: WASD moves, mouse aims, left click fires; hold right click to zoom a bow or spell, and use the wheel to adjust that zoom. Q swaps attack/defense weapon. Swords strike within 2.5 metres; bows and spells both reach 55 metres. Bow zoom is moderate; spell zoom is tighter. Controller: left stick moves, right stick aims, right trigger fires, left trigger zooms, D-pad up/down adjusts zoom, A jumps, Y swaps, B rolls, left stick press sprints and right shoulder crouches. Start opens pause; Back shows scores. Bindings are listed in Settings.\n\n[b]Touchscreen[/b]\nMove and Aim regions work independently. Hold Fire while aiming; Jump, Swap, Roll, Sprint and Crouch use labeled buttons. Hold Zoom and use Zoom +/− to adjust it. Pause and Scores have their own buttons. Releasing a finger releases its control.\n\n[b]Presentation[/b]\nSettings changes shadows, atmospheric fog and antialiasing. Particle Off retains minimal shot and hit feedback. Focus loss pauses the local match and clears held controls. Hardware performance and controller/touch ergonomics still require device testing."
	UITextStandard.attach(body, UITextStandard.Role.BODY, {"base_size": 22, "context": &"arena_play"})
	column.add_child(body)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size.y = 48
	back.pressed.connect(queue_free)
	column.add_child(back)
	back.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
