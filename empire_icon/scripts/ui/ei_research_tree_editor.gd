## EIResearchTreeEditor — the Empire Icon Research Tree dev tool.
##
## A sibling tab to the Faction Editor (inside the shared EditorTabHost). It authors each faction's
## research tree: "every building at every level gets a research array", and each array holds
## EIResearchItems. An item is created from scratch (CUSTOM) or seeded from an existing GEAR / SPECIAL
## card (which populates its name + art). Each item carries a list of tunable buffs (EIResearchEffect)
## chosen from drop-downs, e.g. "Melee damage +5 (specific units)", "Carry weight +5 (all units)",
## "Storm damage ×2 (all units)".
##
## The editor mutates the cached EIFactionDef.research_items in place (so edits are live), and
## Save-to-Core writes the faction's .tres via ResourceSaver + EILibrary.reload(), exactly like the
## Faction Editor. In-match application of these buffs is a deliberate follow-up (the data + authoring
## ships first); see docs/EMPIRE_ICON.md.
class_name EIResearchTreeEditor
extends Control

signal closed

## Embedded inside the EditorTabHost tab (no own backdrop / Close button); set before _ready().
var embedded: bool = false
var _tab_host: Node = null
var _host: Node = null

var _faction: int = Constants.GuildFaction.IMPERIAL_LEGION
## The selected research SUBJECT: a building or a unit. `_building_id` holds the subject id (a building id
## or a unit card id) — kept for continuity; `_subject_kind` disambiguates.
var _subject_kind: int = EIResearchItem.SubjectKind.BUILDING
var _building_id: StringName = &""
var _current_item: EIResearchItem = null

# Top-bar widgets.
var _faction_opt: OptionButton = null
var _save_btn: Button = null
var _status: Label = null

# Confirm before the (destructive to CC + barracks) auto-populate; created lazily.
var _confirm_dialog: ConfirmationDialog = null

# Left pane.
var _building_opt: OptionButton = null

# Centre pane (the 2D tech-tree view of the selected building's research).
var _canvas: EIResearchTreeCanvas = null

# Right pane (the selected item's form).
var _form_box: VBoxContainer = null
var _effects_box: VBoxContainer = null

## Directory an uploaded research icon is written into. The picker (AssetPickerGrid) lists every image in
## the game via AssetCatalog and streams its thumbnails lazily.
const THUMBS_DIR: String = "res://empire_icon/assets/thumbs/"


## Standalone entry point (parity with EIFactionEditor); normally launched embedded via EditorTabHost.
static func open_for(host: Node) -> EIResearchTreeEditor:
	var editor := EIResearchTreeEditor.new()
	editor._host = host
	var layer := CanvasLayer.new()
	layer.name = "EIResearchTreeEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


func set_tab_host(host: Node) -> void:
	_tab_host = host


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_populate_factions()
	_populate_subjects()
	_rebuild_canvas()


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var host_panel: Control = _build_chrome()

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	host_panel.add_child(root)

	root.add_child(_build_top_bar())
	root.add_child(HSeparator.new())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)

	# Left controls | centre tech-tree canvas | right item form.
	body.add_child(_build_left_pane())
	body.add_child(_build_canvas_pane())

	var form_scroll := ScrollContainer.new()
	form_scroll.custom_minimum_size = Vector2(420, 0)
	form_scroll.size_flags_horizontal = Control.SIZE_FILL
	form_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(form_scroll)
	_form_box = VBoxContainer.new()
	_form_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form_box.add_theme_constant_override("separation", 8)
	form_scroll.add_child(_form_box)


## The centre pane: a scroll region wrapping the 2D research-tree canvas (it can grow wider/taller than
## the viewport, so both scroll axes are enabled).
func _build_canvas_pane() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 1.0)
	sb.set_corner_radius_all(8)
	scroll.add_theme_stylebox_override("panel", sb)
	_canvas = EIResearchTreeCanvas.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.item_selected.connect(_on_canvas_item_selected)
	_canvas.add_requested.connect(_on_add_item)
	_canvas.tree_changed.connect(_on_canvas_tree_changed)
	scroll.add_child(_canvas)
	return scroll


func _build_chrome() -> Control:
	if embedded:
		var panel := PanelContainer.new()
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		var esb := StyleBoxFlat.new()
		esb.bg_color = Color(0.09, 0.10, 0.13, 1.0)
		esb.set_content_margin_all(14)
		panel.add_theme_stylebox_override("panel", esb)
		add_child(panel)
		return panel

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.04, 0.05, 0.07, 0.92)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 24
	frame.offset_top = 24
	frame.offset_right = -24
	frame.offset_bottom = -24
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.10, 0.13, 1.0)
	sb.border_color = Color(0.30, 0.34, 0.42)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	frame.add_theme_stylebox_override("panel", sb)
	add_child(frame)
	return frame


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "EMPIRE ICON — RESEARCH TREES"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#E0C341"))
	bar.add_child(title)

	var tag := Label.new()
	tag.text = "dev tool"
	tag.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	bar.add_child(tag)

	bar.add_child(_spacer())

	bar.add_child(_mini_label("Faction:"))
	_faction_opt = ThemedDropdown.make(&"empire_menu")
	_faction_opt.custom_minimum_size = Vector2(190, 0)
	_faction_opt.item_selected.connect(_on_faction_selected)
	bar.add_child(_faction_opt)

	var new_faction_btn := Button.new()
	new_faction_btn.text = "+ New Faction"
	new_faction_btn.tooltip_text = "Create a new faction seeded from the Default Template's research tree (Save to Core to persist)."
	new_faction_btn.pressed.connect(_on_new_faction_pressed)
	bar.add_child(new_faction_btn)

	bar.add_child(_spacer())

	_status = Label.new()
	_status.add_theme_color_override("font_color", Color(0.6, 0.7, 0.6))
	bar.add_child(_status)

	_save_btn = Button.new()
	_save_btn.text = "Save to Core"
	MenuStyle.style_save_to_core_button(_save_btn)
	_save_btn.pressed.connect(_on_save_pressed)
	bar.add_child(_save_btn)

	if not embedded:
		var close := Button.new()
		close.text = "Close (Esc)"
		close.pressed.connect(_on_close_pressed)
		bar.add_child(close)
	return bar


