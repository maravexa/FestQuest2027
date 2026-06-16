## TDResultOverlay — the IconsTD end-of-match screen (VICTORY / DEFEAT + stars + Retry / Continue).
##
## A full-rect overlay TDBattleController parks over the match when it ends. Emits retry_requested
## and continue_requested; the controller owns what those mean (rebuild the match vs. report the
## result) and keeps a reference so its pause/time logic knows a blocking overlay is up.
##
## (Strong candidate to promote to a shared end-of-match overlay across the mini-games later — the
## victory/defeat + stars + retry/continue shape is common to all three.)
class_name TDResultOverlay
extends Control

signal retry_requested
signal continue_requested

## Builds the overlay contents for a finished match. `stars` is only shown on a win.
func setup(won: bool, stars: int) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0, 0, 0, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var box: VBoxContainer = VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.add_theme_constant_override("separation", 24)
	add_child(box)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "VICTORY" if won else "DEFEAT", 96)
	title.add_theme_color_override("font_color", Color("#5CE65C") if won else Color("#FF6B6B"))
	box.add_child(title)

	if won:
		var stars_label: Label = Label.new()
		stars_label.text = TDFormat.stars_text(stars)
		stars_label.add_theme_font_size_override("font_size", 64)
		stars_label.add_theme_color_override("font_color", Color("#FFD24A"))
		stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(stars_label)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)

	var retry: Button = Button.new()
	retry.text = "RETRY"
	MenuStyle.style_menu_button(retry, 28, 220, 64)
	retry.pressed.connect(func() -> void: retry_requested.emit())
	row.add_child(retry)

	var cont: Button = Button.new()
	cont.text = "CONTINUE"
	MenuStyle.style_menu_button(cont, 28, 220, 64)
	MenuStyle.style_start_button(cont)
	cont.pressed.connect(func() -> void: continue_requested.emit())
	row.add_child(cont)
