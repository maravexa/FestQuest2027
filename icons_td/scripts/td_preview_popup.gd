## TDPreviewPopup — the floating info card for an IconsTD tower or creep.
##
## A small PanelContainer the TDField parks next to whatever the player hovers (transient) or
## clicks (pinned) on the play surface. It reads everything straight off the shared card model —
## a TDTower's CardDefinition / derived tower stats, or a TDEnemy's live TCGCardInstance — so the
## numbers match exactly what the engine simulates (range, damage, element, fire rate for towers;
## live HP and status stacks for creeps).
##
## Purely a display widget: it never captures input (mouse_filter IGNORE throughout) so clicks and
## hovers keep flowing to the TDField underneath. TDField owns positioning and visibility.
class_name TDPreviewPopup
extends PanelContainer

const TITLE_FONT_SIZE: int = 22
const SUB_FONT_SIZE: int = 14
const ROW_FONT_SIZE: int = 16

var _title: Label = null
var _subtitle: Label = null
var _rows: VBoxContainer = null

## The TDTower / TDEnemy currently displayed, so TDField can skip rebuilding the static rows when
## the same target stays shown (it only refreshes a creep's live HP / status each frame instead).
var shown_ref: Object = null

## Live-updating value labels for a shown creep (null while a tower is shown).
var _hp_value: Label = null
var _status_value: Label = null

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_popup_panel(self)
	custom_minimum_size = Vector2(232.0, 0.0)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 3)
	add_child(vb)

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	_title.add_theme_constant_override("outline_size", 4)
	_title.add_theme_color_override("font_outline_color", Color.BLACK)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_title)

	_subtitle = Label.new()
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.add_theme_font_size_override("font_size", SUB_FONT_SIZE)
	_subtitle.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	vb.add_child(_subtitle)

	var sep: HSeparator = HSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sep)

	_rows = VBoxContainer.new()
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_theme_constant_override("separation", 2)
	vb.add_child(_rows)

# ---------------------------------------------------------------------------
# Tower
# ---------------------------------------------------------------------------

func display_tower(t: TDTower) -> void:
	shown_ref = t
	_hp_value = null
	_status_value = null
	var def: CardDefinition = t.definition
	if def == null:
		return
	var element: Constants.ElementType = t.get_element()
	_set_header(def.card_name, def.rarity, def.living_type, "Tower")
	_clear_rows()
	_add_row("Damage", str(t.get_damage()), Constants.STAT_COLORS["dmg"])
	_add_row("Element", _element_name(element), _element_color(element))
	_add_row("Attack", _attack_type_name(t.get_attack_type()), Color.WHITE)
	_add_row("Range", "%.1f cells" % t.get_range_cells(), Color.WHITE)
	var cd: float = t.get_cooldown()
	if cd > 0.0:
		_add_row("Fire rate", "%.2f / s" % (1.0 / cd), Color.WHITE)
	if t.has_splash():
		_add_row("Splash", "%d cell radius" % t.get_splash_radius_cells(), Color.WHITE)
	var slow: float = t.get_slow_pct()
	if slow > 0.0:
		# The ward is repurposed as a slow bubble that is only live in DEFENSE stance.
		_add_row("Ward slow", "%d%% (DEFENSE)" % roundi(slow * 100.0), TDField.COLOR_DEFENSE)
	_add_row("Cost", "%d ⬡" % t.get_cost(), Color("#9CE0FF"))
	var attacking: bool = t.is_attacking()
	_add_row("Stance", "ATTACK" if attacking else "DEFENSE",
		Color.WHITE if attacking else TDField.COLOR_DEFENSE)
	if t.kills > 0:
		_add_row("Kills", str(t.kills), Color("#FFE08A"))
	_add_keywords(def.keywords)

# ---------------------------------------------------------------------------
# Creep
# ---------------------------------------------------------------------------

func display_creep(e: TDEnemy) -> void:
	shown_ref = e
	var inst: TCGCardInstance = e.inst
	if inst == null or inst.definition == null:
		return
	var def: CardDefinition = inst.definition
	var element: Constants.ElementType = def.get_attack_element()
	_set_header(def.card_name, def.rarity, inst.get_effective_living_type(), "Creep")
	_clear_rows()
	_hp_value = _add_row("HP", _hp_text(inst), Constants.STAT_COLORS["hp"])
	_add_row("Attack", str(def.attack), Constants.STAT_COLORS["dmg"])
	_add_row("Defense", str(def.defense), Constants.STAT_COLORS["shd"])
	_add_row("Speed", str(def.speed), Constants.STAT_COLORS["spd"])
	_add_row("Element", _element_name(element), _element_color(element))
	_add_row("Leak dmg", str(e.leak_damage), Color("#FF8080"))
	_status_value = _add_row("Status", _creep_status_text(e), Color("#FFE08A"))
	_add_keywords(def.keywords)

