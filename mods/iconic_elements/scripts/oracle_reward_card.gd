class_name IconicElementsOracleRewardCard
extends Control
## Face-down/revealed card used by the dedicated Oracle composition.

signal pressed

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const CurrencySymbol = preload("res://shared/ui/currency_symbol.gd")
const GOLD := Color("e8c45d")
const AETHER_CYAN := Color("71f5ff")

enum DisplayMode { CARD_BACK, CARD, PET, ELECTRUM, PLACEHOLDER }

var face_up := false
var card: Dictionary = {}
var _art: Texture2D
var _quanta: Texture2D
var _mode := DisplayMode.CARD_BACK
var _electrum := 0
var _placeholder_border := AETHER_CYAN
var _rect_size_override := Vector2.ZERO
var _currency_symbol: Control

func _ready() -> void:
	custom_minimum_size = Vector2(170, 238)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	resized.connect(queue_redraw)
	queue_redraw()

func show_back() -> void:
	_mode = DisplayMode.CARD_BACK
	_hide_currency_symbol()
	face_up = false
	card = {}
	_art = null
	_quanta = null
	tooltip_text = "Face-down Oracle reward"
	queue_redraw()

func reveal(value: Dictionary) -> void:
	_mode = DisplayMode.CARD
	_hide_currency_symbol()
	_set_card(value)
	tooltip_text = str(card.get("name", "Oracle reward"))
	queue_redraw()

func reveal_pet(value: Dictionary) -> void:
	_mode = DisplayMode.PET
	_hide_currency_symbol()
	_set_card(value)
	tooltip_text = str(card.get("name", "Oracle pet"))
	queue_redraw()

func show_electrum(value: int, definition: Dictionary) -> void:
	_mode = DisplayMode.ELECTRUM
	_electrum = maxi(0, value)
	face_up = true
	card = {}
	_art = null
	_quanta = null
	tooltip_text = "%d Electrum" % _electrum
	if _currency_symbol == null:
		_currency_symbol = CurrencySymbol.new()
		_currency_symbol.name = "ElectrumSymbol"
		add_child(_currency_symbol)
	_currency_symbol.configure(definition)
	_currency_symbol.visible = true
	_layout_currency_symbol()
	queue_redraw()

func show_placeholder(border := AETHER_CYAN) -> void:
	_mode = DisplayMode.PLACEHOLDER
	_hide_currency_symbol()
	_placeholder_border = border
	face_up = false
	card = {}
	_art = null
	_quanta = null
	tooltip_text = "Oracle reward not yet revealed"
	queue_redraw()

func _set_card(value: Dictionary) -> void:
	card = value.duplicate(true)
	face_up = not card.is_empty()
	_art = Adapter.focused_card_art(card, 1.0) if face_up else null
	_quanta = load("res://mods/iconic_elements/assets/quanta/%d.svg" % int(card.get("element", 0))) as Texture2D if face_up else null

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse and event.device == -1:
		accept_event()
		return
	if not face_up:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pressed.emit()
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		pressed.emit()
		accept_event()

func _draw() -> void:
	var bounds := _card_rect()
	match _mode:
		DisplayMode.CARD:
			_draw_front(bounds, false)
		DisplayMode.PET:
			_draw_front(bounds, false)
		DisplayMode.ELECTRUM:
			_draw_electrum(bounds)
		DisplayMode.PLACEHOLDER:
			_draw_placeholder(bounds)
		_:
			_draw_back(bounds)

func set_rect_size_override(value: Vector2) -> void:
	if _rect_size_override.is_equal_approx(value):
		return
	_rect_size_override = value
	_layout_currency_symbol()
	queue_redraw()

func display_border_color() -> Color:
	match _mode:
		DisplayMode.CARD, DisplayMode.PET:
			return Adapter.element_text_color(int(card.get("element", 0)))
		DisplayMode.ELECTRUM:
			return GOLD
		DisplayMode.PLACEHOLDER:
			return _placeholder_border
		_:
			return GOLD

