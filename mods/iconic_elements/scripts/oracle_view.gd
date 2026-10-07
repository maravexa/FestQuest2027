extends Control
signal closed
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Symbols = preload("res://shared/ui/element_symbols.gd")
const Style = preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")

var service = Oracle.new()
var catalog: RefCounted
var machine: SlotMachineController
var _status: Label
var _action: Button
var _preview: Control
var _fortune: Dictionary = {}
var _cycle_element := 1

func configure(source: RefCounted) -> void:
	catalog = source
	service.configure(source)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("080b12")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var body := Style.column(Style.margin(self, int(ProfileBar.BAR_BOTTOM + 24)), 18)
	var heading := Style.label(body, "ORACLE", 48, MenuStyle.MOD_ORANGE)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(space)
	machine = SlotMachineController.new()
	machine.show_header = false
	machine.status_text_override = "TODAY'S FORTUNE"
	machine.show_spin_button = false
	machine.spin_count_override = 1
	machine.payout_guard = service.is_current
	machine.custom_spin_provider = _claim_spin
	machine.reel_face_provider = _cycle_face
	machine.reward_card_texture = func(card: CardDefinition) -> Texture2D: return Adapter.card_art(card.get_meta("iconic_elements", {}))
	machine.reward_card_color = func(card: CardDefinition) -> Color: return Adapter.element_text_color(int(card.get_meta("iconic_elements", {}).get("element", 0)))
	machine.finished.connect(_finished)
	body.add_child(machine)
	_status = Style.label(body, "", 23, Style.GOLD)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var reset := Style.label(body, "One fortune per day. Resets at 00:00 UTC.", 18, Style.MUTED)
	reset.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bottom_space := Control.new()
	bottom_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(bottom_space)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 20)
	body.add_child(actions)
	_action = Style.button(actions, "REVEAL FORTUNE", _reveal, Style.GOLD, 58)
	Style.button(actions, "BACK", func() -> void: closed.emit(), Style.MUTED, 58)
	_preview = Preview.new()
	add_child(_preview)
	var pool: Array[CardDefinition] = []
	for id: String in service.eligible_cards(1, false):
		pool.append(service.collection.card_definition(id))
	machine.configure(pool, 0)
	var setup_error: String = service.error
	if setup_error.is_empty():
		_fortune = service.current_fortune()
	else:
		service.error = setup_error
	if not service.error.is_empty():
		_status.text = service.error
		_action.disabled = true
	elif not service.available():
		machine.show_faces(_faces(_fortune))
		_finished()
	else:
		_status.text = "Reveal an element, its zodiac sign, and your card reward."
	resized.connect(_fit)
	_fit.call_deferred()
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: closed.emit())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: closed.emit())
	ProfileMgr.profile_deleted.connect(func() -> void: closed.emit())

func _fit() -> void:
	if machine != null:
		var available := Vector2(maxf(320, size.x - 100), maxf(200, size.y - ProfileBar.BAR_BOTTOM - 300))
		machine.set_reel_scale(clampf(minf(available.x / SlotMachineController.natural_width(), available.y / SlotMachineController.natural_height(false)), 0.5, 2.6))

func _symbol_face(element: int, zodiac: bool) -> Dictionary:
	var name: String = Oracle.ZODIAC[element] if zodiac else str(catalog.ELEMENTS[element])
	var texture: Texture2D = load("res://mods/iconic_elements/assets/zodiac/%s.svg" % name.to_lower()) if zodiac else Symbols.texture("openetg", element)
	return {"texture": texture, "name": name, "color": Adapter.element_text_color(element), "background": Color("121521")}

func _cycle_face(index: int) -> Variant:
	if index == 0:
		_cycle_element = randi_range(1, 12)
		return _symbol_face(_cycle_element, false)
	if index == 1:
		return _symbol_face(_cycle_element, true)
	var ids := service.eligible_cards(_cycle_element, false)
	return service.collection.card_definition(ids.pick_random()) if not ids.is_empty() else null

func _faces(fortune: Dictionary) -> Array:
	if fortune.is_empty() or int(fortune.get("element", 0)) < 1:
		return []
	var element := int(fortune.element)
	return [_symbol_face(element, false), _symbol_face(element, true), service.collection.card_definition(str(fortune.card_id))]

func _claim_spin() -> Dictionary:
	var result: Dictionary = service.claim()
	if not result.get("ok", false):
		_status.text = str(result.get("error", "Oracle could not save your fortune."))
		return {}
	_fortune = result.fortune
	# Award is already committed together with its day receipt. The machine only reveals it.
	return {"faces": _faces(_fortune), "card": service.collection.card_definition(str(_fortune.card_id))}

func _reveal() -> void:
	if not service.is_current() or machine.is_spinning():
		return
	var can_claim: bool = service.available()
	if not service.error.is_empty():
		_status.text = service.error
		return
	if not can_claim:
		if not _fortune.is_empty():
			_preview.show_elements_card(catalog.cards[str(_fortune.card_id)], get_global_mouse_position())
		return
	if not machine.has_spins_remaining():
		var pool: Array[CardDefinition] = []
		for id: String in service.eligible_cards(1, false):
			pool.append(service.collection.card_definition(id))
		machine.configure(pool, 0)
	_action.disabled = true
	_status.text = "Revealing your fortune…"
	machine.spin_all()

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
	if not service.error.is_empty():
		_status.text = service.error
		_action.text = "RETRY"
		return
	machine.show_faces(_faces(_fortune))
	_action.text = "VIEW CARD"
	var card: Dictionary = catalog.cards.get(str(_fortune.get("card_id", "")), {})
	_status.text = "%s added to your collection. +%d Electrum." % [str(card.get("name", "Card")), int(_fortune.get("electrum", 0))]
