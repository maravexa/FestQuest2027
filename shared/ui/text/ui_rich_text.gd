## UIRichText — RichTextLabel counterpart of UIText: styles itself from UITextStandard and stays
## responsive to viewport resizes and theme changes. Pre-configured the way every detail RTL in
## the project is built (BBCode on, no scroll, fit content). For retrofitting an existing plain
## RichTextLabel without changing its type, use UITextStandard.attach() instead.
class_name UIRichText
extends RichTextLabel

## Semantic role — picks size band, floor, colour, and outline default. See UITextStandard.Role.
@export var role: UITextStandard.Role = UITextStandard.Role.BODY
## UIThemeMgr context whose text_styles may override this label (empty = standard only).
@export var theme_context: StringName = &""
## Local size multiplier on top of the responsive role size (role floor still applies).
@export_range(0.5, 3.0, 0.05) var size_scale: float = 1.0


func _init() -> void:
	bbcode_enabled = true
	scroll_active = false
	fit_content = true


func _ready() -> void:
	_apply()
	get_window().size_changed.connect(_apply)
	if theme_context != &"":
		UIThemeMgr.theme_changed.connect(_on_theme_changed)


func _exit_tree() -> void:
	var win: Window = get_window()
	if win != null and win.size_changed.is_connected(_apply):
		win.size_changed.disconnect(_apply)


func _enter_tree() -> void:
	if is_node_ready() and not get_window().size_changed.is_connected(_apply):
		get_window().size_changed.connect(_apply)
		_apply()


## Code-built factory. opts is forwarded to UITextStandard.apply (context/color/scale).
static func make(p_role: UITextStandard.Role, opts: Dictionary = {}) -> UIRichText:
	var rtl: UIRichText = UIRichText.new()
	rtl.role = p_role
	rtl.theme_context = opts.get("context", &"")
	rtl.size_scale = float(opts.get("scale", 1.0))
	return rtl


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == theme_context:
		_apply()


func _apply() -> void:
	var opts: Dictionary = {"scale": size_scale}
	if theme_context != &"":
		opts["context"] = theme_context
	UITextStandard.apply(self, role, opts)