func _card_rect() -> Rect2:
	var target_ratio := 5.0 / 7.0
	var card_size := _rect_size_override if _rect_size_override.x > 0.0 and _rect_size_override.y > 0.0 else size
	if card_size.x / maxf(1.0, card_size.y) > target_ratio:
		card_size.x = card_size.y * target_ratio
	else:
		card_size.y = card_size.x / target_ratio
	return Rect2((size - card_size) * 0.5, card_size).grow(-3.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_currency_symbol()

func _hide_currency_symbol() -> void:
	if _currency_symbol != null:
		_currency_symbol.visible = false

func _layout_currency_symbol() -> void:
	if _currency_symbol == null:
		return
	var bounds := _card_rect()
	var diameter := minf(bounds.size.x, bounds.size.y) * 0.54
	var center := bounds.get_center() - Vector2(0, bounds.size.y * 0.08)
	_currency_symbol.position = center - Vector2.ONE * diameter * 0.5
	_currency_symbol.size = Vector2.ONE * diameter

func _draw_back(bounds: Rect2) -> void:
	draw_style_box(_box(Color("8d4938"), GOLD, 5.0), bounds)
	var inset := bounds.grow(-bounds.size.x * 0.09)
	draw_rect(inset, Color("a85b49"), true)
	draw_rect(inset, Color("e8b899"), false, 2.0)
	var center := inset.get_center()
	var span := inset.size.x * 0.28
	# Mirrored branching marks echo the original card back without copying its raster art.
	for direction in [-1.0, 1.0]:
		var root := center + Vector2(0, direction * inset.size.y * 0.35)
		var trunk := center + Vector2(0, direction * inset.size.y * 0.08)
		draw_line(root, trunk, Color("e8b899"), 4.0, true)
		for side in [-1.0, 1.0]:
			draw_line(trunk, trunk + Vector2(side * span, direction * span * 0.75), Color("e8b899"), 4.0, true)
	draw_circle(center, bounds.size.x * 0.07, Color("d7a482"))

func _draw_front(bounds: Rect2, conceal_identity: bool) -> void:
	var element := int(card.get("element", 0))
	var accent := Adapter.element_text_color(element)
	draw_style_box(_box(Color("121521"), accent, 5.0), bounds)
	var pad := bounds.size.x * 0.055
	var title_height := bounds.size.y * 0.12
	var title_rect := Rect2(bounds.position + Vector2(pad, pad), Vector2(bounds.size.x - pad * 2.0, title_height))
	var title_bg:=Adapter.title_surface(int(card.get("element",0)))
	draw_rect(title_rect, title_bg, true)
	var font := ThemeDB.fallback_font
	var font_size := clampi(roundi(bounds.size.x * 0.09), 13, 22)
	var title := "???" if conceal_identity else str(card.get("name", "Card"))
	draw_string(font, title_rect.position + Vector2(0, title_rect.size.y * 0.72), title, HORIZONTAL_ALIGNMENT_CENTER, title_rect.size.x, font_size, Adapter.title_color(title_bg,accent))
	var art_rect := Rect2(bounds.position + Vector2(pad, pad + title_height + 3.0), Vector2(bounds.size.x - pad * 2.0, bounds.size.x - pad * 2.0))
	if _art != null:
		draw_texture_rect(_art, art_rect, false)
	else:
		draw_rect(art_rect, Adapter.element_color(element).darkened(0.5), true)
	draw_rect(art_rect, accent.darkened(0.25), false, 2.0)
	var footer := Rect2(Vector2(art_rect.position.x, art_rect.end.y + 4.0), Vector2(art_rect.size.x, maxf(0.0, bounds.end.y - art_rect.end.y - pad - 4.0)))
	draw_rect(footer, Color(0.035, 0.04, 0.055, 0.93), true)
	var orb_edge := minf(footer.size.y * 0.66, footer.size.x * 0.18)
	if _quanta != null:
		draw_texture_rect(_quanta, Rect2(footer.position + Vector2(5.0, (footer.size.y - orb_edge) * 0.5), Vector2.ONE * orb_edge), false)
	var kind := "Pet" if conceal_identity else str(card.get("kind", "card")).capitalize()
	draw_string(font, footer.position + Vector2(orb_edge + 10.0, footer.size.y * 0.63), kind, HORIZONTAL_ALIGNMENT_LEFT, footer.size.x - orb_edge - 14.0, maxi(12, font_size - 2), Color("d7dbe7"))

func _draw_electrum(bounds: Rect2) -> void:
	draw_style_box(_box(Color("121521"), GOLD, 5.0), bounds)
	var font := ThemeDB.fallback_font
	var value_size := clampi(roundi(bounds.size.x * 0.17), 22, 38)
	draw_string(font, Vector2(bounds.position.x, bounds.end.y - bounds.size.y * 0.14), "+%d" % _electrum, HORIZONTAL_ALIGNMENT_CENTER, bounds.size.x, value_size, GOLD)

func _draw_placeholder(bounds: Rect2) -> void:
	draw_style_box(_box(Color("121521"), _placeholder_border, 5.0), bounds)
	var font_size := clampi(roundi(bounds.size.x * 0.18), 22, 38)
	draw_string(ThemeDB.fallback_font, bounds.position + Vector2(0, bounds.size.y * 0.54), "—", HORIZONTAL_ALIGNMENT_CENTER, bounds.size.x, font_size, Color("aeb7c9"))

func _box(background: Color, border: Color, radius: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(roundi(radius))
	return style
