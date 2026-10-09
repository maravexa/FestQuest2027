class_name TDParticleTowerPreview
extends Control
## Particle Editor backing layer that mirrors IconsTD's buildable grid and square tower portrait.
## Kept in the TD domain; the shared editor receives it through a factory Callable.

var definition: CardDefinition = null

func setup(card: CardDefinition) -> TDParticleTowerPreview:
	definition = card
	queue_redraw()
	return self

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	queue_redraw()

## The visible context is 3×3, but one center cell is the production emission footprint.
func particle_preview_extent() -> float:
	return minf(size.x, size.y) / 3.0

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), TDPalette.BG, true)
	var cell_size := minf(size.x, size.y) / 3.0
	var origin := (size - Vector2.ONE * cell_size * 3.0) * 0.5
	for y: int in range(3):
		for x: int in range(3):
			var rect := Rect2(origin + Vector2(x, y) * cell_size, Vector2.ONE * cell_size)
			draw_rect(rect, TDPalette.BUILD, true)
			draw_rect(rect, TDPalette.GRID, false, 1.0)
	if definition == null:
		return
	var center := origin + Vector2.ONE * cell_size * 1.5
	var half := cell_size * 0.42
	var tower_rect := Rect2(center - Vector2.ONE * half, Vector2.ONE * half * 2.0)
	var texture := CardDatabase.get_card_texture(definition.id)
	if TDCreepPortrait.draw_square_into(self, texture, definition.art_focus, tower_rect, Color.WHITE):
		draw_rect(tower_rect, _tower_color(), false, TDField.PORTRAIT_BORDER_WIDTH)
	else:
		draw_rect(tower_rect, _tower_color(), true)
		draw_rect(tower_rect, Color.WHITE, false, TDField.PORTRAIT_BORDER_WIDTH)

func _tower_color() -> Color:
	var tower := TDTower.new(definition)
	return TDFormat.element_color(tower.get_element())
