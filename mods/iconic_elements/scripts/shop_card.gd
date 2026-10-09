extends "res://mods/iconic_elements/scripts/hand_card.gd"
## Bazaar tile: the readable detail-card composition, fitted into a browser cell.
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const DETAIL_SIZE := Vector2(300, 420)
var _detail: CardDetailCreaturePanel

func setup(card: TCGCardInstance, index: int, display_spawn_cost: int = -1) -> void:
	super.setup(card, index, display_spawn_cost)
	if _detail == null:
		_detail = Detail.new()
		_detail.compact_mode = true
		_detail.name = "ScaledDetailCard"
		_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_detail)
		resized.connect(_layout_detail)
	_detail.update_card(card)
	# The inherited HandCard remains the browser's input/focus surface. Its visual
	# layers are hidden, while this exact detail panel is scaled by the tile rect.
	for child: CanvasItem in get_children():
		if child != _detail:
			child.visible = false
	_detail.show()
	_layout_detail()

func setup_presentation(model: Variant, index: int = -1, display_spawn_cost: int = -1) -> void:
	super.setup_presentation(model, index, display_spawn_cost)
	if _detail == null:
		_detail = Detail.new()
		_detail.compact_mode = true
		_detail.name = "ScaledDetailCard"
		_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_detail)
		resized.connect(_layout_detail)
	_detail.update_presentation(model)
	for child: CanvasItem in get_children():
		if child != _detail:
			child.visible = false
	_detail.show()
	_layout_detail()

func _layout_detail() -> void:
	if _detail == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var factor := minf(size.x / DETAIL_SIZE.x, size.y / DETAIL_SIZE.y)
	_detail.scale = Vector2.ONE * factor
	_detail.size = DETAIL_SIZE
	_detail.position = (size - DETAIL_SIZE * factor) * 0.5
