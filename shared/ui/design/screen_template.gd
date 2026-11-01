extends Control
## Opt-in screen shell: content scrolls, navigation remains reachable, caller owns state.
const Kit = preload("res://shared/ui/design/kit.gd")
const Safe = preload("res://shared/ui/design/safe_region.gd")
signal back_requested
var body: VBoxContainer
var actions: HFlowContainer
var _margin: MarginContainer
func _ready() -> void:
 set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 _margin = MarginContainer.new(); add_child(_margin)
 _margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 var column := VBoxContainer.new(); column.add_theme_constant_override("separation",16); _margin.add_child(column)
 actions = HFlowContainer.new(); actions.add_theme_constant_override("h_separation",8); actions.add_theme_constant_override("v_separation",8); column.add_child(actions)
 actions.add_child(Kit.button("Back",func(): back_requested.emit()))
 var scroll := ScrollContainer.new(); scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED; scroll.follow_focus=true; scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL; column.add_child(scroll)
 body=VBoxContainer.new(); body.size_flags_horizontal=Control.SIZE_EXPAND_FILL; body.add_theme_constant_override("separation",16); scroll.add_child(body)
 resized.connect(layout); layout()
func layout() -> void:
 if _margin == null:return
 var inset := Safe.insets(self)
 for entry in [["left",inset.x],["top",inset.y],["right",inset.z],["bottom",inset.w]]:
  _margin.add_theme_constant_override("margin_"+entry[0],16+int(entry[1]))
func _unhandled_input(event:InputEvent) -> void:
 if event.is_action_pressed("ui_cancel"):
  get_viewport().set_input_as_handled();back_requested.emit()
