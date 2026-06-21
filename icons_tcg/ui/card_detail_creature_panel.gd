## CardDetailCreaturePanel — creature-only detail view.
## Shows stats, art, name, ATK/DEF/CLASS ability cells, aura info, flavor text, and type/rarity.
##
## Use this component directly in contexts that only need creature info (e.g. the card editor).
## Use CardPreviewController for the full two-column layout (creature + gear side by side).
##
## Layout (60/40 vertical split):
##   TOP 60%  — base stats filling above, card art anchored to bottom
##   BOTTOM 40% — title (10%), ATK/DEF abilities (40%), class ability (40%),
##               footer (10%): guild (left) · card type (center) · subclass (right)
##
## All text auto-scales proportionally to card height via _scale_fonts().
##
## Public API:
##   update_card(card, is_hand_card, board_state, is_player) — populates all fields
##   apply_guild_style(guild) — applies guild-themed background/border to this panel
class_name CardDetailCreaturePanel
extends PanelContainer

## Emitted when a card region is clicked while interactive mode is on (off by default). The region
## name is one of: "art" (card image), "stats" (the top stats bar), "name" (the card-name line),
## "atk"/"def" (the ability cells), "class" (the class-ability cell). The card editor uses this to
## drive its context-sensitive edit panel from clicks on the live preview.
signal region_clicked(region: StringName)

## Emitted in EDITABLE mode (off by default) when an inline edit on the card face is committed. The
## card editor connects this and writes the value back into the live card definition. `path` names the
## field:
##   "card_name" · "hp" · "attack" · "defense" · "speed" · "flavor_text" · "subclass" (text/int)
##   "faction" · "card_class" · "season" · "living_type" (enum id)
##   "<slot>.name" · "<slot>.description" · "<slot>.attack_type" where <slot> is atk/def/class/gear/special
## `value` is a String for text, or an int for stats / enum ids / attack types.
signal edit_committed(path: StringName, value: Variant)

# ---------------------------------------------------------------------------
# UI references
# ---------------------------------------------------------------------------

var _hp_stat: Label = null
var _dmg_stat: Label = null
var _shd_stat: Label = null
var _spd_stat: Label = null
var _hp_sub: Label = null
var _dmg_sub: Label = null
var _shd_sub: Label = null
var _spd_sub: Label = null
var _card_name_label: Label = null
var _living_type_icon: TextureRect = null
var _living_type_icon_bg: PanelContainer = null
var _living_type_spacer: Control = null
var _season_badge_bg: PanelContainer = null
var _season_label: Label = null
var _season_spacer: Control = null
var _art_rect: TextureRect = null
var _art_fallback: ColorRect = null
var _atk_ability_cell: PanelContainer = null
var _atk_ability_text: RichTextLabel = null
var _atk_attack_icon: TextureRect = null
var _def_ability_cell: PanelContainer = null
var _def_ability_text: RichTextLabel = null
var _def_attack_icon: TextureRect = null
var _class_ability_cell: PanelContainer = null
var _class_ability_text: RichTextLabel = null
var _flavor_text_label: Label = null
var _type_label: Label = null
var _guild_label: Label = null
var _subclass_label: Label = null
var _rarity_label: Label = null
var _name_panel: PanelContainer = null
var _aura_section: VBoxContainer = null
var _aura_text: Label = null
var _last_scaled_height: float = -1.0
var _art_container_style: StyleBoxFlat = null
var _current_guild_accent: Color = Color.GRAY
var _rarity_panel_style: StyleBoxFlat = null
## The two top-half regions kept as members so interactive mode can make them clickable (the rest of
## the clickable regions — name panel, ability cells — are already members above).
var _stats_area: VBoxContainer = null
var _art_container: PanelContainer = null
## Interactive (editor) mode: when on, the card regions emit region_clicked on a left click.
var _interactive_regions: bool = false
var _interactive_wired: bool = false

## EDITABLE (card-editor) mode — strictly gated; OFF for every read-only consumer (shop / hover /
## detail views), so their rendering is byte-for-byte unchanged. When ON, the text/stat/footer/badge
## elements catch left-clicks and open an inline editor (golden border) right on the card; the ability
## cells wrap their name/description in clickable BBCode meta so those edit in place too.
var _editable: bool = false
var _editable_wired: bool = false
## The card currently shown — inline editors read the BASE field values from its definition (the visible
## stat text is effective cur/max, so we can't parse the edit target out of the label).
var _current_card: TCGCardInstance = null
## The active transient inline editor overlay (a LineEdit / TextEdit / ThemedDropdown), or null.
var _inline_editor: Control = null
## Which UIThemeMgr context the inline enum/badge ThemedDropdowns follow (the card editor lives under
## the Icons TCG menu chrome). Settable so this panel can be reused in editable mode elsewhere.
var inline_dropdown_context: StringName = &"tcg_menu"

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_default_style()
	add_child(_build_detail_vbox())
	resized.connect(_scale_fonts)
	call_deferred("_scale_fonts")
	# ESC-to-cancel for the inline editor is only needed in editable mode; set_editable() turns it on.
	set_process_unhandled_key_input(false)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Populate all creature detail fields from a TCGCardInstance.
## Pass board_state and is_player to show active aura descriptions (board context).
func update_card(card: TCGCardInstance, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true) -> void:
	_populate_card_detail(card, is_hand_card)
	_populate_aura_info(card, board_state, is_player)

## Apply guild-themed background and border to this panel.
## Call after update_card() when the card's faction changes.
func apply_guild_style(guild: Constants.GuildFaction) -> void:
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_fill)
	_current_guild_accent = guild_accent
	var bg_color: Color = guild_fill.lerp(Color.BLACK, 0.5)
	bg_color.a = 0.85
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = guild_accent
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	add_theme_stylebox_override("panel", style)
	if _art_container_style != null:
		_art_container_style.border_color = guild_accent
		_art_container_style.set_border_width_all(2)
	if _rarity_panel_style != null:
		_rarity_panel_style.border_color = guild_accent
		var rarity_bg: Color = guild_fill
		rarity_bg.a = 0.05
		_rarity_panel_style.bg_color = rarity_bg
	if _name_panel != null:
		var name_style: StyleBoxFlat = StyleBoxFlat.new()
		name_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		name_style.border_color = guild_accent
		name_style.set_border_width_all(1)
		name_style.set_corner_radius_all(3)
		name_style.content_margin_top = 2
		name_style.content_margin_bottom = 2
		name_style.content_margin_left = 4
		name_style.content_margin_right = 4
		_name_panel.add_theme_stylebox_override("panel", name_style)

# ---------------------------------------------------------------------------
# Interactive regions (editor only)
# ---------------------------------------------------------------------------

