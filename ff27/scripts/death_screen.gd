## DeathScreen — the overworld "You Died" overlay shown when the player's health hits 0. A full-screen
## dark-red vignette that fades in over a big "You Died" title and a Retry button. Built entirely in code
## on its own top CanvasLayer (PROCESS_MODE_ALWAYS) so it draws over the HUD and keeps animating even if
## the tree is paused. Retry emits `retry_requested`; OverworldController handles the actual respawn
## (restore health + reposition the persistent player at the map spawn — no map reload).
class_name DeathScreen
extends CanvasLayer

signal retry_requested()

const DIM_COLOR: Color = Color(0.06, 0.0, 0.0, 0.88)
const FADE_TIME: float = 0.9

var _dim: ColorRect = null
var _retry: Button = null


func _ready() -> void:
	layer = 95   # above the HUD (and below the pause layer at 100)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	# Full-screen vignette; STOP mouse filter so clicks can't fall through to the world behind it.
	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(DIM_COLOR.r, DIM_COLOR.g, DIM_COLOR.b, 0.0)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 44)
	center.add_child(vb)

	var title: Label = Label.new()
	title.text = "You Died"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 96)
	title.add_theme_color_override("font_color", Color(0.78, 0.09, 0.09))
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	vb.add_child(title)

	_retry = Button.new()
	_retry.text = "Retry"
	_retry.custom_minimum_size = Vector2(240, 60)
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_retry.add_theme_font_size_override("font_size", 30)
	_retry.pressed.connect(_on_retry_pressed)
	vb.add_child(_retry)


func _on_retry_pressed() -> void:
	retry_requested.emit()


## Reveals the screen and fades the vignette in. The Retry button grabs focus so a keyboard/controller
## can trigger it too.
func show_death() -> void:
	visible = true
	if _dim != null:
		_dim.color = Color(DIM_COLOR.r, DIM_COLOR.g, DIM_COLOR.b, 0.0)
		var tw: Tween = create_tween()
		tw.tween_property(_dim, "color:a", DIM_COLOR.a, FADE_TIME)
	if _retry != null:
		_retry.grab_focus()


func hide_death() -> void:
	visible = false
