extends IBPlayerInput
## Local Versus intentionally uses one keyboard seat and one assigned gamepad.
## Godot's global action state merges devices, so use the same binding specs
## with raw per-device input. LAN, solo and touch keep the shared input path.
var keyboard := false
var device := -1


func _strength(action: StringName) -> float:
	if keyboard:
		var key := MiniGameSettings.get_keycode(&"brawl", action)
		return 1.0 if key > 0 and Input.is_key_pressed(key) else 0.0
	if device < 0:
		return 0.0
	var binding := MiniGameSettings.get_pad_binding(&"brawl", action)
	match binding.get("type", ""):
		"button":
			return 1.0 if Input.is_joy_button_pressed(device, binding.button) else 0.0
		"axis":
			var value := Input.get_joy_axis(device, binding.axis) * float(binding.value)
			var threshold := InputMap.action_get_deadzone(action)
			return clampf(inverse_lerp(threshold, 1.0, value), 0.0, 1.0)
	return 0.0
