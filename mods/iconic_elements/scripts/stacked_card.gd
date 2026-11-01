extends "res://mods/iconic_elements/scripts/shop_card.gd"
## A complete, fitted title strip stays exposed when successive rows overlap.
var _stack_title: Label
var _title_panel: PanelContainer
func _ensure_detail() -> void:
	super._ensure_detail()
	if _stack_title != null: return
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	_title_panel = PanelContainer.new()
	_title_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_title_panel)
	_stack_title = Label.new()
	_stack_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stack_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stack_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack_title.clip_text = true
	_title_panel.add_child(_stack_title)
func setup_presentation(model: Variant, index: int = -1, display_spawn_cost: int = -1) -> void:
	super.setup_presentation(model, index, display_spawn_cost)
	if model == null: return
	_ignore_detail_input(_detail)
	_stack_title.text = model.title
	_title_panel.add_theme_stylebox_override("panel", Adapter.panel_style(Color("171821"), Adapter.element_text_color(int(model.payload.get("element", 0))), 3, 2))
	_layout_detail()
func _layout_detail() -> void:
	super._layout_detail()
	if _stack_title == null: return
	_title_panel.position = Vector2.ZERO
	_title_panel.size = Vector2(size.x, maxf(32, size.y * 0.22))
	var font := _stack_title.get_theme_font("font")
	var px := 22
	while px > 6 and font.get_string_size(_stack_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > size.x - 12: px -= 1
	_stack_title.add_theme_font_size_override("font_size", px)

func _ignore_detail_input(node: Node) -> void:
	if node is Control: node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children(): _ignore_detail_input(child)