## Refreshes only the live fields of an already-shown creep (HP + status), so TDField can update a
## pinned/hovered creep every frame without rebuilding the whole panel.
func update_creep_dynamic(e: TDEnemy) -> void:
	if e == null or e.inst == null:
		return
	if _hp_value != null:
		_hp_value.text = _hp_text(e.inst)
		_hp_value.add_theme_color_override("font_color",
			Color(0.30, 0.85, 0.35).lerp(Color(0.90, 0.30, 0.30), 1.0 - e.hp_fraction()))
	if _status_value != null:
		_status_value.text = _creep_status_text(e)

# ---------------------------------------------------------------------------
# Building blocks
# ---------------------------------------------------------------------------

func _set_header(card_name: String, rarity: Constants.Rarity, living: Constants.LivingType, role: String) -> void:
	_title.text = card_name
	# Lift the rarity tint toward white so the darker rarities (common brown) stay legible on black.
	var rc: Color = Constants.RARITY_COLORS.get(rarity, Color.WHITE)
	_title.add_theme_color_override("font_color", rc.lerp(Color.WHITE, 0.4))
	_subtitle.text = "%s · %s · %s" % [_rarity_name(rarity), _living_name(living), role]

func _clear_rows() -> void:
	# Detach immediately (then free deferred) so a rebuild frame doesn't briefly stack the old rows
	# under the new ones and double the panel's size.
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()

## Adds a "Label  value" row and returns the value Label so callers can live-update it.
func _add_row(key: String, value: String, value_color: Color) -> Label:
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	_rows.add_child(row)

	var key_label: Label = Label.new()
	key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_label.text = key
	key_label.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
	key_label.add_theme_color_override("font_color", Color(0.70, 0.73, 0.80))
	key_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(key_label)

	var val_label: Label = Label.new()
	val_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	val_label.text = value
	val_label.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
	val_label.add_theme_color_override("font_color", value_color)
	val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val_label)
	return val_label

func _add_keywords(keywords: Array[StringName]) -> void:
	if keywords.is_empty():
		return
	var parts: PackedStringArray = []
	for kw: StringName in keywords:
		parts.append(String(kw).capitalize())
	var note: Label = Label.new()
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	note.text = ", ".join(parts)
	note.add_theme_font_size_override("font_size", SUB_FONT_SIZE)
	note.add_theme_color_override("font_color", Color(0.65, 0.80, 0.95))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(200.0, 0.0)
	_rows.add_child(note)

# ---------------------------------------------------------------------------
# Text / colour helpers
# ---------------------------------------------------------------------------

func _hp_text(inst: TCGCardInstance) -> String:
	return "%d / %d" % [maxi(inst.current_hp, 0), inst.max_hp]

## A short readout of a creep's active control / element status, or "—" if none.
func _creep_status_text(e: TDEnemy) -> String:
	var inst: TCGCardInstance = e.inst
	if inst == null:
		return "—"
	var parts: PackedStringArray = []
	if inst.is_frozen:
		parts.append("Frozen")
	if inst.is_stunned:
		parts.append("Shocked")
	for el: int in inst.element_stacks:
		var n: int = int(inst.element_stacks[el])
		if n > 0:
			parts.append("%s x%d" % [_element_name(el).capitalize(), n])
	if parts.is_empty():
		return "—"
	return ", ".join(parts)

func _element_color(element: Constants.ElementType) -> Color:
	return Constants.ELEMENT_COLORS.get(element, Color(0.7, 0.7, 0.8))

func _element_name(element: int) -> String:
	return String(Constants.ElementType.keys()[element]).capitalize()

func _rarity_name(rarity: Constants.Rarity) -> String:
	return String(Constants.Rarity.keys()[rarity]).capitalize()

func _living_name(living: Constants.LivingType) -> String:
	return String(Constants.LivingType.keys()[living]).capitalize()

func _attack_type_name(at: Constants.AttackType) -> String:
	return String(Constants.AttackType.keys()[at]).capitalize()
