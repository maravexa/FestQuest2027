## Device-aware Icon Brawl help, reachable from the menu and the shared pause descriptor.
extends PanelContainer

static func open_for(host: Node) -> Control:
	var help := load("res://icon_brawl/scripts/ui/ib_help_menu.gd").new() as Control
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
	title.text = "Icon Brawl Help"
	UITextStandard.attach(title, UITextStandard.Role.HEADER, {"base_size": 30, "context": &"brawl_play"})
	column.add_child(title)
	var body := RichTextLabel.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.bbcode_enabled = true
	body.focus_mode = Control.FOCUS_ALL
	body.scroll_active = true
	body.text = "[b]Match[/b]\nKnock the opponent beyond the blast bounds until their stocks are depleted to win. Standard is three stocks / three minutes; Quick is one stock / one minute. At time, more stocks wins, then lower damage; exact ties and double KOs award no victory. Training has unlimited stocks and time. Damage increases knockback. Jump twice to recover; shield blocks attacks, grab beats shield, dodge avoids attacks. Hold Strong to charge a smash. Up/Down determines attack direction.\n\n[b]Controls[/b]\nKeyboard: A/D moves, W jumps, Up Arrow aims up, S aims down (tap twice to drop through a thin platform); J weak, K strong, L special, Space hold shield / tap tech, Shift dodge, I grab. Controller: left stick moves and aims, A jumps, X weak, Y strong, B special, right shoulder hold shield / tap tech, left shoulder dodge, left trigger grab. Start pauses. Bindings are listed in Settings.\n\n[b]Touchscreen[/b]\nMove region drives movement and Up/Down aim without jumping. Labeled Jump, Weak, Strong, Special, Shield, Dodge, Grab and Pause buttons support simultaneous fingers. Hold Shield or Strong while moving.\n\n[b]Recovery[/b]\nThin platforms catch you from above. Tap Down, release, then tap Down again within 250 ms on the same platform to drop. Holding Down in the air fast-falls without passing through platforms. After being launched, tap Shield within 180 ms before hitting a floor, wall or ceiling to tech, but only after stun ends. While airborne against a solid wall, press away to wall-jump; tech plus away chains immediately. Fresh presses are required, and wall jumps do not refill air jumps, dodge or special. On touch, move Down twice through the center, or drag away from the wall, while tapping Shield with another finger.\n\n[b]Pause and presentation[/b]\nFocus loss freezes fighters and clears buffered controls. Video settings control shadows, atmospheric fog, antialiasing and decorative particles. Particle Off retains minimal impact and shield feedback. Device performance and touch/controller ergonomics still require hardware testing."
	UITextStandard.attach(body, UITextStandard.Role.BODY, {"base_size": 22, "context": &"brawl_play"})
	column.add_child(body)
	var back := Button.new()
	back.text = "Back"
	UITextStandard.attach(back, UITextStandard.Role.BODY, {"base_size": 22, "context": &"brawl_play"})
	back.custom_minimum_size.y = 48.0 / maxf(UITextStandard.canvas_shrink(self), 0.5)
	get_viewport().size_changed.connect(func() -> void:
		back.custom_minimum_size.y = 48.0 / maxf(UITextStandard.canvas_shrink(self), 0.5))
	back.pressed.connect(queue_free)
	column.add_child(back)
	back.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
