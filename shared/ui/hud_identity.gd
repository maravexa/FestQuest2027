## Passive account/fighter presentation. Owners supply identity; no combat, input or profile writes.
extends HBoxContainer
var portrait: TextureRect
var name_label: Label
var details: VBoxContainer
var _holder: Control
var _fallback: Label
var _built := false

static func portrait_side(canvas_height: float) -> float:
	# A common 108 px logical tile at the reference 1080 canvas, bounded at 96..128.
	return clampf(roundf(canvas_height * 0.1),96.0,128.0)

func setup(context: StringName) -> void:
	if _built: return
	_built = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation",12)
	_holder = Control.new()
	_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	var backing := Panel.new()
	backing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06,0.08,0.12,0.94)
	style.border_color = Color(0.48,0.55,0.67)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	backing.add_theme_stylebox_override("panel",style)
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder.add_child(backing)
	portrait = TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_SCALE # ArtFocus supplies a square atlas.
	portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	portrait.offset_left = 2; portrait.offset_top = 2; portrait.offset_right = -2; portrait.offset_bottom = -2
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder.add_child(portrait)
	_fallback = Label.new()
	_fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_fallback,UITextStandard.Role.STAT,{"base_size":32,"context":context})
	_holder.add_child(_fallback)
	details = VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(details)
	name_label = Label.new()
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(name_label,UITextStandard.Role.STAT,{"base_size":22,"context":context})
	details.add_child(name_label)
	set_metrics(1080,280)

func set_identity(source: Texture2D, display_name: String, focus: ArtFocus = null) -> void:
	name_label.text = display_name
	portrait.texture = ArtFocus.make_atlas(source,focus) if source != null else null
	_fallback.text = display_name.left(2).to_upper()
	_fallback.visible = source == null

func set_metrics(canvas_height: float, detail_width: float) -> void:
	var side := portrait_side(canvas_height)
	_holder.custom_minimum_size = Vector2.ONE * side
	_holder.size = Vector2.ONE * side
	details.custom_minimum_size.x = detail_width
	custom_minimum_size.x = side + 12.0 + detail_width
	size.x = custom_minimum_size.x
	# Holder remains square even when wrapping names and stacked stats make the row taller.
