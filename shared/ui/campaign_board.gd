extends PanelContainer
## Equal campaign posters share a viewport-sized board; content cannot enlarge a season page.
var items:=GridContainer.new()
var scroll:=ScrollContainer.new()
var inset:=18
var gap:=16
var framed:=true
var _margin:=MarginContainer.new()
func _init()->void:
 var margin:MarginContainer=_margin
 add_child(margin)
 scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;scroll.follow_focus=true;margin.add_child(scroll)
 items.size_flags_horizontal=Control.SIZE_EXPAND_FILL;items.size_flags_vertical=Control.SIZE_EXPAND_FILL
 items.add_theme_constant_override("h_separation",gap);items.add_theme_constant_override("v_separation",gap)
 scroll.add_child(items)
func _ready()->void:
 if framed:add_theme_stylebox_override("panel",preload("res://shared/ui/bounty_poster_visuals.gd").board_style())
 else:add_theme_stylebox_override("panel",StyleBoxEmpty.new())
 for edge:String in ["left","right","top","bottom"]:_margin.add_theme_constant_override("margin_"+edge,inset)
 items.add_theme_constant_override("h_separation",gap);items.add_theme_constant_override("v_separation",gap)
 scroll.resized.connect(layout_items);items.child_order_changed.connect(layout_items);layout_items.call_deferred()
func layout_items()->void:
 if not is_inside_tree():return
 var landscape:=get_viewport_rect().size.x>=get_viewport_rect().size.y
 items.columns=maxi(1,items.get_child_count()) if landscape else mini(2,maxi(1,items.get_child_count()))
 scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED if landscape else ScrollContainer.SCROLL_MODE_AUTO
 for poster:Control in items.get_children():poster.custom_minimum_size=Vector2(0,maxf(0,scroll.size.y-2) if landscape else 420)
