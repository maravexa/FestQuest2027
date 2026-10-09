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
var _pending_presentation: Variant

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
	_click_preview = true
	_show_presentation(Adapter.presentation(card), at)

func show_elements_hover(card: Dictionary, at: Vector2) -> void:
	if card.is_empty() or bool(card.get("hidden", false)):
		hide_preview()
		return
	_touch_hand_index = int(card.get("presentation_hand_index", -1))
	queue_presentation(Adapter.presentation(card), at, true)

func queue_presentation(model: Variant, at: Vector2, immediate := false) -> void:
	if model == null or model.hidden or not hover_info_enabled():
		return
	_click_preview = false
	_pending_presentation = model
	_pending_pos = at
	_static_mode = false
	if _preview_visible or immediate:
		_show_pending()
	else:
		_hover_timer = 0.0

func show_presentation(model: Variant, at: Vector2) -> void:
	if model == null or model.hidden:
		hide_preview()
		return
	_click_preview = true
	_show_presentation(model, at)

func _process(delta: float) -> void:
	if _pending_presentation != null and not _preview_visible:
		_hover_timer += delta
		if _hover_timer >= HOVER_DELAY:
			_show_pending()
	else:
		super._process(delta)

func hide_elements_hover() -> void:
	if not _click_preview:
		hide_preview()

func hide_preview() -> void:
	_pending_presentation = null
	super.hide_preview()
	if _touch_close != null:
		_touch_close.hide()
		_touch_play.hide()

func queue_preview(card_instance: TCGCardInstance, hover_global_pos: Vector2, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true, immediate: bool = false) -> void:
	_pending_presentation = null
	_click_preview = false
	super.queue_preview(card_instance, hover_global_pos, is_hand_card, board_state, is_player, immediate)

func show_card_floating(card_instance: TCGCardInstance, hover_global_pos: Vector2) -> void:
	_pending_presentation = null
	_click_preview = true
	super.show_card_floating(card_instance, hover_global_pos)

func _show_pending() -> void:
	if _pending_presentation != null:
		var model: Variant = _pending_presentation
		var at := _pending_pos
		_pending_presentation = null
		_show_presentation(model, at)
		return
	super._show_pending()
	_after_preview_shown()

func _show_presentation(model: Variant, at: Vector2) -> void:
	_pending_presentation = null
	_pending_card = null
	_hover_timer = 0.0
	_apply_flank_widths()
	_creature_panel.update_presentation(model)
	_aura_panel_container.hide()
	_gear_panel_container.hide()
	_update_preview_size()
	_position_preview(at)
	_preview_panel.show()
	_preview_visible = true
	_after_preview_shown()

func _after_preview_shown() -> void:
	if input_passthrough:
		# Population can reveal scrolling/detail descendants after _ready(). Reapply
		# the board's click-through contract whenever a preview is shown.
		_make_preview_passthrough(_preview_panel)
	# Automatic previews must not steal hover from the source when screen clamping
	# places them underneath the cursor. Their wheel is routed below instead.
	_creature_panel._atk_ability_text.mouse_filter = Control.MOUSE_FILTER_STOP if _click_preview and not input_passthrough else Control.MOUSE_FILTER_IGNORE

func _position_preview(hovered_card_global_pos: Vector2) -> void:
	# Deliberate click/touch inspection remains centered. Automatic desktop hover
	# follows the shared TCG cursor-adjacent placement and flips at screen edges.
	if _click_preview or UITouch.is_touch_device():
		var viewport := get_viewport_rect().size
		if viewport.x < 10.0 or viewport.y < 10.0:
			return
		var panel_size := _preview_panel.size
		_preview_panel.position = (viewport - panel_size) * 0.5
	else:
		super._position_preview(hovered_card_global_pos)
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