## Enable (or disable) click routing on the card regions. Off by default, so every other use of this
## panel — the floating hover preview, the deck-builder shop preview — stays fully mouse-transparent.
## With it on, the art image, stats bar, name line, ATK/DEF cells, and class cell catch left-clicks and
## emit region_clicked(<region>); the card editor maps those to its context-sensitive edit panel.
func set_interactive(on: bool) -> void:
	_interactive_regions = on
	var regions: Dictionary = _interactive_region_map()
	for region: StringName in regions:
		var ctrl: Control = regions[region]
		if ctrl == null:
			continue
		ctrl.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		if on:
			ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Wire the gui_input handlers once (the bound Callable can't be cheaply checked with is_connected).
	if on and not _interactive_wired:
		_interactive_wired = true
		for region: StringName in regions:
			var ctrl: Control = regions[region]
			if ctrl != null:
				ctrl.gui_input.connect(_on_region_gui_input.bind(region))

## The clickable regions keyed by the region name emitted to region_clicked.
func _interactive_region_map() -> Dictionary:
	return {
		&"art": _art_container,
		&"stats": _stats_area,
		&"name": _name_panel,
		&"atk": _atk_ability_cell,
		&"def": _def_ability_cell,
		&"class": _class_ability_cell,
	}

func _on_region_gui_input(event: InputEvent, region: StringName) -> void:
	if not _interactive_regions:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		region_clicked.emit(region)
		accept_event()

# ---------------------------------------------------------------------------
# Inline editing on the card face (editor only)
# ---------------------------------------------------------------------------

## Turn the card face into a live-edit surface (off by default — read-only consumers never call this).
## Clicking a text / stat / footer element or a badge opens an inline editor with a golden border right
## on the card; the ability cells' name/description edit via clickable BBCode meta. Each committed edit
## is reported through edit_committed(path, value) for the card editor to apply to the live definition.
func set_editable(on: bool) -> void:
	_editable = on
	# ESC cancels an open inline editor — only listen while editable so read-only consumers stay inert.
	set_process_unhandled_key_input(on)
	# Wire the stable editable elements once (the ability cells re-wire their own meta each populate).
	if on and not _editable_wired:
		_editable_wired = true
		for path: StringName in _editable_targets():
			var c: Control = _editable_targets()[path]
			if c != null:
				c.gui_input.connect(_on_editable_gui_input.bind(path))
		if _atk_attack_icon != null and _atk_attack_icon.get_parent() != null:
			_atk_attack_icon.get_parent().gui_input.connect(_on_attack_badge_gui_input.bind("atk"))
		if _def_attack_icon != null and _def_attack_icon.get_parent() != null:
			_def_attack_icon.get_parent().gui_input.connect(_on_attack_badge_gui_input.bind("def"))
	# Toggle hit-testing + cursor on every editable element (and the ability RTLs, for meta clicks).
	var filter: int = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	for path: StringName in _editable_targets():
		var c: Control = _editable_targets()[path]
		if c != null:
			c.mouse_filter = filter
			if on:
				c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for rtl: RichTextLabel in [_atk_ability_text, _def_ability_text, _class_ability_text]:
		if rtl != null:
			rtl.mouse_filter = filter
	for icon: TextureRect in [_atk_attack_icon, _def_attack_icon]:
		if icon != null:
			var bg: Control = icon.get_parent() as Control
			if bg != null:
				bg.mouse_filter = filter
				if on:
					bg.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

## The stable click-to-edit elements keyed by the edit path. (Ability name/description/attack-type are
## handled separately — they re-render every populate, so they wire their own meta / badge clicks.)
func _editable_targets() -> Dictionary:
	return {
		&"card_name": _card_name_label,
		&"hp": _hp_stat,
		&"attack": _dmg_stat,
		&"defense": _shd_stat,
		&"speed": _spd_stat,
		&"flavor_text": _flavor_text_label,
		&"subclass": _subclass_label,
		&"faction": _guild_label,
		&"card_class": _type_label,
		&"season": _season_badge_bg,
		&"living_type": _living_type_icon_bg,
	}

func _on_editable_gui_input(event: InputEvent, path: StringName) -> void:
	if not _editable:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_open_edit_for_path(path)
		accept_event()

## Opens the right inline editor for a stable field, seeded from the live definition (so a stat reads its
## BASE value, not the effective cur/max shown on the card).
func _open_edit_for_path(path: StringName) -> void:
	if _current_card == null:
		return
	var d: CardDefinition = _current_card.definition
	match path:
		&"card_name":
			_begin_inline_edit(path, "text", _card_name_label, d.card_name, [])
		&"hp":
			_begin_inline_edit(path, "int", _hp_stat, d.hp, [])
		&"attack":
			_begin_inline_edit(path, "int", _dmg_stat, d.attack, [])
		&"defense":
			_begin_inline_edit(path, "int", _shd_stat, d.defense, [])
		&"speed":
			_begin_inline_edit(path, "int", _spd_stat, d.speed, [])
		&"flavor_text":
			_begin_inline_edit(path, "multiline", _flavor_text_label, d.flavor_text, [])
		&"subclass":
			_begin_inline_edit(path, "text", _subclass_label, d.subclass, [])
		&"faction":
			_begin_inline_edit(path, "enum", _guild_label, d.faction, _guild_options())
		&"card_class":
			_begin_inline_edit(path, "enum", _type_label, d.card_class, _class_options())
		&"season":
			_begin_inline_edit(path, "enum", _season_badge_bg, d.season, _season_options())
		&"living_type":
			_begin_inline_edit(path, "badge", _living_type_icon_bg, d.living_type, _living_options())

## A clickable ability name / description (BBCode meta) was clicked → edit it in place over the cell.
func _on_ability_meta_clicked(meta: Variant) -> void:
	if not _editable or _current_card == null:
		return
	var parts: PackedStringArray = str(meta).split(".")
	if parts.size() < 2:
		return
	var slot: String = parts[0]
	var field: String = parts[1]
	var ability: CardAbility = _ability_for_slot(slot)
	var anchor: Control = _cell_for_slot(slot)
	if anchor == null:
		return
	var current: String = ""
	if ability != null:
		current = ability.ability_name if field == "name" else ability.description
	var kind: String = "text" if field == "name" else "multiline"
	# Size the editor to the clicked text line (not the whole cell) so it no longer covers the other
	# line or the corner attack-type badge.
	_begin_inline_edit(StringName("%s.%s" % [slot, field]), kind, anchor, current, [], _ability_edit_rect(slot, field, anchor))

## The attack-type corner badge was clicked → open the melee/ranged/spell badge dropdown for that cell's
## active ability (gear/special reuse the ATK cell, so resolve the slot from the card class at click time).
func _on_attack_badge_gui_input(event: InputEvent, which: String) -> void:
	if not _editable or _current_card == null:
		return
	if not (event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
		return
	accept_event()
	var slot: String = which
	if which == "atk":
		match _current_card.definition.card_class:
			Constants.CardClass.GEAR:
				slot = "gear"
			Constants.CardClass.SPECIAL:
				slot = "special"
	var ability: CardAbility = _ability_for_slot(slot)
	var current: int = ability.attack_type if ability != null else Constants.AttackType.MELEE
	var anchor: Control = null
	if which == "atk" and _atk_attack_icon != null:
		anchor = _atk_attack_icon.get_parent() as Control
	elif _def_attack_icon != null:
		anchor = _def_attack_icon.get_parent() as Control
	if anchor == null:
		return
	_begin_inline_edit(StringName("%s.attack_type" % slot), "badge", anchor, current, _attack_type_options())

func _ability_for_slot(slot: String) -> CardAbility:
	if _current_card == null:
		return null
	var d: CardDefinition = _current_card.definition
	match slot:
		"atk":
			return d.attack_ability
		"def":
			return d.defense_ability
		"class":
			return d.class_ability
		"gear":
			return d.get_gear_ability()
		"special":
			return d.get_special_ability()
	return null

func _cell_for_slot(slot: String) -> Control:
	match slot:
		"atk", "gear", "special":
			return _atk_ability_cell
		"def":
			return _def_ability_cell
		"class":
			return _class_ability_cell
	return null

# ── Option builders (id + text, plus an icon for badge dropdowns) ──────────────────────────────────

func _guild_options() -> Array:
	var out: Array = []
	for g: int in Constants.GuildFaction.values():
		out.append({"id": g, "text": Constants.GUILD_DISPLAY_NAMES.get(g, "Unknown")})
	return out

func _class_options() -> Array:
	return [
		{"id": Constants.CardClass.MINION, "text": "Minion"},
		{"id": Constants.CardClass.ICON, "text": "Icon"},
		{"id": Constants.CardClass.GEAR, "text": "Gear"},
		{"id": Constants.CardClass.SPECIAL, "text": "Special"},
	]

func _season_options() -> Array:
	var out: Array = []
	for s: int in Constants.Season.values():
		out.append({"id": s, "text": Constants.Season.keys()[s]})
	return out

func _living_options() -> Array:
	return [
		{"id": Constants.LivingType.LIVING, "text": "Living", "icon": Constants.get_living_type_icon(Constants.LivingType.LIVING)},
		{"id": Constants.LivingType.UNDEAD, "text": "Undead", "icon": Constants.get_living_type_icon(Constants.LivingType.UNDEAD)},
		{"id": Constants.LivingType.MECH, "text": "Mech", "icon": Constants.get_living_type_icon(Constants.LivingType.MECH)},
	]

func _attack_type_options() -> Array:
	return [
		{"id": Constants.AttackType.MELEE, "text": "Melee", "icon": Constants.get_attack_type_icon(Constants.AttackType.MELEE)},
		{"id": Constants.AttackType.RANGED, "text": "Ranged", "icon": Constants.get_attack_type_icon(Constants.AttackType.RANGED)},
		{"id": Constants.AttackType.SPELL, "text": "Spell", "icon": Constants.get_attack_type_icon(Constants.AttackType.SPELL)},
	]

# ── The transient inline editor overlay ───────────────────────────────────────────────────────────

## Spawns an inline editor (LineEdit / TextEdit / ThemedDropdown) sized to the on-card text it replaces
## and given a golden edit border. `target_rect` (global) overrides the anchor's rect — used so an
## ability name/description edits over just its text line, not the whole cell. Any open editor commits
## first. Commit reports edit_committed(path, value); the editor is a top_level child floating over the card.
func _begin_inline_edit(path: StringName, kind: String, anchor: Control, current: Variant, options: Array, target_rect: Rect2 = Rect2()) -> void:
	_close_inline_editor(true)
	if anchor == null:
		return
	var ed: Control = _make_inline_editor(kind, current, options)
	ed.set_meta("edit_path", path)
	ed.set_meta("edit_kind", kind)
	ed.top_level = true
	add_child(ed)
	# A ThemedDropdown themes its face + popup on _ready (the add_child above); stamp the golden edit
	# border on top so it still reads as "being edited". Text editors are styled here for the first time.
	_style_inline_editor(ed)
	# Match the footprint of the text being edited: an explicit target_rect (an ability line) wins; else
	# the clicked element's own rect. Floors are small + font-relative so a small target (a stat number)
	# doesn't balloon over its neighbours the way the old fixed 90×24 minimum did.
	var r: Rect2 = target_rect if target_rect.size.x > 0.0 else anchor.get_global_rect()
	var min_h: float = float(_inline_font_size()) + 10.0
	ed.global_position = r.position
	ed.size = Vector2(maxf(r.size.x, 44.0), maxf(r.size.y, min_h))
	_inline_editor = ed
	ed.grab_focus()
	if ed is OptionButton:
		(ed as OptionButton).show_popup()
	elif ed is LineEdit:
		(ed as LineEdit).select_all()

func _make_inline_editor(kind: String, current: Variant, options: Array) -> Control:
	match kind:
		"multiline":
			var te: TextEdit = TextEdit.new()
			te.text = str(current)
			te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			te.focus_exited.connect(func() -> void: _commit_editor_if_current(te))
			return te
		"enum", "badge":
			# The shared themed dropdown: unified popup styling + enforced icon thumbnails (so the
			# living-type / attack-type glyphs no longer render at full resolution in the list).
			var ob: ThemedDropdown = ThemedDropdown.new()
			ob.theme_context = inline_dropdown_context
			ob.fit_to_longest_item = false
			ob.clip_text = true
			for opt: Dictionary in options:
				var icon: Texture2D = opt.get("icon", null)
				if kind == "badge" and icon != null:
					ob.add_icon_item(icon, str(opt["text"]), int(opt["id"]))
				else:
					ob.add_item(str(opt["text"]), int(opt["id"]))
			for i: int in ob.item_count:
				if ob.get_item_id(i) == int(current):
					ob.selected = i
					break
			# Commit the EXPLICIT id handed to item_selected (rather than re-reading `selected` on a
			# later popup_hide). Re-reading raced the popup-hide vs selection-update order, so a pick
			# could commit the OLD value — the "faction dropdown doesn't update on selection" bug.
			ob.item_selected.connect(func(idx: int) -> void:
				if idx >= 0:
					ob.set_meta("picked_id", ob.get_item_id(idx))
				_commit_editor_if_current(ob))
			# Dismissing the list with no pick (click-away / ESC) cancels — deferred so a same-frame
			# pick runs first (and sets picked_id), making this robust to the signal order.
			ob.get_popup().popup_hide.connect(func() -> void: _on_inline_popup_hide.call_deferred(ob))
			return ob
		_:
			var le: LineEdit = LineEdit.new()
			le.text = str(current)
			le.text_submitted.connect(func(_t: String) -> void: _commit_editor_if_current(le))
			le.focus_exited.connect(func() -> void: _commit_editor_if_current(le))
			return le

## The inline editor font size, proportional to card height (shared by the styling + the size floor).
func _inline_font_size() -> int:
	return maxi(11, int(size.y * 0.03))

## Golden-bordered, dark, readable styling for the inline editor (applied to every relevant theme slot;
## extra slots a given control doesn't use are simply ignored). For a ThemedDropdown this overrides the
## component's themed face with the golden edit border while leaving its themed popup + icon cap intact.
func _style_inline_editor(ctrl: Control) -> void:
	ctrl.add_theme_font_size_override("font_size", _inline_font_size())
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.06, 0.09, 0.98)
	box.border_color = Color("#FFC23B")  # golden highlight border around the element being edited
	box.set_border_width_all(2)
	box.set_corner_radius_all(3)
	box.set_content_margin_all(3)
	for slot_name: String in ["normal", "focus", "hover", "pressed", "read_only"]:
		ctrl.add_theme_stylebox_override(slot_name, box)
	ctrl.add_theme_color_override("font_color", Color.WHITE)

## Commit + tear down the open editor, but only if `ed` is still the active one (a stale editor losing
## focus during teardown is ignored, so it can't clobber a newly opened editor).
func _commit_editor_if_current(ed: Control) -> void:
	if ed != _inline_editor:
		return
	_close_inline_editor(true)

## Cancels (commit=false) when a dropdown popup closes WITHOUT a pick — i.e. the user dismissed the list
## (clicked away or pressed ESC). Deferred so a same-frame item_selected (a real pick) has already set
## picked_id; if it did, this is a no-op. Robust regardless of the popup_hide / item_selected order.
func _on_inline_popup_hide(ed: Control) -> void:
	if ed == _inline_editor and is_instance_valid(ed) and not ed.has_meta("picked_id"):
		_close_inline_editor(false)

## ESC discards the open inline edit. Only processed in editable mode while an editor is open
## (set_editable toggles the listener). The dropdown popup consumes ESC itself (→ popup_hide → cancel),
## so this primarily covers the LineEdit / TextEdit editors.
func _unhandled_key_input(event: InputEvent) -> void:
	if _inline_editor == null:
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		_close_inline_editor(false)
		get_viewport().set_input_as_handled()

func _close_inline_editor(commit: bool) -> void:
	if _inline_editor == null or not is_instance_valid(_inline_editor):
		_inline_editor = null
		return
	var ed: Control = _inline_editor
	_inline_editor = null  # clear first so a focus_exited re-entry no-ops
	if commit:
		_emit_editor_value(ed)
	ed.queue_free()

func _emit_editor_value(ed: Control) -> void:
	var path: StringName = ed.get_meta("edit_path", &"")
	var kind: String = str(ed.get_meta("edit_kind", "text"))
	if path == &"":
		return
	var value: Variant = null
	match kind:
		"multiline":
			value = (ed as TextEdit).text
		"enum", "badge":
			# Prefer the explicit id captured on selection; fall back to the live selection otherwise.
			if ed.has_meta("picked_id"):
				value = int(ed.get_meta("picked_id"))
			else:
				value = (ed as OptionButton).get_selected_id()
		"int":
			var t: String = (ed as LineEdit).text.strip_edges()
			if t.is_valid_int():
				value = int(t)
		_:
			value = (ed as LineEdit).text
	if value != null:
		edit_committed.emit(path, value)

## The on-card footprint for an ability name/description inline edit: one text line at the clicked
## position for the NAME (kept clear of the corner attack-type badge), or from the clicked line down to
## the cell bottom for the multiline DESCRIPTION. Sized to the text rather than the whole cell.
func _ability_edit_rect(slot: String, field: String, cell: Control) -> Rect2:
	var cell_rect: Rect2 = cell.get_global_rect()
	var rtl: RichTextLabel = _cell_text_for_slot(slot)
	var line_h: float = 16.0
	if rtl != null:
		line_h = maxf(float(rtl.get_theme_font_size("normal_font_size")), 12.0)
	var pad: float = 2.0
	var click_y: float = get_global_mouse_position().y
	var width: float = cell_rect.size.x - pad * 2.0
	var top_lo: float = cell_rect.position.y
	var top_hi: float = cell_rect.position.y + cell_rect.size.y - line_h
	if field == "name":
		# Keep clear of the top-right attack-type badge when it is showing.
		var icon: TextureRect = _attack_icon_for_slot(slot)
		if icon != null:
			var bg: Control = icon.get_parent() as Control
			if bg != null and bg.visible:
				width -= bg.size.x + pad
		var n_top: float = clampf(click_y - line_h * 0.5 - pad, top_lo, maxf(top_hi, top_lo))
		return Rect2(cell_rect.position.x + pad, n_top, maxf(width, 40.0), line_h + pad * 2.0)
	# Description: from the clicked line down to the cell bottom so the multiline editor has room.
	var d_top: float = clampf(click_y - line_h * 0.5 - pad, top_lo, maxf(top_hi, top_lo))
	var d_bottom: float = cell_rect.position.y + cell_rect.size.y - pad
	return Rect2(cell_rect.position.x + pad, d_top, maxf(width, 40.0), maxf(d_bottom - d_top, line_h + pad * 2.0))

## The RichTextLabel rendering a slot's ability text (for measuring the clicked line height).
func _cell_text_for_slot(slot: String) -> RichTextLabel:
	match slot:
		"atk", "gear", "special":
			return _atk_ability_text
		"def":
			return _def_ability_text
		"class":
			return _class_ability_text
	return null

## The attack-type corner icon for a slot (so the name editor can avoid overlapping it). Null for class.
func _attack_icon_for_slot(slot: String) -> TextureRect:
	match slot:
		"atk", "gear", "special":
			return _atk_attack_icon
		"def":
			return _def_attack_icon
	return null

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _apply_default_style() -> void:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.08, 0.15, 0.85)
	style.border_color = Color(0.3, 0.3, 0.5, 0.8)
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	add_theme_stylebox_override("panel", style)

