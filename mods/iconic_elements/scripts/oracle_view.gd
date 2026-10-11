extends Control
signal closed
signal reveal_finished

const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const OracleWheel = preload("res://mods/iconic_elements/scripts/oracle_wheel.gd")
const OracleRewardCard = preload("res://mods/iconic_elements/scripts/oracle_reward_card.gd")
const ORACLE_BLUE := Color("61a9e8")

var service = Oracle.new()
var catalog: RefCounted
var wheel: IconicElementsOracleWheel
var reward_card: IconicElementsOracleRewardCard
var _wheel_holder: Control
var _fortune_label: Label
var _electrum_value: Label
var _pet_value: Label
var _card_value: Label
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
	var margin := Style.margin(self, int(ProfileBar.BAR_BOTTOM + 12), 16)
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 16)
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(split)

	var wheel_panel := Style.panel(split, Color("304c72"), 8)
	wheel_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wheel_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wheel_panel.size_flags_stretch_ratio = 1.0
	_wheel_holder = Control.new()
	_wheel_holder.custom_minimum_size = Vector2(280, 360)
	wheel_panel.add_child(_wheel_holder)
	wheel = OracleWheel.new()
	wheel.name = "OracleWheel"
	_wheel_holder.add_child(wheel)

	var right_panel := Style.panel(split, Color("304c72"), 14)
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.0
	var right := Style.column(right_panel, 10)
	var heading := Style.label(right, "ORACLE", 42, ORACLE_BLUE)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(content)
	var fortune_panel := Style.panel(content, Color("426d9c"), 16)
	fortune_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fortune_panel.size_flags_stretch_ratio = 1.0
	var fortune_box := Style.column(fortune_panel, 7)
	fortune_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_fortune_label = Style.label(fortune_box, "", 23, Color("dcecff"))
	_fortune_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fortune_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fortune_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fortune_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status = Style.label(fortune_box, "", 16, Style.GOLD)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var reward_panel := Style.panel(content, Color("8d7440"), 12)
	reward_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reward_panel.size_flags_stretch_ratio = 2.0
	var reward_split := HBoxContainer.new()
	reward_split.add_theme_constant_override("separation", 12)
	reward_panel.add_child(reward_split)
	reward_card = OracleRewardCard.new()
	reward_card.name = "RewardCard"
	reward_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reward_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reward_card.size_flags_stretch_ratio = 1.0
	reward_card.pressed.connect(_inspect_reward)
	reward_split.add_child(reward_card)
	var details := VBoxContainer.new()
	details.alignment = BoxContainer.ALIGNMENT_CENTER
	details.add_theme_constant_override("separation", 18)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.size_flags_stretch_ratio = 1.0
	reward_split.add_child(details)
	_electrum_value = _detail(details, "ELECTRUM BONUS")
	_pet_value = _detail(details, "PET")
	_card_value = _detail(details, "CARD")

	var reset := Style.label(right, "One fortune per day · resets at 00:00 UTC", 15, Style.MUTED)
	reset.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 12)
	right.add_child(actions)
	_action = Style.button(actions, "CONSULT ORACLE", _reveal, ORACLE_BLUE, 52)
	Style.button(actions, "BACK", func() -> void: closed.emit(), Style.MUTED, 52)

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
		_fortune_label.text = "Ask the wheel to reveal today's fortune."
	_wheel_holder.resized.connect(_fit_wheel)
	_fit_wheel.call_deferred()
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: closed.emit())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: closed.emit())
	ProfileMgr.profile_deleted.connect(func() -> void: closed.emit())

func _detail(parent: Node, caption: String) -> Label:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	parent.add_child(box)
	var heading := Style.label(box, caption, 15, Style.MUTED)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var value := Style.label(box, "—", 22, Color.WHITE)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return value

func _fit_wheel() -> void:
	if wheel == null or not is_instance_valid(_wheel_holder):
		return
	var edge := maxf(1.0, minf(_wheel_holder.size.x, _wheel_holder.size.y))
	wheel.position = (_wheel_holder.size - Vector2.ONE * edge) * 0.5
	wheel.size = Vector2.ONE * edge

func _clear_result() -> void:
	reward_card.show_back()
	_electrum_value.text = "—"
	_pet_value.text = "—"
	_card_value.text = "—"
	_status.text = ""

func _show_fortune(fortune: Dictionary) -> void:
	if fortune.is_empty() or int(fortune.get("element", 0)) not in range(1, 13):
		return
	var card: Dictionary = catalog.cards.get(str(fortune.card_id), {})
	wheel.show_element(int(fortune.element))
	reward_card.reveal(card)
	_fortune_label.text = service.fortune_text(fortune)
	_electrum_value.text = "+%d" % int(fortune.get("electrum", 0))
	_pet_value.text = "???" if int(fortune.get("pet_battles", 0)) > 0 else "—"
	_card_value.text = str(card.get("name", "Card"))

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
	_fortune_label.text = "The wheel is turning…"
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
