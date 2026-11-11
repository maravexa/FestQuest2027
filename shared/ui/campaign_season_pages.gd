extends Control
## Own only the rotating level-button region. Header/footer/navigation stay with the host.
signal page_changed(id:StringName)
var _pages:Dictionary={}
var _active:StringName=&""
var _tween:Tween
var _blocker:Control
var _generation:=0
var _moving:=false
var _return_focus:=false
func _ready()->void:
 clip_contents=true;mouse_filter=Control.MOUSE_FILTER_PASS
 resized.connect(_resize_pages);_resize_pages()
func add_page(id:StringName,page:Control)->bool:
 if id==&"" or _pages.has(id) or page==null or page.get_parent()!=null or page==self:return false
 _pages[id]=page;add_child(page)
 page.minimum_size_changed.connect(func():
  if id==_active:_fit_minimum())
 if _active==&"":_active=id
 _resize_pages();return true
func page_ids()->Array:
 return _pages.keys().duplicate()
func active_id()->StringName:return _active
func transition_active()->bool:return _moving
func show_page(id:StringName,animate:=true)->bool:
 if not _pages.has(id):return false
 if id==_active:return true
 _generation+=1
 if _tween!=null:_tween.kill();_tween=null
 var previous:Control=_pages[_active]
 var next:Control=_pages[id]
 var focus:=get_viewport().gui_get_focus_owner() if is_inside_tree() else null
 var restore_focus:bool=(_return_focus and focus==null) or focus!=null and (previous==focus or previous.is_ancestor_of(focus))
 if focus!=null and restore_focus:focus.release_focus()
 _return_focus=restore_focus
 var direction:=1 if _pages.keys().find(id)>_pages.keys().find(_active) else -1
 _active=id;_fit_minimum()
 for key:StringName in _pages:
  var page:Control=_pages[key];page.visible=key==id;page.position=Vector2.ZERO;page.size=size
 if not animate or not is_inside_tree():
  _finish(_generation,restore_focus);return true
 _moving=true
 if not is_instance_valid(_blocker):
  _blocker=Control.new();_blocker.name="SeasonTransitionInputGate";_blocker.mouse_filter=Control.MOUSE_FILTER_STOP;_blocker.z_index=4095;add_child(_blocker)
 _blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 next.modulate.a=0;next.position.x=80*direction
 var generation:=_generation
 _tween=create_tween().set_parallel(true)
 _tween.tween_property(next,"modulate:a",1.0,.18)
 _tween.tween_property(next,"position:x",0.0,.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
 _tween.finished.connect(_finish.bind(generation,restore_focus),CONNECT_ONE_SHOT)
 return true
func _fit_minimum()->void:
 if _pages.has(_active):custom_minimum_size=(_pages[_active] as Control).get_combined_minimum_size()
func _resize_pages()->void:
 if _moving:
  _generation+=1
  if _tween!=null:_tween.kill();_tween=null
  _finish(_generation,_return_focus)
 for key:StringName in _pages:
  var page:Control=_pages[key];page.position=Vector2.ZERO;page.size=size;page.visible=key==_active;page.modulate.a=1
 _fit_minimum()
func _finish(generation:int,restore_focus:bool)->void:
 if generation!=_generation:return
 _moving=false;_tween=null;_return_focus=false
 if is_instance_valid(_blocker):remove_child(_blocker);_blocker.queue_free();_blocker=null
 if _pages.has(_active):
  var page:Control=_pages[_active];page.position=Vector2.ZERO;page.modulate.a=1
  var current_focus:=get_viewport().gui_get_focus_owner() if is_inside_tree() else null
  if restore_focus and (current_focus==null or is_ancestor_of(current_focus)):_focus_first(page)
 page_changed.emit(_active)
func _focus_first(node:Node)->bool:
 if node is Control and node.focus_mode==Control.FOCUS_ALL and node.is_visible_in_tree() and (not node is BaseButton or not node.disabled):
  node.grab_focus();return true
 for child:Node in node.get_children():
  if _focus_first(child):return true
 return false
