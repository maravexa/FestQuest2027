extends "res://shared/ui/gameplay_touch_controls.gd"
## Landscape trial: direction never jumps. Full actions remain explicit, including held charge/shield.
func setup(_move_actions: Array, _button_labels: Dictionary, _aim_actions: Array = []) -> void:
	super.setup([&"brawl_move_left", &"brawl_move_right", &"brawl_aim_up", &"brawl_drop"], {
		&"brawl_jump": "Jump", &"brawl_attack_weak": "Weak", &"brawl_attack_strong": "Strong",
		&"brawl_special": "Special", &"brawl_shield": "Shield", &"brawl_dodge": "Dodge",
		&"brawl_grab": "Grab", &"brawl_pause": "Pause"})
	_regions[0].rect = Rect2(0.03, 0.62, 0.25, 0.33)
	for i: int in range(1, _regions.size()):
		_regions[i].rect = Rect2(0.62 + float((i-1) % 4) * 0.09, 0.65 + float((i-1) / 4) * 0.15, 0.08, 0.13)
	queue_redraw()

func _draw() -> void:
	for region: Dictionary in _regions:
		var rect := Rect2(region.rect.position * size, region.rect.size * size)
		draw_style_box(_style(), rect)
		var label := str(region.get("label", "Move / Aim"))
		var font := ThemeDB.fallback_font
		var font_size := 28
		var extent := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, rect.get_center() + Vector2(-extent.x * 0.5, font.get_ascent(font_size) * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, font_size, Color.WHITE)
		if region.has("actions"):
			draw_circle(rect.get_center(), minf(rect.size.x, rect.size.y) * 0.4, Color(0.7, 0.8, 1.0, 0.2), false, 2)
