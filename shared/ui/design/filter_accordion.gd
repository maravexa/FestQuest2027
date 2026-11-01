extends Node
## View-local expansion state. Filter models remain owned by the consumer.
const Kit = preload("res://shared/ui/design/kit.gd")
var sections: Array[Dictionary] = []
var manual_mode := false
var _scroll: ScrollContainer
var _queued := false
var _last_extent := Vector2.ZERO
var _last_window := Vector2i.ZERO
var _rail: ScrollContainer
var _rail_box: VBoxContainer
var _workspace: HBoxContainer
var _landscape_rail := false
func add_section(section: VBoxContainer, title: String, summary: Callable, reset: Button = null) -> void:
 var existing := section.get_children()
 var header := Button.new()
 header.name = "AccordionHeader"
 header.custom_minimum_size.y = 64
 header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 header.focus_mode = Control.FOCUS_ALL
 header.add_theme_stylebox_override("normal",Kit.box(Color("20212b"),Color("55586a")))
 header.add_theme_stylebox_override("focus",Kit.box(Color.TRANSPARENT,Color("ffe29a"),3))
 section.add_child(header);section.move_child(header,0)
 var labels := BoxContainer.new()
 labels.vertical=true
 labels.add_theme_constant_override("separation",8)
 labels.mouse_filter=Control.MOUSE_FILTER_IGNORE
 labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 labels.offset_left=12;labels.offset_right=-12;labels.offset_top=6;labels.offset_bottom=-6
 header.add_child(labels)
 var caption := Label.new();caption.add_theme_font_size_override("font_size",18);caption.mouse_filter=Control.MOUSE_FILTER_IGNORE
 labels.add_child(caption)
 var detail := Label.new();detail.add_theme_font_size_override("font_size",16);detail.size_flags_horizontal=Control.SIZE_EXPAND_FILL;detail.clip_text=true;detail.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;detail.mouse_filter=Control.MOUSE_FILTER_IGNORE
 labels.add_child(detail)
 var body := VBoxContainer.new();body.name="AccordionBody";body.add_theme_constant_override("separation",8)
 section.add_child(body)
 for child in existing:
  child.reparent(body,false)
  if child is Label and child.text==title:child.hide()
 if reset != null:
  reset.text="Apply sort" if title=="Sort" else "All / reset"
  reset.custom_minimum_size.y=48
 body.hide()
 var record := {"title":title,"section":section,"header":header,"caption":caption,"detail":detail,"body":body,"summary":summary,"open":false,"labels":labels,"reset":reset}
 sections.append(record)
 _fit_header(record)
 header.resized.connect(_fit_header.bind(record))
 header.pressed.connect(toggle.bind(sections.size()-1))
 refresh()
func mount() -> void:
 if sections.is_empty():return
 var node: Node=sections[0].section
 while node != null:
  if node is ScrollContainer:_scroll=node;break
  node=node.get_parent()
 if _scroll != null:
  _scroll.resized.connect(queue_fit)
  var parent := _scroll.get_parent()
  var index := _scroll.get_index()
  _workspace=HBoxContainer.new();_workspace.name="FilterAccordionWorkspace"
  _workspace.size_flags_vertical=Control.SIZE_EXPAND_FILL
  _workspace.size_flags_horizontal=Control.SIZE_EXPAND_FILL
  _workspace.add_theme_constant_override("separation",8)
  parent.add_child(_workspace);parent.move_child(_workspace,index)
  _rail=ScrollContainer.new();_rail.name="FilterSectionRail"
  _rail.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
  _rail.custom_minimum_size.x=196
  _rail_box=VBoxContainer.new();_rail_box.add_theme_constant_override("separation",8);_rail.add_child(_rail_box)
  _workspace.add_child(_rail)
  _scroll.reparent(_workspace,false)
  _scroll.visibility_changed.connect(func():_workspace.visible=_scroll.visible)
 get_viewport().size_changed.connect(_on_viewport_resize)
 _on_viewport_resize()
func refresh() -> void:
 for record in sections:
  var detail: String=str(record.summary.call()) if record.summary.is_valid() else "All"
  record.caption.text=("▾ " if record.open else "▸ ")+str(record.title).to_upper()
  record.detail.text=detail
  record.header.tooltip_text=str(record.title)+": "+detail
func toggle(index: int) -> void:
 if index<0 or index>=sections.size():return
 manual_mode=true
 var header: Control=sections[index].header
 var anchor_y := header.get_global_rect().position.y
 var opened: bool=not sections[index].open
 for i in sections.size():_set_open(i,opened and i==index)
 refresh()
 if _landscape_rail:
  _rail.ensure_control_visible(header)
  _scroll.scroll_vertical=0
 else:_restore_anchor(header,anchor_y)
func _restore_anchor(header: Control, anchor_y: float) -> void:
 await get_tree().process_frame
 await get_tree().process_frame
 if not is_instance_valid(header) or not is_instance_valid(_scroll):return
 _scroll.scroll_vertical += roundi(header.get_global_rect().position.y-anchor_y)
func _set_open(index: int, opened: bool) -> void:
 sections[index].open=opened
 sections[index].body.visible=opened
 if _landscape_rail:
  sections[index].section.visible=opened
  _sync_section_parents()
