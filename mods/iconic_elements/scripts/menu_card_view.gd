extends "res://icons_tcg/ui/menu_card_view.gd"
## Lightweight Elements face using the same rules/status/cost formatters as details.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const PreparedText = preload("res://mods/iconic_elements/scripts/prepared_menu_text.gd")
var compact_face := true
var _payload: Dictionary = {}
var _badge_source := ""
var _rules_source := ""
var _cost_source := ""

static func create(compact: bool, overlapped: bool = false) -> HandCard:
	var view := new()
	view.compact_face = compact or overlapped
	view.stacked = overlapped
	return view

func setup(card: TCGCardInstance, index: int, display_spawn_cost: int = -1) -> void:
	setup_presentation(Adapter.presentation(card.definition.get_meta("iconic_elements",{}),false),index,display_spawn_cost)
	_card=card;_definition=card.definition

func setup_presentation(model: Variant,index: int = -1, display_spawn_cost: int = -1) -> void:
	release_art()
	if model==null:return
	_model=model;_payload=model.payload;hand_index=index;_display_spawn_cost=display_spawn_cost
	if model.hidden:return
	_bound_identity=true
	var prepared := PreparedText.values(_payload, model.title, compact_face)
	_fill = prepared.fill
	_accent = prepared.accent
	_name_label.text = prepared.title
	_rules_source = prepared.rules
	_badge_source = prepared.badges
	_cost_source = prepared.cost
	_art_stats.text = prepared.stats
	_type_text = prepared.type
	_layout_face()

func release_art()->void:
	super.release_art()
	_payload={};_badge_source="";_rules_source="";_cost_source=""

func apply_browser_artwork(texture:Texture2D)->void:
	if not _bound_identity:return
	var art:=texture
	if not compact_face and texture!=null:art=ArtFocus.make_atlas(texture,Adapter.card_focus(_payload),1.0)
	super.apply_browser_artwork(art)

func _layout_face()->void:
	if _name_label==null or not _bound_identity:return
	var w:=maxf(1,size.x-8);var h:=maxf(1,size.y-8)
	var factor:=size.x/300.0
	var point:=maxi(8,roundi(26*factor))
	_set_font(_name_label,"font_size",point)
	_name_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT if compact_face else HORIZONTAL_ALIGNMENT_CENTER
	var heading:=h*0.13 if compact_face else h*0.1
	if stacked:heading=maxf(32,h*0.22)
	var cost_width:=minf(w*0.36,72*factor) if not stacked else 0.0
	_put(_name_label,Rect2(Vector2(6,4 if compact_face else h*0.7+4),Vector2(w-cost_width,heading)))
	if stacked:
		var font:=_name_label.get_theme_font("font")
		while point>6 and font.get_string_size(_name_label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,point).x>w:point-=1
		_set_font(_name_label,"font_size",point)
	_face_art=Rect2(Vector2(4,4+heading),Vector2(w,h*0.47)) if compact_face else Rect2(Vector2(4,4+h*0.1),Vector2(w,h*0.6))
	_put(_art_rect,_face_art)
	var rules_top:=_face_art.end.y+3 if compact_face else h*0.8+4
	var badge_height:=maxf(12,roundi(22*factor)) if not _badge_source.is_empty() else 0.0
	_face_rules=Rect2(Vector2(4,rules_top),Vector2(w,maxf(1,size.y-8-rules_top))) if compact_face else Rect2(Vector2(4,rules_top),Vector2(w,h*0.1))
	_put(_rules,Rect2(_face_rules.position+Vector2(4,2),_face_rules.size-Vector2(8,badge_height+4)))
	_put(_badges,Rect2(Vector2(8,_face_rules.end.y-badge_height-2),Vector2(w-8,badge_height)))
	_put(_cost,Rect2(Vector2(size.x-4-cost_width,4 if compact_face else h*0.9+4),Vector2(cost_width,heading)))
	if not compact_face:_put(_cost,Rect2(Vector2(size.x-w*0.4-4,h*0.9+4),Vector2(w*0.4,h*0.1)))
	_put(_art_stats,Rect2(Vector2(6,_face_art.end.y-32*factor),Vector2(w-8,maxf(12,32*factor))))
	var rules_point:=maxi(8,roundi((28 if compact_face else 26)*factor))
	for label in [_rules,_badges,_cost,_art_stats]:
		_set_font(label,"normal_font_size",rules_point)
		_set_font(label,"bold_font_size",rules_point)
		label.add_theme_color_override("default_color",Color.WHITE)
	_set_text(_rules,_rules_source.replace("14x14","%dx%d"%[rules_point-2,rules_point-2]))
	_set_text(_cost,_cost_source.replace("14x14","%dx%d"%[maxi(10,point),maxi(10,point)]))
	_set_text(_badges,_badge_source)
	var badge_point:=maxi(1,roundi(22*factor))
	while badge_point>1:
		_set_font(_badges,"normal_font_size",badge_point)
		_set_text(_badges,_badge_source.replace("14x14","%dx%d"%[badge_point,badge_point]))
		if _badges.get_content_width()<=_badges.size.x:break
		badge_point-=1
	_rules.show();_cost.visible=not stacked;_badges.visible=not _badge_source.is_empty();_art_stats.visible=compact_face
	_put(_lock_text,Rect2(Vector2(2,size.y*0.42),Vector2(w,size.y*0.16)))
	queue_redraw()

func _draw_core()->void:
	var point:=maxi(8,roundi(24*size.x/300.0))
	draw_rect(_face_rules,Adapter.text_surface(0.84))
	draw_rect(_face_rules,_accent.darkened(0.35),false,1)
	if compact_face:
		if bool(_payload.get("upgraded",false)):_line("★",Rect2(Vector2(size.x-24,size.y-20),Vector2(20,16)),point,Color.GOLD)
	else:
		var kind:=str(_payload.get("kind",""))
		var left:="%d HP"%int(_payload.get("hp",0)) if kind=="creature" else kind.capitalize()
		var right:="%d %s"%[_payload.get("block",0) if kind=="shield" else _payload.get("attack",0),"BLK" if kind=="shield" else "ATK"] if kind in ["creature","weapon","shield"] else ""
		_line(left,Rect2(Vector2(4,4),Vector2(size.x*0.5-4,size.y*0.1)),point,Constants.STAT_COLORS.hp)
		_line(right,Rect2(Vector2(size.x*0.5,4),Vector2(size.x*0.5-4,size.y*0.1)),point,Constants.STAT_COLORS.dmg)
		_line(_type_text,Rect2(Vector2(4,size.y*0.9),Vector2(size.x*0.6,size.y*0.1-4)),point,_accent)

## Avoid invalidating text shaping when a resize leaves its semantic size unchanged.
func _set_font(label: Control, key: StringName, value: int) -> void:
	if not label.has_theme_font_size_override(key) or label.get_theme_font_size(key) != value:
		label.add_theme_font_size_override(key,value)
func _set_text(label: RichTextLabel, value: String) -> void:
	if label.text != value: label.text = value
