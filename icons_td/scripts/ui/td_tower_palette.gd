## Shared card-art buttons for the TD loadout. Emits selection requests; TDField owns selection.
## Icons display placement prices; Specials unlock independently and recharge over simulation time.
class_name TDTowerPalette
extends ScrollContainer

## Requests an Icon or Special, or null to cancel the current selection.
signal icon_armed(card: CardDefinition)

var _engine: TDEngine = null

var _grid: GridContainer = null
## Unique loadout cards and their parallel buttons + grid cells (the
## button wrapped with its name label); _selected_index indexes all three (-1 = nothing armed).
var _cards: Array[CardDefinition] = []
var _buttons: Array[Button] = []
var _cells: Array[Control] = []
## Parallel labels show each purchase price or the Special's remaining cooldown.
var _cost_labels: Array[Label] = []
var _cooldown_rings: Array[Control] = []
const CooldownRing = preload("res://icons_td/scripts/ui/td_cooldown_ring.gd")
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
		_grid.remove_child(child)
		child.queue_free()
	_cards.clear()
	_buttons.clear()
	_cells.clear()
	_cost_labels.clear()
	_cooldown_rings.clear()
	_selected_index = -1
	var seen: Dictionary = {}
	var special_slot: int = 0
	for card: CardDefinition in deck:
		if card == null or seen.has(card.id):
			continue
		seen[card.id] = true
		var idx: int = _buttons.size()
		var btn: Button = _make_tower_button(card)
		if card.card_class == Constants.CardClass.SPECIAL:
			special_slot += 1
			var key := Label.new()
			key.text = str(special_slot)
			key.position = Vector2(7, 4)
			key.mouse_filter = Control.MOUSE_FILTER_IGNORE
			UITextStandard.attach(key, UITextStandard.Role.STAT, {"context": &"td_play", "base_size": 22, "color": Color.WHITE})
			btn.add_child(key)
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

## Locked Specials show their independent unlock price; unlocked ones show readiness and recharge.
func update_state(essence: int, placed_ids: Dictionary = {}, next_cost: int = -1,
		td_engine: TDEngine = null) -> void:
	_engine = td_engine
	for i: int in _cards.size():
		var card: CardDefinition = _cards[i]
		var special: bool = card.card_class == Constants.CardClass.SPECIAL
		var cost: int = next_cost if next_cost >= 0 else Constants.TD_TOWER_COST_BASE
		var disabled: bool = placed_ids.has(card.id)
		var ready: bool = true
		if special and _engine != null:
			var info: Dictionary = _engine.get_special_info(card)
			cost = int(info.cost)
			disabled = not bool(info.supported) or _engine.game_over or bool(info.unlock_blocked)
			ready = bool(info.ready)
			var remaining: float = float(info.cooldown_remaining)
			_cooldown_rings[i].update_cooldown(remaining, float(info.cooldown_seconds))
			_cost_labels[i].text = ("%.1fs" % remaining if remaining > 0.000001 else "Ready") if info.unlocked else "⬡%d" % cost
			_buttons[i].tooltip_text = "%s · Special
%s · %.0fs cooldown
%s" % [card.card_name,
				"Place an Icon first" if info.unlock_blocked else ("Unlocked" if info.unlocked else "Unlock for %d Essence" % cost), float(info.cooldown_seconds), info.description]
		else:
			_cost_labels[i].text = "⬡%d" % cost
		_buttons[i].disabled = disabled
		# Keep labels and the recharge ring readable while dimming only unavailable art.
		_buttons[i].get_child(0).modulate = Color.WHITE if essence >= cost and not disabled and (not special or ready) else Color(0.55, 0.55, 0.55)

## The field owns selection. This synchronization never emits another selection request.
func set_selected_card(card: CardDefinition) -> void:
	_selected_index = -1
	for i: int in _cards.size():
		var selected: bool = card != null and card.id == _cards[i].id
		_buttons[i].set_pressed_no_signal(selected)
		if selected:
			_selected_index = i


func _on_pressed(idx: int) -> void:
	var card: CardDefinition = _cards[idx]
	if card.card_class == Constants.CardClass.SPECIAL and _engine != null:
		if not _engine.get_special_info(card).unlocked and not _engine.try_unlock_special(card):
			_buttons[idx].set_pressed_no_signal(_selected_index == idx)
			return
	icon_armed.emit(null if _selected_index == idx else card)

## The four shortcuts follow Special order in the equipped deck, independently of Icon slots.
func arm_special(slot: int) -> void:
	var index: int = 0
	for i: int in _cards.size():
		if _cards[i].card_class != Constants.CardClass.SPECIAL: continue
		if index == slot:
			if _cards[i] == (_cards[_selected_index] if _selected_index >= 0 else null): return
			_on_pressed(i)
			return
		index += 1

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
	var range_label: String = "Special" if card.card_class == Constants.CardClass.SPECIAL else TDFormat.attack_type_name(ab.attack_type if ab != null else Constants.AttackType.MELEE)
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
	var ring: Control = null
	if card.card_class == Constants.CardClass.SPECIAL:
		ring = CooldownRing.new()
		ring.hide()
		btn.add_child(ring)
	_cooldown_rings.append(ring)

	# Blue Essence-cost number pinned to the bottom-right corner, heavy black outline for legibility.
	# Seeded with the base cost; update_state refreshes it to the live escalating next-tower price.
	var cost: Label = Label.new()
	cost.text = "⬡%d" % Constants.TD_TOWER_COST_BASE
	UITextStandard.attach(cost, UITextStandard.Role.STAT, {"context": &"td_play", "base_size": 18, "color": Color("#9CE0FF")})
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
	UITextStandard.attach(l, UITextStandard.Role.CAPTION, {"context": &"td_play", "outlined": true})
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


## Cycle usable loadout identities; selection still routes through the normal purchase/arm handler.
func cycle_card(direction: int) -> void:
	if _cards.is_empty(): return
	var start: int = _selected_index
	for offset: int in range(1, _cards.size() + 1):
		var index: int = posmod(start + offset * direction, _cards.size())
		if not _buttons[index].disabled:
			_on_pressed(index)
			ensure_control_visible(_cells[index])
			return
