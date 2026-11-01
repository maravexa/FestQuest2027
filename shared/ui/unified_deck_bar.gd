extends Button
## Pinned identity bar shared by both deck flows; details live in the config picker.
var picture: TextureRect
var caption: Label
func _init() -> void:
	custom_minimum_size.y=104;size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var row:=HBoxContainer.new();row.add_theme_constant_override("separation",12)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);row.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(row)
	picture=TextureRect.new();picture.custom_minimum_size.x=104;picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED;picture.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(picture)
	caption=Label.new();caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL;caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;caption.add_theme_font_size_override("font_size",26)
	caption.clip_text=true;caption.mouse_filter=Control.MOUSE_FILTER_IGNORE;row.add_child(caption)
func display(title: String, texture: Texture2D, color: Color) -> void:
	caption.text=title;tooltip_text=title;picture.texture=texture
	var gradient:=Gradient.new();gradient.colors=PackedColorArray([color.darkened(0.7),color.darkened(0.3),color.darkened(0.65)])
	gradient.offsets=PackedFloat32Array([0,0.5,1]);var tex:=GradientTexture2D.new();tex.gradient=gradient
	var style:=StyleBoxTexture.new();style.texture=tex
	for state in ["normal","hover","pressed","focus"]:add_theme_stylebox_override(state,style)
