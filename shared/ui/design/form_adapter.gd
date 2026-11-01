extends RefCounted
const Compatibility = preload("res://shared/ui/design/compatibility.gd")
static func apply(root: Node) -> void:
 if root is SpinBox or root is LineEdit or root is OptionButton: Compatibility.field(root)
 elif root is Button: Compatibility.action(root)
 elif root is Label: Compatibility.body(root)
 if root is BoxContainer: root.add_theme_constant_override("separation",8)
 for child in root.get_children(): apply(child)
