## ElementPip — a small colored circle representing exactly 1 element stack.
## Used by CardSlot to show floating element counters on the slot border.
## One pip is created per stack — 4 fire stacks = 4 red pips.
class_name ElementPip
extends Control

## The single-node scene's runtime defaults, without a nested scene preload.
static func create_view() -> ElementPip:
	var view := ElementPip.new()
	view.name = "ElementPip"
	return view


const Symbols = preload("res://shared/ui/element_symbols.gd")
var element_color: Color = Color.WHITE
var symbol: Texture2D

const PIP_SIZE := 10.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func setup(color: Color, element: int = -1) -> void:
	element_color = color
	symbol = Symbols.texture("icons_tcg", element, Symbols.contrasting_ink(color))
	custom_minimum_size = Vector2(PIP_SIZE + 2.0, PIP_SIZE + 2.0)
	queue_redraw()

func _draw() -> void:
	var center := Vector2(size.x / 2.0, size.y / 2.0)
	var radius := PIP_SIZE / 2.0

	# High contrast border — white for dark element colors, black for light ones
	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	var border_color: Color
	if brightness > 0.5:
		border_color = Color(0.05, 0.05, 0.05, 0.9)  # black border for light pips
	else:
		border_color = Color(0.95, 0.95, 0.95, 0.9)  # white border for dark pips

	# Border circle (slightly larger)
	draw_circle(center, radius + 1.5, border_color)
	# Filled circle in element color
	draw_circle(center, radius, element_color)
	if symbol != null:
		var edge := PIP_SIZE * 0.8
		draw_texture_rect(symbol, Rect2(center - Vector2.ONE * edge * 0.5, Vector2.ONE * edge), false)
	# No number — each pip represents exactly 1 stack
