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
	body.text = "[b]Match[/b]\nKnock the opponent beyond the blast bounds until their stocks are depleted to win. Standard is three stocks / three minutes; Quick is one stock / one minute. At time, more stocks wins, then lower damage; exact ties and double KOs award no victory. Training has unlimited stocks and time. Damage increases knockback. Tap Jump for a short hop, hold for full height, and jump again in the air to recover. Run and press Weak for a dash strike on a default fighter. Ordinary aerials stop hitting on landing and have a brief landing recovery. Shield blocks, grab beats shield, and dodge evades. A successful grab holds the opponent. Press Weak to pummel. Return to neutral, then tap or flick a direction to throw. When grabbed, tap buttons or flick the stick to escape before the throw. Raise Shield just before a strike for a timed guard without shield loss. Hold a direction to air-dodge that way. Hold Strong to charge a smash. Aim Up or Down and attack in the air. Press Jump and Attack together to start an aerial on takeoff. Attack without a horizontal direction in the air for a close strike. On the ground, hold Down to crouch and attack low, or add Left/Right for a short slide tackle.\n\n[b]Fighters[/b]\nAll-rounders use a quick elemental burst. Rushdown fighters dash and can spin through nearby opponents. Heavy fighters resist launch, throw farther and have a powerful special with a long wind-up. Zoners hold Special to grow a projectile, then release to fire. Meter powers Specials. The named mages, sliders and Blademaster Rio can cast at low meter. Press Special with aim neutral for Neutral, Left or Right for Side, or hold Up or Down. Other fighters get one weaker Special per airtime when meter is low. Up + Special also gives one recovery boost per airtime.\n\n[b]Controls[/b]\nKeyboard: A/D moves, W jumps, Up Arrow aims up, S aims down (tap and release to drop through a thin platform); J weak, K strong, L special, Space hold shield / tap tech, Shift dodge, I grab. Controller: left stick moves and aims, A jumps, X weak, Y strong, B special, right shoulder hold shield / tap tech, left shoulder dodge, left trigger grab. While holding a fighter, flick away from your facing to throw behind you, or flick Up or Down to throw vertically. From a ledge, use Jump, Attack, or Dodge to climb in different ways. Start opens the match menu. Taunt on the ground with D-pad Up Cheer, Right Challenge, Down Bow, Left Wave. Keyboard equivalents are 1–4. Bindings are listed in Settings.\n\n[b]Touchscreen[/b]\nMove region drives movement and Up/Down aim without jumping. Labeled Jump, Weak, Strong, Special, Shield, Dodge, Grab and Pause buttons support simultaneous fingers. Hold Shield, Strong or a chargeable Special while moving.\n\n[b]Recovery[/b]\nThin platforms catch you from above. Tap and release Down once on a thin platform to drop. Hold Down to crouch, or combine it with an attack to strike low. Holding Down while descending fast-falls without passing through platforms. After being launched, tap Shield within 180 ms before hitting a floor, wall or ceiling to tech, but only after stun ends. While airborne against a solid wall, press away to wall-jump; tech plus away chains immediately. Fresh presses are required, and wall jumps do not refill air jumps, dodge or special. On touch, flick Down and return to center to drop, or drag away from a wall to wall-jump. The Shield button accepts a separate finger.\n\n[b]Training and versus[/b]\nTraining’s Pause menu can replay one simulation frame at a time and show red hitboxes, blue hurtboxes and attack timings. Set the dummy to Idle, Jump, Guard or Fight. For two people on one desktop, open Multiplayer → Local Versus. Player 1 uses the keyboard and Player 2 uses the first connected controller.\n\n[b]LAN[/b]\nOpen Multiplayer on two to four devices. Each player chooses an owned built-in Season 25 fighter. The host picks the stage and rules. Guests select the room in the server list and choose Join Game. Direct IP is available when a room does not appear. The host selects Start Match when everyone is ready. Use the same game build and Wi-Fi or wired LAN. The host uses UDP 27137 for play and 27138 for discovery. Opening the match menu suspends your controls while the round continues.\n\n[b]Pause and presentation[/b]\nFocus loss in solo play freezes fighters and clears buffered controls. Video settings control shadows, atmospheric fog, antialiasing and decorative particles. Particle Off retains minimal impact and shield feedback. Device performance and touch/controller ergonomics still require hardware testing."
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