func _build_detail_vbox() -> VBoxContainer:
	var main_vbox: VBoxContainer = VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_theme_constant_override("separation", 0)
	main_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ---- TOP HALF (60%) — stats fill above, art anchored at bottom ----
	var top_half: VBoxContainer = VBoxContainer.new()
	top_half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_half.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_half.size_flags_stretch_ratio = 1.5
	top_half.add_theme_constant_override("separation", 4)
	top_half.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(top_half)

	# Stats area — shrinks to minimum height so art_container absorbs all remaining space.
	var stats_area: VBoxContainer = VBoxContainer.new()
	_stats_area = stats_area
	stats_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_area.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	stats_area.add_theme_constant_override("separation", 2)
	stats_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_half.add_child(stats_area)

	# Stats row: 4 bold color-coded numbers (HP/DMG/SHD/SPD)
	var stats_row: HBoxContainer = HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 8)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_area.add_child(stats_row)

	_hp_stat = _make_stat_label()
	_hp_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.hp)
	stats_row.add_child(_hp_stat)

	_dmg_stat = _make_stat_label()
	_dmg_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.dmg)
	stats_row.add_child(_dmg_stat)

	_shd_stat = _make_stat_label()
	_shd_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.shd)
	stats_row.add_child(_shd_stat)

	_spd_stat = _make_stat_label()
	_spd_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.spd)
	stats_row.add_child(_spd_stat)

	# Sub-labels row: dim gray labels (HP, DMG, SHD, SPD)
	var sub_row: HBoxContainer = HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 8)
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_area.add_child(sub_row)

	_hp_sub = _make_sub_label("HP")
	sub_row.add_child(_hp_sub)
	_dmg_sub = _make_sub_label("DMG")
	sub_row.add_child(_dmg_sub)
	_shd_sub = _make_sub_label("SHD")
	sub_row.add_child(_shd_sub)
	_spd_sub = _make_sub_label("SPD")
	sub_row.add_child(_spd_sub)

	# Card art — fills the remaining space in the top half.
	# SIZE_EXPAND_FILL with stretch_ratio 2.0 gives art ~2/3 of top half, stats ~1/3.
	# custom_minimum_size.y prevents collapse when no texture is assigned.
	var art_container: PanelContainer = PanelContainer.new()
	_art_container = art_container
	art_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_container.size_flags_stretch_ratio = 2.0
	art_container.custom_minimum_size = Vector2(0.0, 60.0)
	art_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_container_style = StyleBoxFlat.new()
	_art_container_style.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	_art_container_style.set_corner_radius_all(4)
	art_container.add_theme_stylebox_override("panel", _art_container_style)
	top_half.add_child(art_container)

	_art_fallback = ColorRect.new()
	_art_fallback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_fallback.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_fallback.color = Color(0.2, 0.2, 0.3, 0.5)
	_art_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_container.add_child(_art_fallback)

	_art_rect = TextureRect.new()
	_art_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	art_container.add_child(_art_rect)

	# ---- BOTTOM HALF (40%) — title 10%, atk/def 40%, class 40%, type/rarity 10% ----
	var bottom_half: VBoxContainer = VBoxContainer.new()
	bottom_half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_half.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_half.size_flags_stretch_ratio = 1.0
	bottom_half.add_theme_constant_override("separation", 2)
	bottom_half.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(bottom_half)

	# Title row — 10% of bottom half; guild-accented border applied in apply_guild_style().
	_name_panel = PanelContainer.new()
	_name_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_stretch_ratio = 0.1
	_name_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_default_style: StyleBoxFlat = StyleBoxFlat.new()
	name_default_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	name_default_style.border_color = Color(0.3, 0.3, 0.5, 0.8)
	name_default_style.set_border_width_all(1)
	name_default_style.set_corner_radius_all(3)
	name_default_style.content_margin_top = 2
	name_default_style.content_margin_bottom = 2
	name_default_style.content_margin_left = 4
	name_default_style.content_margin_right = 4
	_name_panel.add_theme_stylebox_override("panel", name_default_style)
	bottom_half.add_child(_name_panel)

	# Name row — card name fills, with the Living Type icon docked at the far right.
	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	name_row.add_theme_constant_override("separation", 4)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_panel.add_child(name_row)

	# Season badge: a grey chip docked at the far LEFT of the name line showing S25 / S26 / S27 in
	# black text (mirroring the Living badge on the right). Same light-grey background as the Living /
	# attack-type icons. Its width is set in _scale_fonts(). The name stays centered because the two
	# mirror spacers below balance both badges (left spacer ↔ living badge, right spacer ↔ season chip).
	_season_badge_bg = PanelContainer.new()
	_season_badge_bg.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_season_badge_bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_season_badge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var season_bg_style: StyleBoxFlat = StyleBoxFlat.new()
	season_bg_style.bg_color = Color(0.82, 0.82, 0.82, 0.9)
	season_bg_style.set_corner_radius_all(3)
	season_bg_style.set_content_margin_all(2)
	_season_badge_bg.add_theme_stylebox_override("panel", season_bg_style)
	_season_badge_bg.visible = false
	name_row.add_child(_season_badge_bg)

	_season_label = Label.new()
	_season_label.add_theme_color_override("font_color", Color.BLACK)
	_season_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_season_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_season_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_season_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# clip_text so the label never inflates the square badge past its set size if a token runs long.
	_season_label.clip_text = true
	_season_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_season_badge_bg.add_child(_season_label)

	# Left spacer mirrors the Living Type badge's width so the centered name stays
	# centered in the full line rather than in the leftover space beside the icon.
	# Width is matched to the badge in _scale_fonts(); visibility tracks the badge.
	_living_type_spacer = Control.new()
	_living_type_spacer.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_living_type_spacer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_living_type_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_living_type_spacer.visible = false
	name_row.add_child(_living_type_spacer)

	_card_name_label = Label.new()
	_card_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_name_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_name_label.add_theme_font_size_override("font_size", 14)
	_card_name_label.add_theme_constant_override("outline_size", 2)
	_card_name_label.add_theme_color_override("font_color", Color.WHITE)
	_card_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_card_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(_card_name_label)

	# Right spacer mirrors the season chip's width so the centered name stays centered across the full
	# line (the left spacer above mirrors the living badge). Width set in _scale_fonts(); visibility
	# tracks the season chip.
	_season_spacer = Control.new()
	_season_spacer.size_flags_horizontal = Control.SIZE_SHRINK_END
	_season_spacer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_season_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_season_spacer.visible = false
	name_row.add_child(_season_spacer)

	# Living Type badge: heart glyph for Living, skull glyph for Undead, cog for Mech. Light-grey
	# background panel (matching the ATK/DEF attack-type icons) for contrast. Hidden for non-creatures
	# with no subclass glyph. Square size set in _scale_fonts(). Sits flush against the right edge.
	_living_type_icon_bg = PanelContainer.new()
	_living_type_icon_bg.size_flags_horizontal = Control.SIZE_SHRINK_END
	_living_type_icon_bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_living_type_icon_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lt_bg_style: StyleBoxFlat = StyleBoxFlat.new()
	lt_bg_style.bg_color = Color(0.82, 0.82, 0.82, 0.9)
	lt_bg_style.set_corner_radius_all(3)
	lt_bg_style.set_content_margin_all(2)
	_living_type_icon_bg.add_theme_stylebox_override("panel", lt_bg_style)
	_living_type_icon_bg.visible = false
	name_row.add_child(_living_type_icon_bg)

	_living_type_icon = TextureRect.new()
	_living_type_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_living_type_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_living_type_icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_living_type_icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_living_type_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_living_type_icon_bg.add_child(_living_type_icon)

	# ATK/DEF ability row — 40% of bottom half, split 50/50 horizontally
	var atk_def_row: HBoxContainer = HBoxContainer.new()
	atk_def_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atk_def_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	atk_def_row.size_flags_stretch_ratio = 0.4
	atk_def_row.add_theme_constant_override("separation", 3)
	atk_def_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_half.add_child(atk_def_row)

	_atk_ability_cell = PanelContainer.new()
	_atk_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atk_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_atk_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_def_row.add_child(_atk_ability_cell)

	_atk_ability_text = _make_ability_label()
	_atk_ability_cell.add_child(_atk_ability_text)
	_atk_attack_icon = _make_attack_icon_overlay(_atk_ability_cell)

	_def_ability_cell = PanelContainer.new()
	_def_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_def_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_def_row.add_child(_def_ability_cell)

	_def_ability_text = _make_ability_label()
	_def_ability_cell.add_child(_def_ability_text)
	_def_attack_icon = _make_attack_icon_overlay(_def_ability_cell)

	# Class ability section — 40% of bottom half, full width.
	# Also houses aura info and flavor text (contextual, hidden by default).
	_class_ability_cell = PanelContainer.new()
	_class_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_class_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_class_ability_cell.size_flags_stretch_ratio = 0.4
	_class_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_half.add_child(_class_ability_cell)

	var class_inner_vbox: VBoxContainer = VBoxContainer.new()
	class_inner_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	class_inner_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	class_inner_vbox.add_theme_constant_override("separation", 2)
	class_inner_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_class_ability_cell.add_child(class_inner_vbox)

	_class_ability_text = _make_ability_label()
	class_inner_vbox.add_child(_class_ability_text)

	# Aura section — hidden when no active auras; shown in light green
	_aura_section = VBoxContainer.new()
	_aura_section.add_theme_constant_override("separation", 1)
	_aura_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_section.visible = false
	class_inner_vbox.add_child(_aura_section)

	_aura_text = Label.new()
	_aura_text.add_theme_font_size_override("font_size", 10)
	_aura_text.add_theme_color_override("font_color", Color("#88CC88"))
	_aura_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_aura_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_aura_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_section.add_child(_aura_text)

	# Flavor text — italic dimmed gray, hidden when empty
	_flavor_text_label = Label.new()
	_flavor_text_label.add_theme_font_size_override("font_size", 9)
	_flavor_text_label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55, 0.9))
	_flavor_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flavor_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_flavor_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flavor_text_label.visible = false
	class_inner_vbox.add_child(_flavor_text_label)

	# Type/rarity footer — 10% of bottom half.
	# Guild dark bg. Three equal-width columns: guild name (left), card type centered
	# in rarity color (enlarged), and subclass (right). _rarity_label left null.
	var rarity_wrapper: PanelContainer = PanelContainer.new()
	rarity_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rarity_wrapper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rarity_wrapper.size_flags_stretch_ratio = 0.1
	rarity_wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rarity_panel_style = StyleBoxFlat.new()
	_rarity_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_rarity_panel_style.set_border_width_all(1)
	_rarity_panel_style.border_color = Color.GRAY
	_rarity_panel_style.corner_radius_bottom_left = 3
	_rarity_panel_style.corner_radius_bottom_right = 3
	_rarity_panel_style.content_margin_top = 2
	_rarity_panel_style.content_margin_bottom = 2
	_rarity_panel_style.content_margin_left = 4
	_rarity_panel_style.content_margin_right = 4
	rarity_wrapper.add_theme_stylebox_override("panel", _rarity_panel_style)
	bottom_half.add_child(rarity_wrapper)

	# Three equal-width columns keep the card type centered while flanking it with the
	# guild (left) and subclass (right). clip_text on each stops a long name from pushing
	# the centered type off-axis.
	var footer_row: HBoxContainer = HBoxContainer.new()
	footer_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	footer_row.add_theme_constant_override("separation", 4)
	footer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rarity_wrapper.add_child(footer_row)

	_guild_label = _make_footer_label(HORIZONTAL_ALIGNMENT_LEFT)
	footer_row.add_child(_guild_label)

	_type_label = _make_footer_label(HORIZONTAL_ALIGNMENT_CENTER)
	_type_label.add_theme_color_override("font_color", Color.WHITE)
	footer_row.add_child(_type_label)

	_subclass_label = _make_footer_label(HORIZONTAL_ALIGNMENT_RIGHT)
	footer_row.add_child(_subclass_label)
	# _rarity_label stays null — card type in rarity color replaces the separate rarity badge

	return main_vbox

