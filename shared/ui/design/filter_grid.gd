extends RefCounted
## Stable adaptive chip columns; IDs/order/callbacks remain with the consumer.
static func attach(grid: GridContainer, maximum := 12, reference: GridContainer = null) -> void:
 if grid.has_meta("ui36_chip_grid"): return
 grid.set_meta("ui36_chip_grid",true)
 grid.add_theme_constant_override("h_separation",8);grid.add_theme_constant_override("v_separation",8)
 var grid_ref: WeakRef = weakref(grid)
 var reference_ref: WeakRef = weakref(reference) if is_instance_valid(reference) else null
 var fit := func() -> void:
  var target := grid_ref.get_ref() as GridContainer
  var sizing_reference: GridContainer = reference_ref.get_ref() as GridContainer if reference_ref != null else null
  if not is_instance_valid(target) or not target.is_inside_tree(): return
  var required := 56.0
  var count := 0
  for child in (sizing_reference.get_children() if is_instance_valid(sizing_reference) else target.get_children()):
   if child is Button and child.visible:
    count += 1
    var style: StyleBox = child.get_theme_stylebox("normal")
    var label_width: float = child.get_theme_font("font").get_string_size(str(child.get_meta("sort_label",child.text)) + (" ▲" if child.has_meta("sort_label") else ""),HORIZONTAL_ALIGNMENT_LEFT,-1,child.get_theme_font_size("font_size")).x
    required = maxf(required,ceilf(label_width + style.get_content_margin(SIDE_LEFT) + style.get_content_margin(SIDE_RIGHT) + 4))
  var available := minf(target.size.x,target.get_viewport_rect().size.x-32)
  var columns := clampi(int((available+8)/(required+8)),1,mini(maximum,maxi(1,count)))
  if target.columns != columns:target.columns=columns
  if is_instance_valid(sizing_reference):
   var visible_buttons := 0
   var spacers: Array=[]
   for child in target.get_children():
    if child is Button and child.visible:visible_buttons+=1
    elif child.has_meta("filter_spacer"):spacers.append(child)
   var needed := maxi(0,columns-visible_buttons)
   while spacers.size()>needed:
    var spacer: Control=spacers.pop_back();target.remove_child(spacer);spacer.queue_free()
   while spacers.size()<needed:
    var spacer := Control.new();spacer.set_meta("filter_spacer",true);spacer.mouse_filter=Control.MOUSE_FILTER_IGNORE;spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;target.add_child(spacer);spacers.append(spacer)
 grid.visibility_changed.connect(func():fit.call_deferred());grid.resized.connect(fit);grid.child_order_changed.connect(func():fit.call_deferred());fit.call_deferred()
static func chip(button:Button) -> void:
 button.add_theme_font_size_override("font_size",18)
 button.custom_minimum_size = Vector2(maxf(56,button.custom_minimum_size.x),maxf(56,button.custom_minimum_size.y))
 button.focus_mode=Control.FOCUS_ALL
 button.add_theme_stylebox_override("focus",preload("res://shared/ui/design/kit.gd").box(Color.TRANSPARENT,Color("ffe29a"),3))