func _build_left_pane() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(360, 0)
	col.size_flags_horizontal = Control.SIZE_FILL
	col.add_theme_constant_override("separation", 8)

	col.add_child(_section("Research tree"))

	_building_opt = ThemedDropdown.make(&"empire_menu")
	_building_opt.item_selected.connect(_on_subject_selected)
	col.add_child(_labeled("Subject", _building_opt))

	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	note.text = "Pick a BUILDING or a UNIT. The tree shows its research as four rarity rows (Common→Exotic = building/unit levels 1→4) that fill the height. Press a row's “+” to add an item; LEFT-CLICK a square to edit it on the right; DRAG a square sideways to set its column."
	col.add_child(note)

	var link_note := Label.new()
	link_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	link_note.add_theme_color_override("font_color", Color(0.62, 0.72, 0.8))
	link_note.text = "RIGHT-CLICK a square to start a prerequisite link (it rings), then RIGHT-CLICK a square on another row to wire/unwire the dependency. The unlocked research stacks into its prerequisite's column. Right-click empty space to cancel."
	col.add_child(link_note)

	col.add_child(_rarity_legend())

	col.add_child(_section("Auto-populate"))
	var auto_btn := Button.new()
	auto_btn.text = "⟳ Auto-populate research"
	auto_btn.tooltip_text = "Fill this faction's Command Center (potions + god-ability specials) and Barracks (weapon / armor / shield) research from its cards, matched to levels by rarity (Common→1, Odd→2, Rare→3, Exotic→4)."
	auto_btn.pressed.connect(_on_auto_populate_pressed)
	col.add_child(auto_btn)
	var auto_note := Label.new()
	auto_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	auto_note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	auto_note.text = "Command Center → potions + specials (2 per civ level, each unlocks its god ability). Barracks → weapon/armor/shield. Other buildings are left untouched."
	col.add_child(auto_note)
	return col


# ---------------------------------------------------------------------------
# Faction / building / level pickers
# ---------------------------------------------------------------------------

func _populate_factions() -> void:
	_faction_opt.clear()
	# The editable "Default Template" first, then the six guilds, then any editor-created custom factions.
	var ids: Array[int] = EILibrary.editor_faction_ids()
	for i: int in ids.size():
		var g: int = ids[i]
		_faction_opt.add_item(EILibrary.faction_def(g).display_name, g)
		_faction_opt.set_item_metadata(i, g)
	# Keep the current faction selected if it's still present (after a save / New Faction); else default
	# to the first guild so opening the tool still lands on Imperial Legion, not the template.
	var sel: int = ids.find(_faction)
	if sel < 0:
		_faction = EILibrary.S25_GUILDS[0]
		sel = ids.find(_faction)
	_faction_opt.selected = maxi(sel, 0)


func _on_faction_selected(idx: int) -> void:
	_faction = int(_faction_opt.get_item_metadata(idx))
	_current_item = null
	_populate_subjects()
	_rebuild_canvas()


## Create a new faction (id allocated above the guilds), seeded with a copy of the template's research
## tree, select it, and focus the tool on it. It lives in EILibrary's cache until Save to Core writes it.
func _on_new_faction_pressed() -> void:
	var d: EIFactionDef = EILibrary.create_custom_faction()
	_faction = d.faction
	_current_item = null
	_populate_factions()
	_populate_subjects()
	_rebuild_canvas()
	_set_status("Created \"%s\" — edit its tree and Save to Core to persist." % d.display_name, true)


## Populate the Subject dropdown: every building first (grouped), then the faction's unit cards. Each
## entry's metadata is a {kind, id} dict so the canvas knows whether to render a building or a unit tree.
func _populate_subjects() -> void:
	_building_opt.clear()
	_building_opt.add_separator("Buildings")
	for def: EIBuildingDef in EILibrary.building_defs():
		var i: int = _building_opt.item_count
		_building_opt.add_item(EILibrary.display_name_for(def, _faction))
		_building_opt.set_item_metadata(i, {"kind": EIResearchItem.SubjectKind.BUILDING, "id": def.id})
	var units: Array = _faction_unit_cards()
	if not units.is_empty():
		_building_opt.add_separator("Units")
		for c: CardDefinition in units:
			var ui: int = _building_opt.item_count
			_building_opt.add_item("%s  (%s)" % [c.card_name if c.card_name != "" else String(c.id), RarityBadge.get_rarity_display_name(c.rarity)])
			_building_opt.set_item_metadata(ui, {"kind": EIResearchItem.SubjectKind.UNIT, "id": c.id})
	# Select the first real (non-separator) entry — the first building.
	for i: int in _building_opt.item_count:
		if _building_opt.is_item_separator(i):
			continue
		_building_opt.selected = i
		_apply_subject_meta(_building_opt.get_item_metadata(i))
		return
	_building_id = &""


## Read a Subject dropdown entry's {kind, id} metadata into _subject_kind / _building_id.
func _apply_subject_meta(meta: Variant) -> void:
	if meta is Dictionary:
		_subject_kind = int(meta.get("kind", EIResearchItem.SubjectKind.BUILDING))
		_building_id = StringName(meta.get("id", &""))


func _on_subject_selected(idx: int) -> void:
	if _building_opt.is_item_separator(idx):
		return
	_apply_subject_meta(_building_opt.get_item_metadata(idx))
	_current_item = null
	_rebuild_canvas()


# ---------------------------------------------------------------------------
# Research-tree canvas
# ---------------------------------------------------------------------------