# ---------------------------------------------------------------------------
# Font auto-scaling
# ---------------------------------------------------------------------------

## Recalculate all font sizes proportional to card height.
## Scale all fonts to a known target height *immediately*, bypassing the deferred resized path.
## CardPreviewController calls this with the final panel height before the panel is laid out, so
## the content's minimum size is already correct on the very first show. Without it, the first
## hover of a match can briefly scale fonts against a stale (zero/oversized) `size.y`, ballooning
## the panel's minimum size so the PanelContainer renders giant/stretched until a re-hover resets it.
func scale_to_height(card_height: float) -> void:
	_scale_fonts(card_height)

## Connected to the resized signal (which passes no argument, so explicit_height stays -1 and the
## live `size.y` is used). Only sets font_size overrides — never custom_minimum_size.
func _scale_fonts(explicit_height: float = -1.0) -> void:
	# Clamp to a sane maximum so proportional sizes never exceed Godot's
	# 4096-px glyph-bitmap limit (text_server_adv rasterize_bitmap).
	var card_height: float = minf(explicit_height if explicit_height > 0.0 else size.y, 2048.0)
	if card_height <= 0.0:
		return
	# Guard against layout feedback loops: resized → _scale_fonts → font change →
	# fit_content RTL minimum size change → parent relayout → resized → ...
	# Skip if the height hasn't meaningfully changed since last scaling.
	if absf(card_height - _last_scaled_height) < 1.0:
		return
	_last_scaled_height = card_height

	# Stat numbers (large colored values)
	var stat_size: int = int(card_height * 0.028)
	for lbl: Label in [_hp_stat, _dmg_stat, _shd_stat, _spd_stat]:
		if lbl:
			lbl.add_theme_font_size_override("font_size", stat_size)

	# Sub-labels (HP, DMG, SHD, SPD)
	var sub_size: int = int(card_height * 0.020)
	for lbl: Label in [_hp_sub, _dmg_sub, _shd_sub, _spd_sub]:
		if lbl:
			lbl.add_theme_font_size_override("font_size", sub_size)

	# Card name
	var name_size: int = int(card_height * 0.035)
	if _card_name_label:
		_card_name_label.add_theme_font_size_override("font_size", name_size)

	# Living Type badge — a square sized to the name line, docked at its far right.
	# The left spacer matches the badge width so the name stays centered in the full line.
	if _living_type_icon_bg:
		var lt_box: float = maxf(float(name_size) * 1.4, 16.0)
		_living_type_icon_bg.custom_minimum_size = Vector2(lt_box, lt_box)
		if _living_type_spacer:
			_living_type_spacer.custom_minimum_size = Vector2(lt_box, 0.0)
		# Season chip — a SQUARE grey badge (same box as the living badge) so the two read as a matched
		# pair. The season text (S25 / S26 / S27 / MOD) shrinks to fit the square ratio; its mirror
		# spacer matches the square width so the centered name reads centered across the whole line.
		var season_w: float = lt_box
		if _season_badge_bg:
			_season_badge_bg.custom_minimum_size = Vector2(season_w, lt_box)
		if _season_label:
			_season_label.add_theme_font_size_override("font_size", maxi(7, int(float(name_size) * 0.46)))
		if _season_spacer:
			_season_spacer.custom_minimum_size = Vector2(season_w, 0.0)

	# Ability text (RichTextLabel uses normal_font_size)
	var ability_size: int = int(card_height * 0.022)
	for rtl: RichTextLabel in [_atk_ability_text, _def_ability_text, _class_ability_text]:
		if rtl:
			rtl.add_theme_font_size_override("normal_font_size", ability_size)

	# Attack-type icon overlays — sized to span ~two lines of ability text,
	# anchored to the top-right corner of each ability cell.
	var icon_box: float = maxf(float(ability_size) * 2.4, 20.0)
	for icon: TextureRect in [_atk_attack_icon, _def_attack_icon]:
		if icon:
			var bg: Control = icon.get_parent() as Control
			if bg:
				bg.offset_top = 2.0
				bg.offset_right = -2.0
				bg.offset_left = -2.0 - icon_box
				bg.offset_bottom = 2.0 + icon_box

	# Aura and flavor (smaller contextual text)
	if _aura_text:
		_aura_text.add_theme_font_size_override("font_size", int(card_height * 0.018))
	if _flavor_text_label:
		_flavor_text_label.add_theme_font_size_override("font_size", int(card_height * 0.016))

	# Card type label fills the footer cell vertically (~double the old badge size)
	if _type_label:
		_type_label.add_theme_font_size_override("font_size", int(card_height * 0.040))
	# Guild / subclass flank the type at a smaller size so the centered type stays dominant.
	var footer_flank_size: int = int(card_height * 0.026)
	if _guild_label:
		_guild_label.add_theme_font_size_override("font_size", footer_flank_size)
	if _subclass_label:
		_subclass_label.add_theme_font_size_override("font_size", footer_flank_size)
	if _rarity_label:
		_rarity_label.add_theme_font_size_override("font_size", int(card_height * 0.020))

