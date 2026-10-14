extends "res://mods/iconic_elements/scripts/hand_card.gd"
## Bazaar tile: the readable detail-card composition, fitted into a browser cell.
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const DETAIL_SIZE := Vector2(300, 420)
var _detail: CardDetailCreaturePanel

func _ensure_detail() -> void:
	if _detail != null:
		return
	_detail = Detail.new()
	_detail.compact_mode = true
	_detail.name = "ScaledDetailCard"
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_detail)
	resized.connect(_layout_detail)
	for child: CanvasItem in get_children():
		if child != _detail:
			child.visible = false

func setup(card: TCGCardInstance, index: int, display_spawn_cost: int = -1) -> void:
	_card = card
	setup_presentation(Adapter.presentation(card.definition.get_meta("iconic_elements", {}), not browser_art_managed), index, display_spawn_cost)
	_card = card

func setup_presentation(model: Variant, index: int = -1, display_spawn_cost: int = -1) -> void:
	# The inherited widget supplies input/selection, while only the compact face is painted.
	_presentation = model
	_card = null
	hand_index = index
	_display_spawn_cost = display_spawn_cost
	_ensure_detail()
	_detail.defer_artwork = browser_art_managed
	if model == null:
		release_art()
		return
	_apply_elements_style(model.payload)
	_selected = false
	_violation = false
	if _violation_wash != null:
		_violation_wash.hide()
	_apply_border()
	_detail.update_presentation(model)
	_detail.show()
	_layout_detail()

func apply_browser_artwork(texture: Texture2D) -> void:
	if _detail != null:
		_detail.apply_browser_artwork(texture)

func release_art() -> void:
	super.release_art()
	if _detail != null:
		_detail.release_art()

func _apply_content_scale() -> void:
	_layout_detail()

func _layout_detail() -> void:
	if _detail == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var factor := minf(size.x / DETAIL_SIZE.x, size.y / DETAIL_SIZE.y)
	_detail.scale = Vector2.ONE * factor
	_detail.size = DETAIL_SIZE
	_detail.position = (size - DETAIL_SIZE * factor) * 0.5
