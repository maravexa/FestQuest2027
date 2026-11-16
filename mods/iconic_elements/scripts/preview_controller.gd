extends CardPreviewController
## Reuses shared hover timing, screen clamping, settings, and lifecycle cleanup.
const ElementsDetail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var _click_preview := false
var _touch_dismiss_until := 0
## Match details remain inspectable while the board beneath accepts play and target clicks.
var input_passthrough := false
var _pending_presentation: Variant

func _ready() -> void:
	super._ready()
	if input_passthrough:
		_make_preview_passthrough(_preview_panel)

func _make_preview_passthrough(node: Node) -> void:
	# The shared preview's outer containers ignore the mouse, but alternate detail
	# panels can contain interactive scroll/text descendants. A floating detail
	# must never make the covered board squares unclickable.
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		_make_preview_passthrough(child)

func show_elements_card(card: Dictionary, at: Vector2) -> void:
	if card.is_empty() or bool(card.get("hidden", false)):
		hide_preview()
		return
	_click_preview = true
	_show_presentation(Adapter.presentation(card), at)

func show_elements_hover(card: Dictionary, at: Vector2) -> void:
	if card.is_empty() or bool(card.get("hidden", false)):
		hide_preview()
		return
	queue_presentation(Adapter.presentation(card), at, true)

func queue_presentation(model: Variant, at: Vector2, immediate := false) -> void:
	if model == null or model.hidden or not hover_info_enabled():
		return
	_click_preview = false
	_pending_presentation = model
	preload("res://shared/ui/overlay_host.gd").own(_preview_panel, false, self, true)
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
	if match_context and not hover_info_enabled():
		hide_preview()
		return
	_pending_pos = at
	_pending_presentation = null
	_pending_card = null
	_hover_timer = 0.0
	_apply_flank_widths()
	_creature_panel.update_presentation(model)
	var effects: Array[Dictionary] = []
	if show_match_status(): effects.assign(model.inspection_effects)
	populate_inspection_effects(effects)
	_gear_panel_container.hide()
	var element := int(model.payload.get("element", 0))
	var flank_style := Adapter.panel_style(Adapter.card_surface(element), Adapter.element_text_color(element), 6)
	flank_style.content_margin_left = 10
	flank_style.content_margin_right = 10
	_aura_panel_container.add_theme_stylebox_override("panel", flank_style)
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
	set_inspection_interactive(_click_preview and not input_passthrough)
	# Automatic previews must not steal hover from the source when screen clamping
	# places them underneath the cursor. Their wheel is routed below instead.
	_creature_panel._atk_ability_text.mouse_filter = Control.MOUSE_FILTER_STOP if _click_preview and not input_passthrough else Control.MOUSE_FILTER_IGNORE

func _position_preview(hovered_card_global_pos: Vector2) -> void:
	# Deliberate browser-style inspection remains centered. Desktop hover and a
	# held touch share the cursor/finger-adjacent placement and edge flipping.
	if _click_preview and not match_context:
		var viewport := get_viewport_rect().size
		if viewport.x < 10.0 or viewport.y < 10.0:
			return
		var panel_size := _preview_panel.size
		_preview_panel.position = (viewport - panel_size) * 0.5
	else:
		super._position_preview(hovered_card_global_pos)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not _click_preview and _preview_panel != null:
		hide_preview()

func _input(event: InputEvent) -> void:
	if event is InputEventPanGesture:
		super._input(event)
		return
	if event is InputEventMouse and event.device == -1 and not input_passthrough and ((_preview_visible and _click_preview) or Time.get_ticks_msec() < _touch_dismiss_until):
		get_viewport().set_input_as_handled()
		return
	if not _preview_visible or _static_mode:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		hide_preview()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch and event.pressed and _click_preview and not input_passthrough:
		if not get_preview_rect().has_point(event.position):
			_touch_dismiss_until = Time.get_ticks_msec() + 250
			hide_preview()
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	if _click_preview and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and not get_preview_rect().has_point(event.position):
		hide_preview()
		if not input_passthrough: get_viewport().set_input_as_handled()
		return
	if event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		return
	# Click-open previews scroll only over the preview and leave browsers free.
	if _click_preview and not get_preview_rect().has_point(event.position):
		return
	var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.0
	if not scroll_inspection(direction, event.position):
		# Hover cards remain mouse-passive, but their source can route wheel input
		# here. The shared primary-scroll helper requires click inspection ownership.
		_creature_panel.scroll_rules(direction)
	get_viewport().set_input_as_handled()

func _create_detail_panel() -> CardDetailCreaturePanel:
	return ElementsDetail.new()

func _populate_aura_panel(_card: TCGCardInstance, _board_state: TCGBoardState, _is_player: bool, _is_hand: bool = false) -> void:
	# Original triggers and status are already rendered from the native match data.
	_aura_panel_container.hide()

func _populate_gear_slots(_card: TCGCardInstance) -> void:
	_gear_panel_container.hide()

func _uses_key_value_effects() -> bool:
	return true
