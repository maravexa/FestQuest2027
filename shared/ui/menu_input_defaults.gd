extends RefCounted
## Native UI fallback only: preserve keys and any explicit pad mapping per action.
static func ensure_pad_defaults() -> void:
 var buttons := {&"ui_accept":JOY_BUTTON_A,&"ui_cancel":JOY_BUTTON_B,&"ui_up":JOY_BUTTON_DPAD_UP,&"ui_down":JOY_BUTTON_DPAD_DOWN,&"ui_left":JOY_BUTTON_DPAD_LEFT,&"ui_right":JOY_BUTTON_DPAD_RIGHT}
 for action:StringName in buttons:
  var has_pad:=false
  for event:InputEvent in InputMap.action_get_events(action):
   if event is InputEventJoypadButton or event is InputEventJoypadMotion:has_pad=true;break
  if has_pad:continue
  var button:=InputEventJoypadButton.new();button.device=-1;button.button_index=buttons[action];InputMap.action_add_event(action,button)
  if action in [&"ui_up",&"ui_down",&"ui_left",&"ui_right"]:
   var axis:=InputEventJoypadMotion.new();axis.device=-1
   axis.axis=JOY_AXIS_LEFT_Y if action in [&"ui_up",&"ui_down"] else JOY_AXIS_LEFT_X
   axis.axis_value=-1 if action in [&"ui_up",&"ui_left"] else 1
   InputMap.action_add_event(action,axis)
