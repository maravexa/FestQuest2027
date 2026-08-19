## UIText — a Label that styles itself from the project text standard (UITextStandard) and stays
## responsive to viewport resizes and theme changes on its own. Use it in .tscn scenes or via
## UIText.make() in code-built UI; for retrofitting an existing plain Label without changing its
## type, use UITextStandard.attach() instead — same behaviour, no node swap.
##
## The exported knobs mirror UITextStandard.apply()'s opts. Leave theme_context empty for the
## plain standard look; set it (e.g. &"tcg_play") to let that context's committed
## &"text_<role>" UITextStyle override colour/outline/size via the Unified Theme Editor.
class_name UIText
extends Label

## Semantic role — picks size band, floor, colour, and outline default. See UITextStandard.Role.
@export var role: UITextStandard.Role = UITextStandard.Role.BODY
## UIThemeMgr context whose text_styles may override this label (empty = standard only).
@export var theme_context: StringName = &""
## Local size multiplier on top of the responsive role size (role floor still applies).
@export_range(0.5, 3.0, 0.05) var size_scale: float = 1.0
## Tri-state outline: default follows the role, or force on/off.
@export_enum("Role Default", "On", "Off") var outline_mode: int = 0
## Explicit colour override (alpha 0 = use the role/theme colour). Lifted to the legibility floor.
@export var color_override: Color = Color(0.0, 0.0, 0.0, 0.0)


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


## Code-built factory. opts is forwarded to UITextStandard.apply (context/color/outlined/scale).
static func make(p_role: UITextStandard.Role, p_text: String = "", opts: Dictionary = {}) -> UIText:
	var lbl: UIText = UIText.new()
	lbl.text = p_text
	lbl.role = p_role
	lbl.theme_context = opts.get("context", &"")
	lbl.size_scale = float(opts.get("scale", 1.0))
	if opts.has("outlined"):
		lbl.outline_mode = 1 if opts["outlined"] else 2
	if opts.has("color"):
		lbl.color_override = opts["color"]
	return lbl


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == theme_context:
		_apply()


func _apply() -> void:
	var opts: Dictionary = {"scale": size_scale}
	if theme_context != &"":
		opts["context"] = theme_context
	if outline_mode != 0:
		opts["outlined"] = outline_mode == 1
	if color_override.a > 0.0:
		opts["color"] = color_override
	UITextStandard.apply(self, role, opts)
