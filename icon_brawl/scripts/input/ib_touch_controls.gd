extends "res://shared/ui/gameplay_touch_controls.gd"
## Direction never jumps. Full actions remain explicit, including held charge/shield.
func setup(_move_actions: Array, _button_labels: Dictionary, _aim_actions: Array = []) -> void:
	super.setup([&"brawl_move_left", &"brawl_move_right", &"brawl_aim_up", &"brawl_drop"], {
		&"brawl_jump": "Jump", &"brawl_attack_weak": "Weak", &"brawl_attack_strong": "Strong",
		&"brawl_special": "Special", &"brawl_shield": "Shield", &"brawl_dodge": "Dodge",
		&"brawl_grab": "Grab", &"brawl_pause": "Pause"})
	overlay_toggle = true
	responsive_labels = true
