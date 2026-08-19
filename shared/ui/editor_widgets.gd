## EditorWidgets — the shared widget kit for the project's in-game authoring tools (the TD map and
## wave editors, the Arena map editor, the Brawl stage editor, the Empire Icon faction and research
## tree editors).
##
## Those five tools had each grown their own private copy of the same four helpers. The 2026 text
## audit found `_mini_label` byte-identical in five files, `_set_status` byte-identical in five,
## `_labeled` in five more, and the section header in **three mutually incompatible** forms
## (`#E0C341` at 15 px, `Color(0.7, 0.78, 0.95)` at 14 px, `#3FE0B0` at 16 px) for one role.
##
## Every helper here is sized and coloured through UITextStandard roles, so the tools inherit the
## legibility floors instead of restating a grey each. Each tool keeps its own accent colour — the
## kit takes it as an argument rather than flattening five layers into one palette.
##
## All methods are static, like MenuStyle and FormBuilder. Adoption pattern: delete the private
## helper and call through, keeping the tool's accent:
##     func _mini_label(text: String) -> Label: return EditorWidgets.mini_label(text)
class_name EditorWidgets


## Status-line tints. Shared so "saved" reads the same green in every tool.
const STATUS_OK: Color = Color("#7FCF7F")
const STATUS_ERR: Color = Color("#E68A8A")
## Default width of a labelled row's name column.
const DEFAULT_LABEL_WIDTH: int = 170


## A small de-emphasised caption ("cells", "px", a unit suffix). CAPTION role, muted.
static func mini_label(text: String) -> Label:
	var l: Label = Label.new()
	l.text = text
	UITextStandard.attach(l, UITextStandard.Role.CAPTION)
	return l


## A tool's section header, in that tool's accent. SECTION role uppercases it.
static func section_header(text: String, accent: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	UITextStandard.attach(l, UITextStandard.Role.SECTION, {"color": accent})
	return l


## A tool's title-bar heading, in that tool's accent.
static func title_label(text: String, accent: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	UITextStandard.attach(l, UITextStandard.Role.TITLE, {"color": accent})
	return l


## The status line a tool writes results into. Pair with set_status().
static func status_label() -> Label:
	var l: Label = Label.new()
	UITextStandard.attach(l, UITextStandard.Role.BODY, {"keep_color": true})
	l.add_theme_color_override("font_color", STATUS_OK)
	return l


## Writes a result into a status label built by status_label().
static func set_status(label: Label, text: String, ok: bool = true) -> void:
	if label == null:
		return
	label.text = text
	label.add_theme_color_override("font_color", STATUS_OK if ok else STATUS_ERR)


## A labelled form row: a fixed-width name column followed by the caller's edit widget, which
## expands to fill. Returned UNPARENTED.
static func labeled_row(text: String, control: Control, label_width: int = DEFAULT_LABEL_WIDTH) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l: Label = Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(label_width, 0)
	UITextStandard.attach(l, UITextStandard.Role.BODY)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


## A labelled block: the name above its widget rather than beside it, for controls too wide for a
## row (a multi-line field, a grid).
static func labeled_block(text: String, control: Control) -> VBoxContainer:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	var l: Label = Label.new()
	l.text = text
	UITextStandard.attach(l, UITextStandard.Role.BODY)
	col.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(control)
	return col
