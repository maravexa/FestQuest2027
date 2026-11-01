extends HandCard
## Menu-only fixed face. Inherits input compatibility, never gameplay UI construction.
var face_mode := "core"
var stacked := false
var _model: Variant
var _definition: CardDefinition
var _values: Array = []
var _stances: Array = []
var _bottom := ""
var _type_text := ""
var _cost_text := ""
var _fill := Color("252635")
var _accent := Color.GRAY
var _rarity := Color.WHITE
var _rules: RichTextLabel
var _cost: RichTextLabel
var _badges: RichTextLabel
var _art_stats: RichTextLabel
var _lock_text: Label
var _face_art := Rect2()
var _face_rules := Rect2()
var _face_stances := Rect2()
var _face_type := Rect2()
var _bound_identity := false

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_content_host = Control.new()
	_content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content_host)
	_art_rect = TextureRect.new()
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content_host.add_child(_art_rect)
	_name_label = Label.new()
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_content_host.add_child(_name_label)
	_rules = _rich()
	_cost = _rich()
	_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cost.autowrap_mode = TextServer.AUTOWRAP_OFF
	_badges = _rich()
	_badges.autowrap_mode = TextServer.AUTOWRAP_OFF
	_art_stats = _rich()
	_art_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_art_stats.autowrap_mode = TextServer.AUTOWRAP_OFF
	_lock_text = Label.new()
	_lock_text.text = "LOCKED"
	_lock_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lock_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lock_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lock_text.add_theme_color_override("font_color", LOCKED_LABEL_COLOR)
	_lock_text.add_theme_constant_override("outline_size", 4)
	var lock_style := StyleBoxFlat.new()
	lock_style.bg_color = Color(0,0,0,0.8)
	_lock_text.add_theme_stylebox_override("normal", lock_style)
	_lock_text.hide()
	_content_host.add_child(_lock_text)
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	PanelButtonFocus.attach(self, _activate)
	focus_entered.connect(_on_mouse_entered)
	focus_exited.connect(_on_mouse_exited)
	if UITouch.is_touch_device():
		_long_press = UITouch.LongPressTracker.new()
		_long_press.on_long_press = func() -> void: hand_card_right_clicked.emit(hand_index)
	resized.connect(_layout_face)
	_layout_face()

func _rich() -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content_host.add_child(label)
	return label

func setup(card: TCGCardInstance, index: int, display_spawn_cost: int = -1) -> void:
	release_art()
	_card = card
	if card == null: return
	_definition = card.definition
	hand_index = index
	_display_spawn_cost = display_spawn_cost
	_bound_identity = true
	var d := _definition
	_fill = Constants.GUILD_COLORS.get(d.faction, Color("252635")).lerp(Constants.GUILD_FILL_COLORS.get(d.faction, Color.GRAY), 0.35)
	_accent = Constants.GUILD_ALT_COLORS.get(d.faction, Color.GRAY)
	_rarity = Constants.RARITY_COLORS.get(d.rarity, Color.WHITE)
	_name_label.text = d.card_name
	_values = [d.hp, d.attack, d.defense, StatDisplay.speed_display_value(d.card_class, d.speed)]
	_type_text = Constants.CardClass.keys()[d.card_class]
	var cost := display_spawn_cost if display_spawn_cost >= 0 else card.get_spawn_cost()
	_cost_text = str(cost) if cost > 0 else ""
	_bottom = _get_gear_subtype_name(d) if d.card_class == Constants.CardClass.GEAR else d.subclass.to_upper() if d.card_class == Constants.CardClass.SPECIAL and not d.subclass.is_empty() else "SPECIAL" if d.card_class == Constants.CardClass.SPECIAL else ""
	_stances = [] if not _bottom.is_empty() else [d.attack_ability, d.defense_ability]
	_layout_face()

func get_card_def() -> CardDefinition: return _definition
func get_card_instance() -> TCGCardInstance: return _card
func get_presentation() -> Variant: return _model

func release_art() -> void:
	_art_generation += 1
	ArtworkService.shared().cancel(_art_subscription)
	_art_subscription = 0
	_card = null; _definition = null; _model = null; _bound_identity = false
	hand_index = -1
	_values.clear(); _stances.clear(); _bottom = ""; _type_text = ""; _cost_text = ""
	_selected = false; _violation = false; _locked = false; _dimmed = false
	_preview_touch_index = -1
	if _long_press != null: _long_press.cancel()
	for label in [_name_label, _rules, _cost, _badges, _art_stats]:
		if label != null: label.text = ""
	if _art_rect != null: _art_rect.texture = null; _art_rect.hide()
	if _lock_text != null: _lock_text.hide()
	if _violation_wash != null: _violation_wash.hide()
	modulate = Color.WHITE
	queue_redraw()

func apply_browser_artwork(texture: Texture2D) -> void:
	if not _bound_identity: return
	_art_rect.texture = texture
	_art_rect.visible = texture != null
	queue_redraw()

func set_locked(value: bool) -> void:
	_locked = value
	_lock_text.visible = value
	_apply_tint()
	queue_redraw()
