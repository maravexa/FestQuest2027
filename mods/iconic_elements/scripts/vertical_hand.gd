extends Control
## Persistent overlapping square cards, ordered like the classic vertical hand.
signal card_pressed(index: int)
signal preview_requested(card: Dictionary, at: Vector2)
signal hover_preview_requested(card: Dictionary, at: Vector2)
signal hover_preview_ended
const Tile = preload("res://mods/iconic_elements/scripts/card_view.gd")
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
var _cards: Array[Button] = []
var _data: Array = []

func _ready() -> void:
	# PASS lets the sandbox handle Ctrl+Click on unused hand space while child cards continue to own
	# their normal presses. Non-sandbox clicks still fall through to the board.
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(_layout)

func update_cards(cards: Array) -> void:
	var previous: Dictionary = {}
	for card: Button in _cards:
		previous[card.get_meta("hand_key")] = card
	var next: Array[Button] = []
	_data = cards
	for index in cards.size():
		var data: Dictionary = cards[index]
		# Unknown hands expose only position, never a private identity used as a lookup key.
		var key := "hidden:%d" % index if bool(data.get("hidden", false)) else "uid:%d" % int(data.get("uid", -index - 1))
		var fresh := not previous.has(key)
		var card: Button = Tile.new() if fresh else previous[key]
		previous.erase(key)
		card.set_meta("hand_key", key)
		card.set_meta("hand_index", index)
		card.configure(data)
		card.cost_outside = true
		card.playable = not bool(data.get("presentation_dimmed", false))
		card.selected = bool(data.get("presentation_selected", false))
		card.targetable = bool(data.get("presentation_targetable", false))
		if fresh:
			card.preview_requested.connect(func(face: Dictionary, at: Vector2) -> void: preview_requested.emit(face, at))
			card.hover_preview_requested.connect(func(face: Dictionary, at: Vector2) -> void: hover_preview_requested.emit(face, at))
			card.hover_preview_ended.connect(func() -> void: hover_preview_ended.emit())
			card.pressed.connect(func() -> void: card_pressed.emit(int(card.get_meta("hand_index"))))
			add_child(card)
		else:
			card.refresh_presentation()
		move_child(card, index)
		next.append(card)
	for card: Button in previous.values():
		remove_child(card)
		card.queue_free()
	_cards = next
	_layout()

func _layout() -> void:
	var edge := minf(Timing.HAND_EDGE, maxf(1, size.x - 12))
	var step := Timing.HAND_STEP * edge / Timing.HAND_EDGE
	for index in _cards.size():
		_cards[index].position = Vector2(0, index * step)
		_cards[index].size = Vector2.ONE * edge

func get_card_control(index: int) -> Button:
	return _cards[index] if index >= 0 and index < _cards.size() else null

func card_count() -> int:
	return _cards.size()
