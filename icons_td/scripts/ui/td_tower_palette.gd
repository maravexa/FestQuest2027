## TDTowerPalette — the in-match tower roster, drawn as card-art buttons.
##
## The right-column palette TDBattleController used to build and manage inline: each unique Icon in
## the player's roster becomes a square portrait button — the card art framed by its authored ArtFocus
## (the same square focal crop as the profile picture and the in-world tower), the Essence cost in the
## corner, a faction-coloured border, and the Icon's name labelled beneath. Pressing one arms it for
## placement (a thicker, brighter faction frame marks the armed one) or disarms it; the affordability
## pass dims the Icons the player can't currently afford. Emits icon_armed(card) — card is null on
## disarm — so the host forwards the choice to the play field without the palette knowing about TDField.
class_name TDTowerPalette
extends ScrollContainer

## Emitted when the armed Icon changes: the card to arm, or null when the player disarmed.
signal icon_armed(card: CardDefinition)

var _grid: GridContainer = null
## Unique Icons (the roster de-duplicated by id) and their parallel buttons + grid cells (the
## button wrapped with its name label); _selected_index indexes all three (-1 = nothing armed).
var _cards: Array[CardDefinition] = []
var _buttons: Array[Button] = []
var _cells: Array[Control] = []
## The blue Essence-cost label on each button, parallel to _buttons — updated live each frame to the
## engine's escalating next-tower cost (all Icons share it; the cost depends on the board count, not
## which Icon), so every button shows the current price.
var _cost_labels: Array[Label] = []
var _selected_index: int = -1

func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	add_child(_grid)

## (Re)builds the palette from the roster — de-duplicated by id, slot order preserved.
func setup(deck: Array[CardDefinition]) -> void:
	for child: Node in _grid.get_children():
		child.queue_free()
	_cards.clear()
	_buttons.clear()
	_cells.clear()
	_cost_labels.clear()
	_selected_index = -1
	var seen: Dictionary = {}
	for card: CardDefinition in deck:
		if card == null or seen.has(card.id):
			continue
		seen[card.id] = true
		var idx: int = _buttons.size()
		var btn: Button = _make_tower_button(card)
		btn.pressed.connect(func() -> void: _on_pressed(idx))
		# Each grid cell stacks the square portrait button over the Icon's name label.
		var cell: VBoxContainer = VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 2)
		cell.add_child(btn)
		cell.add_child(_make_name_label(card))
		_grid.add_child(cell)
		_cards.append(card)
		_buttons.append(btn)
		_cells.append(cell)

## Refreshes each Icon's availability + the live next-tower price. An Icon already on the field (its id
## in [placed_ids]) is disabled and greyed — one of each per match, so it can't be armed again until
## sold; an Icon the player can't currently afford (essence < next_cost) is greyed too; everything else
## is full-bright and armable. [next_cost] is the engine's escalating next-tower cost (100 → 150 → …) —
## the same for every Icon — so every button's cost label is set to it (-1 falls back to the base cost).
func update_state(essence: int, placed_ids: Dictionary = {}, next_cost: int = -1) -> void:
	var cost: int = next_cost if next_cost >= 0 else Constants.TD_TOWER_COST_BASE
	for i: int in range(_cards.size()):
		var placed: bool = placed_ids.has(_cards[i].id)
		var affordable: bool = essence >= cost
		_buttons[i].disabled = placed
		_cells[i].modulate = Color.WHITE if (affordable and not placed) else Color(0.55, 0.55, 0.55)
		if i < _cost_labels.size():
			_cost_labels[i].text = "⬡%d" % cost
	# If the armed Icon just hit the field, drop the armed highlight (the field already disarmed it).
	if _selected_index >= 0 and _selected_index < _cards.size() and placed_ids.has(_cards[_selected_index].id):
		_buttons[_selected_index].button_pressed = false
		_selected_index = -1

func _on_pressed(idx: int) -> void:
	# Toggle selection; pressing the armed card again disarms it.
	_selected_index = -1 if _selected_index == idx else idx
	for i: int in range(_buttons.size()):
		_buttons[i].button_pressed = (i == _selected_index)
	icon_armed.emit(_cards[idx] if _selected_index == idx else null)