# ---------------------------------------------------------------------------
# Populate
# ---------------------------------------------------------------------------

func _populate_card_detail(card: TCGCardInstance, _is_hand_card: bool) -> void:
	_current_card = card
	# Ensure guild accent is set before styling ability cells (in case apply_guild_style wasn't called first)
	_current_guild_accent = Constants.GUILD_ALT_COLORS.get(card.definition.faction, _current_guild_accent)

	# Stats — live effective values (large colored numbers)
	_hp_stat.text = "%d / %d" % [card.current_hp, card.get_effective_max_hp()]
	_dmg_stat.text = str(card.get_effective_attack())
	_shd_stat.text = "%d / %d" % [card.current_shield, card.get_effective_shield()]
	_spd_stat.text = str(card.get_effective_speed())

	# Card name
	_card_name_label.text = card.definition.card_name
	_update_living_type_icon(card)
	_update_season_badge(card)

	# Art — resolve the player's active variant theme for this card (variants change art only, so the
	# DEFAULT theme returns the original base art unchanged).
	var texture: Texture2D = CardDatabase.get_active_card_texture(card.definition.id)
	if texture != null:
		_art_rect.texture = texture
		_art_rect.visible = true
		_art_fallback.visible = false
	else:
		_art_rect.visible = false
		var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
		_art_fallback.color = guild_fill * Color(1, 1, 1, 0.3)
		_art_fallback.visible = true

	# Abilities — layout depends on card class.
	#   GEAR / SPECIAL cards carry a single ability and render one full-width cell
	#   (labelled GEAR / SPECIAL) instead of the creature ATK/DEF/CLASS triplet.
	#   Creatures (ICON / MINION) show ATK/DEF side by side with CLASS full width below.
	match card.definition.card_class:
		Constants.CardClass.GEAR:
			_style_gear_cell(_atk_ability_cell, _atk_ability_text, _atk_attack_icon, card.definition, "gear")
			_hide_ability_cell(_def_ability_cell, _def_attack_icon)
			_class_ability_cell.visible = false
		Constants.CardClass.SPECIAL:
			_style_ability_cell(_atk_ability_cell, _atk_ability_text, _atk_attack_icon, card.definition.get_special_ability(), "SPECIAL", "special")
			_hide_ability_cell(_def_ability_cell, _def_attack_icon)
			_class_ability_cell.visible = false
		_:
			# ability_name must be non-empty to show the cell; null or empty name hides it gracefully.
			_style_ability_cell(_atk_ability_cell, _atk_ability_text, _atk_attack_icon, card.definition.attack_ability, "ATK", "atk")
			_style_ability_cell(_def_ability_cell, _def_ability_text, _def_attack_icon, card.definition.defense_ability, "DEF", "def")
			_style_class_ability_cell(_class_ability_cell, _class_ability_text, card.definition.class_ability, card.definition.faction, "class")

	_update_flavor_text(card)
	_update_type_rarity(card)

