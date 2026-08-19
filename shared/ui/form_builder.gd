class_name FormBuilder
extends RefCounted

## Shared, static form-widget helpers for the project's in-game editor screens.
##
## Several editors (theme_editor, cutscene_editor, …) hand-build the same little
## form widgets — a labelled field row, a gold section header. Those bodies had
## drifted into near-duplicates (the field-row body was byte-identical between the
## theme and cutscene editors bar a label min-width). This class hosts the common
## shapes so the widget setup lives in exactly one place and stays visually
## identical across editors.
##
## Adoption pattern: these builders return UNPARENTED controls. The caller decides
## which container to add them to (each editor parents into its own fields column),
## e.g.
##     var row := FormBuilder.field_row("Name", 210)
##     _fields_container.add_child(row)
##     row.add_child(my_edit_widget)


## A labelled field row: an HBoxContainer whose first child is a fixed-width label,
## ready for the caller to append its edit widget(s). Returned UNPARENTED — add it
## to the target container yourself. `min_label_width` defaults to 180 (the width
## most editors use); pass 210 for the wider theme-editor layout.
static func field_row(label_text: String, min_label_width: int = 180) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(min_label_width, 0)
	# HEADER role: base 16 matches the engine default these rows used to inherit, so the look is
	# unchanged — it just gains the floor and short-window compensation.
	UITextStandard.attach(lbl, UITextStandard.Role.HEADER, {"color": Color(0.85, 0.85, 0.9)})
	row.add_child(lbl)
	return row


## A gold, upper-cased section header label. Returned UNPARENTED — add it to the
## target container yourself. SECTION role (docs/TEXT_LEGIBILITY_AUDIT.md) keeps the accent gold
## while picking up the size floor and short-window compensation.
static func section(title: String) -> Label:
	var lbl := Label.new()
	lbl.text = title.to_upper()
	UITextStandard.attach(lbl, UITextStandard.Role.SECTION, {"color": MenuStyle.COIN_GOLD})
	return lbl
