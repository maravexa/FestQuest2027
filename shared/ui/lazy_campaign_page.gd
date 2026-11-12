extends Control
## Build an optional season's existing page only when it is first shown.
signal content_ready
var factory:Callable
var canceled:Callable
var _loaded:=false
var _loading:=false
func _ready()->void:
 visibility_changed.connect(_ensure_content)
 _ensure_content.call_deferred()
func menu_content_ready()->bool:return _loaded
func _ensure_content()->void:
 if _loaded or _loading or not is_visible_in_tree():return
 _loading=true
 var parent:Node=get_parent()
 var guarded:=false
 while parent!=null:
  if parent.has_meta("menu_ready") and not bool(parent.get_meta("menu_ready")):guarded=true;break
  parent=parent.get_parent()
 var gate:Control=null
 if not guarded:
  gate=preload("res://shared/ui/menu_readiness.gd").begin(self,canceled)
  await gate.painted()
 else:await get_tree().process_frame
 if not is_inside_tree() or is_queued_for_deletion():return
 if not is_visible_in_tree():
  _loading=false
  if gate!=null:gate.finish()
  return
 var content:Control=factory.call() if factory.is_valid() else null
 if content!=null:
  add_child(content);content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 _loaded=true;_loading=false
 if gate!=null:gate.finish()
 content_ready.emit()
