## ToastNotifier — reusable stacked toast notifications (top-right corner).
## Extracted from the FF27 loot popup so any layer can reuse the same
## slide-in / hold / fade-out stack without re-rolling the tween code.
## Subclass (or instance) and call show_toast() with any Control; make_panel()
## builds the standard accent-dot + title + dim-suffix toast body.
class_name ToastNotifier
extends CanvasLayer

const MAX_VISIBLE: int = 5
const HOLD_TIME: float = 2.5
const FADE_TIME: float = 0.5

var _toast_container: VBoxContainer


func _ready() -> void:
	layer = 5
	_toast_container = VBoxContainer.new()
	_toast_container.anchors_preset = Control.PRESET_TOP_RIGHT
	_toast_container.anchor_left = 1.0
	_toast_container.anchor_right = 1.0
	_toast_container.anchor_top = 0.0
	_toast_container.anchor_bottom = 0.0
	_toast_container.offset_left = -320
	_toast_container.offset_right = -20
	_toast_container.offset_top = 20
	_toast_container.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toast_container.add_theme_constant_override("separation", 4)
	add_child(_toast_container)


## Pushes a toast onto the stack (newest on top), trimming the oldest beyond
## MAX_VISIBLE, then runs the slide-in / hold / fade-out animation and frees
## the entry when done.
func show_toast(entry: Control) -> void:
	# Detach the oldest entry SYNCHRONOUSLY (remove_child) before queue_free: queue_free is
	# deferred, so get_child_count() would not drop until end-of-frame — checking it in this
	# loop after a bare queue_free spins forever the moment a burst pushes the stack to
	# MAX_VISIBLE within one frame (rapid loot pickups), hanging the main thread.
	while _toast_container.get_child_count() >= MAX_VISIBLE:
		var oldest: Node = _toast_container.get_child(
			_toast_container.get_child_count() - 1
		)
		_toast_container.remove_child(oldest)
		oldest.queue_free()

	_toast_container.add_child(entry)
	_toast_container.move_child(entry, 0)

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


## Builds the standard toast body: accent-colored dot + accent-colored title +
## optional dim gray suffix (e.g. an "x3" quantity).
static func make_panel(title: String, accent: Color, suffix: String = "") -> PanelContainer:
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

	var dot: ColorRect = ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.color = accent
	hbox.add_child(dot)

	# BODY / CAPTION roles (docs/TEXT_LEGIBILITY_AUDIT.md). The accent is a caller-supplied item
	# colour — rarity tints and guild colours both land here — so it passes through the role's
	# legibility floor rather than being trusted as-is.
	var name_label: Label = Label.new()
	name_label.text = title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(name_label, UITextStandard.Role.BODY, {"color": accent})
	hbox.add_child(name_label)

	if suffix != "":
		var suffix_label: Label = Label.new()
		suffix_label.text = suffix
		UITextStandard.attach(suffix_label, UITextStandard.Role.CAPTION)
		hbox.add_child(suffix_label)

	return panel
