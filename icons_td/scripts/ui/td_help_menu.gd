## Device-aware tower-defense help, reachable from the menu and the shared pause descriptor.
extends PanelContainer

static func open_for(host: Node) -> Control:
	var help := load("res://icons_td/scripts/ui/td_help_menu.gd").new() as Control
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
	title.text = "IconsTD Help"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(title, UITextStandard.Role.HEADER, {"base_size": 30, "context": &"td_play"})
	column.add_child(title)
	var body := RichTextLabel.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.bbcode_enabled = true
	body.text = "[b]Defend the base[/b]\nChoose an owned Icon from the loadout and place it on a buildable cell. Start waves and use Specials to defend the path. A Special may need an area, an enemy or a tower; Recall chooses a source tower, then a destination cell. Only the existing simulation decides valid placement, targets, prices and cooldowns.\n\n[b]Stances[/b]\nAttack covers more path. Defense reaches 65% as far: melee interrupts reliably, ranged deals +50% primary damage to shieldless creeps at or below 35% HP, and damaging spells focus on one target instead of splashing. Healing retains its base-first and Undead targeting. Melee interruption has a shared 0.4-second recovery window; Mech cannot be interrupted. Switching preserves shot recharge and locks switching for two simulation seconds. The blue placement ring shows Defense range; healing placement marks base reach green or red. Tower shields do not protect the base. Three stars require zero leaks, even if their damage was prevented or healed.\n\n[b]Keyboard and mouse[/b]\nClick a portrait to arm it, then click the field. Right-click cancels a card or switches a tower stance; Shift+right-click sells. Arrow keys move a cell cursor; Enter selects, I inspects, Q/E cycles the loadout, R switches selected tower stance, Delete sells, Space starts a wave and P pauses. 1–4 arm loadout Specials. Settings lists current bindings.\n\n[b]Controller[/b]\nDirections or left stick move the gold cell cursor with held repeat. Shoulders cycle loadout cards. A confirms placement, area targeting or each Recall step. X inspects and selects the tower under the cursor. Y changes its stance; right trigger sells it. B cancels an armed card or selected tower before opening pause. Back starts a wave; Start opens pause. Controller bindings are configurable.\n\n[b]Touchscreen[/b]\nTap a portrait, then the field. Hold a tower to switch stance. Select a tower to use visible Stance/Sell buttons. Cancel Target disarms the card and clears a Recall source without casting. The ordinary wave and pause controls remain available.\n\n[b]Suspension[/b]\nLocal pause or focus loss freezes simulation and cooldowns. Root-mounted settings, text fields and dialogs suppress gameplay shortcuts; navigation requires releasing held directions after closing a modal."
	UITextStandard.attach(body, UITextStandard.Role.BODY, {"base_size": 22, "context": &"td_play"})
	column.add_child(body)
	var back := Button.new()
	back.text = "Back"
	preload("res://shared/ui/design/compatibility.gd").action(back)
	back.pressed.connect(queue_free)
	column.add_child(back)
	back.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
