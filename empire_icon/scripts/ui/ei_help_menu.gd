## Device-aware RTS help, reachable from the menu and the shared pause descriptor.
extends PanelContainer

static func open_for(host: Node) -> Control:
	var help := load("res://empire_icon/scripts/ui/ei_help_menu.gd").new() as Control
	help.z_index = 1000
	host.get_viewport().add_child(help)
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
	title.text = "Empire Icon Help"
	UITextStandard.attach(title, UITextStandard.Role.HEADER, {"base_size": 30, "context": &"empire_play"})
	column.add_child(title)
	var body := RichTextLabel.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.bbcode_enabled = true
	body.text = "[b]Win[/b]\nDestroy every enemy command center. Gather resources with villagers, build a settlement, research upgrades and summon heroes.\n\n[b]Mouse and keyboard[/b]\nLeft click selects units or opens a friendly building. Drag selects a group. Right click commands the selection: move, gather, attack, build, repair, deposit or garrison. A producer's open panel uses right click to set its rally point. WASD pans; Q/E rotates; wheel zooms. Shift+Q/W/E/R/A/S/D chooses a building, Shift+F finds an idle villager. 1–8 arms a god ability.\n\n[b]Controller[/b]\nLeft stick pans, right stick moves the visible cursor. A selects or confirms a building/ability target; hold A and move the right stick to box-select a group; X commands; Y cycles friendly units; shoulders zoom. B cancels the armed tool or opens pause. Use directional UI navigation to choose Build, Civilization or Abilities tabs and their buttons. Bindings can be changed in Settings.\n\n[b]Touchscreen[/b]\nTap the field to select or set a target. The on-screen Select/Command buttons act at that cursor. Move and Aim regions pan the camera and move the cursor. Hold Select while moving Aim to box-select a group; release Select to finish. Next cycles units; +/− zooms; Rotate ↶/↷ turns the camera. Choose buildings/abilities from the bottom tabs, then tap the desired world position to confirm. Command after selecting a worker and tapping a resource sends that worker to gather. Press and hold a build button for details.\n\n[b]Small screens and pause[/b]\nThe bottom command bar becomes three tabs. The Build list scrolls when mods add buildings. Cancel closes a target or panel before opening pause. Focus loss pauses the local simulation and clears held touch/drag input. Video settings affect presentation; fog-of-war knowledge always follows your units and buildings."
	UITextStandard.attach(body, UITextStandard.Role.BODY, {"base_size": 22, "context": &"empire_play"})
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
