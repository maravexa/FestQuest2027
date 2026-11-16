## Device-aware Icon Brawl help, reachable from the menu and the shared pause descriptor.
extends PanelContainer

static func open_for(host: Node) -> Control:
	var help := load("res://icon_brawl/scripts/ui/ib_help_menu.gd").new() as Control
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
	title.text = "Icon Brawl Help"
	UITextStandard.attach(title, UITextStandard.Role.HEADER, {"base_size": 30, "context": &"brawl_play"})
	column.add_child(title)
	var body := RichTextLabel.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.bbcode_enabled = true
	body.text = "[b]Match[/b]\nKnock the opponent beyond the blast bounds until their stocks are depleted to win. Standard is three stocks / three minutes; Quick is one stock / one minute. At time, more stocks wins, then lower damage; exact ties and double KOs award no victory. Training has unlimited stocks and time. Damage increases knockback. Jump twice to recover; shield blocks attacks, grab beats shield, dodge avoids attacks. Hold Strong to charge a smash. Up/Down determines attack direction.\n\n[b]Controls[/b]\nKeyboard: A/D moves, W jumps, Up Arrow aims up, S drops/aims down; J weak, K strong, L special, Space shield, Shift dodge, I grab. Controller: left stick moves and aims, A jumps, X weak, Y strong, B special, right shoulder shield, left shoulder dodge, left trigger grab. Start pauses. Bindings are listed in Settings.\n\n[b]Touchscreen[/b]\nMove region drives movement and Up/Down aim without jumping. Labeled Jump, Weak, Strong, Special, Shield, Dodge, Grab and Pause buttons support simultaneous fingers. Hold Shield or Strong while moving.\n\n[b]Pause and presentation[/b]\nFocus loss freezes fighters and clears buffered controls. Video settings control shadows, atmospheric fog, antialiasing and decorative particles. Particle Off retains minimal impact and shield feedback. Device performance and touch/controller ergonomics still require hardware testing."
	UITextStandard.attach(body, UITextStandard.Role.BODY, {"base_size": 22, "context": &"brawl_play"})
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
