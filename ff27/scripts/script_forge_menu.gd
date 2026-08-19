## ScriptForgeMenu — the UI for compiling and decompiling Scripts from code snippets.
##
## One Control, hosted on a PROCESS_MODE_ALWAYS CanvasLayer over the (paused) overworld —
## the same chrome as the Crafting Station (StationMenu) and pause menu. Two views:
##   • Build   — a table of firmware (device targets) + an ordered list of function slots
##               (each joined by AND/OR and optionally NOT-tagged), an available-snippets
##               panel on the right, a live RAM / budget readout, and the green Compile button.
##   • Library — the compiled scripts, each decompilable back into its snippets.
##
## ScriptForge owns all validation and inventory mutation; this is pure presentation.
class_name ScriptForgeMenu
extends Control

signal closed

const RARITY_NAMES: Array[String] = ["Common", "Odd", "Rare", "Exotic"]
const LIVING_NAMES: Array[String] = ["Living", "Undead", "Mech"]
const JOIN_OPTIONS: Array[String] = ["AND", "OR"]

# Build state (mirrors the three arrays ScriptForge.compile expects).
var _build_firmware: Array[StringName] = []
var _build_slots: Array[Dictionary] = []      # {function_id, join, negate}
var _build_operators: Array[StringName] = []
var _view: String = "build"

## When true the menu is embedded inside another host (the CyberGIRL crafting hub) rather than
## shown as a standalone full-screen overworld overlay: the dimming catcher and Close button are
## hidden, ui_cancel is left for the host to handle, and the panel fills the host area.
var _embedded: bool = false

# Nodes
var _title: Label = null
var _build_tab: Button = null
var _library_tab: Button = null
var _build_root: Control = null
var _library_root: Control = null
var _firmware_box: HBoxContainer = null
var _device_label: Label = null
var _slots_box: VBoxContainer = null
var _operators_box: HFlowContainer = null
var _operator_cap_label: Label = null
var _ram_label: Label = null
var _name_edit: LineEdit = null
var _panel_box: VBoxContainer = null
var _library_box: VBoxContainer = null
var _compile_button: Button = null
var _status_label: Label = null

# Layout nodes kept for embedded-mode reconfiguration.
var _catcher: ColorRect = null
var _center: CenterContainer = null
var _panel: PanelContainer = null
var _close_button: Button = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false


