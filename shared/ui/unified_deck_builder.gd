## UnifiedDeckBuilder — the shared deck-builder screen used by every mini-game that fields a
## roster of Icons (Empire Icon, IconsTD, and any future layer). It is deliberately identical in
## look and behaviour across games; only three things vary, and they are injected as config before
## the screen is added to the tree:
##
##   * deck_limit     — how many Icons a deck may hold (Empire Icon 4, IconsTD 10).
##   * deck_get/_set  — Callables that read/write the saving game's persistent deck (its own save
##                      manager), so the screen never hard-codes which manager owns the deck.
##   * card_class     — which CardClass the pool is filtered to (ICON for both shippers).
##
## The pool is the player's UNLOCKED cards of that class/season; on a fresh profile it falls back to
## every matching card in the database so the builder is never empty. Saving commits via deck_set.
##
## Opened as a full-screen overlay by UnifiedProfileBar's DECK button (and reachable nowhere else),
## mirroring how the IconsTD deck builder was opened. Emits back_requested to close.
class_name UnifiedDeckBuilder
extends PanelContainer

signal back_requested

# --- Injected configuration (set before add_child) ---------------------------------------------
## Max Icons the deck may hold.
var deck_limit: int = 4
## Reads the persistent deck → Array (of StringName/String card ids). Required.
var deck_get: Callable = Callable()
## Writes the persistent deck ← Array of card ids. Required.
var deck_set: Callable = Callable()
## Pool filter: the CardClass shown (Icons by default — both shipping games are Icon-only).
var card_class: int = Constants.CardClass.ICON
## Pool filter: the seasons shown (S25 for both shipping games).
var seasons: Array = [Constants.Season.S25]
## Heading text (e.g. "ICON DECK").
var builder_title: String = "ICON DECK"

# --- State -------------------------------------------------------------------------------------
var _working: Array[StringName] = []
var _pool: Array[CardDefinition] = []
var _showing_fallback: bool = false

var _pool_grid: GridContainer = null
var _deck_grid: GridContainer = null
var _count_label: Label = null
var _note_label: Label = null


func _ready() -> void:
	# Cover the whole screen. This is code-instantiated and added as a child of the profile bar (a
	# plain Control), so anchoring to PRESET_FULL_RECT alone only sizes it to *that bar's* rect — which
	# is why the deck builder popped over too small in IconsTD / Empire Icon. Going top-level anchors
	# it directly to the viewport instead, so it always fills the screen no matter the bar's size or
	# position — exactly how the Icons & Minions deck-builder scene (a baked full-rect root) pops over.
	top_level = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_working = _load_working()
	_build_pool()
	_build_ui()
	_refresh()
	# A nested top bar keeps the doubloon readout + profile visible; its SHOP/DECK buttons are inert
	# here (shop_navigation_enabled = false) so it can't recursively reopen this overlay.
	var bar := UnifiedProfileBar.new()
	bar.shop_navigation_enabled = false
	add_child(bar)


## Reads the saving game's deck via deck_get, trimmed to ids. Empty when no source is wired.
func _load_working() -> Array[StringName]:
	var out: Array[StringName] = []
	if not deck_get.is_valid():
		return out
	var raw: Variant = deck_get.call()
	if raw is Array:
		for v: Variant in raw:
			var sid: StringName = StringName(str(v))
			if sid != &"" and sid not in out:
				out.append(sid)
	return out


func _build_pool() -> void:
	_pool.clear()
	for card: CardDefinition in CardCollectionMgr.get_available_cards(seasons):
		if card != null and card.card_class == card_class:
			_pool.append(card)
	if _pool.is_empty():
		_showing_fallback = true
		for card: CardDefinition in CardDatabase.query(seasons, [], &""):
			if card != null and card.card_class == card_class:
				_pool.append(card)


func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 40)
	frame.add_theme_constant_override("margin_right", 40)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 32)
	add_child(frame)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	frame.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, builder_title, 64)
	column.add_child(title)

	_note_label = Label.new()
	_note_label.add_theme_font_size_override("font_size", 20)
	_note_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(_note_label)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 24)
	column.add_child(split)

	# --- Left: available Icons ---
	var left_box: VBoxContainer = VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_box.size_flags_stretch_ratio = 2.0
	split.add_child(left_box)

	var left_head: Label = Label.new()
	left_head.text = "Unlocked Icons"
	left_head.add_theme_font_size_override("font_size", 26)
	left_head.add_theme_color_override("font_color", Color.WHITE)
	left_box.add_child(left_head)

	var pool_scroll: ScrollContainer = ScrollContainer.new()
	pool_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pool_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_box.add_child(pool_scroll)

	_pool_grid = GridContainer.new()
	_pool_grid.columns = 4
	_pool_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pool_grid.add_theme_constant_override("h_separation", 12)
	_pool_grid.add_theme_constant_override("v_separation", 12)
	pool_scroll.add_child(_pool_grid)

	# --- Right: current roster ---
	var right_box: VBoxContainer = VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_box.size_flags_stretch_ratio = 1.0
	split.add_child(right_box)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 26)
	_count_label.add_theme_color_override("font_color", Color("#FFD24A"))
	right_box.add_child(_count_label)

	var deck_scroll: ScrollContainer = ScrollContainer.new()
	deck_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_box.add_child(deck_scroll)

	_deck_grid = GridContainer.new()
	_deck_grid.columns = 2
	_deck_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_grid.add_theme_constant_override("h_separation", 12)
	_deck_grid.add_theme_constant_override("v_separation", 12)
	deck_scroll.add_child(_deck_grid)

	# --- Bottom buttons ---
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	column.add_child(buttons)

	var save_btn: Button = Button.new()
	save_btn.text = "SAVE"
	MenuStyle.style_menu_button(save_btn, 26, 220, 60)
	MenuStyle.style_start_button(save_btn)
	save_btn.pressed.connect(_on_save)
	buttons.add_child(save_btn)

	var clear_btn: Button = Button.new()
	clear_btn.text = "CLEAR"
	MenuStyle.style_menu_button(clear_btn, 26, 220, 60)
	clear_btn.pressed.connect(_on_clear)
	buttons.add_child(clear_btn)

	var back_btn: Button = Button.new()
	back_btn.text = "BACK"
	MenuStyle.style_menu_button(back_btn, 26, 220, 60)
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	buttons.add_child(back_btn)