## Rebuild the centre tech-tree view for the current faction + building, preserving (and re-showing) the
## current selection when it still exists.
func _rebuild_canvas() -> void:
	if _canvas == null:
		return
	_canvas.set_subject(_faction, _subject_kind, _building_id)
	if _current_item != null and _current_item.building_id == _building_id \
			and _current_item.subject_kind == _subject_kind \
			and _current_item in EILibrary.faction_research_items(_faction):
		_canvas.set_selected(_current_item.id)
		_show_item_form(_current_item)
	else:
		_current_item = null
		_clear_form()


func _on_canvas_item_selected(item: EIResearchItem) -> void:
	_current_item = item
	_show_item_form(item)


func _on_canvas_tree_changed() -> void:
	# A dependency edge was wired/cleared or a square was dragged to a new column on the canvas; keep the
	# form's prerequisite checklist in sync with the new structure.
	if _current_item != null:
		_show_item_form(_current_item)
	_set_status("Tree updated — Save to Core to persist.", true)


## Add a new research item at `level` on the current subject (building or unit), driven by a row's "+".
func _on_add_item(level: int) -> void:
	if _building_id == &"":
		return
	var fd: EIFactionDef = EILibrary.faction_def(_faction)
	var item := EIResearchItem.new()
	item.id = _new_item_id_for(_building_id, level)
	item.subject_kind = _subject_kind
	item.building_id = _building_id
	item.building_level = level
	item.display_name = "New Research"
	fd.research_items.append(item)
	_current_item = item
	_rebuild_canvas()
	_set_status("Item added — Save to Core to persist.", true)


func _on_remove_item() -> void:
	if _current_item == null:
		return
	var fd: EIFactionDef = EILibrary.faction_def(_faction)
	var removed_id: StringName = _current_item.id
	fd.research_items.erase(_current_item)
	# Scrub the removed item's id from every other item's prerequisites so no dangling edges remain.
	for it: EIResearchItem in fd.research_items:
		if it != null and removed_id in it.prerequisites:
			it.prerequisites.erase(removed_id)
	_current_item = null
	_rebuild_canvas()
	_set_status("Item removed — Save to Core to persist.", true)


## A unique research-item id for an arbitrary building + level within the faction. Accounts for items
## already in the faction (including ones appended earlier in the same loop), so auto-populate's many
## appends each get a fresh id.
func _new_item_id_for(building_id: StringName, level: int) -> StringName:
	var existing: Dictionary = {}
	for it: EIResearchItem in EILibrary.faction_research_items(_faction):
		if it != null:
			existing[it.id] = true
	var base: String = "res_%s_%s_l%d" % [EILibrary.faction_key(_faction), String(building_id), level]
	var n: int = 1
	while existing.has(StringName("%s_%d" % [base, n])):
		n += 1
	return StringName("%s_%d" % [base, n])


# ---------------------------------------------------------------------------
# Auto-populate (seed the faction's Command Center + Barracks research from its cards)
# ---------------------------------------------------------------------------

func _on_auto_populate_pressed() -> void:
	if _confirm_dialog == null:
		_confirm_dialog = ConfirmationDialog.new()
		_confirm_dialog.title = "Auto-populate research"
		_confirm_dialog.confirmed.connect(_do_auto_populate)
		add_child(_confirm_dialog)
	_confirm_dialog.dialog_text = "Auto-fill %s's Command Center (potions + god-ability specials) and Barracks (weapon / armor / shield) research, matched to levels by rarity?\n\nThis REPLACES those two buildings' existing research items. Other buildings are untouched. Save to Core to persist." % EILibrary.faction_def(_faction).display_name
	_confirm_dialog.popup_centered(Vector2i(480, 200))


## Replace the Command Center + Barracks research arrays with items seeded from this faction's cards:
## the Command Center gets POTION gear + SPECIAL cards (two per civ level, each defaulting to its
## UNLOCK_GOD_ABILITY buff); the Barracks gets WEAPON / ARMOR / SHIELD gear. Cards land on the level
## matching their rarity (Common→1 … Exotic→4), clamped to the building's level span. Research on every
## OTHER building is preserved.
func _do_auto_populate() -> void:
	var fd: EIFactionDef = EILibrary.faction_def(_faction)
	var kept: Array[EIResearchItem] = []
	for it: EIResearchItem in fd.research_items:
		if it != null and it.building_id != &"command_center" and it.building_id != &"barracks":
			kept.append(it)
	fd.research_items = kept

	# Command Center: potions (by rarity) + specials (2 per civ level, each unlocking its god ability).
	_populate_gear(fd, &"command_center", ["Potion"])
	_populate_specials(fd)
	# Barracks: weapon / armor / shield (by rarity).
	_populate_gear(fd, &"barracks", ["Weapon", "Armor", "Shield"])

	_current_item = null
	_select_building_in_dropdown(&"command_center")
	_rebuild_canvas()
	_set_status("Auto-populated Command Center + Barracks — Save to Core to persist.", true)


## Append a seeded GEAR research item for every gear card whose subclass is in `subclasses`, on
## `building_id`, each at the level matching its rarity (clamped to the building's research level span).
func _populate_gear(fd: EIFactionDef, building_id: StringName, subclasses: Array) -> void:
	var def: EIBuildingDef = EILibrary.building_def(building_id)
	var levels: int = EILibrary.research_levels_for(def)
	for c: CardDefinition in _cards_of_class(Constants.CardClass.GEAR):
		if c.subclass in subclasses:
			var level: int = clampi(_rarity_research_level(c.rarity), 1, levels)
			fd.research_items.append(_make_seeded_item(building_id, level, c, false))


## Append the faction's SPECIAL cards to the Command Center, two per civ level (in rarity order), each
## with the UNLOCK_GOD_ABILITY buff so researching it reveals that god ability.
func _populate_specials(fd: EIFactionDef) -> void:
	var levels: int = EILibrary.research_levels_for(EILibrary.building_def(&"command_center"))
	var specials: Array = _cards_of_class(Constants.CardClass.SPECIAL)
	for i: int in specials.size():
		var level: int = clampi(i / EIGodAbilities.ABILITIES_PER_TIER + 1, 1, levels)
		fd.research_items.append(_make_seeded_item(&"command_center", level, specials[i], true))