func _build_ui() -> void:
	_catcher = ColorRect.new()
	_catcher.color = Color(0, 0, 0, 0.55)
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_catcher)

	_center = CenterContainer.new()
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(920, 600)
	MenuStyle.apply_popup_panel(panel)
	_center.add_child(panel)
	_panel = panel

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	_title = Label.new()
	_title.text = "Script Forge"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(_title, UITextStandard.Role.TITLE, {"color": MenuStyle.POPUP_BORDER_GOLD})
	vbox.add_child(_title)

	# Tabs.
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 8)
	vbox.add_child(tabs)
	_build_tab = Button.new()
	_build_tab.text = "Build"
	MenuStyle.style_menu_button(_build_tab, 15, 150, 34)
	_build_tab.pressed.connect(_set_view.bind("build"))
	tabs.add_child(_build_tab)
	_library_tab = Button.new()
	_library_tab.text = "Library"
	MenuStyle.style_menu_button(_library_tab, 15, 150, 34)
	_library_tab.pressed.connect(_set_view.bind("library"))
	tabs.add_child(_library_tab)

	# Content stack: build view + library view (one visible at a time).
	var content := MarginContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(content)
	_build_root = _build_build_view()
	content.add_child(_build_root)
	_library_root = _build_library_view()
	content.add_child(_library_root)

	# Footer: status + actions.
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	vbox.add_child(_status_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(buttons)

	_compile_button = Button.new()
	_compile_button.text = "▶  COMPILE"
	MenuStyle.style_menu_button(_compile_button, 20, 260, 52)
	MenuStyle.style_start_button(_compile_button)
	_compile_button.pressed.connect(_on_compile)
	buttons.add_child(_compile_button)

	_close_button = Button.new()
	_close_button.text = "Close"
	MenuStyle.style_menu_button(_close_button, 18, 180, 52)
	MenuStyle.style_back_button(_close_button)
	_close_button.pressed.connect(_close)
	buttons.add_child(_close_button)


## Reconfigures the forge to live inside another container (the CyberGIRL crafting hub) instead of
## as a standalone full-screen overworld overlay: hides the dimming catcher and the Close button,
## stops it consuming ui_cancel (the host owns Back), and lets the panel fill the host area rather
## than float centred at a fixed size. Call once, after the node is in the tree.
func set_embedded(value: bool) -> void:
	if _embedded == value:
		return
	_embedded = value
	if _catcher != null:
		_catcher.visible = not value
	if _close_button != null:
		_close_button.visible = not value
	if value and _panel != null and _center != null and _panel.get_parent() == _center:
		_center.visible = false
		_center.remove_child(_panel)
		add_child(_panel)
		_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_panel.custom_minimum_size = Vector2.ZERO


func _build_build_view() -> Control:
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 16)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Left: the build table.
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(left)

	left.add_child(_section_header("Firmware  (device targets)"))
	_firmware_box = HBoxContainer.new()
	_firmware_box.add_theme_constant_override("separation", 6)
	left.add_child(_firmware_box)
	_device_label = Label.new()
	_device_label.add_theme_font_size_override("font_size", 13)
	_device_label.add_theme_color_override("font_color", Color(0.6, 0.85, 0.9))
	left.add_child(_device_label)

	left.add_child(_divider())
	left.add_child(_section_header("Functions"))
	var hint := Label.new()
	hint.text = "First function is the free base. Add more via AND / OR; tick NOT to negate."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	left.add_child(hint)
	_slots_box = VBoxContainer.new()
	_slots_box.add_theme_constant_override("separation", 4)
	left.add_child(_slots_box)

	left.add_child(_divider())
	left.add_child(_section_header("Operators"))
	_operators_box = HFlowContainer.new()
	left.add_child(_operators_box)
	_operator_cap_label = Label.new()
	_operator_cap_label.add_theme_font_size_override("font_size", 12)
	_operator_cap_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	left.add_child(_operator_cap_label)

	left.add_child(_divider())
	_ram_label = Label.new()
	_ram_label.add_theme_font_size_override("font_size", 18)
	left.add_child(_ram_label)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	var name_label := Label.new()
	name_label.text = "Name:"
	name_label.add_theme_font_size_override("font_size", 14)
	name_row.add_child(name_label)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "(auto)"
	_name_edit.custom_minimum_size = Vector2(240, 0)
	name_row.add_child(_name_edit)
	left.add_child(name_row)

	# Right: the available-snippets panel.
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	right.custom_minimum_size = Vector2(300, 0)
	main.add_child(right)
	right.add_child(_section_header("Available Code Snippets"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_panel_box = VBoxContainer.new()
	_panel_box.add_theme_constant_override("separation", 4)
	_panel_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_panel_box)

	return main


func _build_library_view() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_library_box = VBoxContainer.new()
	_library_box.add_theme_constant_override("separation", 8)
	_library_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_library_box)
	return scroll


# ── Lifecycle ────────────────────────────────────────────────────────────────

func open() -> void:
	_build_firmware.clear()
	_build_slots.clear()
	_build_operators.clear()
	_name_edit.text = ""
	_status_label.text = ""
	if not ScriptForge.snippets_changed.is_connected(_refresh_all):
		ScriptForge.snippets_changed.connect(_refresh_all)
	_set_view("build")
	visible = true


func _close() -> void:
	if ScriptForge.snippets_changed.is_connected(_refresh_all):
		ScriptForge.snippets_changed.disconnect(_refresh_all)
	visible = false
	closed.emit()


func _set_view(view: String) -> void:
	_view = view
	_build_root.visible = view == "build"
	_library_root.visible = view == "library"
	_compile_button.visible = view == "build"
	_build_tab.disabled = view == "build"
	_library_tab.disabled = view == "library"
	_refresh_all()


# ── Refresh ──────────────────────────────────────────────────────────────────

func _refresh_all() -> void:
	if _view == "build":
		_refresh_firmware()
		_refresh_slots()
		_refresh_operators()
		_refresh_panel()
		_refresh_validation()
	else:
		_refresh_library()


func _refresh_firmware() -> void:
	for child: Node in _firmware_box.get_children():
		child.queue_free()
	for i: int in _build_firmware.size():
		var snip: CodeSnippet = SnippetDatabase.get_snippet(_build_firmware[i])
		var chip := Button.new()
		chip.text = "%s  [%s]  ✕" % [_name_of(snip), _rarity_of(snip)]
		MenuStyle.style_menu_button(chip, 13, 0, 30)
		chip.pressed.connect(_remove_firmware.bind(i))
		_firmware_box.add_child(chip)
	if _build_firmware.size() < 3:
		var hint := Label.new()
		hint.text = "+ add firmware →" if _build_firmware.is_empty() else "(+%d more)" % (3 - _build_firmware.size())
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		_firmware_box.add_child(hint)
	# Device summary + budget.
	var types: Array[String] = []
	for fid: StringName in _build_firmware:
		var fw: CodeSnippet = SnippetDatabase.get_snippet(fid)
		if fw != null:
			types.append(LIVING_NAMES[int(fw.firmware_type)])
	var runs: String = ", ".join(types) if not types.is_empty() else "—"
	_device_label.text = "Runs on: %s    •    Budget: %d RAM" % [runs, ScriptForge.get_budget(_build_firmware)]