func queue_fit() -> void:
 if _queued or manual_mode:return
 _queued=true
 _fit.call_deferred()
func _fit() -> void:
 _queued=false
 if manual_mode or not is_inside_tree() or not is_instance_valid(_scroll):return
 var extent := _scroll.size
 var window_extent := get_window().size
 if extent==_last_extent and window_extent==_last_window:return
 _last_extent=extent;_last_window=window_extent
 # Short physical windows stay collapsed even when legacy canvas scaling reports1080 units.
 var closed_height := 0.0
 for child in _scroll.get_children():
  if child is Control:closed_height=maxf(closed_height,child.get_combined_minimum_size().y)
 for record in sections:
  if record.open:closed_height-=record.body.get_combined_minimum_size().y+8
 var budget := maxf(0,extent.y-closed_height-64) if window_extent.y>=600 else 0.0
 for i in sections.size():
  var record: Dictionary=sections[i]
  var needed: float=record.body.get_combined_minimum_size().y+8
  var opened: bool=record.section.visible and needed>8 and budget>=needed
  _set_open(i,opened)
  if opened:budget-=needed
 refresh()
 _trim_to_fit()

func _trim_to_fit() -> void:
 await get_tree().process_frame
 await get_tree().process_frame
 if manual_mode or not is_instance_valid(_scroll):return
 for i in range(sections.size()-1,-1,-1):
  var content_height := 0.0
  for child in _scroll.get_children():
   if child is Control:content_height=maxf(content_height,child.get_combined_minimum_size().y)
  if content_height<=_scroll.size.y-32:break
  if sections[i].open:
   _set_open(i,false)
   await get_tree().process_frame
   await get_tree().process_frame
   if manual_mode:return
 refresh()

func _fit_header(record: Dictionary) -> void:
 var width: float=record.header.size.x
 var horizontal: bool=not _landscape_rail and width>=320
 record.labels.vertical=not horizontal
 var title_size := 32 if width>=600 and horizontal else (26 if horizontal else 20)
 var detail_size := 22 if width>=600 and horizontal else (18 if horizontal else 16)
 var padding := 16 if horizontal else 12
 record.labels.offset_left=padding;record.labels.offset_right=-padding
 record.labels.offset_top=10;record.labels.offset_bottom=-10
 # Avoid invalidating text/layout when the local override already matches.
 if not record.labels.has_theme_constant_override("separation") or record.labels.get_theme_constant("separation")!=(16 if horizontal else 4):
  record.labels.add_theme_constant_override("separation",16 if horizontal else 4)
 if not record.caption.has_theme_font_size_override("font_size") or record.caption.get_theme_font_size("font_size")!=title_size:
  record.caption.add_theme_font_size_override("font_size",title_size)
 if not record.detail.has_theme_font_size_override("font_size") or record.detail.get_theme_font_size("font_size")!=detail_size:
  record.detail.add_theme_font_size_override("font_size",detail_size)
 record.caption.size_flags_horizontal=Control.SIZE_FILL
 record.detail.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 record.detail.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
 record.header.custom_minimum_size.y=72 if horizontal else 76
 record.caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
 record.detail.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
func _on_viewport_resize() -> void:
 if not is_instance_valid(_rail):return
 var physical := get_window().size
 var logical := get_viewport().get_visible_rect().size
 var compact: bool=(physical.y<600 and physical.x>physical.y) or (logical.y<600 and logical.x>logical.y)
 _landscape_rail=compact
 _rail.visible=compact
 for record in sections:
  var parent: Node=_rail_box if compact else record.section
  if record.header.get_parent()!=parent:record.header.reparent(parent,false)
  if not compact:record.section.move_child(record.header,0)
  record.header.custom_minimum_size.x=180 if compact else 0
  record.section.visible=record.open if compact else true
  _fit_header(record)
  if is_instance_valid(record.reset):record.body.move_child(record.reset,record.body.get_child_count()-1 if compact else 0)
  for child in record.body.get_children():
   if child is VBoxContainer:
    if not child.has_meta("accordion_season_heading") and child.get_child_count()>1 and child.get_child(0) is Button and child.get_child(1) is GridContainer:
     child.set_meta("accordion_season_heading",child.get_child(0))
    if child.has_meta("accordion_season_heading"):
     child.move_child(child.get_meta("accordion_season_heading"),child.get_child_count()-1 if compact else 0)
 _sync_section_parents()
 _reveal_selected()
 queue_fit()

func _sync_section_parents() -> void:
 var section_nodes: Array=sections.map(func(r):return r.section)
 for record in sections:
  var parent: Node=record.section.get_parent()
  if parent is VBoxContainer and not section_nodes.has(parent):
   var only_sections := true
   var any_open := false
   for child in parent.get_children():
    if child is Control:
     if not section_nodes.has(child):only_sections=false
     if child.visible:any_open=true
   if only_sections:parent.visible=not _landscape_rail or any_open
func _reveal_selected() -> void:
 await get_tree().process_frame
 await get_tree().process_frame
 if not _landscape_rail or not is_instance_valid(_rail):return
 for record in sections:
  if record.open:_rail.ensure_control_visible(record.header)