## Build one research item seeded from a card on a building+level. `god_unlock` adds the
## UNLOCK_GOD_ABILITY buff (used for specials).
func _make_seeded_item(building_id: StringName, level: int, card: CardDefinition, god_unlock: bool) -> EIResearchItem:
	var item := EIResearchItem.new()
	item.id = _new_item_id_for(building_id, level)
	item.building_id = building_id
	item.building_level = level
	item.source = EIResearchItem.Source.GEAR_CARD if card.card_class == Constants.CardClass.GEAR else EIResearchItem.Source.SPECIAL_CARD
	item.source_card_id = card.id
	item.display_name = card.card_name
	if god_unlock:
		var eff := EIResearchEffect.new()
		eff.effect_type = EIResearchEffect.EffectType.UNLOCK_GOD_ABILITY
		item.effects.append(eff)
	return item


## Map a card rarity to its research-tree level: Common→1, Odd→2, Rare→3, Exotic→4.
func _rarity_research_level(rarity: int) -> int:
	match rarity:
		Constants.Rarity.COMMON: return 1
		Constants.Rarity.ODD: return 2
		Constants.Rarity.RARE: return 3
		Constants.Rarity.EXOTIC: return 4
		_: return 1


## Point the Subject dropdown (and the canvas) at a BUILDING `building_id` after auto-populate.
func _select_building_in_dropdown(building_id: StringName) -> void:
	for i: int in _building_opt.item_count:
		if _building_opt.is_item_separator(i):
			continue
		var meta: Variant = _building_opt.get_item_metadata(i)
		if meta is Dictionary and int(meta.get("kind", -1)) == EIResearchItem.SubjectKind.BUILDING \
				and StringName(meta.get("id", &"")) == building_id:
			_building_opt.select(i)
			_subject_kind = EIResearchItem.SubjectKind.BUILDING
			_building_id = building_id
			return


# ---------------------------------------------------------------------------
# Item form
# ---------------------------------------------------------------------------

