## LootPopup — toast notification for item pickups. Shows in the overworld HUD top-right.
## Listens to InventoryManager.item_added and creates fading entries.
class_name LootPopup
extends CanvasLayer

const MAX_VISIBLE: int = 5
const HOLD_TIME: float = 2.5
const FADE_TIME: float = 0.5

var _popup_container: VBoxContainer


func _ready() -> void:
	layer = 5
	_popup_container = VBoxContainer.new()
	_popup_container.anchors_preset = Control.PRESET_TOP_RIGHT
	_popup_container.anchor_left = 1.0
	_popup_container.anchor_right = 1.0
	_popup_container.anchor_top = 0.0
	_popup_container.anchor_bottom = 0.0
	_popup_container.offset_left = -320
	_popup_container.offset_right = -20
	_popup_container.offset_top = 20
	_popup_container.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_popup_container.add_theme_constant_override("separation", 4)
	add_child(_popup_container)

	InventoryManager.item_added.connect(_on_item_added)


func _on_item_added(item_id: String, quantity: int, _new_total: int) -> void:
	var item: Dictionary = ItemDatabase.get_item(item_id)
	if item.is_empty():
		return

	# Trim oldest if at max
	while _popup_container.get_child_count() >= MAX_VISIBLE:
		var oldest: Node = _popup_container.get_child(
			_popup_container.get_child_count() - 1
		)
		oldest.queue_free()

	var entry: PanelContainer = _create_entry(item, quantity)
	_popup_container.add_child(entry)
	_popup_container.move_child(entry, 0)

	# Slide in from right
	entry.modulate.a = 0.0
	entry.position.x = 50.0
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(entry, "modulate:a", 1.0, 0.2)
	tween.tween_property(entry, "position:x", 0.0, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.set_parallel(false)
	tween.tween_interval(HOLD_TIME)
	tween.tween_property(entry, "modulate:a", 0.0, FADE_TIME)
	tween.tween_callback(entry.queue_free)


func _create_entry(item: Dictionary, quantity: int) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.05, 0.1, 0.85)
	bg.border_color = Color(0.3, 0.3, 0.4, 0.6)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(4)
	bg.content_margin_left = 10
	bg.content_margin_right = 10
	bg.content_margin_top = 6
	bg.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", bg)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	panel.add_child(hbox)

	# Rarity dot
	var dot: ColorRect = ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.color = ItemDatabase.get_rarity_color(item.get("rarity", 0))
	hbox.add_child(dot)

	# Item name
	var name_label: Label = Label.new()
	name_label.text = item.get("name", "???")
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", ItemDatabase.get_rarity_color(item.get("rarity", 0)))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(name_label)

	# Quantity
	var qty_label: Label = Label.new()
	qty_label.text = "x%d" % quantity
	qty_label.add_theme_font_size_override("font_size", 14)
	qty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hbox.add_child(qty_label)

	return panel
