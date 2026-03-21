## HandCard — a card in the player's hand (different display from board slot).
class_name HandCard
extends PanelContainer

signal hand_card_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)

var hand_index: int = -1
var _card: TCGCardInstance = null
var _dimmed: bool = false
var _selected: bool = false

var _base_style: StyleBoxFlat = null
var _rarity_bar: Panel = null
var _art_rect: TextureRect = null
var _name_label: Label = null
var _class_label: Label = null
var _info_label: Label = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)

func _build_ui() -> void:
	custom_minimum_size = Vector2(120, 80)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = Color("#2A2A3E")
	_base_style.set_border_width_all(1)
	_base_style.border_color = Color("#444466")
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(4)
	add_theme_stylebox_override("panel", _base_style)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 3)
	add_child(hbox)

	# Rarity left border bar
	_rarity_bar = Panel.new()
	_rarity_bar.custom_minimum_size = Vector2(3, 0)
	_rarity_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar_style: StyleBoxFlat = StyleBoxFlat.new()
	bar_style.bg_color = Color("#22AA22")
	_rarity_bar.add_theme_stylebox_override("panel", bar_style)
	hbox.add_child(_rarity_bar)

	# Small card art thumbnail
	_art_rect = TextureRect.new()
	_art_rect.custom_minimum_size = Vector2(40, 28)
	_art_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.visible = false
	hbox.add_child(_art_rect)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 1)
	hbox.add_child(vbox)

	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", 10)
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vbox.add_child(_name_label)

	_class_label = Label.new()
	_class_label.add_theme_font_size_override("font_size", 8)
	vbox.add_child(_class_label)

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 9)
	_info_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_info_label)

func setup(card: TCGCardInstance, index: int) -> void:
	_card = card
	hand_index = index
	if card == null:
		return

	_name_label.text = card.definition.card_name

	# Class badge
	var class_names: Array[String] = ["ICON", "MINION", "GEAR", "SPECIAL"]
	var cls: String = class_names[card.definition.card_class] if card.definition.card_class < class_names.size() else "?"
	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
	_class_label.text = cls
	_class_label.add_theme_color_override("font_color", guild_color)

	# Guild background tint
	_base_style.bg_color = Color("#2A2A3E").lerp(guild_color, 0.1)

	# Info line
	match card.definition.card_class:
		Constants.CardClass.ICON, Constants.CardClass.MINION:
			_info_label.text = "♥%d ⚔%d 🛡%d ⚡%d [%d]" % [
				card.definition.hp, card.definition.attack,
				card.definition.defense, card.definition.speed,
				card.get_spawn_cost()
			]
		Constants.CardClass.GEAR:
			var subtype: String = card.definition.subclass if not card.definition.subclass.is_empty() else "Gear"
			_info_label.text = subtype
		Constants.CardClass.SPECIAL:
			_info_label.text = "Special"

	# Rarity border
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#22AA22"))
	var bar_style: StyleBoxFlat = _rarity_bar.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	bar_style.bg_color = rarity_color
	_rarity_bar.add_theme_stylebox_override("panel", bar_style)

	# Card art thumbnail
	var texture: Texture2D = CardDatabase.get_card_texture(card.definition.id)
	if texture:
		_art_rect.texture = texture
		_art_rect.visible = true
	else:
		_art_rect.visible = false

func set_dimmed(dimmed: bool) -> void:
	_dimmed = dimmed
	modulate = Color(0.5, 0.5, 0.5, 0.7) if dimmed else Color.WHITE

func set_selected(selected: bool) -> void:
	_selected = selected
	if selected:
		_base_style.border_color = Color.GOLD
		_base_style.set_border_width_all(2)
	else:
		_base_style.border_color = Color("#444466")
		_base_style.set_border_width_all(1)

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			hand_card_clicked.emit(hand_index)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			hand_card_right_clicked.emit(hand_index)