func _show_item_form(item: EIResearchItem) -> void:
	_clear_form()
	if item == null:
		return

	_form_box.add_child(_section("Research item"))
	_form_box.add_child(_read_row("Attached to", "%s · Level %d (%s)" % [_subject_display_name(item),
		item.building_level, RarityBadge.get_rarity_display_name(EILibrary.level_rarity(item.building_level))]))

	# Destructive: delete this item entirely (also scrubs it from other items' prerequisites). Lives here
	# in the item panel so there's an obvious way to remove a research item once it's been selected.
	var remove_btn := Button.new()
	remove_btn.text = "🗑  Remove Research Item"
	remove_btn.tooltip_text = "Delete this research item from the tree (removes any dependency links to it). Save to Core to persist."
	_style_remove_button(remove_btn)
	remove_btn.pressed.connect(_on_remove_item)
	_form_box.add_child(remove_btn)

	# Source: new custom item, or seeded from a GEAR / SPECIAL card.
	var source_opt := ThemedDropdown.make(&"empire_menu")
	source_opt.add_item("New custom item")
	source_opt.set_item_metadata(0, EIResearchItem.Source.CUSTOM)
	source_opt.add_item("From Gear card")
	source_opt.set_item_metadata(1, EIResearchItem.Source.GEAR_CARD)
	source_opt.add_item("From Special card")
	source_opt.set_item_metadata(2, EIResearchItem.Source.SPECIAL_CARD)
	source_opt.selected = _source_index(item.source)
	source_opt.item_selected.connect(func(i: int) -> void:
		item.source = int(source_opt.get_item_metadata(i))
		if item.source == EIResearchItem.Source.CUSTOM:
			item.source_card_id = &""
		_show_item_form(item))
	_form_box.add_child(_labeled("Source", source_opt))

	# Card picker (only when sourced from a card). Selecting a card populates name + art.
	if item.source != EIResearchItem.Source.CUSTOM:
		var card_class: int = Constants.CardClass.GEAR if item.source == EIResearchItem.Source.GEAR_CARD else Constants.CardClass.SPECIAL
		var cards: Array = _cards_of_class(card_class)
		var card_opt := ThemedDropdown.make(&"empire_menu")
		if cards.is_empty():
			card_opt.add_item("(no %s cards for this faction)" % _kind_word(card_class))
			card_opt.disabled = true
		else:
			for i: int in cards.size():
				var c: CardDefinition = cards[i]
				card_opt.add_item(c.card_name if c.card_name != "" else String(c.id))
				card_opt.set_item_metadata(i, c.id)
				if c.id == item.source_card_id:
					card_opt.selected = i
			card_opt.item_selected.connect(func(i: int) -> void:
				_apply_source_card(item, CardDatabase.get_card(StringName(card_opt.get_item_metadata(i)))))
		_form_box.add_child(_labeled("Card", card_opt))

	# Name + description.
	var name_edit := LineEdit.new()
	name_edit.text = item.display_name
	name_edit.text_changed.connect(func(t: String) -> void:
		item.display_name = t
		_refresh_list_label(item))
	_form_box.add_child(_labeled("Name", name_edit))

	var desc_edit := LineEdit.new()
	desc_edit.text = item.description
	desc_edit.placeholder_text = "Short description (optional)"
	desc_edit.text_changed.connect(func(t: String) -> void: item.description = t)
	_form_box.add_child(_labeled("Description", desc_edit))

	# Profile image. A picked / uploaded picture OVERRIDES the source card art (and is the ONLY picture a
	# CUSTOM item has). The shared lazy-loading ImagePickerGrid streams its thumbnails in over a few
	# frames / off-thread, so the picker never hitches. The preview reflects the current pick.
	_form_box.add_child(_section("Profile image"))
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(0, 140)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = _item_texture(item)
	_form_box.add_child(icon)

	var img_note := Label.new()
	img_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	img_note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	img_note.text = "Pick a picture for this research's icon (overrides the source card art). Custom research has no card, so set its icon here. Upload… imports a new one."
	_form_box.add_child(img_note)

	# Bound height so the (potentially large) thumbnail grid doesn't dominate the form — it scrolls.
	var picker_scroll := ScrollContainer.new()
	picker_scroll.custom_minimum_size = Vector2(0, 200)
	picker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	picker_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var picker := AssetPickerGrid.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Context-aware: scope to Empire Icon + the shared spine (incl. card art) + the overworld, with a
	# Source/Category/Search filter bar so a research icon can be found among any art in the game.
	picker.configure_catalog(
		[AssetCatalog.AssetType.IMAGE],
		[AssetCatalog.Source.EMPIRE_ICON, AssetCatalog.Source.SHARED, AssetCatalog.Source.OVERWORLD],
		true, THUMBS_DIR, "research_%s" % String(item.id))
	picker.image_selected.connect(func(path: String) -> void:
		item.icon_path = path
		if is_instance_valid(icon):
			icon.texture = _item_texture(item)
		_refresh_list_label(item)
		_set_status("Icon set — Save to Core to persist.", true))
	picker_scroll.add_child(picker)
	_form_box.add_child(picker_scroll)
	picker.set_selected_path(item.icon_path)

	var clear_icon := Button.new()
	clear_icon.text = "Clear icon (use source card art)" if item.source_card_id != &"" else "Clear icon"
	clear_icon.pressed.connect(func() -> void:
		item.icon_path = ""
		if is_instance_valid(icon):
			icon.texture = _item_texture(item)
		if is_instance_valid(picker):
			picker.set_selected_path("")
		_refresh_list_label(item)
		_set_status("Icon cleared — Save to Core to persist.", true))
	_form_box.add_child(clear_icon)

	# Cost (blank → tier default). Each resource label is tinted its resource color (EILibrary.RESOURCE_COLORS).
	_form_box.add_child(_section("Research cost"))
	for kind: int in EILibrary.ALL_RESOURCES:
		_form_box.add_child(_resource_cost_row(item.cost, kind))
	var cost_hint := Label.new()
	cost_hint.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	cost_hint.text = "Leave all at 0 to use the level default (%s)." % EILibrary.format_cost(item.effective_cost())
	cost_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_form_box.add_child(cost_hint)

	# Research time (0 → default).
	_form_box.add_child(_section("Research time"))
	_form_box.add_child(_labeled("Seconds (0 = default %ds)" % int(EILibrary.RESEARCH_SECONDS),
		_float_spin(item.research_seconds, 0.0, 600.0, 1.0, func(v: float) -> void: item.research_seconds = v)))

	# Prerequisites (the dependency tree). Checkboxes for same-building items at a strictly lower level;
	# this is the second authoring path alongside the canvas's Link mode, kept in sync.
	_form_box.add_child(_section("Prerequisites"))
	_form_box.add_child(_prerequisites_picker(item))

	# Buffs (effects).
	_form_box.add_child(_section("Buffs"))
	var buff_note := Label.new()
	buff_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	buff_note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	buff_note.text = "Add the effects this research grants. Each picks WHAT it changes, HOW (add / multiply) and WHICH units it targets."
	_form_box.add_child(buff_note)

	_effects_box = VBoxContainer.new()
	_effects_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_effects_box.add_theme_constant_override("separation", 8)
	_form_box.add_child(_effects_box)
	_rebuild_effects(item)

	var add_effect := Button.new()
	add_effect.text = "+ Add effect"
	add_effect.pressed.connect(func() -> void:
		item.effects.append(EIResearchEffect.new())
		_rebuild_effects(item)
		_refresh_list_label(item))
	_form_box.add_child(add_effect)


func _apply_source_card(item: EIResearchItem, card: CardDefinition) -> void:
	if card == null:
		return
	item.source = EIResearchItem.Source.GEAR_CARD if card.card_class == Constants.CardClass.GEAR else EIResearchItem.Source.SPECIAL_CARD
	item.source_card_id = card.id
	item.display_name = card.card_name
	# A SPECIAL becomes a god ability: default its buff to UNLOCK that god ability, so 'research the
	# special at the command center to gain it' works out of the box (the god abilities start locked).
	if card.card_class == Constants.CardClass.SPECIAL:
		_ensure_god_unlock_effect(item)
	_show_item_form(item)
	_refresh_list_label(item)
	_set_status("Populated from %s — Save to Core to persist." % card.card_name, true)


## Ensure a SPECIAL-sourced research item carries the UNLOCK_GOD_ABILITY buff (selected by default), so
## researching it reveals the god ability it was seeded from. Adds one only if the item has none yet.
func _ensure_god_unlock_effect(item: EIResearchItem) -> void:
	for e: EIResearchEffect in item.effects:
		if e != null and e.effect_type == EIResearchEffect.EffectType.UNLOCK_GOD_ABILITY:
			return
	var eff := EIResearchEffect.new()
	eff.effect_type = EIResearchEffect.EffectType.UNLOCK_GOD_ABILITY
	item.effects.append(eff)


# ---------------------------------------------------------------------------
# Effects editor
# ---------------------------------------------------------------------------

func _rebuild_effects(item: EIResearchItem) -> void:
	if _effects_box == null:
		return
	for c: Node in _effects_box.get_children():
		c.queue_free()
	if item.effects.is_empty():
		var empty := Label.new()
		empty.text = "No buffs yet — press “Add effect”."
		empty.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
		_effects_box.add_child(empty)
		return
	for i: int in item.effects.size():
		_effects_box.add_child(_effect_row(item, item.effects[i], i))


