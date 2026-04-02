## Shop2DController — manages the FestQuest 2D Slithering Crescent shop UI.
## Shows rotating + permanent stock, doubloon prices, rotation timer.
class_name Shop2DController
extends Control

signal closed

@onready var timer_label: Label = $TimerLabel
@onready var doubloon_label: Label = $DoubloonLabel
@onready var item_list: VBoxContainer = $ItemScroll/ItemList
@onready var back_button: Button = $BackButton

var _listings: Array = []
var _season: Constants.Season = Constants.Season.S25


func _ready() -> void:
	back_button.pressed.connect(_on_back_pressed)
	CurrencyMgr.doubloons_changed.connect(_update_doubloon_display)
	_refresh_shop()


func setup(context: Dictionary) -> void:
	if context.has("season"):
		_season = context["season"] as Constants.Season
	_refresh_shop()


func _refresh_shop() -> void:
	_listings = ShopManager.get_festquest_inventory(_season)
	_update_doubloon_display(CurrencyMgr.get_doubloons_raw())
	_rebuild_item_list()


func _rebuild_item_list() -> void:
	for child: Node in item_list.get_children():
		child.queue_free()

	for listing: ShopListing in _listings:
		var row: HBoxContainer = HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		# Rarity badge
		var badge: ColorRect = ColorRect.new()
		badge.custom_minimum_size = Vector2(24, 96)
		badge.color = Constants.RARITY_COLORS.get(listing.rarity, Color.WHITE)
		row.add_child(badge)

		# Card name
		var name_label: Label = Label.new()
		var card: CardDefinition = CardDatabase.get_card(listing.item_id)
		name_label.text = card.card_name if card != null else str(listing.item_id)
		name_label.add_theme_font_size_override("font_size", 48)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)

		# Type badge
		if card != null:
			var type_label: Label = Label.new()
			match card.living_type:
				Constants.LivingType.LIVING:
					type_label.text = "[Living]"
				Constants.LivingType.UNDEAD:
					type_label.text = "[Undead]"
				Constants.LivingType.MECH:
					type_label.text = "[Mech]"
			type_label.add_theme_font_size_override("font_size", 48)
			type_label.custom_minimum_size = Vector2(240, 0)
			row.add_child(type_label)

		# Price
		var price_label: Label = Label.new()
		price_label.text = _format_doubloons(listing.price)
		price_label.add_theme_font_size_override("font_size", 48)
		price_label.custom_minimum_size = Vector2(360, 0)
		price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(price_label)

		# Buy button
		var buy_btn: Button = Button.new()
		buy_btn.text = "Buy"
		buy_btn.add_theme_font_size_override("font_size", 48)
		buy_btn.custom_minimum_size = Vector2(180, 0)
		var can_afford: bool = CurrencyMgr.get_doubloons_raw() >= listing.price
		var in_stock: bool = listing.stock != 0
		buy_btn.disabled = not can_afford or not in_stock
		if not can_afford:
			name_label.modulate = Color(0.5, 0.5, 0.5)
			price_label.modulate = Color(0.5, 0.5, 0.5)
		if not in_stock:
			buy_btn.text = "Sold"
		buy_btn.pressed.connect(_on_buy_pressed.bind(listing))
		row.add_child(buy_btn)

		item_list.add_child(row)


func _on_buy_pressed(listing: ShopListing) -> void:
	if ShopManager.purchase_card(listing.item_id, "doubloons"):
		_refresh_shop()


func _update_doubloon_display(_raw: int) -> void:
	var display: Dictionary = CurrencyMgr.get_doubloons_display()
	doubloon_label.text = "%dg %ds %dc" % [display["gold"], display["silver"], display["copper"]]


func _format_doubloons(copper_amount: int) -> String:
	var gold: int = int(copper_amount / float(Constants.GOLD))
	var remaining: int = copper_amount - gold * Constants.GOLD
	var silver: int = int(remaining / float(Constants.SILVER))
	remaining -= silver * Constants.SILVER
	var parts: Array = []
	if gold > 0:
		parts.append("%dg" % gold)
	if silver > 0:
		parts.append("%ds" % silver)
	if remaining > 0 or parts.is_empty():
		parts.append("%dc" % remaining)
	return " ".join(parts)


func _process(delta: float) -> void:
	# Advance shop timer
	ShopManager.advance_fq_time(delta)

	# Update rotation timer display
	var remaining: float = ShopManager.get_fq_time_remaining()
	var mins: int = int(remaining / 60.0)
	var secs: int = int(remaining) % 60
	timer_label.text = "New stock in: %d:%02d" % [mins, secs]


func _on_back_pressed() -> void:
	# Return to overworld — this scene is part of the FestQuest layer, not a GameLayerMgr layer
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()
