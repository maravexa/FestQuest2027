## AttackArrowsOverlay — draws attack arrows from attacker to target.
## Sits as a full-rect overlay above the board. mouse_filter = IGNORE so clicks pass through.
## Supports two modes:
##   Flash arrows     — animate as traveling projectiles (travel → hold → fade), then expire.
##   Persistent arrows — appear during end-of-combat preview, static, stay until cleared.
class_name AttackArrowsOverlay
extends Control

## Active arrows.
## Each entry: {
##   from_pos: Vector2,       # local space
##   to_pos: Vector2,         # local space
##   damage: int,
##   element: Constants.ElementType,
##   offset: Vector2,         # perpendicular offset for parallel arrows (local space)
##   age: float,              # seconds since creation
##   total_lifetime: float,
##   travel_time: float,      # Phase 1: head moves from source to target
##   hold_time: float,        # Phase 2: full arrow visible, damage number shown
##   is_persistent: bool,     # preview arrows — no animation, never expire
##   is_preview: bool,        # hover damage preview — static + translucent (a persistent subset)
## }
var _arrows: Array[Dictionary] = []

## Emitted whenever a flash arrow is added, carrying the same global-space endpoints + damage +
## element. The LAN host listens to this single choke point to relay every combat tracer (normal
## hits, heals, cleanses, momentum hops, splash, direct attacks) to viewers — no per-call-site
## wiring. Single-player ignores it.
signal flash_arrow_added(from_global: Vector2, to_global: Vector2, damage: int, element: Constants.ElementType)

const TRAVEL_TIME: float = 0.25    # arrow head travels from source to target
const HOLD_TIME: float = 1.50      # full arrow holds before fading
const FADE_TIME: float = 0.25      # tail dissolves toward head
const TOTAL_LIFETIME: float = 2.0  # TRAVEL + HOLD + FADE
const PREVIEW_OPACITY: float = 0.5 # translucency factor for hover preview arrows

func _process(delta: float) -> void:
	var needs_redraw := false
	var to_remove: Array[int] = []

	for i in range(_arrows.size()):
		var arrow := _arrows[i]
		if not arrow.is_persistent:
			arrow.age += delta
			needs_redraw = true
			if arrow.age >= arrow.total_lifetime:
				to_remove.append(i)
		else:
			# Persistent arrows with a live source need a redraw every frame so that
			# stance-dependent values (damage, element) are always current.
			if arrow.has("source"):
				needs_redraw = true

	# Remove expired flash arrows (reverse order to preserve indices)
	for i in range(to_remove.size() - 1, -1, -1):
		_arrows.remove_at(to_remove[i])

	if needs_redraw or not to_remove.is_empty():
		queue_redraw()

	if _arrows.is_empty():
		set_process(false)

## Add a flash arrow — travels from source to target, holds, then fades out.
## offset is a perpendicular displacement in global space used for parallel parry arrows.
## duration_scale shortens/lengthens the whole travel→hold→fade lifetime uniformly (1.0 = the
## card-game default). IconsTD passes a fraction so its rapid tower fire reads as snappy zaps that
## don't pile up on screen, while the thickness-by-damage look is shared unchanged.
## `shape` is a ProjectileShape.Kind — the 2D translation of the unified projectile look (BOLT = the
## classic arrow and the default, so existing callers are unchanged; BALL = a traveling orb, CONE =
## a spray wedge, BEAM = an instant full-length flash, BURST = an impact flash at the target). The
## element still supplies the colour. The LAN relay signal keeps its original 4-arg shape; viewers
## fall back to the default arrow (shape is a local cosmetic only).
func add_flash_arrow(from_global: Vector2, to_global: Vector2, damage: int, element: Constants.ElementType, offset: Vector2 = Vector2.ZERO, duration_scale: float = 1.0, shape: int = ProjectileShape.Kind.BOLT) -> void:
	var inv := get_global_transform().affine_inverse()
	var local_offset: Vector2 = inv.basis_xform(offset)
	var life_scale: float = maxf(duration_scale, 0.05)
	_arrows.append({
		"from_pos": inv * from_global + local_offset,
		"to_pos": inv * to_global + local_offset,
		"damage": damage,
		"element": element,
		"offset": local_offset,
		"age": 0.0,
		"total_lifetime": TOTAL_LIFETIME * life_scale,
		"travel_time": TRAVEL_TIME * life_scale,
		"hold_time": HOLD_TIME * life_scale,
		"is_persistent": false,
		"shape": shape,
	})
	set_process(true)
	queue_redraw()
	flash_arrow_added.emit(from_global, to_global, damage, element)