func _effect_row(item: EIResearchItem, effect: EIResearchEffect, idx: int) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.13, 0.17, 1.0)
	sb.border_color = Color(0.25, 0.28, 0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var head := HBoxContainer.new()
	var head_lbl := Label.new()
	head_lbl.text = "Effect %d — %s" % [idx + 1, effect.describe()]
	head_lbl.add_theme_color_override("font_color", Color("#9FD6FF"))
	head_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_lbl)
	var del := Button.new()
	del.text = "✕"
	del.pressed.connect(func() -> void:
		item.effects.remove_at(idx)
		_rebuild_effects(item)
		_refresh_list_label(item))
	head.add_child(del)
	box.add_child(head)

	# Effect type (rebuilds the row group, since conditional fields depend on it).
	var type_opt := ThemedDropdown.make(&"empire_menu")
	for t: int in EIResearchEffect.EffectType.values():
		var pos: int = type_opt.item_count
		type_opt.add_item(String(EIResearchEffect.TYPE_NAMES.get(t, "Effect")))
		type_opt.set_item_metadata(pos, t)
		if t == effect.effect_type:
			type_opt.selected = pos
	type_opt.item_selected.connect(func(i: int) -> void:
		effect.effect_type = int(type_opt.get_item_metadata(i))
		_rebuild_effects(item)
		_refresh_list_label(item))
	box.add_child(_labeled("Effect", type_opt))

	# Element parameter.
	if EIResearchEffect.type_needs_element(effect.effect_type):
		var el_opt := ThemedDropdown.make(&"empire_menu")
		var el_keys: Array = Constants.ElementType.keys()
		for e: int in el_keys.size():
			el_opt.add_item(String(el_keys[e]).capitalize())
			el_opt.set_item_metadata(e, e)
			if e == effect.element:
				el_opt.selected = e
		el_opt.item_selected.connect(func(i: int) -> void:
			effect.element = int(el_opt.get_item_metadata(i))
			_after_effect_change(item, idx))
		box.add_child(_labeled("Element", el_opt))

	# Keyword parameter.
	if EIResearchEffect.type_needs_keyword(effect.effect_type):
		var kw_opt := ThemedDropdown.make(&"empire_menu")
		kw_opt.add_item("(none)")
		kw_opt.set_item_metadata(0, &"")
		var kws: Array = Constants.KEYWORDS
		for k: int in kws.size():
			var pos: int = kw_opt.item_count
			kw_opt.add_item(String(kws[k]))
			kw_opt.set_item_metadata(pos, kws[k])
			if StringName(kws[k]) == effect.keyword:
				kw_opt.selected = pos
		kw_opt.item_selected.connect(func(i: int) -> void:
			effect.keyword = StringName(kw_opt.get_item_metadata(i))
			_after_effect_change(item, idx))
		box.add_child(_labeled("Keyword", kw_opt))

	# Operation + magnitude (skipped for presence-only effects: keyword grants and god-ability unlocks).
	if EIResearchEffect.type_has_magnitude(effect.effect_type):
		var op_opt := ThemedDropdown.make(&"empire_menu")
		for o: int in EIResearchEffect.Operation.values():
			var pos: int = op_opt.item_count
			op_opt.add_item(String(EIResearchEffect.OP_NAMES.get(o, "Op")))
			op_opt.set_item_metadata(pos, o)
			if o == effect.operation:
				op_opt.selected = pos
		op_opt.item_selected.connect(func(i: int) -> void:
			effect.operation = int(op_opt.get_item_metadata(i))
			_after_effect_change(item, idx))
		box.add_child(_labeled("Operation", op_opt))

		box.add_child(_labeled("Amount", _float_spin(effect.magnitude, -10000.0, 10000.0, 0.5,
			func(v: float) -> void:
				effect.magnitude = v
				_after_effect_change(item, idx))))

	# Target scope (faction-wide effects ignore it).
	if EIResearchEffect.type_is_faction_wide(effect.effect_type):
		var fw := Label.new()
		fw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if effect.effect_type == EIResearchEffect.EffectType.UNLOCK_GOD_ABILITY:
			var sp: String = item.display_name if item.source_card_id != &"" else "(seed this item from a Special card)"
			fw.text = "Unlocks the god ability from this item's Special card: %s. God abilities start LOCKED — research this at the Command Center to gain it." % sp
		else:
			fw.text = "Faction-wide effect (applies to the whole faction)."
		fw.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
		box.add_child(fw)
		return panel

	var scope_opt := ThemedDropdown.make(&"empire_menu")
	for s: int in EIResearchEffect.TargetScope.values():
		var pos: int = scope_opt.item_count
		scope_opt.add_item(String(EIResearchEffect.SCOPE_NAMES.get(s, "Scope")))
		scope_opt.set_item_metadata(pos, s)
		if s == effect.target_scope:
			scope_opt.selected = pos
	scope_opt.item_selected.connect(func(i: int) -> void:
		effect.target_scope = int(scope_opt.get_item_metadata(i))
		_rebuild_effects(item)
		_refresh_list_label(item))
	box.add_child(_labeled("Applies to", scope_opt))

	if effect.target_scope == EIResearchEffect.TargetScope.SPECIFIC_UNITS:
		box.add_child(_unit_picker(effect))
	elif effect.target_scope == EIResearchEffect.TargetScope.BY_RARITY:
		var rar_opt := ThemedDropdown.make(&"empire_menu")
		for r: int in _unit_rarities():
			var pos: int = rar_opt.item_count
			rar_opt.add_item(_rarity_label(r))
			rar_opt.set_item_metadata(pos, r)
			if r == effect.target_rarity:
				rar_opt.selected = pos
		rar_opt.item_selected.connect(func(i: int) -> void:
			effect.target_rarity = int(rar_opt.get_item_metadata(i))
			_after_effect_change(item, idx))
		box.add_child(_labeled("Unit tier", rar_opt))

	return panel


