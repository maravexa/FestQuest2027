## TDWaveEditorPanel — the IconsTD Map Editor's wave-table editor.
##
## Edits a TDMapDef's creep faction and full wave list in place, so a modder can author exactly how
## many waves a map has and, per wave, which creeps (by rarity tier / icon) and how many of each spawn.
## A wave is a sequence of spawn GROUPS (see TDLevelLibrary / TDWaveDirector): each group is a rarity
## tier + count, optionally flagged as the ICON creeps. The panel writes straight onto the bound
## TDMapDef (the same arrays/dicts TDMapEditor saves to core), normalizing any legacy flat wave to the
## group form on bind so old authored maps load cleanly.
##
## Structural edits (add/remove a wave or group, change the wave count) rebuild the list; scalar edits
## (HP mult, interval, rarity, count, icon toggle) write through without a rebuild so spinning a value
## doesn't lose focus.
class_name TDWaveEditorPanel
extends ScrollContainer

## Rarity dropdown labels, indexed by Constants.Rarity (Common=0 … Exotic=3).
const RARITY_LABELS: Array[String] = ["Common", "Odd", "Rare", "Exotic"]
## Bounds for the wave-count control.
const MIN_WAVES: int = 1
const MAX_WAVES: int = 80

## The document being edited (its `waves` + `creep_faction` are mutated directly).
var _def: TDMapDef = null

var _faction_opt: OptionButton = null
var _count_spin: SpinBox = null
## The container holding one entry box per wave.
var _list: VBoxContainer = null

func _init() -> void:
	custom_minimum_size = Vector2(340, 0)
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_build())
	preload("res://shared/ui/design/form_adapter.gd").apply.call_deferred(self)

## Points the panel at a freshly loaded map and rebuilds the UI from its waves. Call from the editor's
## _load_map (after the def is loaded).
func bind(def: TDMapDef) -> void:
	_def = def
	if _def == null:
		return
	_normalize_waves()
	_reflect_faction()
	_count_spin.min_value = 0 if _def.endless else MIN_WAVES
	_count_spin.tooltip_text = "Authored opening waves; generated waves continue indefinitely." if _def.endless else "Total waves to clear."
	_count_spin.set_value_no_signal(_def.waves.size())
	_rebuild_list()
	preload("res://shared/ui/design/form_adapter.gd").apply.call_deferred(self)

# ---------------------------------------------------------------------------
# UI construction (static chrome)
# ---------------------------------------------------------------------------

func _build() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(0, 0)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	box.add_child(_section("Waves"))

	var help := Label.new()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(help, UITextStandard.Role.CAPTION, {"context": &"td_menu"})
	help.text = "Per wave, add creep groups: a rarity tier + how many. Tick Icon for an icon (boss) group. Creeps are drawn from the chosen faction and map season's roster."
	box.add_child(help)

	# Creep faction: "Any" + the six guilds, in load order.
	_faction_opt = ThemedDropdown.make(&"td_menu")
	_faction_opt.add_item("Any faction")
	_faction_opt.set_item_metadata(0, -1)
	for faction: int in Constants.GUILD_LOAD_ORDER:
		_faction_opt.add_item(String(Constants.GUILD_DISPLAY_NAMES.get(faction, "Guild %d" % faction)))
		_faction_opt.set_item_metadata(_faction_opt.item_count - 1, faction)
	_faction_opt.item_selected.connect(_on_faction_selected)
	box.add_child(_labeled("Creep faction", _faction_opt))

	# Wave count: add default waves / truncate to match.
	_count_spin = SpinBox.new()
	_count_spin.min_value = MIN_WAVES
	_count_spin.max_value = MAX_WAVES
	_count_spin.step = 1
	_count_spin.value_changed.connect(func(v: float) -> void: _set_wave_count(int(v)))
	box.add_child(_labeled("Wave count", _count_spin))

	box.add_child(HSeparator.new())

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	box.add_child(_list)
	return box

# ---------------------------------------------------------------------------
# Faction
# ---------------------------------------------------------------------------

func _on_faction_selected(idx: int) -> void:
	if _def != null:
		_def.creep_faction = int(_faction_opt.get_item_metadata(idx))

func _reflect_faction() -> void:
	for i: int in _faction_opt.item_count:
		if int(_faction_opt.get_item_metadata(i)) == _def.creep_faction:
			_faction_opt.select(i)
			return
	_faction_opt.select(0)  # "Any" when the stored value isn't in the list

# ---------------------------------------------------------------------------
# Wave list
# ---------------------------------------------------------------------------

## Adds/removes trailing waves so the list has exactly `count`. New waves clone the shape of the last
## existing wave (sensible escalation) or fall back to a plain default.
func _set_wave_count(count: int) -> void:
	if _def == null:
		return
	count = clampi(count, 0 if _def.endless else MIN_WAVES, MAX_WAVES)
	while _def.waves.size() > count:
		_def.waves.remove_at(_def.waves.size() - 1)
	while _def.waves.size() < count:
		_def.waves.append(_default_wave())
	_rebuild_list()
	preload("res://shared/ui/design/form_adapter.gd").apply.call_deferred(self)

func _rebuild_list() -> void:
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for i: int in _def.waves.size():
		_list.add_child(_build_wave_entry(i))