func _refresh_slots() -> void:
	for child: Node in _slots_box.get_children():
		child.queue_free()
	if _build_slots.is_empty():
		var empty := Label.new()
		empty.text = "No functions yet — pick one from the panel."
		empty.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		empty.add_theme_font_size_override("font_size", 12)
		_slots_box.add_child(empty)
		return
	for i: int in _build_slots.size():
		_slots_box.add_child(_build_slot_row(i))


func _build_slot_row(i: int) -> Control:
	var slot: Dictionary = _build_slots[i]
	var fn: CodeSnippet = SnippetDatabase.get_snippet(StringName(slot.get("function_id", &"")))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	# Join control: BASE label for the first slot, AND/OR dropdown for the rest.
	if i == 0:
		var base_lbl := Label.new()
		base_lbl.text = "BASE"
		base_lbl.custom_minimum_size = Vector2(78, 0)
		base_lbl.add_theme_font_size_override("font_size", 13)
		base_lbl.add_theme_color_override("font_color", Color(0.7, 0.8, 0.7))
		row.add_child(base_lbl)
	else:
		var join_opt := ThemedDropdown.new()
		join_opt.custom_minimum_size = Vector2(78, 0)
		for j: int in JOIN_OPTIONS.size():
			join_opt.add_item(JOIN_OPTIONS[j], j)
		join_opt.select(JOIN_OPTIONS.find(String(slot.get("join", "AND"))))
		join_opt.item_selected.connect(_on_join_changed.bind(i))
		row.add_child(join_opt)

	# NOT toggle.
	var not_check := CheckBox.new()
	not_check.text = "NOT"
	not_check.set_pressed_no_signal(bool(slot.get("negate", false)))
	not_check.toggled.connect(_on_negate_toggled.bind(i))
	row.add_child(not_check)

	# Function name + RAM.
	var name_lbl := Label.new()
	name_lbl.text = _name_of(fn)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 14)
	row.add_child(name_lbl)

	var ram_lbl := Label.new()
	ram_lbl.text = "%d RAM" % (fn.ram_cost if fn != null else 0)
	ram_lbl.add_theme_font_size_override("font_size", 13)
	ram_lbl.add_theme_color_override("font_color", Color(0.8, 0.7, 0.4))
	row.add_child(ram_lbl)

	var remove := Button.new()
	remove.text = "✕"
	MenuStyle.style_menu_button(remove, 12, 32, 28)
	remove.pressed.connect(_remove_slot.bind(i))
	row.add_child(remove)
	return row


func _refresh_operators() -> void:
	for child: Node in _operators_box.get_children():
		child.queue_free()
	if _build_operators.is_empty():
		var empty := Label.new()
		empty.text = "No operators placed."
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		_operators_box.add_child(empty)
	for i: int in _build_operators.size():
		var snip: CodeSnippet = SnippetDatabase.get_snippet(_build_operators[i])
		var chip := Button.new()
		chip.text = "%s [%s] ✕" % [_name_of(snip), _rarity_of(snip)]
		MenuStyle.style_menu_button(chip, 12, 0, 28)
		chip.pressed.connect(_remove_operator.bind(i))
		_operators_box.add_child(chip)
	# Capacity readout per kind.
	var caps: Dictionary = {CodeSnippet.OperatorKind.AND: 0, CodeSnippet.OperatorKind.OR: 0, CodeSnippet.OperatorKind.NOT: 0}
	for oid: StringName in _build_operators:
		var o: CodeSnippet = SnippetDatabase.get_snippet(oid)
		if o != null:
			caps[o.operator_kind] += o.operator_slots()
	_operator_cap_label.text = "Capacity — AND: %d   OR: %d   NOT: %d" % [
		caps[CodeSnippet.OperatorKind.AND], caps[CodeSnippet.OperatorKind.OR], caps[CodeSnippet.OperatorKind.NOT]]