# ---------------------------------------------------------------------------
# Population
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if _note_label != null:
		if _showing_fallback:
			_note_label.text = "No Icons unlocked yet — showing all Icons. Buy them in the Shop to keep them."
		else:
			_note_label.text = "Click an Icon to add it. Right-side slots remove on click."
	if _count_label != null:
		_count_label.text = "Deck: %d / %d Icons" % [_working.size(), deck_limit]
	_populate_pool()
	_populate_deck()


func _populate_pool() -> void:
	for child: Node in _pool_grid.get_children():
		child.queue_free()
	for card: CardDefinition in _pool:
		var in_deck: bool = card.id in _working
		_pool_grid.add_child(_make_tile(card, in_deck, false))


func _populate_deck() -> void:
	for child: Node in _deck_grid.get_children():
		child.queue_free()
	for id: StringName in _working:
		var card: CardDefinition = CardDatabase.get_card(id)
		if card == null:
			continue
		_deck_grid.add_child(_make_tile(card, true, true))


# ---------------------------------------------------------------------------
# Card tile
# ---------------------------------------------------------------------------

func _make_tile(card: CardDefinition, in_deck: bool, is_deck_slot: bool) -> Control:
	var tile: PanelContainer = PanelContainer.new()
	tile.custom_minimum_size = Vector2(0, 96)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.mouse_filter = Control.MOUSE_FILTER_STOP
	var element: int = card.get_attack_element()
	var accent: Color = Constants.ELEMENT_COLORS.get(element, Color(0.6, 0.6, 0.7))
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.16) if not (in_deck and not is_deck_slot) else Color(0.18, 0.16, 0.10)
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	tile.add_theme_stylebox_override("panel", style)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	tile.add_child(row)

	var art: TextureRect = TextureRect.new()
	art.custom_minimum_size = Vector2(72, 72)
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# EXPAND_IGNORE_SIZE keeps the tile at custom_minimum_size; without it the TextureRect reports the
	# full card-art dimensions as its minimum and blows the deck-builder grids past the screen.
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tex: Texture2D = CardDatabase.get_card_texture(card.id)
	if tex != null:
		art.texture = tex
	row.add_child(art)

	var text_col: VBoxContainer = VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_col)

	var name_label: Label = Label.new()
	name_label.text = card.card_name
	name_label.add_theme_font_size_override("font_size", 20)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.clip_text = true
	text_col.add_child(name_label)

	var meta: Label = Label.new()
	meta.text = "%s · %s" % [_rarity_text(card.rarity), _element_text(element)]
	meta.add_theme_font_size_override("font_size", 16)
	meta.add_theme_color_override("font_color", accent)
	text_col.add_child(meta)

	tile.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			if is_deck_slot:
				_remove(card.id)
			else:
				_add(card.id))
	return tile


# ---------------------------------------------------------------------------
# Mutations
# ---------------------------------------------------------------------------

func _add(id: StringName) -> void:
	if id in _working or _working.size() >= deck_limit:
		return
	_working.append(id)
	_refresh()


func _remove(id: StringName) -> void:
	var idx: int = _working.find(id)
	if idx >= 0:
		_working.remove_at(idx)
		_refresh()


func _on_save() -> void:
	if deck_set.is_valid():
		deck_set.call(_working.duplicate())
	back_requested.emit()


func _on_clear() -> void:
	_working.clear()
	_refresh()


# ---------------------------------------------------------------------------
# Text helpers
# ---------------------------------------------------------------------------

func _rarity_text(rarity: int) -> String:
	match rarity:
		Constants.Rarity.COMMON: return "Common"
		Constants.Rarity.ODD: return "Odd"
		Constants.Rarity.RARE: return "Rare"
		_: return "Exotic"


func _element_text(element: int) -> String:
	var names: Dictionary = {
		Constants.ElementType.FIRE: "Fire", Constants.ElementType.STORM: "Storm",
		Constants.ElementType.FROST: "Frost", Constants.ElementType.POISON: "Poison",
		Constants.ElementType.MAGIC: "Magic", Constants.ElementType.PHYSICAL: "Physical",
		Constants.ElementType.HEAL: "Heal", Constants.ElementType.SANGUINE: "Sanguine",
		Constants.ElementType.HEX: "Hex", Constants.ElementType.SHRED: "Shred",
	}
	return names.get(element, "Physical")
