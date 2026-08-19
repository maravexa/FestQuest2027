## UIStatRow — the shared "name …… value" readout row, on UITextStandard roles.
##
## The 2026 text audit found this shape hand-rolled at ~15 sites across the overworld, the TCG
## panels and the mini-game HUDs, at 11/12/13/14/16 px with four different label greys for what is
## visually one thing. Both halves are BODY-sized here (the number and its name are read together,
## so they share a size) and told apart by colour: the name is muted, the value is primary.
##
## Two shapes, matching the two ways the project lays these out:
##   add_to_grid(grid, "Draw calls")   → appends name + value cells to a 2-column GridContainer
##   make_row("Draw calls", "1,204")   → a standalone HBoxContainer row
## Both return the VALUE Label so the caller can live-update it.
##
## opts (all optional):
##   role: UITextStandard.Role — size band for BOTH halves (default BODY)
##   label_color / value_color: Color — override the muted/primary defaults
##   outlined: bool — outline both halves (pass true for a HUD drawn over a live 3D scene)
##   min_label_width: int — fixed name-column width (HBox shape only)
##   align_value_right: bool — right-align the value (default true; correct for numeric readouts)
class_name UIStatRow
extends RefCounted


## Appends a name cell and a value cell to a 2-column GridContainer. Returns the value Label.
static func add_to_grid(grid: GridContainer, label_text: String, value_text: String = "—", opts: Dictionary = {}) -> Label:
	var name_label: Label = _make_name(label_text, opts)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(name_label)
	var value_label: Label = _make_value(value_text, opts)
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(value_label)
	return value_label


## A standalone row. The value Label is returned; it is also reachable from the row via
## `row.get_meta(&"value_label")` for callers that keep the container instead.
static func make_row(label_text: String, value_text: String = "—", opts: Dictionary = {}) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var name_label: Label = _make_name(label_text, opts)
	var min_w: int = int(opts.get("min_label_width", 0))
	if min_w > 0:
		name_label.custom_minimum_size = Vector2(min_w, 0)
	else:
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value_label: Label = _make_value(value_text, opts)
	row.add_child(value_label)
	row.set_meta(&"value_label", value_label)
	return row


static func _make_name(text: String, opts: Dictionary) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	var role: UITextStandard.Role = opts.get("role", UITextStandard.Role.BODY)
	UITextStandard.attach(lbl, role, {
		"color": opts.get("label_color", UITextStandard.COLOR_MUTED),
		"outlined": opts.get("outlined", false),
	})
	return lbl


static func _make_value(text: String, opts: Dictionary) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	if bool(opts.get("align_value_right", true)):
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var role: UITextStandard.Role = opts.get("role", UITextStandard.Role.BODY)
	UITextStandard.attach(lbl, role, {
		"color": opts.get("value_color", UITextStandard.COLOR_PRIMARY),
		"outlined": opts.get("outlined", false),
	})
	return lbl