func _refresh_panel() -> void:
	for child: Node in _panel_box.get_children():
		child.queue_free()
	_add_panel_section("Firmware", CodeSnippet.SnippetClass.FIRMWARE)
	_add_panel_section("Functions", CodeSnippet.SnippetClass.FUNCTION)
	_add_panel_section("Operators", CodeSnippet.SnippetClass.OPERATOR)


func _add_panel_section(title: String, snippet_class: CodeSnippet.SnippetClass) -> void:
	var owned: Array[CodeSnippet] = []
	for snip: CodeSnippet in SnippetDatabase.get_by_class(snippet_class):
		if ScriptForge.get_snippet_count(snip.snippet_id) > 0:
			owned.append(snip)
	if owned.is_empty():
		return
	owned.sort_custom(func(a: CodeSnippet, b: CodeSnippet) -> bool:
		if a.rarity != b.rarity:
			return int(a.rarity) < int(b.rarity)
		return a.snippet_name < b.snippet_name)
	var header := Label.new()
	header.text = title
	header.add_theme_font_size_override("font_size", 13)
	header.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	_panel_box.add_child(header)
	for snip: CodeSnippet in owned:
		var avail: int = ScriptForge.get_snippet_count(snip.snippet_id) - _placed_count(snip.snippet_id)
		var btn := Button.new()
		btn.text = _panel_label(snip, avail)
		MenuStyle.style_menu_button(btn, 12, 0, 30)
		btn.disabled = avail <= 0
		btn.pressed.connect(_add_snippet.bind(snip.snippet_id))
		_panel_box.add_child(btn)


func _panel_label(snip: CodeSnippet, avail: int) -> String:
	var owned: int = ScriptForge.get_snippet_count(snip.snippet_id)
	var extra: String = ""
	if snip.snippet_class == CodeSnippet.SnippetClass.FUNCTION:
		extra = "  ·  %d RAM  ·  val %d" % [snip.ram_cost, snip.effect_value()]
	elif snip.snippet_class == CodeSnippet.SnippetClass.FIRMWARE:
		extra = "  ·  %s" % LIVING_NAMES[int(snip.firmware_type)]
	elif snip.snippet_class == CodeSnippet.SnippetClass.OPERATOR:
		extra = "  ·  +%d slots" % snip.operator_slots()
	return "%s [%s]%s   (%d/%d)" % [_name_of(snip), _rarity_of(snip), extra, avail, owned]


func _refresh_validation() -> void:
	var v: Dictionary = ScriptForge.validate(_build_firmware, _build_slots, _build_operators)
	var over: bool = int(v.ram) > int(v.budget)
	_ram_label.text = "RAM:  %d / %d" % [v.ram, v.budget]
	_ram_label.add_theme_color_override("font_color", Color(0.9, 0.4, 0.4) if over else Color(0.6, 0.85, 0.6))
	_compile_button.disabled = not bool(v.ok)
	if bool(v.ok):
		_status_label.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
		_status_label.text = "Ready to compile."
	else:
		_status_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.4))
		_status_label.text = String(v.error)


func _refresh_library() -> void:
	for child: Node in _library_box.get_children():
		child.queue_free()
	var scripts: Array[CompiledScript] = ScriptForge.get_scripts()
	if scripts.is_empty():
		var empty := Label.new()
		empty.text = "No compiled scripts yet."
		empty.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		_library_box.add_child(empty)
		return
	for script: CompiledScript in scripts:
		_library_box.add_child(_build_library_row(script))