## A wrapping grid of CheckBoxes toggling membership in target_card_ids. Lists the faction's imported
## TCG unit cards AND the Empire-Icon-specific water units (the three dock ships) — the ships aren't
## cards, so this picker is the only place they can be buffed (e.g. "gather rate +N" on the fishing
## boat). EIUnit._research_effect_targets_me matches a ship by its ship def id.
func _unit_picker(effect: EIResearchEffect) -> Control:
	var box := VBoxContainer.new()
	box.add_child(_mini_label("Units that get this buff:"))
	var grid := FlowContainer.new()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	var units: Array = _faction_unit_cards()
	if units.is_empty():
		grid.add_child(_mini_label("(no unit cards for this faction)"))
	for c: CardDefinition in units:
		grid.add_child(_target_checkbox(effect, c.id, c.card_name if c.card_name != "" else String(c.id)))
	box.add_child(grid)

	# Empire-Icon-specific water units (the dock ships): light boat / transport / war ship. Same faction
	# across the board, so they're listed for every faction's research.
	var ships: Array[EIShipDef] = EILibrary.ship_defs()
	if not ships.is_empty():
		box.add_child(_mini_label("Ships (Empire Icon units):"))
		var ship_grid := FlowContainer.new()
		ship_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ship_grid.add_theme_constant_override("h_separation", 10)
		ship_grid.add_theme_constant_override("v_separation", 4)
		for s: EIShipDef in ships:
			ship_grid.add_child(_target_checkbox(effect, s.id, s.display_name if s.display_name != "" else String(s.id)))
		box.add_child(ship_grid)
	return box


## A wrapping list of checkboxes for the research items this one can depend on: same building, strictly
## lower level (so the tree only unlocks upward). Toggling updates item.prerequisites and redraws the
## canvas lines. Stays in sync with the canvas's Link mode (both edit the same array).
func _prerequisites_picker(item: EIResearchItem) -> Control:
	var box := VBoxContainer.new()
	var candidates: Array[EIResearchItem] = []
	for it: EIResearchItem in EILibrary.faction_research_items(_faction):
		if it != null and it != item and it.subject_kind == item.subject_kind \
				and it.building_id == item.building_id and it.building_level < item.building_level:
			candidates.append(it)
	if candidates.is_empty():
		box.add_child(_mini_label("No lower-level research on this building yet — add items on the rows above to depend on them."))
		return box
	box.add_child(_mini_label("Must research these first (same building, lower level):"))
	var grid := FlowContainer.new()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	for it: EIResearchItem in candidates:
		var label: String = it.display_name if it.display_name != "" else String(it.id)
		var cb := CheckBox.new()
		cb.text = "%s (L%d)" % [label, it.building_level]
		cb.button_pressed = it.id in item.prerequisites
		cb.toggled.connect(func(on: bool) -> void:
			if on:
				if it.id not in item.prerequisites:
					item.prerequisites.append(it.id)
			else:
				item.prerequisites.erase(it.id)
			if _canvas != null:
				_canvas.set_subject(_faction, _subject_kind, _building_id)
				_canvas.set_selected(item.id)
			_set_status("Dependency updated — Save to Core to persist.", true))
		grid.add_child(cb)
	box.add_child(grid)
	return box


## A small swatch legend mirroring the canvas rows (muted rarity colors, Common→Exotic = levels 1→4).
func _rarity_legend() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_section("Rows"))
	var tiers: Array = [
		[Constants.Rarity.COMMON, "Common · L1"],
		[Constants.Rarity.ODD, "Odd · L2"],
		[Constants.Rarity.RARE, "Rare · L3"],
		[Constants.Rarity.EXOTIC, "Exotic · L4"],
	]
	for t: Array in tiers:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var sw := ColorRect.new()
		sw.custom_minimum_size = Vector2(22, 16)
		var c: Color = Constants.RARITY_COLORS.get(int(t[0]), Color(0.3, 0.3, 0.3)).darkened(0.45)
		c.a = 0.85
		sw.color = c
		row.add_child(sw)
		row.add_child(_mini_label(String(t[1])))
		box.add_child(row)
	return box


## A checkbox toggling membership of `id` in the effect's target_card_ids (shared by unit cards + ships).
func _target_checkbox(effect: EIResearchEffect, id: StringName, label: String) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = label
	cb.button_pressed = id in effect.target_card_ids
	cb.toggled.connect(func(on: bool) -> void:
		if on:
			if id not in effect.target_card_ids:
				effect.target_card_ids.append(id)
		else:
			effect.target_card_ids.erase(id))
	return cb


## After a value-only edit (no structural change), just refresh the header line + the list caption.
func _after_effect_change(item: EIResearchItem, idx: int) -> void:
	_refresh_list_label(item)
	if _effects_box == null or idx < 0 or idx >= _effects_box.get_child_count():
		return
	var panel: Node = _effects_box.get_child(idx)
	# The header label is the first child of the panel's VBox's first HBox.
	var box: Node = panel.get_child(0) if panel.get_child_count() > 0 else null
	if box == null or box.get_child_count() == 0:
		return
	var head: Node = box.get_child(0)
	if head.get_child_count() > 0 and head.get_child(0) is Label:
		(head.get_child(0) as Label).text = "Effect %d — %s" % [idx + 1, item.effects[idx].describe()]


# ---------------------------------------------------------------------------
# Save to core
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	var fd: EIFactionDef = EILibrary.faction_def(_faction)
	var err: int = _save_resource(fd, EILibrary.faction_def_path(_faction))
	if err != OK:
		_set_status("Save failed (error %d). Project files may be read-only." % err, false)
		return
	# Remember the selection, reload so the on-disk overrides become the live defs, then rebind.
	var sel_id: StringName = _current_item.id if _current_item != null else &""
	EILibrary.reload()
	_current_item = _resolve_item(sel_id)
	_rebuild_canvas()
	_set_status("Saved to core ✓", true)