## Sets the name-line badge. Creatures (and non-scroll specials) show the heart glyph for Living
## and the skull glyph for Undead, using the instance's effective living type so runtime conversions
## (Necromancy / Grave Robbing) are reflected. GEAR shows a subclass glyph (weapon/amulet/shield/
## armor/potion) and SPECIAL cards with the "Scroll" subclass show a scroll glyph. Mech, and any
## unmapped subclass, resolve to null and leave the badge hidden.
func _update_living_type_icon(card: TCGCardInstance) -> void:
	if _living_type_icon == null or _living_type_icon_bg == null:
		return
	var tex: Texture2D = Constants.get_card_detail_badge_icon(
		card.definition.card_class, card.definition.subclass, card.get_effective_living_type())
	_living_type_icon.texture = tex
	_living_type_icon_bg.visible = tex != null
	if _living_type_spacer != null:
		_living_type_spacer.visible = tex != null

## Sets the season chip at the far left of the name line (S25 / S26 / S27 / MOD). Its mirror spacer's
## visibility tracks the chip so the centered card name stays centered across the whole line.
func _update_season_badge(card: TCGCardInstance) -> void:
	if _season_label == null or _season_badge_bg == null:
		return
	var season: int = card.definition.season
	var keys: Array = Constants.Season.keys()
	var label: String = str(keys[season]) if season >= 0 and season < keys.size() else ""
	_season_label.text = label
	_season_badge_bg.visible = label != ""
	if _season_spacer != null:
		_season_spacer.visible = label != ""