## A palette button: the Icon's square focal-crop portrait (or a faction-coloured block), with the
## Essence cost as a blue corner number. The border is the card's faction colour; its width + brightness
## grow with selection state (idle → hover → armed). The button is kept square so the focal crop — the
## same framing as the profile picture and the in-world tower — never distorts.
func _make_tower_button(card: CardDefinition) -> Button:
	var btn: Button = Button.new()
	btn.toggle_mode = true
	btn.clip_contents = true
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 92)
	# Bind the height to the (column-driven) width so the portrait button stays square.
	btn.resized.connect(func() -> void:
		if not is_equal_approx(btn.custom_minimum_size.y, btn.size.x):
			btn.custom_minimum_size.y = btn.size.x
	)
	var ab: CardAbility = card.attack_ability
	var range_label: String = TDFormat.attack_type_name(ab.attack_type if ab != null else Constants.AttackType.MELEE)
	# Cost is omitted from the tooltip — it escalates with the board, so the live blue corner label
	# (refreshed in update_state) is the single source of truth instead of a baked-in number here.
	btn.tooltip_text = "%s · %s" % [card.card_name, range_label]
	var faction: Color = Constants.GUILD_FILL_COLORS.get(card.faction, Color(0.55, 0.55, 0.65))
	btn.add_theme_stylebox_override("normal", _tower_btn_style(faction, 2))
	btn.add_theme_stylebox_override("hover", _tower_btn_style(faction.lightened(0.2), 3))
	btn.add_theme_stylebox_override("pressed", _tower_btn_style(faction.lightened(0.4), 4))
	btn.add_theme_stylebox_override("focus", _tower_btn_style(faction.lightened(0.2), 3))

	# Square focal crop (the profile-picture framing), or a faction-coloured block when the Icon has no
	# art, inset so the frame stays visible.
	var fill_child: Control
	var tex: Texture2D = CardDatabase.get_card_texture(card.id)
	if tex != null:
		var art: TextureRect = TextureRect.new()
		art.texture = ArtFocus.make_atlas(tex, card.art_focus)
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fill_child = art
	else:
		var block: ColorRect = ColorRect.new()
		block.color = faction
		fill_child = block
	fill_child.set_anchors_preset(Control.PRESET_FULL_RECT)
	fill_child.offset_left = 3
	fill_child.offset_top = 3
	fill_child.offset_right = -3
	fill_child.offset_bottom = -3
	fill_child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(fill_child)

	# Blue Essence-cost number pinned to the bottom-right corner, heavy black outline for legibility.
	# Seeded with the base cost; update_state refreshes it to the live escalating next-tower price.
	var cost: Label = Label.new()
	cost.text = "⬡%d" % Constants.TD_TOWER_COST_BASE
	cost.add_theme_font_size_override("font_size", UITouch.font_px(22))
	cost.add_theme_color_override("font_color", Color("#9CE0FF"))
	cost.add_theme_constant_override("outline_size", 7)
	cost.add_theme_color_override("font_outline_color", Color.BLACK)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost.anchor_left = 1.0
	cost.anchor_top = 1.0
	cost.anchor_right = 1.0
	cost.anchor_bottom = 1.0
	cost.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cost.grow_vertical = Control.GROW_DIRECTION_BEGIN
	cost.offset_left = -4
	cost.offset_top = -4
	cost.offset_right = -4
	cost.offset_bottom = -2
	btn.add_child(cost)
	_cost_labels.append(cost)
	return btn

## The Icon's name, labelled beneath its portrait button. Centered, outlined for legibility, and
## clipped with an ellipsis so a long name never widens the cell.
func _make_name_label(card: CardDefinition) -> Label:
	var l: Label = Label.new()
	l.text = card.card_name
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", UITouch.font_px(14))
	l.add_theme_color_override("font_color", Color(0.9, 0.9, 0.92))
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size = Vector2(0, 18)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## A tower-button stylebox: dark fill (so the inset 3px portrait frame reads) with the card's
## faction-coloured border, whose width grows with selection state (2 idle, 3 hover, 4 armed).
func _tower_btn_style(border: Color, width: int) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.08, 0.09, 0.12, 0.95)
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(6)
	return s