func _build_library_row(script: CompiledScript) -> Control:
	var panel := PanelContainer.new()
	MenuStyle.apply_popup_panel(panel, Color(0.3, 0.3, 0.35, 0.6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_lbl := Label.new()
	name_lbl.text = "%s   [%s]   %d RAM" % [script.script_name, RARITY_NAMES[int(script.display_rarity)], script.total_ram]
	name_lbl.add_theme_font_size_override("font_size", 16)
	info.add_child(name_lbl)
	var detail := Label.new()
	detail.text = _script_summary(script)
	detail.add_theme_font_size_override("font_size", 12)
	detail.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	info.add_child(detail)

	var decompile := Button.new()
	decompile.text = "Decompile"
	MenuStyle.style_menu_button(decompile, 13, 130, 40)
	decompile.pressed.connect(_on_decompile.bind(script))
	row.add_child(decompile)
	return panel


func _script_summary(script: CompiledScript) -> String:
	var fw: Array[String] = []
	for fid: StringName in script.firmware:
		var f: CodeSnippet = SnippetDatabase.get_snippet(fid)
		if f != null:
			fw.append(LIVING_NAMES[int(f.firmware_type)])
	var parts: Array[String] = []
	for slot: Dictionary in script.slots:
		var fn: CodeSnippet = SnippetDatabase.get_snippet(StringName(slot.get("function_id", &"")))
		var prefix: String = String(slot.get("join", "AND"))
		if bool(slot.get("negate", false)):
			prefix += " NOT"
		parts.append("%s %s" % [prefix, _name_of(fn)])
	return "Runs on: %s   |   %s" % [", ".join(fw), "  ".join(parts)]


# ── Build mutations ──────────────────────────────────────────────────────────

func _placed_count(snippet_id: StringName) -> int:
	var n: int = 0
	for fid: StringName in _build_firmware:
		if fid == snippet_id:
			n += 1
	for oid: StringName in _build_operators:
		if oid == snippet_id:
			n += 1
	for slot: Dictionary in _build_slots:
		if StringName(slot.get("function_id", &"")) == snippet_id:
			n += 1
	return n


func _add_snippet(snippet_id: StringName) -> void:
	var snip: CodeSnippet = SnippetDatabase.get_snippet(snippet_id)
	if snip == null:
		return
	match snip.snippet_class:
		CodeSnippet.SnippetClass.FIRMWARE:
			if _build_firmware.size() >= 3:
				_flash("Max 3 firmware (one per device type).")
				return
			for fid: StringName in _build_firmware:
				var existing: CodeSnippet = SnippetDatabase.get_snippet(fid)
				if existing != null and existing.firmware_type == snip.firmware_type:
					_flash("Already have %s-type firmware." % LIVING_NAMES[int(snip.firmware_type)])
					return
			_build_firmware.append(snippet_id)
		CodeSnippet.SnippetClass.FUNCTION:
			_build_slots.append({
				"function_id": snippet_id,
				"join": "BASE" if _build_slots.is_empty() else "AND",
				"negate": false,
			})
		CodeSnippet.SnippetClass.OPERATOR:
			_build_operators.append(snippet_id)
	_refresh_all()


func _remove_firmware(index: int) -> void:
	if index >= 0 and index < _build_firmware.size():
		_build_firmware.remove_at(index)
		_refresh_all()


func _remove_operator(index: int) -> void:
	if index >= 0 and index < _build_operators.size():
		_build_operators.remove_at(index)
		_refresh_all()


func _remove_slot(index: int) -> void:
	if index >= 0 and index < _build_slots.size():
		_build_slots.remove_at(index)
		_normalize_slots()
		_refresh_all()


func _on_join_changed(item_index: int, slot_index: int) -> void:
	if slot_index >= 0 and slot_index < _build_slots.size():
		_build_slots[slot_index]["join"] = JOIN_OPTIONS[item_index]
		_refresh_validation()


func _on_negate_toggled(pressed: bool, slot_index: int) -> void:
	if slot_index >= 0 and slot_index < _build_slots.size():
		_build_slots[slot_index]["negate"] = pressed
		_refresh_validation()


## Keeps the first slot the BASE function and every other slot an AND/OR join.
func _normalize_slots() -> void:
	for i: int in _build_slots.size():
		if i == 0:
			_build_slots[0]["join"] = "BASE"
		elif String(_build_slots[i].get("join", "AND")) == "BASE":
			_build_slots[i]["join"] = "AND"


# ── Actions ──────────────────────────────────────────────────────────────────

func _on_compile() -> void:
	var res: Dictionary = ScriptForge.compile(_build_firmware, _build_slots, _build_operators, _name_edit.text)
	if not bool(res.ok):
		_flash(String(res.error))
		return
	var script: CompiledScript = res.script
	_build_firmware.clear()
	_build_slots.clear()
	_build_operators.clear()
	_name_edit.text = ""
	_refresh_all()  # snippets_changed also fires, but refresh now so the cleared build shows
	_flash("Compiled \"%s\"!" % script.script_name)


func _on_decompile(script: CompiledScript) -> void:
	if ScriptForge.decompile(script):
		_flash("Decompiled \"%s\" — snippets returned." % script.script_name)
		_refresh_library()


func _flash(message: String) -> void:
	_status_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	_status_label.text = message


# ── Small builders / helpers ─────────────────────────────────────────────────

func _section_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	return lbl


func _divider() -> HSeparator:
	return HSeparator.new()


func _name_of(snip: CodeSnippet) -> String:
	return snip.snippet_name if snip != null else "—"


func _rarity_of(snip: CodeSnippet) -> String:
	return RARITY_NAMES[int(snip.rarity)] if snip != null else "?"


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		_close()