func _populate_aura_info(card: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> void:
	if board_state == null or _aura_section == null:
		if _aura_section != null:
			_aura_section.visible = false
		return
	var descriptions: Array[String] = AuraCalculator.get_aura_descriptions(card, board_state, is_player)
	if descriptions.is_empty():
		_aura_section.visible = false
	else:
		_aura_section.visible = true
		_aura_text.text = "\n".join(descriptions)

func _update_type_rarity(card: TCGCardInstance) -> void:
	var type_str: String = Constants.CardClass.keys()[card.definition.card_class]
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#835220"))
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(card.definition.faction, guild_fill)

	_type_label.text = type_str
	_type_label.add_theme_color_override("font_color", rarity_color)

	# Guild on the left in its bright accent; subclass on the right in a soft off-white.
	if _guild_label != null:
		_guild_label.text = Constants.GUILD_DISPLAY_NAMES.get(card.definition.faction, "")
		_guild_label.add_theme_color_override("font_color", guild_accent)
	if _subclass_label != null:
		_subclass_label.text = card.definition.subclass
		_subclass_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.88))

	if _rarity_panel_style != null:
		var rarity_bg: Color = guild_fill
		rarity_bg.a = 0.05
		_rarity_panel_style.bg_color = rarity_bg

func _update_flavor_text(card: TCGCardInstance) -> void:
	if card.definition.flavor_text != null and card.definition.flavor_text != "":
		_flavor_text_label.text = '"%s"' % card.definition.flavor_text
		_flavor_text_label.visible = true
	else:
		_flavor_text_label.visible = false

# ---------------------------------------------------------------------------
# Formatting helpers
# ---------------------------------------------------------------------------

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

func _make_sub_label(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color("#666666"))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

## Footer label (guild / type / subclass). Equal-width expanding columns with
## clip_text so the centered type stays put regardless of the flanking text length.
func _make_footer_label(alignment: int) -> Label:
	var lbl: Label = Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.size_flags_stretch_ratio = 1.0
	lbl.horizontal_alignment = alignment
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_constant_override("outline_size", 2)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

## Builds a floating attack-type icon overlay docked to the top-right corner of
## an ability cell. The overlay Control fills the PanelContainer (which forces
## children to fill) while the TextureRect inside it is anchored to the corner.
func _make_attack_icon_overlay(cell: PanelContainer) -> TextureRect:
	var overlay: Control = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(overlay)

	# Light grey background panel for contrast, docked to the top-right corner.
	# Its square size is set in _scale_fonts() to span ~two lines of ability text.
	var bg: PanelContainer = PanelContainer.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color(0.82, 0.82, 0.82, 0.9)
	bg_style.set_corner_radius_all(3)
	bg_style.set_content_margin_all(2)
	bg.add_theme_stylebox_override("panel", bg_style)
	bg.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	bg.offset_top = 2.0
	bg.offset_right = -2.0
	bg.offset_left = -34.0
	bg.offset_bottom = 34.0
	bg.visible = false
	overlay.add_child(bg)

	var icon: TextureRect = TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(icon)
	return icon

## Formats a stat modifier with an explicit sign so boosts read as "+N".
func _format_modifier(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)

