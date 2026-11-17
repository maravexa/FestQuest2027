extends Node
## Scoped main-menu layout. Keeps controller node references and navigation callbacks intact.
const Kit = preload("res://shared/ui/design/kit.gd")
var frame: MarginContainer
var scroll: ScrollContainer
var column: VBoxContainer
static func install(root: Control) -> void:
 if root.has_node("DesignMainLayout"): return
 var helper := new(); helper.name = "DesignMainLayout"; root.add_child(helper)
 helper.frame = root.get_node("Frame")
 helper.column = helper.frame.get_node("Row/ContentColumn")
 helper.scroll = ScrollContainer.new(); helper.scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
 root.add_child(helper.scroll); root.move_child(helper.scroll,0)
 helper.frame.reparent(helper.scroll,false)
 helper.frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 helper.frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
 helper.frame.visibility_changed.connect(func(): helper.scroll.visible = helper.frame.visible)
 root.get_viewport().size_changed.connect(helper.fit)
 helper.scroll.resized.connect(helper.fit)
 for child in helper.column.get_children():
  if child is Button:
   child.set_meta("design_main_action",true)
   child.clip_text = true
   child.resized.connect(helper.fit)
 helper.fit.call_deferred()
func fit() -> void:
 if not is_instance_valid(frame): return
 var width := get_viewport().get_visible_rect().size.x
 frame.get_node("Row/LeftSpacer").visible = width >= 1000
 frame.get_node("Row/RightSpacer").visible = width >= 1000
 for edge in ["left","right","bottom"]: frame.add_theme_constant_override("margin_"+edge,16 if width < 840 else 24)
 frame.add_theme_constant_override("margin_top",128)
 column.add_theme_constant_override("separation",16)
 var titles: Array = column.get_node("TitleRow").get_children()
 for title in titles:
  if title is Label:
   var pad := 8 if width < 600 else 18
   if title.get_theme_stylebox("normal").get_content_margin(SIDE_LEFT) != pad:
    var box: StyleBox = title.get_theme_stylebox("normal").duplicate()
    box.set_content_margin(SIDE_LEFT,pad)
    box.set_content_margin(SIDE_RIGHT,pad)
    title.add_theme_stylebox_override("normal",box)
 var title_size := 24
 var short_landscape := get_window().size.y < 600 or get_viewport().get_visible_rect().size.y < 600
 var title_cap := mini(72,roundi(get_viewport().get_visible_rect().size.y*0.16)) if short_landscape else mini(160,roundi(get_viewport().get_visible_rect().size.y*0.14))
 for candidate in range(title_cap,23,-1):
  var required := 16.0 * maxi(0,titles.size()-1)
  for title in titles:
   if title is Label: required += title.get_theme_font("font").get_string_size(title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,candidate).x + title.get_theme_stylebox("normal").get_minimum_size().x
  if required <= maxf(240,minf(column.size.x-16,width-64)):
   title_size = candidate
   break
 for title in titles:
  if title is Label:
   title.add_theme_font_size_override("font_size",title_size)
   title.add_theme_constant_override("outline_size",maxi(2,roundi(title_size*0.08)))
 var buttons: Array = column.get_children().filter(func(child): return child is Button and child.visible)
 var title_height := float(title_size) * 1.3
 var available_height := get_viewport().get_visible_rect().size.y - 128.0 - 24.0 - title_height - 16.0 * buttons.size()
 var action_height := maxf(56.0, available_height / maxf(1.0, buttons.size()))
 for child in buttons:
  if child is Button:
   child.custom_minimum_size = Vector2(0,56)
   child.size_flags_horizontal = Control.SIZE_EXPAND_FILL

   var font: Font = child.get_theme_font("font")
   var style: StyleBox = child.get_theme_stylebox("normal")
   var available: Vector2 = Vector2(column.size.x, action_height) - Vector2(style.get_content_margin(SIDE_LEFT)+style.get_content_margin(SIDE_RIGHT)+16,style.get_content_margin(SIDE_TOP)+style.get_content_margin(SIDE_BOTTOM))
   var fitted := 20
   for points in range(mini(96,roundi(action_height*0.55)),19,-1):
    var glyph: Vector2 = font.get_string_size(child.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points)
    if glyph.x <= available.x and glyph.y <= available.y:
     fitted = points
     break
   if child.get_theme_font_size("font_size") != fitted: child.add_theme_font_size_override("font_size",fitted)
