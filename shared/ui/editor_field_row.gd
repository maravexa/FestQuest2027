extends BoxContainer
const CONTROL_HEIGHT := 62.0
## One label/control/validation geometry for both card editors.
static func create(title: String, field: Control) -> BoxContainer:
	var row := new(); row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	var label := Label.new(); label.text = title; label.add_theme_font_size_override("font_size", 18)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; row.add_child(label)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.y = maxf(CONTROL_HEIGHT, field.custom_minimum_size.y)
	var text: Control = field.get_line_edit() if field is SpinBox else field
	if field is ThemedDropdown: field.manage_font_size = false
	text.add_theme_font_size_override("font_size", 18)
	if field is ThemedDropdown: field.refresh_face_metrics()
	if field is SpinBox: field.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(field)
	if not field.has_meta("editor_audio_preview"):
		var accessory := Control.new(); accessory.name="AccessorySlot"
		accessory.custom_minimum_size.x=56;row.add_child(accessory)
	row.resized.connect(row._adapt)
	row._adapt.call_deferred()
	return row

var _last_width := -1.0
func _process(_delta: float) -> void:
	if is_equal_approx(size.x,_last_width): return
	_last_width = size.x
	_adapt()

func _adapt() -> void:
	var row := self
	var label := get_child(0) as Label
	if label == null: return
	var available := row.size.x
	var parent := row.get_parent()
	while parent != null:
		if parent is Control and parent.size.x>0: available = minf(available, maxf(1,parent.size.x - 24))
		parent = parent.get_parent()
	row.vertical = available < 360
	var accessory := get_node_or_null("AccessorySlot") as Control
	if accessory!=null: accessory.visible=not row.vertical
	var fs := 22 if available < 700 else (26 if available < 1100 else 30)
	label.add_theme_font_size_override("font_size", fs)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 0 if row.vertical else floorf(available * 0.36)
	label.size_flags_horizontal = Control.SIZE_FILL
	var field := get_child(1) as Control
	style_field(field, fs)

static func style_field(field: Control, fs: int = 22) -> void:
	field.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	field.custom_minimum_size.y = maxf(CONTROL_HEIGHT, field.custom_minimum_size.y)
	if field is BoxContainer:
		for child in field.get_children():
			if child is Control: style_field(child,fs)
	var text: Control = field.get_line_edit() if field is SpinBox else field
	text.set_meta("editor_semantic_size",true)
	text.add_theme_font_size_override("font_size", fs)
	if field is OptionButton:
		field.get_popup().add_theme_font_size_override("font_size", fs)
	if field is ThemedDropdown:
		field.manage_font_size = false
		field.refresh_face_metrics()
	if field is CheckBox and not field.has_meta("editor_checkbox"):style_checkbox(field)

static func style_checkbox(field: CheckBox, border: Color = Color(0.65,0.65,0.7)) -> void:
	if border.get_luminance()<0.15:border=border.lightened(0.35)
	field.set_meta("editor_checkbox",true)
	field.set_meta("editor_semantic_size",true)
	field.custom_minimum_size.y=CONTROL_HEIGHT
	field.add_theme_font_size_override("font_size",24)
	for checked in [false,true]:
		var image:=Image.create(32,32,false,Image.FORMAT_RGBA8);image.fill(Color(0.12,0.12,0.14))
		for x in 32:
			for y in 32:
				if x<3 or y<3 or x>=29 or y>=29:image.set_pixel(x,y,border)
				elif checked and x>=8 and x<24 and y>=8 and y<24:image.set_pixel(x,y,border.lightened(0.25))
		field.add_theme_icon_override("checked" if checked else "unchecked",ImageTexture.create_from_image(image))
	field.add_theme_constant_override("h_separation",12)
