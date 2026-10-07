extends CardPreviewController
## Reuses shared hover timing, screen clamping, settings, and lifecycle cleanup.
const ElementsDetail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
signal touch_play_requested(hand_index: int)
var _click_preview := false
## Match details remain inspectable while the board beneath accepts play and target clicks.
var input_passthrough := false
var _touch_hand_index := -1
var _touch_close: Button
var _touch_play: Button

func _ready() -> void:
	super._ready()
	if input_passthrough:
		_make_preview_passthrough(_preview_panel)
	if UITouch.is_touch_device():
		_touch_close = Button.new()
		_touch_close.text = "X"
		_touch_close.custom_minimum_size = Vector2(UITouch.MIN_TARGET_PX, UITouch.MIN_TARGET_PX)
		_touch_close.pressed.connect(hide_preview)
		_touch_close.z_index = 102
		add_child(_touch_close)
		_touch_play = Button.new()
		_touch_play.text = "PLAY"
		_touch_play.custom_minimum_size = Vector2(120, UITouch.MIN_TARGET_PX)
		_touch_play.pressed.connect(func() -> void:
			if _touch_hand_index >= 0:
				touch_play_requested.emit(_touch_hand_index)
			hide_preview())
		_touch_play.z_index = 102
		add_child(_touch_play)

func _make_preview_passthrough(node: Node) -> void:
	# The shared preview's outer containers ignore the mouse, but alternate detail
	# panels can contain interactive scroll/text descendants. A centred desktop
	# hover must never make the covered board squares unclickable.
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		_make_preview_passthrough(child)

func show_elements_card(card: Dictionary, at: Vector2) -> void:
	if card.is_empty() or bool(card.get("hidden", false)):
		hide_preview()
		return
	_touch_hand_index = int(card.get("presentation_hand_index", -1))
	show_card_floating(Adapter.make_instance(card.duplicate(true)), at)

func show_elements_hover(card: Dictionary, at: Vector2) -> void:
	if card.is_empty() or bool(card.get("hidden", false)):
		hide_preview()
		return
	_touch_hand_index = int(card.get("presentation_hand_index", -1))
	queue_preview(Adapter.make_instance(card.duplicate(true)), at, bool(card.get("presentation_in_hand", false)), null, true, true)

func hide_elements_hover() -> void:
	if not _click_preview:
		hide_preview()

func hide_preview() -> void:
	super.hide_preview()
	if _touch_close != null:
		_touch_close.hide()
		_touch_play.hide()

func queue_preview(card_instance: TCGCardInstance, hover_global_pos: Vector2, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true, immediate: bool = false) -> void:
	_click_preview = false
	super.queue_preview(card_instance, hover_global_pos, is_hand_card, board_state, is_player, immediate)

func show_card_floating(card_instance: TCGCardInstance, hover_global_pos: Vector2) -> void:
	_click_preview = true
	super.show_card_floating(card_instance, hover_global_pos)

func _show_pending() -> void:
	super._show_pending()
	if input_passthrough:
		# Population can reveal scrolling/detail descendants after _ready(). Reapply
		# the board's click-through contract whenever a preview is shown.
		_make_preview_passthrough(_preview_panel)
	# Automatic previews must not steal hover from the source when screen clamping
	# places them underneath the cursor. Their wheel is routed below instead.
	_creature_panel._atk_ability_text.mouse_filter = Control.MOUSE_FILTER_STOP if _click_preview and not input_passthrough else Control.MOUSE_FILTER_IGNORE

func _position_preview(hovered_card_global_pos: Vector2) -> void:
	# Deliberate click/touch inspection is a reading task, so it remains centered.
	# Desktop hover is part of targeting: pin it to the edge opposite the hovered
	# card so a detail panel never blankets the central creature field.
	var viewport := get_viewport_rect().size
	if viewport.x < 10.0 or viewport.y < 10.0:
		return
	var panel_size := _preview_panel.size
	var margin := 8.0
	if _click_preview or UITouch.is_touch_device():
		_preview_panel.position = (viewport - panel_size) * 0.5
	else:
		var on_left := hovered_card_global_pos.x >= viewport.x * 0.5
		var x := margin if on_left else viewport.x - panel_size.x - margin
		_preview_panel.position = Vector2(maxf(margin, x), clampf((viewport.y - panel_size.y) * 0.5, margin, maxf(margin, viewport.y - panel_size.y - margin)))
	if _touch_close != null:
		# The base controller calls this before it marks the preview visible, so
		# get_preview_rect() deliberately reports an empty rectangle at this point.
		# The panel's rect is already laid out and is the stable touch-control anchor.
		var rect := _preview_panel.get_global_rect()
		_touch_close.position = rect.position - Vector2(8, 8)
		_touch_play.position = Vector2(rect.get_center().x - _touch_play.custom_minimum_size.x * 0.5, rect.end.y + 10)
		_touch_close.show()
		_touch_play.visible = _touch_hand_index >= 0

func _input(event: InputEvent) -> void:
	if not _preview_visible or _static_mode:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		hide_preview()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	if _click_preview and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and not get_preview_rect().has_point(event.position):
		hide_preview()
		return
	if event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		return
	# Hover previews disappear when leaving their source card, so their wheel works
	# there. Click-open previews scroll only over the preview and leave browsers free.
	if _click_preview and not get_preview_rect().has_point(event.position):
		return
	_creature_panel.scroll_rules(1.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.0)
	get_viewport().set_input_as_handled()

func _create_detail_panel() -> CardDetailCreaturePanel:
	return ElementsDetail.new()

func _populate_aura_panel(_card: TCGCardInstance, _board_state: TCGBoardState, _is_player: bool, _is_hand: bool = false) -> void:
	# Original triggers and status are already rendered from the native match data.
	_aura_panel_container.hide()

func _populate_gear_slots(_card: TCGCardInstance) -> void:
	_gear_panel_container.hide()
