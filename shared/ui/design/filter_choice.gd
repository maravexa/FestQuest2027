extends RefCounted
## Sort and Display use one state/geometry contract; consumers own semantics.
static func apply(button: Button, active: bool, accent: Color) -> void:
 button.set_meta("shared_filter_choice",accent)
 button.add_theme_font_size_override("font_size",18)
 button.custom_minimum_size=Vector2(56,56)
 button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 button.focus_mode=Control.FOCUS_ALL
 button.add_theme_color_override("font_color",Color.WHITE)
 for state in ["normal","hover","pressed"]:
  var box := StyleBoxFlat.new()
  box.bg_color=accent.lerp(Color.BLACK,(0.3 if active else 0.65) if state=="normal" else 0.15)
  box.border_color=accent;box.set_border_width_all(2 if active else 1);box.set_corner_radius_all(4)
  box.content_margin_left=6;box.content_margin_right=6;box.content_margin_top=4;box.content_margin_bottom=4
  button.add_theme_stylebox_override(state,box)
 button.add_theme_stylebox_override("focus",preload("res://shared/ui/design/kit.gd").box(Color.TRANSPARENT,Color("ffe29a"),3))
