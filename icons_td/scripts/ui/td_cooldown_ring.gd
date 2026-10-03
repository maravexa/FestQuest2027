## Simulation-driven recharge indicator layered over a Special's portrait.
extends Control

var progress: float = 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func update_cooldown(remaining: float, duration: float) -> void:
	visible = remaining > 0.000001
	progress = clampf(1.0 - remaining / maxf(0.001, duration), 0.0, 1.0)
	queue_redraw()

func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = maxf(4.0, minf(size.x, size.y) * 0.33)
	draw_circle(center, radius + 5.0, Color(0, 0, 0, 0.55))
	draw_arc(center, radius, -PI * 0.5, PI * 1.5, 64, Color(0.2, 0.25, 0.3), 7.0, true)
	if progress > 0.0:
		draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * progress, 64, Color("#9CE0FF"), 7.0, true)