## Set persistent arrows (for end-of-combat preview) — replaces any existing persistent arrows.
## arrow_data entries must have: from_global, to_global, damage, element.
## Optional: source — an object with get_effective_attack() / get_active_element() for live updates.
func set_persistent_arrows(arrow_data: Array[Dictionary]) -> void:
	# Remove existing persistent arrows, keep flash arrows and translucent hover-preview arrows
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.is_persistent or a.get("is_preview", false))

	var inv := get_global_transform().affine_inverse()
	for data: Dictionary in arrow_data:
		var entry: Dictionary = {
			"from_pos": inv * data.from_global,
			"to_pos": inv * data.to_global,
			"damage": data.damage,
			"element": data.element,
			"offset": Vector2.ZERO,
			"age": 0.0,
			"total_lifetime": 0.0,
			"travel_time": 0.0,
			"hold_time": 0.0,
			"is_persistent": true,
		}
		if data.has("source"):
			entry["source"] = data["source"]
		_arrows.append(entry)

	# Ensure _process is running so persistent arrows with live sources get redrawn each frame.
	if not _arrows.is_empty():
		set_process(true)
	queue_redraw()

## Clear persistent arrows only (flash arrows animate on their own; preview arrows persist).
func clear_persistent_arrows() -> void:
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.is_persistent or a.get("is_preview", false))
	queue_redraw()

## Set translucent hover-preview arrows — replaces any existing preview arrows.
## Used during target selection to show the damage that WOULD be dealt (including
## splash/momentum hops) before the player commits to a target.
## arrow_data entries must have: from_global, to_global, damage, element.
func set_preview_arrows(arrow_data: Array[Dictionary]) -> void:
	# Remove existing preview arrows, keep flash and end-of-combat persistent arrows
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.get("is_preview", false))

	var inv := get_global_transform().affine_inverse()
	for data: Dictionary in arrow_data:
		_arrows.append({
			"from_pos": inv * data.from_global,
			"to_pos": inv * data.to_global,
			"damage": data.damage,
			"element": data.element,
			"offset": Vector2.ZERO,
			"age": 0.0,
			"total_lifetime": 0.0,
			"travel_time": 0.0,
			"hold_time": 0.0,
			"is_persistent": true,
			"is_preview": true,
		})

	if not _arrows.is_empty():
		set_process(true)
	queue_redraw()

## Clear hover-preview arrows only (flash + persistent arrows are left untouched).
func clear_preview_arrows() -> void:
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.get("is_preview", false))
	queue_redraw()

## Clear everything.
func clear_all() -> void:
	_arrows.clear()
	set_process(false)
	queue_redraw()

func _draw() -> void:
	for arrow: Dictionary in _arrows:
		_draw_arrow(arrow)

