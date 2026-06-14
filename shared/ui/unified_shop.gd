## UnifiedShop — the shared shop screen used by every mini-game. It is the single place doubloons
## are spent: the player buys (and sells back) cards of the configured class. It is identical across
## games; only the default filter varies, and Empire Icon / IconsTD both default it to Icons.
##
## "Doubloons, player profile preferences and shop all land in the same shop screen" (the design
## brief): the doubloon balance and the profile row (→ profile picture / banner editor) both live on
## the nested UnifiedProfileBar that floats on top of this screen, while the card shop fills the body.
##
## Opened as a full-screen overlay by UnifiedProfileBar's SHOP button. Emits back_requested to close.
class_name UnifiedShop
extends PanelContainer

signal back_requested

## Sell-back ratio: a sold card returns this fraction of its buy price (mirrors the TCG shop).
const SELL_RATIO: float = 0.3

# --- Injected configuration (set before add_child) ---------------------------------------------
## The CardClass the shop lists (Icons by default — both shipping games are Icon-only).
var card_class: int = Constants.CardClass.ICON
## The seasons the shop lists (S25 for both shipping games).
var seasons: Array = [Constants.Season.S25]

# --- State -------------------------------------------------------------------------------------
var _stock: Array[CardDefinition] = []
var _grid: GridContainer = null
var _status_label: Label = null


func _ready() -> void:
	# Cover the whole screen. This is code-instantiated and added as a child of the profile bar (a
	# plain Control), so anchoring to PRESET_FULL_RECT alone only sizes it to *that bar's* rect — which
	# is why the shop popped over too small in IconsTD / Empire Icon. Going top-level anchors it
	# directly to the viewport instead, so it always fills the screen no matter the bar's size or
	# position — exactly how the Icons & Minions shop scene (a baked full-rect root) pops over.
	top_level = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_stock()
	_build_ui()
	_refresh()
	CurrencyMgr.doubloons_changed.connect(_on_changed)
	# card_added carries (id, source); card_removed carries (id). Match each arity explicitly.
	CardCollectionMgr.card_added.connect(func(_id: StringName, _src: String) -> void: _refresh())
	CardCollectionMgr.card_removed.connect(func(_id: StringName) -> void: _refresh())
	# Nested top bar: doubloon readout + profile row stay on the shop screen. Its own SHOP/DECK
	# buttons are inert here (shop_navigation_enabled = false) so it can't recursively reopen.
	var bar := UnifiedProfileBar.new()
	bar.shop_navigation_enabled = false
	add_child(bar)


func _build_stock() -> void:
	_stock.clear()
	for card: CardDefinition in CardDatabase.query(seasons, [], &""):
		if card != null and card.card_class == card_class:
			_stock.append(card)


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
	MenuStyle.style_heading(title, "SHOP", 64)
	column.add_child(title)

	var note: Label = Label.new()
	note.text = "Spend doubloons to unlock Icons. Sell any spare copy back for %d%%." % int(SELL_RATIO * 100.0)
	note.add_theme_font_size_override("font_size", 20)
	note.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(note)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color("#FFD24A"))
	column.add_child(_status_label)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(_grid)

	var back_btn: Button = Button.new()
	back_btn.text = "BACK"
	MenuStyle.style_menu_button(back_btn, 26, 220, 60)
	MenuStyle.style_back_button(back_btn)
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)


# ---------------------------------------------------------------------------
# Population
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if _grid == null:
		return
	for child: Node in _grid.get_children():
		child.queue_free()
	for card: CardDefinition in _stock:
		_grid.add_child(_make_tile(card))


func _make_tile(card: CardDefinition) -> Control:
	var tile: PanelContainer = PanelContainer.new()
	tile.custom_minimum_size = Vector2(0, 120)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var element: int = card.get_attack_element()
	var accent: Color = Constants.ELEMENT_COLORS.get(element, Color(0.6, 0.6, 0.7))
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.16)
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
	art.custom_minimum_size = Vector2(84, 84)
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# EXPAND_IGNORE_SIZE keeps the tile at custom_minimum_size; without it the TextureRect reports the
	# full card-art dimensions as its minimum and blows the shop grid far past the screen.
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tex: Texture2D = CardDatabase.get_card_texture(card.id)
	if tex != null:
		art.texture = tex
	row.add_child(art)

	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	var name_label: Label = Label.new()
	name_label.text = card.card_name
	name_label.add_theme_font_size_override("font_size", 19)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.clip_text = true
	col.add_child(name_label)

	var owned: int = CardCollectionMgr.get_owned_count(card.id)
	var owned_label: Label = Label.new()
	owned_label.text = "Owned: %d   ·   Cost: %d⬡" % [owned, card.get_doubloon_cost()]
	owned_label.add_theme_font_size_override("font_size", 15)
	owned_label.add_theme_color_override("font_color", accent)
	col.add_child(owned_label)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	col.add_child(btn_row)

	var buy: Button = Button.new()
	buy.text = "BUY"
	MenuStyle.style_menu_button(buy, 18, 90, 36)
	MenuStyle.style_start_button(buy)
	buy.disabled = CurrencyMgr.get_doubloons_raw() < card.get_doubloon_cost()
	buy.pressed.connect(_on_buy.bind(card))
	btn_row.add_child(buy)

	var sell: Button = Button.new()
	sell.text = "SELL"
	MenuStyle.style_menu_button(sell, 18, 90, 36)
	MenuStyle.style_back_button(sell)
	sell.disabled = owned <= 0
	sell.pressed.connect(_on_sell.bind(card))
	btn_row.add_child(sell)

	return tile


# ---------------------------------------------------------------------------
# Buy / Sell
# ---------------------------------------------------------------------------

func _on_buy(card: CardDefinition) -> void:
	var cost: int = card.get_doubloon_cost()
	if not CurrencyMgr.spend_doubloons(cost):
		_flash("Not enough doubloons for %s." % card.card_name)
		return
	CardCollectionMgr.add_card(card.id, "shop")
	_flash("Bought %s." % card.card_name)
	# card_added / doubloons_changed both fire → grid rebuilds via _on_changed.


func _on_sell(card: CardDefinition) -> void:
	if CardCollectionMgr.get_owned_count(card.id) <= 0:
		return
	CardCollectionMgr.remove_card(card.id)
	CurrencyMgr.add_doubloons(int(card.get_doubloon_cost() * SELL_RATIO))
	_flash("Sold %s." % card.card_name)


func _flash(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func _on_changed(_v: int) -> void:
	_refresh()