## One wave's editor box: header + HP mult / interval spins + a row per spawn group + "Add group".
func _build_wave_entry(index: int) -> Control:
	var wave: Dictionary = _def.waves[index]
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.13, 0.17, 1.0)
	sb.border_color = Color(0.28, 0.32, 0.40)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	panel.add_child(col)

	var head := Label.new()
	head.text = "Wave %d" % (index + 1)
	UITextStandard.attach(head, UITextStandard.Role.SECTION, {"context": &"td_menu", "color": Color("#E0C341")})
	col.add_child(head)

	var hp_spin := _float_spin(float(wave.get("hp_mult", 1.0)), 0.1, 50.0, 0.05,
		func(v: float) -> void: wave["hp_mult"] = v)
	col.add_child(_labeled("HP mult", hp_spin))
	var int_spin := _float_spin(float(wave.get("interval", 0.9)), 0.1, 5.0, 0.05,
		func(v: float) -> void: wave["interval"] = v)
	col.add_child(_labeled("Spawn gap (s)", int_spin))

	var groups: Array = wave.get("groups", [])
	for g_idx: int in groups.size():
		col.add_child(_build_group_row(wave, g_idx))

	var add_btn := Button.new()
	add_btn.text = "+ Add creep group"
	add_btn.pressed.connect(func() -> void:
		var gs: Array = wave.get("groups", [])
		gs.append({"rarity": Constants.Rarity.COMMON, "count": 6, "boss": false})
		wave["groups"] = gs
		_rebuild_list()
		preload("res://shared/ui/design/form_adapter.gd").apply.call_deferred(self))
	col.add_child(add_btn)
	return panel

## One spawn group's row: rarity dropdown, Icon (boss) checkbox, count spin, and a remove button.
func _build_group_row(wave: Dictionary, g_idx: int) -> Control:
	var groups: Array = wave.get("groups", [])
	var g: Dictionary = groups[g_idx]
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation",8)
	row.add_theme_constant_override("v_separation",8)
	row.add_theme_constant_override("separation", 5)

	var rarity_opt := ThemedDropdown.make(&"td_menu")
	for r: int in RARITY_LABELS.size():
		rarity_opt.add_item(RARITY_LABELS[r])
	rarity_opt.select(clampi(int(g.get("rarity", 0)), 0, RARITY_LABELS.size() - 1))
	rarity_opt.item_selected.connect(func(i: int) -> void: g["rarity"] = i)
	rarity_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rarity_opt)

	var icon_chk := CheckBox.new()
	icon_chk.text = "Icon"
	icon_chk.button_pressed = bool(g.get("boss", false))
	icon_chk.toggled.connect(func(on: bool) -> void: g["boss"] = on)
	row.add_child(icon_chk)

	var count_spin := SpinBox.new()
	count_spin.min_value = 0
	count_spin.max_value = 200
	count_spin.step = 1
	count_spin.value = int(g.get("count", 1))
	count_spin.custom_minimum_size = Vector2(70, 0)
	count_spin.value_changed.connect(func(v: float) -> void: g["count"] = int(v))
	row.add_child(count_spin)

	var del := Button.new()
	del.text = "✕"
	del.tooltip_text = "Remove this creep group"
	del.pressed.connect(func() -> void:
		groups.remove_at(g_idx)
		wave["groups"] = groups
		_rebuild_list()
		preload("res://shared/ui/design/form_adapter.gd").apply.call_deferred(self))
	row.add_child(del)
	return row

# ---------------------------------------------------------------------------
# Wave normalization / defaults
# ---------------------------------------------------------------------------

## Converts any legacy flat wave ({rarity, count, boss}) in the bound def to the group form, so the
## editor and director both see one schema. Idempotent (waves already in group form are untouched).
func _normalize_waves() -> void:
	var out: Array[Dictionary] = []
	for w: Dictionary in _def.waves:
		out.append(_normalize_wave(w))
	_def.waves = out

func _normalize_wave(w: Dictionary) -> Dictionary:
	var groups: Array = w.get("groups", [])
	if groups.is_empty():
		groups = [{
			"rarity": int(w.get("rarity", Constants.Rarity.COMMON)),
			"count": int(w.get("count", 1)),
			"boss": bool(w.get("boss", false)),
		}]
	return {
		"hp_mult": float(w.get("hp_mult", 1.0)),
		"speed_mult": float(w.get("speed_mult", 1.0)),
		"interval": float(w.get("interval", 0.9)),
		"reward": int(w.get("reward", 3)),
		"groups": groups,
	}

func _default_wave() -> Dictionary:
	return {
		"hp_mult": 1.0,
		"interval": 0.9,
		"reward": 3,
		"groups": [{"rarity": Constants.Rarity.COMMON, "count": 8, "boss": false}],
	}

# ---------------------------------------------------------------------------
# Small form builders (mirroring TDMapToolsPanel)
# ---------------------------------------------------------------------------

func _section(text: String) -> Label:
	return EditorWidgets.section_header(text, Color("#E0C341"))


func _labeled(text: String, control: Control) -> BoxContainer:
	return preload("res://shared/ui/editor_field_row.gd").create(text,control)

func _float_spin(value: float, lo: float, hi: float, step: float, setter: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.value_changed.connect(func(v: float) -> void: setter.call(v))
	return s
