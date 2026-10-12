class_name IconicElementsOracleWheel
extends Control
## Twelve-part Original-inspired Oracle dial. The ring spins beneath a fixed
## pointer; each sector keeps its historical zodiac/quanta pairing together.

signal spin_finished(element: int)

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ZODIAC := ["", "Capricorn", "Scorpio", "Libra", "Taurus", "Aries", "Leo", "Pisces", "Virgo", "Aquarius", "Sagittarius", "Cancer", "Gemini"]
const ELEMENT_ORDER: Array[int] = [2, 10, 1, 9, 7, 5, 4, 12, 11, 6, 8, 3]
const SPIN_SECONDS := 2.8
const AETHER_CYAN := Color("3adbea")
const AETHER_CYAN_BRIGHT := Color("9bfbff")
const ZODIAC_GOLD := Color("e8c45d")
const ZODIAC_GOLD_BRIGHT := Color("ffe69a")
const ORACLE_ART: Texture2D = preload("res://mods/iconic_elements/assets/card_art/ie_psion_upgraded.png")

var selected_element := 0
var spinning := false
var _ring_rotation := 0.0
var _zodiac_textures: Dictionary = {}
var _quanta_textures: Dictionary = {}
var _spin_tween: Tween

func _ready() -> void:
	custom_minimum_size = Vector2(320, 320)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for element in range(1, 13):
		_zodiac_textures[element] = load("res://mods/iconic_elements/assets/zodiac/%s.svg" % ZODIAC[element].to_lower()) as Texture2D
		_quanta_textures[element] = Adapter.pip_texture(element)
	_update_accessibility()
	queue_redraw()

func show_element(element: int) -> void:
	if element not in ELEMENT_ORDER:
		return
	if _spin_tween != null and _spin_tween.is_valid():
		_spin_tween.kill()
	spinning = false
	selected_element = element
	_ring_rotation = _landing_rotation(element)
	_update_accessibility()
	queue_redraw()

func spin_to(element: int) -> void:
	if spinning or element not in ELEMENT_ORDER:
		return
	spinning = true
	selected_element = 0
	_update_accessibility()
	var normalized := fposmod(_ring_rotation, TAU)
	var landing := _landing_rotation(element)
	var travel := fposmod(landing - normalized, TAU) + TAU * 3.0
	_spin_tween = create_tween()
	_spin_tween.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_spin_tween.tween_method(_set_ring_rotation, _ring_rotation, _ring_rotation + travel, SPIN_SECONDS)
	_spin_tween.tween_callback(func() -> void:
		spinning = false
		selected_element = element
		_ring_rotation = landing
		_update_accessibility()
		queue_redraw()
		spin_finished.emit(element))

func _set_ring_rotation(value: float) -> void:
	_ring_rotation = value
	queue_redraw()

func _landing_rotation(element: int) -> float:
	var index := ELEMENT_ORDER.find(element)
	return -(-PI * 0.5 + float(index) * TAU / 12.0)

func _update_accessibility() -> void:
	if spinning:
		tooltip_text = "Oracle wheel spinning"
	elif selected_element > 0:
		tooltip_text = "%s fortune selected" % ZODIAC[selected_element]
	else:
		tooltip_text = "Oracle wheel with twelve quanta and zodiac signs"

