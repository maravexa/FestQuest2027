extends Node2D
## Noninteractive, bounded cosmetic particles. Never reads or advances match RNG.
var board_controller: Control
var clock := 0.0
var pulse_strength: Dictionary = {true: 0.0, false: 0.0}

func _ready() -> void:
	z_index = 10
	MiniGameSettings.video_changed.connect(_on_video_changed)
	refresh()

func _on_video_changed(game: StringName, key: StringName) -> void:
	if game == &"tcg" and key in [&"", &"particle_quality"]:
		refresh()

func refresh() -> void:
	var board: TCGBoardState = board_controller.get("board_state") if is_instance_valid(board_controller) else null
	var active := board != null and (not (board.environments.get(true, {}) as Dictionary).is_empty() or not (board.environments.get(false, {}) as Dictionary).is_empty())
	set_process(active and ParticleQuality.enabled(&"tcg"))
	queue_redraw()

func pulse(side: bool) -> void:
	pulse_strength[side] = 1.0
	refresh()

func _process(delta: float) -> void:
	clock += delta
	for side: bool in [true, false]:
		pulse_strength[side] = maxf(0.0, float(pulse_strength[side]) - delta * 2.0)
	queue_redraw()

func cell_rectangles(side: bool) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not is_instance_valid(board_controller):
		return out
	for cell: Control in board_controller.call("environment_cells", side):
		if is_instance_valid(cell) and cell.is_visible_in_tree() and cell.size.x > 0.0:
			out.append(get_global_transform().affine_inverse() * cell.get_global_rect())
	return out

func _draw() -> void:
	var board: TCGBoardState = board_controller.get("board_state") if is_instance_valid(board_controller) else null
	if board == null:
		return
	var quality: int = ParticleQuality.tier(&"tcg")
	var particle_budget: int = int(ParticleQuality.EFFECT_CAP[quality])
	var particles_drawn := 0
	for side: bool in [true, false]:
		var effect: Dictionary = board.environments.get(side, {})
		if effect.is_empty():
			continue
		var barrier: bool = board.side_is_protected(side)
		var index := 0
		for cell: Rect2 in cell_rectangles(side):
			if barrier:
				var shimmer: float = 0.8 + 0.15 * sin(clock * 3.0) if quality != ParticleQuality.Tier.OFF else 0.9
				for band: int in range(3):
					var color := Color(0.7, 0.25, 1.0, shimmer * [0.12, 0.3, 0.9][band])
					draw_rect(cell.grow(1.0 + 2.0 * (2 - band)), color, false, float([9, 5, 2][band]))
			else:
				var element: int = int(effect.get("element", Constants.ElementType.FIRE))
				var tint: Color = CombatTextPalette.floating_text_color(element)
				draw_rect(cell.grow(1.0), Color(tint, 0.35), false, 1.0)
				var amount: int = ParticleQuality.scaled_amount(3, &"tcg", 0)
				for particle: int in range(amount):
					if particles_drawn >= particle_budget:
						break
					particles_drawn += 1
					var phase: float = fposmod(clock * 0.4 + index * 0.37 + particle * 0.29, 1.0)
					var x: float = cell.position.x + cell.size.x * fposmod(index * 0.173 + particle * 0.381 + 0.2, 1.0)
					var y: float = cell.position.y + cell.size.y * phase
					var point := Vector2(x, y)
					var color := Color(tint, 0.65 + float(pulse_strength[side]) * 0.3)
					if element == Constants.ElementType.STORM:
						draw_polyline(PackedVector2Array([point + Vector2(-3, -6), point + Vector2(2, -1), point + Vector2(-1, 1), point + Vector2(3, 6)]), color, 1.8, true)
					elif element == Constants.ElementType.FROST:
						draw_line(point + Vector2(-3, 0), point + Vector2(3, 0), color, 1.3)
						draw_line(point + Vector2(0, -3), point + Vector2(0, 3), color, 1.3)
					else:
						draw_circle(Vector2(x, cell.end.y - cell.size.y * phase), 1.8 + 1.2 * phase, color)
			index += 1
