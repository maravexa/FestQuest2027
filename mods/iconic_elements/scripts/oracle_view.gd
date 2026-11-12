extends Control
signal closed
signal reveal_finished

const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const OracleWheel = preload("res://mods/iconic_elements/scripts/oracle_wheel.gd")
const OracleRewardCard = preload("res://mods/iconic_elements/scripts/oracle_reward_card.gd")
const AETHER_CYAN := Color("71f5ff")
const ELECTRUM_GOLD := Color("e8c45d")

var service = Oracle.new()
var catalog: RefCounted
var wheel: IconicElementsOracleWheel
var reward_card: IconicElementsOracleRewardCard
var _electrum_display: IconicElementsOracleRewardCard
var _pet_display: IconicElementsOracleRewardCard
var _title: Label
var _adaptive_split: BoxContainer
var _adaptive_scroll: ScrollContainer
var _wheel_holder: Control
var _adaptive_actions: BoxContainer
var _reward_columns: BoxContainer
var _fortune_label: Label
var _status: Label
var _reset_label: Label
var _action: Button
var _back_button: Button
var _preview: Control
var _fortune: Dictionary = {}
var _revealing := false
var _closed := false

func configure(source: RefCounted) -> void:
	catalog = source

func _ready() -> void:
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,_close)
	await gate.painted()
	if not is_inside_tree() or is_queued_for_deletion():return
	service.configure(catalog)
	if AV.private_enabled(): AudioMgr.require_original_sfx(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("080b12")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := Style.margin(self, 12, 16)
	_adaptive_scroll = ScrollContainer.new()
	_adaptive_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(_adaptive_scroll)
	var page := Style.column(_adaptive_scroll, 16)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_title = Style.label(page, "ORACLE", 42, AETHER_CYAN)
	_title.custom_minimum_size.y = maxf(64.0, ProfileBar.BAR_BOTTOM - 24.0)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var split := BoxContainer.new()
	_adaptive_split = split
	split.add_theme_constant_override("separation", 16)
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(split)

	_wheel_holder = Control.new()
	_wheel_holder.custom_minimum_size = Vector2(280, 360)
	_wheel_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wheel_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_wheel_holder.size_flags_stretch_ratio = 1.0
	split.add_child(_wheel_holder)
	wheel = OracleWheel.new()
	wheel.name = "OracleWheel"
	_wheel_holder.add_child(wheel)

	var right_panel := Style.panel(split, AETHER_CYAN.darkened(0.35), 14)
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.0
	var right := Style.column(right_panel, 10)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(content)
	var fortune_panel := Style.panel(content, AETHER_CYAN.darkened(0.28), 16)
	fortune_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fortune_panel.size_flags_stretch_ratio = 1.0
	var fortune_box := Style.column(fortune_panel, 7)
	fortune_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_fortune_label = Style.label(fortune_box, "", 23, AETHER_CYAN.lightened(0.72))
	_fortune_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fortune_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fortune_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fortune_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status = Style.label(fortune_box, "", 20, ELECTRUM_GOLD)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var reward_panel := Style.panel(content, AETHER_CYAN.darkened(0.35), 12)
	reward_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reward_panel.size_flags_stretch_ratio = 2.0
	_reward_columns = BoxContainer.new()
	_reward_columns.add_theme_constant_override("separation", 12)
	_reward_columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reward_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reward_panel.add_child(_reward_columns)
	_reward_columns.resized.connect(func() -> void: _fit_reward_displays.call_deferred())
	var electrum_column := _reward_column(_reward_columns, "ELECTRUM")
	_electrum_display = _reward_display(electrum_column, "ElectrumReward")
	_electrum_display.show_placeholder(ELECTRUM_GOLD)
	var card_column := _reward_column(_reward_columns, "CARD")
	reward_card = _reward_display(card_column, "RewardCard")
	reward_card.pressed.connect(_inspect_reward)
	var pet_column := _reward_column(_reward_columns, "PET")
	_pet_display = _reward_display(pet_column, "PetReward")
	_pet_display.pressed.connect(_inspect_pet)

	_reset_label = Style.label(right, "", 20, ELECTRUM_GOLD)
	_reset_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_update_reset_countdown()
	var reset_timer := Timer.new()
	reset_timer.wait_time = 1.0
	reset_timer.autostart = true
	reset_timer.timeout.connect(_update_reset_countdown)
	add_child(reset_timer)
	var actions := BoxContainer.new()
	_adaptive_actions = actions
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 12)
	right.add_child(actions)
	_action = Style.button(actions, "CONSULT ORACLE", _reveal, AETHER_CYAN, 52)
	_back_button = Style.button(actions, "BACK", _close, ExitButton.EXIT_RED, 52)
	ExitButton.attach_escape(self, _close)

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
	resized.connect(_adaptive_layout)
	_adaptive_layout.call_deferred()
	_fit_wheel.call_deferred()
	_fit_reward_displays.call_deferred()
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: closed.emit())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: closed.emit())
	ProfileMgr.profile_deleted.connect(func() -> void: closed.emit())

	gate.finish()