func set_violation(value: bool) -> void:
	_violation = value
	if value and _violation_wash == null:
		_build_violation_wash()
	if _violation_wash != null: _violation_wash.visible = value
	queue_redraw()
func _apply_border() -> void: queue_redraw()

func _put(control: Control, rect: Rect2) -> void:
	control.position = rect.position
	control.size = rect.size.max(Vector2.ZERO)

func _layout_face() -> void:
	if _name_label == null: return
	var w := maxf(1, size.x - 4)
	var h := maxf(1, size.y - 4)
	var top := Vector2(2,2)
	var point := maxi(8, roundi(minf(size.x / 205.0, 1.0) * 22))
	_name_label.add_theme_font_size_override("font_size", point)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_face_art = Rect2(top + Vector2(0,h*0.1), Vector2(w,h*0.6))
	_put(_name_label,Rect2(top+Vector2(3,h*0.7),Vector2(w-6,h*0.1)))
	_face_stances = Rect2(top+Vector2(0,h*0.8),Vector2(w,h*0.1))
	_face_type = Rect2(top+Vector2(0,h*0.9),Vector2(w,h*0.1))
	_put(_art_rect,_face_art)
	_put(_lock_text,Rect2(Vector2(2,size.y*0.42),Vector2(w,size.y*0.16)))
	for label in [_rules,_cost,_badges,_art_stats]:label.hide()
	queue_redraw()

func _line(text: String, rect: Rect2, point: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := get_theme_font("font","Label")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, point).x
	var x := rect.position.x + (maxf(0,rect.size.x-width)*0.5 if align==HORIZONTAL_ALIGNMENT_CENTER else maxf(0,rect.size.x-width) if align==HORIZONTAL_ALIGNMENT_RIGHT else 0.0)
	var y := rect.position.y+(rect.size.y-font.get_height(point))*0.5+font.get_ascent(point)
	draw_string(font,Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,rect.size.x,point,color)

func _draw() -> void:
	if not _bound_identity: return
	var rect := Rect2(Vector2.ONE,size-Vector2.ONE*2)
	draw_rect(rect,_fill)
	var color := VIOLATION_BORDER_COLOR if _violation else Color.GOLD if _selected else _accent
	draw_rect(rect,color,false,4 if _violation else 3 if _selected else 2)
	if _art_rect.texture == null: draw_rect(_face_art,_accent.darkened(0.65))
	_draw_core()
	if _locked:
		draw_rect(Rect2(Vector2(2,size.y*0.42),Vector2(size.x-4,size.y*0.16)),Color(0,0,0,0.8))

func _draw_core() -> void:
	var point := maxi(8,roundi(minf(size.x/205.0,1.0)*24))
	for i in _values.size():
		_line("•" if int(_values[i])==0 else str(_values[i]),Rect2(Vector2(2+i*(size.x-4)/4,2),Vector2((size.x-4)/4,size.y*0.1)),point,Constants.STAT_COLORS[STAT_ORDER[i]])
	_line(_type_text,_face_type,point,_rarity)
	_line(_cost_text,_face_type.grow(-3),point,Color.WHITE,HORIZONTAL_ALIGNMENT_RIGHT)
	if not _bottom.is_empty():_line(_bottom,_face_stances,point,Color("aaaaaa"))
	for side in _stances.size():
		var ability:CardAbility=_stances[side]
		var cell:=Rect2(_face_stances.position+Vector2(side*_face_stances.size.x/2,0),Vector2(_face_stances.size.x/2-1,_face_stances.size.y))
		draw_rect(cell,Constants.ELEMENT_COLORS.get(ability.element if ability!=null else Constants.ElementType.PHYSICAL,Color.GRAY))
		if ability==null:continue
		var parts:Array=[]
		var icon:Texture2D=Constants.get_attack_type_icon(ability.attack_type)
		if icon!=null:parts.append({"icon":icon,"color":Constants.STAT_COLORS.dmg if side==0 else Constants.STAT_COLORS.shd})
		for stat in [[ability.damage_modifier,"dmg"],[ability.shield_modifier,"shd"],[ability.speed_modifier,"spd"],[ability.health_modifier,"hp"]]:
			if stat[0]!=0:parts.append({"text":"%+d"%int(stat[0]),"color":Constants.STAT_COLORS[stat[1]]})
		var edge:=minf(cell.size.y-2,cell.size.x/maxi(1,parts.size()))
		var x:=cell.position.x+(cell.size.x-edge*parts.size())/2
		for part in parts:
			var pill:=Rect2(Vector2(x,cell.position.y+1),Vector2(edge,cell.size.y-2));draw_rect(pill,part.color);draw_rect(pill,Color.BLACK,false,1)
			if part.has("icon"):draw_texture_rect(part.icon,pill.grow(-2),false)
			else:_line(part.text,pill,mini(point,maxi(7,int(edge*0.7))),Color.WHITE)
			x+=edge

func _activate() -> void:
	if _bound_identity: super._activate()

func _on_mouse_entered() -> void:
	if _bound_identity: super._on_mouse_entered()

func _on_gui_input(event: InputEvent) -> void:
	if _bound_identity: super._on_gui_input(event)