func _draw_arrow(arrow: Dictionary) -> void:
	var from: Vector2 = arrow.from_pos
	var to: Vector2 = arrow.to_pos
	# For persistent arrows with a live source, query current stance-dependent values so
	# the tracer always reflects the creature's actual attack and element at draw time.
	var damage: int
	var element: Constants.ElementType
	if arrow.is_persistent and arrow.has("source"):
		var src: Object = arrow["source"]
		damage = src.get_effective_attack()
		element = src.get_active_element()
	else:
		damage = arrow.damage
		element = arrow.element
	var age: float = arrow.age
	var is_persistent: bool = arrow.is_persistent

	var element_color: Color = Constants.ELEMENT_COLORS.get(element, Color("#B09980"))

	# Arrow thickness based on damage (scaled up for visibility)
	var thickness: float
	if damage <= 2:
		thickness = 6.0
	elif damage <= 4:
		thickness = 10.5
	elif damage <= 6:
		thickness = 15.0
	else:
		thickness = 19.5

	# Contrasting border color
	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	var border_color: Color
	if brightness > 0.5:
		border_color = Color(0.1, 0.1, 0.1)
	else:
		border_color = Color(0.85, 0.85, 0.85)

	# --- Compute animation state ---
	var head_t: float = 1.0      # how far the head has traveled (0=source, 1=target)
	var tail_t: float = 0.0      # how far the tail has dissolved (0=source, 1=target)
	var opacity: float = 1.0

	if is_persistent:
		head_t = 1.0
		tail_t = 0.0
		opacity = 1.0
	else:
		var travel_time: float = arrow.travel_time
		var hold_time: float = arrow.hold_time
		var fade_start: float = travel_time + hold_time

		if age < travel_time:
			# Phase 1: TRAVEL — head moves toward target
			head_t = age / travel_time
			tail_t = 0.0
			opacity = 1.0
		elif age < fade_start:
			# Phase 2: HOLD — full arrow visible
			head_t = 1.0
			tail_t = 0.0
			opacity = 1.0
		else:
			# Phase 3: FADE — tail dissolves toward head
			head_t = 1.0
			var fade_progress: float = (age - fade_start) / (arrow.total_lifetime - fade_start)
			tail_t = fade_progress
			opacity = 1.0 - fade_progress

	# Hover-preview arrows render translucent so they read as "what would happen"
	# rather than a committed attack.
	if arrow.get("is_preview", false):
		opacity *= PREVIEW_OPACITY

	var line_color := Color(element_color.r, element_color.g, element_color.b, opacity)
	var border_draw := Color(border_color.r, border_color.g, border_color.b, opacity * 0.8)

	# Shape dispatch — the (element × shape) 2D look. BOLT (default) keeps the classic arrow.
	var shape: int = int(arrow.get("shape", ProjectileShape.Kind.BOLT))
	if shape == ProjectileShape.Kind.AUTO:
		shape = ProjectileShape.Kind.BOLT
	match shape:
		ProjectileShape.Kind.NONE:
			return
		ProjectileShape.Kind.BURST:
			_draw_orb(to, thickness, element_color, line_color, border_draw)
			return
		ProjectileShape.Kind.BEAM:
			_draw_beam(from, to, thickness, line_color, border_draw)
			return
		ProjectileShape.Kind.CONE:
			_draw_cone(from, to, thickness, line_color, border_draw)
			return

	# Line-based shapes (BOLT, BALL) travel along the segment.
	var draw_from: Vector2 = from.lerp(to, tail_t)  # tail position
	var draw_to: Vector2 = from.lerp(to, head_t)    # head position

	if shape == ProjectileShape.Kind.BALL:
		# A traveling orb head, no shaft.
		_draw_orb(draw_to, thickness, element_color, line_color, border_draw)
		return

	# Skip if segment is too short to draw meaningfully
	if draw_from.distance_to(draw_to) < 2.0:
		return

	# BOLT — the classic arrow: border line + main line + arrowhead.
	draw_line(draw_from, draw_to, border_draw, thickness + 2.5, true)

	# Main line
	draw_line(draw_from, draw_to, line_color, thickness, true)

	# Bright projectile head glow during travel phase
	if not is_persistent and age < arrow.travel_time:
		var glow_color := Color(
			minf(element_color.r + 0.3, 1.0),
			minf(element_color.g + 0.3, 1.0),
			minf(element_color.b + 0.3, 1.0),
			opacity
		)
		draw_circle(draw_to, thickness + 2.0, glow_color)

	# Arrowhead at the head position
	var direction: Vector2 = (to - from).normalized()
	var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
	var head_size: float = thickness * 3.0
	var head_base: Vector2 = draw_to - direction * head_size

	var head_points := PackedVector2Array([
		draw_to,
		head_base + perpendicular * head_size * 0.5,
		head_base - perpendicular * head_size * 0.5,
	])
	draw_colored_polygon(head_points, border_draw)

	var inner_size: float = head_size * 0.7
	var inner_base: Vector2 = draw_to - direction * inner_size
	var inner_points := PackedVector2Array([
		draw_to,
		inner_base + perpendicular * inner_size * 0.5,
		inner_base - perpendicular * inner_size * 0.5,
	])
	draw_colored_polygon(inner_points, line_color)

	# NOTE: tracers no longer draw an inline damage number. Every damage/heal amount is now shown as a
	# large FloatingCombatText number on the target itself — the committed-hit floating number, the
	# hover-preview number on each affected creature, and the end-of-combat direct-attack total painted
	# on the opponent's identity square. Drawing a pill on the line too would just double up the figure.

# ---------------------------------------------------------------------------
# Shape draw helpers (the 2D translation of ProjectileShape) — BALL / BURST orb, BEAM, CONE.
# BOLT is drawn inline in _draw_arrow above (the classic arrow).
# ---------------------------------------------------------------------------

## A glowing filled orb — the head of a BALL projectile and the impact flash of a BURST.
func _draw_orb(pos: Vector2, thickness: float, element_color: Color, line_color: Color, border_draw: Color) -> void:
	var r: float = thickness + 2.0
	draw_circle(pos, r + 2.5, border_draw)
	draw_circle(pos, r, line_color)
	var glow := Color(
		minf(element_color.r + 0.3, 1.0),
		minf(element_color.g + 0.3, 1.0),
		minf(element_color.b + 0.3, 1.0),
		line_color.a * 0.7
	)
	draw_circle(pos, r * 0.55, glow)

## A thin instant full-length streak (hitscan look) — no arrowhead, no travel.
func _draw_beam(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	if from.distance_to(to) < 2.0:
		return
	var t: float = maxf(thickness * 0.5, 3.0)
	draw_line(from, to, border_draw, t + 2.0, true)
	draw_line(from, to, line_color, t, true)

## A translucent wedge widening from the caster toward the target (flames / breath AoE).
func _draw_cone(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	var dir: Vector2 = to - from
	var length: float = dir.length()
	if length < 2.0:
		return
	dir /= length
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var half: float = thickness * 2.5  # spread at the far (target) end
	var fill := Color(line_color.r, line_color.g, line_color.b, line_color.a * 0.5)
	var poly := PackedVector2Array([
		from,
		to + perp * half,
		to - perp * half,
	])
	draw_colored_polygon(poly, fill)
	draw_polyline(PackedVector2Array([from, to + perp * half, to - perp * half, from]), border_draw, 2.0, true)
