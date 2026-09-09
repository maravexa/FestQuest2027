## FocusFramingOverlay — interactive crop-framing overlay for the card editor's focus panel.
##
## Covers the full source art. Dragging sets the normalized focal point; it draws the crop box and
## focal dot that ArtFocus.make_atlas() will sample, so the overlay and the live square preview stay
## in lockstep (one shared crop math). It only reports changes via `focus_changed`; the controller
## owns the card's ArtFocus and rebuilds the preview.
class_name FocusFramingOverlay
extends Control

signal focus_changed(focal_point: Vector2)
## Emitted when the pointer wheel changes the crop zoom while it is over the art. Controllers keep
## owning/persisting the ArtFocus; this shared overlay only turns the wheel into the same value the
## existing slider would have produced.
signal zoom_changed(value: float)

const ZOOM_MIN: float = 1.0
const ZOOM_MAX: float = 3.0
const ZOOM_STEP: float = 0.05

## Source image dimensions (pixels). Set on card load so the crop box matches the resolver exactly.
var source_size: Vector2 = Vector2(1.0, 1.0)
var focal_point: Vector2 = Vector2(0.5, 0.5)
var zoom: float = 1.0

var _dragging: bool = false

## Syncs the overlay to the current framing (called on card/art load and on zoom changes).
func set_framing(p_source_size: Vector2, p_focal: Vector2, p_zoom: float) -> void:
	source_size = p_source_size
	focal_point = p_focal
	zoom = p_zoom
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			if event.pressed:
				_apply(event.position)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var direction: float = 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			var next_zoom: float = clampf(zoom + direction * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			if not is_equal_approx(next_zoom, zoom):
				zoom = next_zoom
				zoom_changed.emit(zoom)
				queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_apply(event.position)

func _apply(pos: Vector2) -> void:
	var s := size
	if s.x <= 0.0 or s.y <= 0.0:
		return
	focal_point = Vector2(clampf(pos.x / s.x, 0.0, 1.0), clampf(pos.y / s.y, 0.0, 1.0))
	focus_changed.emit(focal_point)
	queue_redraw()

func _draw() -> void:
	var s := size
	if s.x <= 0.0 or s.y <= 0.0:
		return

	# The square the resolver samples: side = min(sw, sh) / zoom in source pixels, scaled into the
	# overlay and clamped to bounds. The overlay shares the source aspect (its AspectRatioContainer
	# parent matches sw/sh), so the x- and y-scale are equal and the box reads square.
	var sw := maxf(source_size.x, 1.0)
	var sh := maxf(source_size.y, 1.0)
	var z := maxf(zoom, 0.01)
	var region_px := minf(sw, sh) / z
	var box_w := region_px / sw * s.x
	var box_h := region_px / sh * s.y

	var cx := focal_point.x * s.x
	var cy := focal_point.y * s.y
	var bx := clampf(cx - box_w * 0.5, 0.0, maxf(s.x - box_w, 0.0))
	var by := clampf(cy - box_h * 0.5, 0.0, maxf(s.y - box_h, 0.0))

	# Dim everything outside the crop box so the framed region reads clearly.
	var dim := Color(0.0, 0.0, 0.0, 0.45)
	draw_rect(Rect2(0.0, 0.0, s.x, by), dim)
	draw_rect(Rect2(0.0, by + box_h, s.x, s.y - (by + box_h)), dim)
	draw_rect(Rect2(0.0, by, bx, box_h), dim)
	draw_rect(Rect2(bx + box_w, by, s.x - (bx + box_w), box_h), dim)

	# Crop-box outline + focal dot (black ring under a bright core for contrast over any art).
	draw_rect(Rect2(bx, by, box_w, box_h), Color(1.0, 1.0, 1.0, 0.9), false, 2.0)
	draw_circle(Vector2(cx, cy), 6.0, Color(0.0, 0.0, 0.0, 0.8))
	draw_circle(Vector2(cx, cy), 4.0, Color(1.0, 0.85, 0.2, 1.0))