func _draw() -> void:
	var edge := minf(size.x, size.y)
	if edge <= 0.0:
		return
	var center := size * 0.5
	# Leave a narrow outer gutter for the fixed roulette pointer so it never hides
	# the selected sector's zodiac glyph.
	var outer := edge * 0.445
	var zodiac_inner := outer * 0.79
	var quanta_inner := outer * 0.48
	var inner := outer * 0.34
	var sector := TAU / 12.0
	draw_circle(center, outer + 5.0, Color(0.02, 0.025, 0.035, 0.98))
	for index in 12:
		var element := ELEMENT_ORDER[index]
		var mid := -PI * 0.5 + float(index) * sector + _ring_rotation
		var start := mid - sector * 0.5
		var finish := mid + sector * 0.5
		var selected := element == selected_element and not spinning
		var zodiac_color := Color(0.12, 0.13, 0.16, 0.98) if index % 2 == 0 else Color(0.075, 0.08, 0.105, 0.98)
		var quanta_color := Adapter.element_color(element).darkened(0.72)
		if selected:
			zodiac_color = Color(0.05, 0.30, 0.34, 0.98)
			quanta_color = Adapter.element_color(element).darkened(0.42)
		_draw_wedge(center, zodiac_inner, outer, start, finish, zodiac_color)
		_draw_wedge(center, quanta_inner, zodiac_inner, start, finish, quanta_color)
		_draw_wedge(center, inner, quanta_inner, start, finish, Color(0.045, 0.05, 0.065, 0.98))
		var zodiac_position := center + Vector2.from_angle(mid) * ((zodiac_inner + outer) * 0.5)
		var quanta_position := center + Vector2.from_angle(mid) * ((quanta_inner + zodiac_inner) * 0.5)
		_draw_centered_texture(_zodiac_textures.get(element), zodiac_position, edge * 0.066,
			ZODIAC_GOLD_BRIGHT if selected else ZODIAC_GOLD)
		_draw_centered_texture(_quanta_textures.get(element), quanta_position, edge * 0.096, Color.WHITE)
	for radius in [inner, quanta_inner, zodiac_inner, outer]:
		draw_arc(center, radius, 0.0, TAU, 96, AETHER_CYAN if radius == outer else Color(AETHER_CYAN, 0.62), maxf(1.0, edge * 0.004), true)
	_draw_oracle(center, inner)
	_draw_pointer(center, outer, edge)

func _draw_wedge(center: Vector2, inner_radius: float, outer_radius: float, start: float, finish: float, color: Color) -> void:
	var points := PackedVector2Array()
	const STEPS := 5
	for step in range(STEPS + 1):
		points.append(center + Vector2.from_angle(lerpf(start, finish, float(step) / STEPS)) * outer_radius)
	for step in range(STEPS, -1, -1):
		points.append(center + Vector2.from_angle(lerpf(start, finish, float(step) / STEPS)) * inner_radius)
	draw_colored_polygon(points, color)

func _draw_centered_texture(texture: Texture2D, center: Vector2, edge: float, tint: Color) -> void:
	if texture == null:
		return
	draw_texture_rect(texture, Rect2(center - Vector2.ONE * edge * 0.5, Vector2.ONE * edge), false, tint)

func _draw_oracle(center: Vector2, radius: float) -> void:
	# The upgraded Psion illustration uses the same centered square crop as other
	# un-authored card focuses, clipped directly to the wheel's inner circle.
	var source_size := Vector2(ORACLE_ART.get_width(), ORACLE_ART.get_height())
	var region := ArtFocus.crop_rect(source_size, null, 1.0)
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	const SEGMENTS := 48
	for index in SEGMENTS:
		var direction := Vector2.from_angle(TAU * float(index) / float(SEGMENTS))
		points.append(center + direction * radius)
		var crop_position := Vector2(0.5, 0.5) + direction * 0.5
		uvs.append(Vector2(
			(region.position.x + crop_position.x * region.size.x) / source_size.x,
			(region.position.y + crop_position.y * region.size.y) / source_size.y))
	draw_colored_polygon(points, Color.WHITE, uvs, ORACLE_ART)
	# Redraw the inner frame over the crop so its edge stays as crisp as the other rings.
	draw_arc(center, radius, 0.0, TAU, 96, Color(AETHER_CYAN, 0.62), maxf(1.0, minf(size.x, size.y) * 0.004), true)

func _draw_pointer(center: Vector2, outer: float, edge: float) -> void:
	var tip := center + Vector2(outer, 0)
	var base := center + Vector2(outer * 1.09, 0)
	var half_width := edge * 0.026
	var triangle := PackedVector2Array([tip, base + Vector2(0, -half_width), base + Vector2(0, half_width)])
	draw_colored_polygon(triangle, AETHER_CYAN_BRIGHT)
	draw_polyline(PackedVector2Array([base + Vector2(0, -half_width), tip, base + Vector2(0, half_width), base + Vector2(0, -half_width)]), AETHER_CYAN, maxf(2.0, edge * 0.006), true)