func _resolve_item(item_id: StringName) -> EIResearchItem:
	if item_id == &"":
		return null
	for it: EIResearchItem in EILibrary.faction_research_items(_faction):
		if it != null and it.id == item_id:
			return it
	return null


func _save_resource(res: Resource, path: String) -> int:
	if res == null:
		return ERR_INVALID_PARAMETER
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return ResourceSaver.save(res, path)


# ---------------------------------------------------------------------------
# Card / unit helpers
# ---------------------------------------------------------------------------

func _cards_of_class(card_class: int) -> Array:
	var out: Array = []
	for c: CardDefinition in CardDatabase.get_all_cards():
		if c.season == Constants.Season.S25 and c.faction == _faction and c.card_class == card_class:
			out.append(c)
	out.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool:
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		return a.card_name.naturalnocasecmp_to(b.card_name) < 0)
	return out


## The display name of a research item's subject — the unit card name for a UNIT subject, else the
## faction-resolved building name.
func _subject_display_name(item: EIResearchItem) -> String:
	if item.is_unit_subject():
		var c: CardDefinition = CardDatabase.get_card(item.building_id)
		return c.card_name if c != null and c.card_name != "" else String(item.building_id)
	var def: EIBuildingDef = EILibrary.building_def(item.building_id)
	return EILibrary.display_name_for(def, _faction) if def != null else String(item.building_id)


func _faction_unit_cards() -> Array:
	var out: Array = []
	for c: CardDefinition in CardDatabase.get_all_cards():
		if c.season == Constants.Season.S25 and c.faction == _faction \
				and (c.card_class == Constants.CardClass.MINION or c.card_class == Constants.CardClass.ICON):
			out.append(c)
	out.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool:
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		return a.card_name.naturalnocasecmp_to(b.card_name) < 0)
	return out


func _item_texture(item: EIResearchItem) -> Texture2D:
	# An explicit icon OVERRIDES the source card art (and is the only picture a CUSTOM item has).
	if item.icon_path != "":
		var t: Texture2D = EILibrary.load_image_texture(item.icon_path)
		if t != null:
			return t
	if item.source_card_id != &"":
		return CardDatabase.get_card_texture(item.source_card_id)
	return null


## The unit rarity tiers (villager / fighter / hero / hero) used by the BY_RARITY scope dropdown.
func _unit_rarities() -> Array:
	return [Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC]


func _rarity_label(rarity: int) -> String:
	match rarity:
		Constants.Rarity.COMMON: return "Villager (Common)"
		Constants.Rarity.ODD: return "Fighter (Odd)"
		Constants.Rarity.RARE: return "Hero (Rare)"
		Constants.Rarity.EXOTIC: return "Hero (Exotic)"
		_: return "Tier %d" % rarity


func _source_index(source: int) -> int:
	match source:
		EIResearchItem.Source.GEAR_CARD: return 1
		EIResearchItem.Source.SPECIAL_CARD: return 2
		_: return 0


func _kind_word(card_class: int) -> String:
	return "Gear" if card_class == Constants.CardClass.GEAR else "Special"


## After a value-only edit (name / icon / buff), refresh the item's square on the canvas in place.
func _refresh_list_label(item: EIResearchItem) -> void:
	if _canvas != null:
		_canvas.refresh_item(item)


# ---------------------------------------------------------------------------
# Small form helpers (mirror EIFactionEditor)
# ---------------------------------------------------------------------------

func _clear_form() -> void:
	_effects_box = null
	for c: Node in _form_box.get_children():
		c.queue_free()


func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color("#3FE0B0"))
	return l


## Red destructive styling for the "Remove Research Item" button.
func _style_remove_button(btn: Button) -> void:
	btn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.92))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	var bgs: Dictionary = {
		"normal": Color(0.52, 0.16, 0.16),
		"hover": Color(0.64, 0.22, 0.22),
		"pressed": Color(0.44, 0.12, 0.12),
	}
	for state: String in bgs.keys():
		var sb := StyleBoxFlat.new()
		sb.bg_color = bgs[state]
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(8)
		sb.border_color = Color(0.82, 0.36, 0.36)
		sb.set_border_width_all(1)
		btn.add_theme_stylebox_override(state, sb)


func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(170, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _read_row(label: String, value: String) -> HBoxContainer:
	var v := Label.new()
	v.text = value
	v.add_theme_color_override("font_color", Color(0.82, 0.85, 0.9))
	return _labeled(label, v)


func _float_spin(value: float, lo: float, hi: float, step: float, setter: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.value_changed.connect(func(v: float) -> void: setter.call(v))
	return s


## A cost row whose LABEL is tinted the resource's color (Food red / Wood green / Stone grey / Metal
## brown), so the four research-cost fields read at a glance — matching the HUD resource readout.
func _resource_cost_row(cost: Dictionary, kind: int) -> HBoxContainer:
	var row := _labeled(String(EILibrary.RESOURCE_NAMES[kind]), _cost_spin(cost, kind))
	var lbl := row.get_child(0) as Label
	if lbl != null:
		lbl.add_theme_color_override("font_color", EILibrary.RESOURCE_COLORS.get(kind, Color.WHITE))
	return row


## A SpinBox bound to one resource entry of a cost Dictionary (erases the key at 0 so blank = default).
func _cost_spin(cost: Dictionary, kind: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 0
	s.max_value = 100000
	s.step = 5
	s.value = int(cost.get(kind, 0))
	s.value_changed.connect(func(v: float) -> void:
		if int(v) <= 0:
			cost.erase(kind)
		else:
			cost[kind] = int(v))
	return s


func _mini_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	return l


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _set_status(text: String, ok: bool = true) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", Color(0.5, 0.8, 0.5) if ok else Color(0.9, 0.5, 0.5))


# ---------------------------------------------------------------------------
# Lifecycle (standalone only; embedded Esc is routed by the host menu)
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


func _on_close_pressed() -> void:
	closed.emit()
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
