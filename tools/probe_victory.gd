extends Node

const SIZES: Array[Vector2i] = [
	Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1280, 720),
	Vector2i(2400, 1080), Vector2i(1080, 2400), Vector2i(960, 540),
]

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var win: Window = get_window()
	for s: Vector2i in SIZES:
		win.size = s
		var pg := PostGameController.new()
		get_tree().root.add_child(pg)
		var cards: Array = CardDatabase.get_all_cards().slice(0, 8)
		pg.show_results("victory", 0, 1, 18, null, {}, 120, true, 2, cards,
			{"status_text": "Tournament Progress: 3 / 6 matches won"}, 0)
		for i in range(8):
			await get_tree().process_frame
		_report(s, pg)
		pg.queue_free()
		await get_tree().process_frame
	check_fit_math()
	get_tree().quit()

func _report(s: Vector2i, pg: PostGameController) -> void:
	var col: Control = pg.column_bodies[1]
	var panel: Control = col.get_parent().get_parent()
	var machine = pg._slot_machine
	var spin: Control = machine._spin_button
	var col_bottom: float = panel.global_position.y + panel.size.y - 18.0
	var budget: float = pg.column_content_height()
	var spin_bottom: float = spin.global_position.y + spin.size.y
	var over: float = spin_bottom - col_bottom
	print("PROBE win=%dx%d canvas=%.0fx%.0f colH=%.0f budget=%.0f machineH=%.0f scale=%.2f OVER=%+.0f %s" % [
		s.x, s.y, get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y,
		panel.size.y, budget, machine.size.y, machine.reel_scale,
		over, "CLIPPED" if over > 0.5 else "ok"])

## Direct check of the two-axis fit rule at budgets headless cannot produce by resizing a window.
static func check_fit_math() -> void:
	var nat_w: float = SlotMachineController.REEL_SIZE.x * 3.0 + 24.0
	var nat_h: float = SlotMachineController.natural_height()
	print("FITMATH natural_w=%.0f natural_h=%.0f" % [nat_w, nat_h])
	for budget: float in [900.0, 658.0, 420.0, 300.0, 220.0, 160.0]:
		var fit: float = minf(600.0 / nat_w, budget / nat_h)
		var scale: float = clampf(fit, 0.55, SlotMachineController.REEL_SCALE_FULL)
		var h: float = nat_h * scale
		print("FITMATH budget=%.0f -> scale=%.2f machineH=%.0f %s" % [
			budget, scale, h, "FITS" if h <= budget + 0.5 else "OVERFLOWS"])
