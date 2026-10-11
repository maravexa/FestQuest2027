extends Control
signal closed
signal reveal_finished

const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const OracleWheel = preload("res://mods/iconic_elements/scripts/oracle_wheel.gd")
const OracleRewardCard = preload("res://mods/iconic_elements/scripts/oracle_reward_card.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")

var service = Oracle.new()
var catalog: RefCounted
var wheel: IconicElementsOracleWheel
var reward_card: IconicElementsOracleRewardCard
var _stage: Control
var _result_panel: PanelContainer
var _element_icon: TextureRect
var _zodiac_icon: TextureRect
var _element_label: Label
var _zodiac_label: Label
var _electrum_label: Label
var _status: Label
var _action: Button
var _preview: Control
var _fortune: Dictionary = {}
var _revealing := false

func configure(source: RefCounted) -> void:
	catalog = source
	service.configure(source)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("080b12")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var body := Style.column(Style.margin(self, int(ProfileBar.BAR_BOTTOM + 16)), 10)
	var heading := Style.label(body, "ORACLE", 46, MenuStyle.MOD_ORANGE)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage = Control.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.custom_minimum_size = Vector2(320, 300)
	body.add_child(_stage)
	wheel = OracleWheel.new()
	wheel.name = "OracleWheel"
	_stage.add_child(wheel)
	_result_panel = Style.panel(_stage, Color("8d7440"), 14)
	_result_panel.name = "FortunePanel"
	var result := Style.column(_result_panel, 6)
	var caption := Style.label(result, "TODAY'S FORTUNE", 18, Style.GOLD)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reward_card = OracleRewardCard.new()
	reward_card.name = "RewardCard"
	reward_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reward_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reward_card.pressed.connect(_inspect_reward)
	result.add_child(reward_card)
	var signs := HBoxContainer.new()
	signs.alignment = BoxContainer.ALIGNMENT_CENTER
	signs.add_theme_constant_override("separation", 10)
	result.add_child(signs)
	_element_icon = _result_icon(signs)
	_element_label = Style.label(signs, "?", 18, Color.WHITE)
	_zodiac_icon = _result_icon(signs)
	_zodiac_label = Style.label(signs, "?", 18, Color.WHITE)
	_electrum_label = Style.label(result, "", 17, Style.GOLD)
	_electrum_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status = Style.label(body, "", 21, Style.GOLD)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var reset := Style.label(body, "One fortune per day. Resets at 00:00 UTC.", 17, Style.MUTED)
	reset.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 20)
	body.add_child(actions)
	_action = Style.button(actions, "CONSULT ORACLE", _reveal, Style.GOLD, 56)
	Style.button(actions, "BACK", func() -> void: closed.emit(), Style.MUTED, 56)
	_preview = Preview.new()
	add_child(_preview)
	var setup_error: String = service.error
	if setup_error.is_empty():
		_fortune = service.current_fortune()
	else:
		service.error = setup_error
	if not service.error.is_empty():
		_status.text = service.error
		_action.disabled = true
	elif not service.available():
		_finished()
	else:
		_clear_result()
		_status.text = "Ask the wheel to reveal today's element and card."
	_stage.resized.connect(_fit)
	resized.connect(_fit)
	_fit.call_deferred()
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: closed.emit())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: closed.emit())
	ProfileMgr.profile_deleted.connect(func() -> void: closed.emit())

func _result_icon(parent: Node) -> TextureRect:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(34, 34)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)
	return icon

func _fit() -> void:
	if wheel == null or not is_instance_valid(_stage):
		return
	var available := _stage.size
	if available.x >= available.y * 1.28:
		var wheel_edge := minf(available.y, available.x * 0.66)
		var panel_width := clampf(wheel_edge * 0.52, 190.0, minf(310.0, available.x - wheel_edge - 16.0))
		var total_width := wheel_edge + panel_width + 20.0
		var start_x := maxf(0.0, (available.x - total_width) * 0.5)
		wheel.position = Vector2(start_x, (available.y - wheel_edge) * 0.5)
		wheel.size = Vector2.ONE * wheel_edge
		_result_panel.position = Vector2(start_x + wheel_edge + 20.0, maxf(0.0, (available.y - wheel_edge * 0.88) * 0.5))
		_result_panel.size = Vector2(panel_width, minf(available.y, wheel_edge * 0.88))
	else:
		var wheel_edge := minf(available.x, available.y * 0.62)
		wheel.position = Vector2((available.x - wheel_edge) * 0.5, 0)
		wheel.size = Vector2.ONE * wheel_edge
		_result_panel.position = Vector2(maxf(0.0, (available.x - minf(300.0, available.x)) * 0.5), wheel_edge + 8.0)
		_result_panel.size = Vector2(minf(300.0, available.x), maxf(190.0, available.y - wheel_edge - 8.0))

func _clear_result() -> void:
	reward_card.show_back()
	_element_icon.texture = null
	_zodiac_icon.texture = null
	_element_label.text = "?"
	_zodiac_label.text = "?"
	_electrum_label.text = ""

func _show_fortune(fortune: Dictionary) -> void:
	if fortune.is_empty() or int(fortune.get("element", 0)) not in range(1, 13):
		return
	var element := int(fortune.element)
	var card: Dictionary = catalog.cards.get(str(fortune.card_id), {})
	wheel.show_element(element)
	reward_card.reveal(card)
	_element_icon.texture = load("res://mods/iconic_elements/assets/quanta/%d.svg" % element)
	_element_label.text = str(catalog.ELEMENTS[element])
	_element_label.add_theme_color_override("font_color", Adapter.element_text_color(element))
	var zodiac: String = Oracle.ZODIAC[element]
	_zodiac_icon.texture = load("res://mods/iconic_elements/assets/zodiac/%s.svg" % zodiac.to_lower())
	_zodiac_label.text = zodiac
	_zodiac_label.add_theme_color_override("font_color", Adapter.element_text_color(element))
	_electrum_label.text = "+%d Electrum" % int(fortune.get("electrum", 0))

func _reveal() -> void:
	if _revealing or not service.is_current() or wheel.spinning:
		return
	if not service.error.is_empty():
		_status.text = service.error
		return
	if not service.available():
		_inspect_reward()
		return
	var result: Dictionary = service.claim()
	if not result.get("ok", false):
		_status.text = str(result.get("error", "Oracle could not save your fortune."))
		return
	_fortune = result.fortune
	_revealing = true
	_action.disabled = true
	_clear_result()
	_status.text = "The wheel is turning…"
	wheel.spin_to(int(_fortune.element))
	await wheel.spin_finished
	if not is_inside_tree():
		return
	_revealing = false
	_finished()
	reveal_finished.emit()

func _inspect_reward() -> void:
	if _fortune.is_empty() or _revealing:
		return
	var card: Dictionary = catalog.cards.get(str(_fortune.get("card_id", "")), {})
	if not card.is_empty():
		_preview.show_elements_card(card, reward_card.get_global_rect().get_center())

func _finished() -> void:
	if not is_inside_tree() or not service.is_current():
		return
	_action.disabled = false
	_fortune = service.current_fortune()
	if not service.error.is_empty():
		_status.text = service.error
		_action.text = "RETRY"
		return
	if service.available():
		_action.text = "RETRY"
		return
	_show_fortune(_fortune)
	_action.text = "VIEW CARD"
	var card: Dictionary = catalog.cards.get(str(_fortune.get("card_id", "")), {})
	_status.text = "%s added to your collection." % str(card.get("name", "Card"))