func _make_ability_label() -> RichTextLabel:
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = false
	rtl.fit_content = false
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.add_theme_font_size_override("normal_font_size", 11)
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Editable mode wraps the ability name/description in [url=…] meta so they catch clicks; the meta
	# never renders underlined, and no urls are emitted in read-only mode (so the look is unchanged).
	rtl.meta_underlined = false
	rtl.meta_clicked.connect(_on_ability_meta_clicked)
	return rtl

## Show or hide the ATK/DEF ability cell.
## Hidden when ability is null or has neither a name nor a description.
## Special cards (ability_name == "") show their description directly under the label prefix.
func _style_ability_cell(cell: PanelContainer, text_label: RichTextLabel, attack_icon: TextureRect, ability: CardAbility, label_prefix: String, slot: String = "") -> void:
	# In editable mode a non-null but empty ability still shows (with click-to-edit placeholders) so it
	# can be filled in on the card; read-only mode keeps hiding the empty cell.
	var editable_slot: bool = _editable and slot != ""
	if ability == null or (not editable_slot and ability.ability_name == "" and ability.description == ""):
		cell.visible = false
		if attack_icon != null:
			var hidden_bg: Control = attack_icon.get_parent() as Control
			if hidden_bg != null:
				hidden_bg.visible = false
		return
	cell.visible = true

	var element_color: Color = Constants.ELEMENT_COLORS.get(ability.element, Color("#947A66"))
	var style := StyleBoxFlat.new()
	style.bg_color = element_color.lerp(Color.BLACK, 0.6)
	style.border_color = _current_guild_accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	var elem_name: String = Constants.ElementType.keys()[ability.element]
	if attack_icon != null:
		var tex: Texture2D = Constants.get_attack_type_icon(ability.attack_type)
		attack_icon.texture = tex
		var icon_bg: Control = attack_icon.get_parent() as Control
		if icon_bg != null:
			icon_bg.visible = tex != null
	var lines: String
	if editable_slot:
		var name_shown: String = ability.ability_name if ability.ability_name != "" else "(name)"
		lines = "[b]%s[/b]: [url=%s.name]%s[/url]\n" % [label_prefix, slot, name_shown]
	elif ability.ability_name != "":
		lines = "[b]%s[/b]: %s\n" % [label_prefix, ability.ability_name]
	else:
		lines = "[b]%s[/b]\n" % label_prefix
	if ability.damage_modifier != 0:
		lines += StatDisplay.bbcode("dmg", "%s DMG" % _format_modifier(ability.damage_modifier)) + " "
	if ability.shield_modifier != 0:
		lines += StatDisplay.bbcode("shd", "%s SHD" % _format_modifier(ability.shield_modifier)) + " "
	if ability.speed_modifier != 0:
		lines += StatDisplay.bbcode("spd", "%s SPD" % _format_modifier(ability.speed_modifier)) + " "
	lines += "%s" % elem_name
	if ability.elemental_chance > 0:
		lines += " [%d%%]" % ability.elemental_chance
	if editable_slot:
		var desc_shown: String = ability.description if ability.description != "" else "(add description…)"
		lines += "\n[url=%s.description]%s[/url]" % [slot, desc_shown]
	elif ability.description != "" and ability.description != ability.ability_name:
		lines += "\n%s" % ability.description
	text_label.bbcode_text = lines

## Hides an ability cell and its attack-type icon overlay.
func _hide_ability_cell(cell: PanelContainer, attack_icon: TextureRect) -> void:
	cell.visible = false
	if attack_icon != null:
		var bg: Control = attack_icon.get_parent() as Control
		if bg != null:
			bg.visible = false

## Render a GEAR card's cell. The stat boost comes from the card's Stats section
## (the source of truth); the gear ability only contributes element, keyword, and
## descriptive text.
func _style_gear_cell(cell: PanelContainer, text_label: RichTextLabel, attack_icon: TextureRect, card_def: CardDefinition, slot: String = "") -> void:
	cell.visible = true
	var editable_slot: bool = _editable and slot != ""
	var ability: CardAbility = card_def.get_gear_ability()
	var element: Constants.ElementType = ability.element if ability != null else Constants.ElementType.PHYSICAL

	var element_color: Color = Constants.ELEMENT_COLORS.get(element, Color("#947A66"))
	var style := StyleBoxFlat.new()
	style.bg_color = element_color.lerp(Color.BLACK, 0.6)
	style.border_color = _current_guild_accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	if attack_icon != null:
		var tex: Texture2D = Constants.get_attack_type_icon(ability.attack_type) if ability != null else null
		attack_icon.texture = tex
		var icon_bg: Control = attack_icon.get_parent() as Control
		if icon_bg != null:
			icon_bg.visible = tex != null

	var lines: String = "[b]GEAR[/b]\n"
	var stat_parts: Array[String] = []
	if card_def.attack != 0:
		stat_parts.append(StatDisplay.bbcode("dmg", "%s ATK" % _format_modifier(card_def.attack)))
	if card_def.defense != 0:
		stat_parts.append(StatDisplay.bbcode("shd", "%s DEF" % _format_modifier(card_def.defense)))
	if card_def.speed != 0:
		stat_parts.append(StatDisplay.bbcode("spd", "%s SPD" % _format_modifier(card_def.speed)))
	var hp_boost: int = card_def.hp + (ability.health_modifier if ability != null else 0)
	if hp_boost != 0:
		stat_parts.append(StatDisplay.bbcode("hp", "%s HP" % _format_modifier(hp_boost)))
	if not stat_parts.is_empty():
		lines += " ".join(stat_parts) + "\n"
	if element != Constants.ElementType.PHYSICAL:
		var elem_line: String = Constants.ElementType.keys()[element]
		if ability != null and ability.elemental_chance > 0:
			elem_line += " [%d%%]" % ability.elemental_chance
		lines += "%s\n" % elem_line
	if editable_slot:
		var gear_desc: String = ability.description if (ability != null and ability.description != "") else "(add description…)"
		lines += "[url=%s.description]%s[/url]" % [slot, gear_desc]
	elif ability != null and ability.description != "":
		lines += ability.description
	text_label.bbcode_text = lines.strip_edges()

## Show or hide the CLASS ability cell.
## Hidden when ability is null — class ability is optional per the card schema.
func _style_class_ability_cell(cell: PanelContainer, text_label: RichTextLabel, ability: CardAbility, guild: Constants.GuildFaction, slot: String = "") -> void:
	if ability == null:
		cell.visible = false
		return
	cell.visible = true
	var editable_slot: bool = _editable and slot != ""

	var muted_color: Color = Constants.GUILD_COLORS.get(guild, Color(0.08, 0.08, 0.12))
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_fill)

	var style := StyleBoxFlat.new()
	style.bg_color = muted_color
	style.border_color = guild_accent
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	var lines: String
	if editable_slot:
		var cname: String = ability.ability_name if ability.ability_name != "" else "(name)"
		lines = "[b]CLASS[/b]: [url=%s.name]%s[/url]" % [slot, cname]
		var cdesc: String = ability.description if ability.description != "" else "(add description…)"
		lines += "\n[url=%s.description]%s[/url]" % [slot, cdesc]
	else:
		lines = "[b]CLASS[/b]: %s" % ability.ability_name
		if ability.description != "":
			lines += "\n%s" % ability.description
	text_label.bbcode_text = lines