func _exit_tree() -> void:
	AV.cancel_owner(get_instance_id())

func _close() -> void:
	if _closed: return
	_closed = true
	AV.cancel_owner(get_instance_id())
	closed.emit()

func _reward_column(parent: Node, caption: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.name = caption.capitalize() + "Column"
	column.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.add_theme_constant_override("separation", 8)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.0
	parent.add_child(column)
	var heading := Style.label(column, caption, 20, Style.MUTED)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return column

func _reward_display(parent: Node, node_name: String) -> IconicElementsOracleRewardCard:
	var display := OracleRewardCard.new()
	display.name = node_name
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(display)
	display.resized.connect(func() -> void: _fit_reward_displays.call_deferred())
	return display

func _fit_reward_displays() -> void:
	if _electrum_display == null or reward_card == null or _pet_display == null:
		return
	var available := Vector2(INF, INF)
	for display: Control in [_electrum_display, reward_card, _pet_display]:
		available.x = minf(available.x, display.size.x)
		available.y = minf(available.y, display.size.y)
	var target_ratio := 5.0 / 7.0
	if available.x / maxf(1.0, available.y) > target_ratio:
		available.x = available.y * target_ratio
	else:
		available.y = available.x / target_ratio
	for display: IconicElementsOracleRewardCard in [_electrum_display, reward_card, _pet_display]:
		display.set_rect_size_override(available)

static func reset_countdown_text(unix_time := -1) -> String:
	var now := int(Time.get_unix_time_from_system()) if unix_time < 0 else unix_time
	var remaining := 86400 - posmod(now, 86400)
	var hours := remaining / 3600
	var minutes := remaining % 3600 / 60
	var seconds := remaining % 60
	return "One fortune per day · resets in %02d:%02d:%02d" % [hours, minutes, seconds]

func _update_reset_countdown() -> void:
	if _reset_label != null:
		_reset_label.text = reset_countdown_text()
	if _action != null and not _revealing and service.error.is_empty() and service.available() and _action.text == "VIEW CARD":
		_fortune = {}
		_clear_result()
		_fortune_label.text = "Ask the wheel to reveal today's fortune."
		_action.text = "CONSULT ORACLE"

func _fit_wheel() -> void:
	if wheel == null or not is_instance_valid(_wheel_holder):
		return
	var edge := maxf(1.0, minf(_wheel_holder.size.x, _wheel_holder.size.y))
	wheel.position = (_wheel_holder.size - Vector2.ONE * edge) * 0.5
	wheel.size = Vector2.ONE * edge

func _clear_result() -> void:
	reward_card.show_back()
	_electrum_display.show_placeholder(ELECTRUM_GOLD)
	_pet_display.show_placeholder(AETHER_CYAN)
	_status.text = ""

func _show_fortune(fortune: Dictionary) -> void:
	if fortune.is_empty() or int(fortune.get("element", 0)) not in range(1, 13):
		return
	var card: Dictionary = service.reward_card(str(fortune.card_id))
	var pet: Dictionary = service.reward_card(str(fortune.get("pet_id", "")))
	wheel.show_element(int(fortune.element))
	reward_card.reveal(card)
	_fortune_label.text = service.fortune_text(fortune)
	_electrum_display.show_electrum(int(fortune.get("electrum", 0)), CurrencyMgr.get_currency_definition(Oracle.CURRENCY_ID))
	if int(fortune.get("pet_battles", 0)) > 0 and not pet.is_empty():
		_pet_display.reveal_pet(pet)
	else:
		_pet_display.show_placeholder(AETHER_CYAN)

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
	AV.play_reel_cue("reel_loop", get_instance_id())
	wheel.spin_to(int(_fortune.element))
	await wheel.spin_finished
	if not is_inside_tree() or _closed:
		return
	_revealing = false
	AV.play_reel_cue("reel_stop", get_instance_id())
	_finished()
	AV.play_reel_cue("reel_settle", get_instance_id())
	reveal_finished.emit()

func _inspect_pet() -> void:
	if _fortune.is_empty() or _revealing: return
	var pet: Dictionary = service.reward_card(str(_fortune.get("pet_id", "")))
	if int(_fortune.get("pet_battles", 0)) > 0 and not pet.is_empty():
		_preview.show_elements_card(pet, _pet_display.get_global_rect().get_center())

func _inspect_reward() -> void:
	if _fortune.is_empty() or _revealing:
		return
	var card: Dictionary = service.reward_card(str(_fortune.get("card_id", "")))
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
	var card: Dictionary = service.reward_card(str(_fortune.get("card_id", "")))
	_status.text = "%s added to your collection." % str(card.get("name", "Card"))

func _adaptive_layout() -> void:
	if _adaptive_split == null: return
	var width := minf(size.x,get_viewport_rect().size.x)
	_adaptive_split.vertical = width < 840
	_reward_columns.vertical = width < 700
	_adaptive_actions.vertical = width < 500
	_wheel_holder.custom_minimum_size = Vector2(0,280 if width < 840 else 360)
	_adaptive_split.custom_minimum_size.y = 800 if width < 840 else 500
