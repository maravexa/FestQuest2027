extends SpeedButton
## Same one-press/focus cycle as the speed control, with an explicit off strike.
class Strike extends Control:
 func _draw() -> void:
  draw_line(Vector2(size.x*.25,size.y*.5),Vector2(size.x*.75,size.y*.5),Color("e5484d"),3,true)
var _strike:Control
func _ready() -> void:
 game=&"tcg";key=&"hover_info";descending_cycle=false
 glyphs={0:"?",1:"?",2:"??"};display_names.assign(["Off","Card","Card + status"])
 super._ready()
 _strike=Strike.new();_strike.mouse_filter=Control.MOUSE_FILTER_IGNORE;_strike.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(_strike)
 _refresh()
func _refresh() -> void:
 super._refresh()
 if _strike!=null:_strike.visible=MiniGameSettings.video_index(game,key)==0;_strike.queue_redraw()
 tooltip_text="Hover preview: %s"%MiniGameSettings.video_display(game,key)

func _on_gui_input(event: InputEvent) -> void:
 # Godot dispatches the emulated mouse before the original touch. Activate only
 # the original event; this also handles mouse-to-touch emulation symmetrically.
 if event.device == InputEvent.DEVICE_ID_EMULATION:
  accept_event()
  return
 if event is InputEventScreenTouch:
  if event.pressed: cycle()
  accept_event()
  return
 super._on_gui_input(event)
