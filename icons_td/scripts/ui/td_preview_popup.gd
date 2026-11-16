## TDPreviewPopup — the floating info card for an IconsTD tower or creep.
##
## A small PanelContainer the TDField parks next to whatever the player hovers (transient) or
## clicks (pinned) on the play surface. It reads everything straight off the shared card model —
## a TDTower's CardDefinition / derived tower stats, or a TDEnemy's live TCGCardInstance — so the
## numbers match exactly what the engine simulates.
##
## A TOWER is shown as a side-by-side stance comparison: a red-bordered ATTACK column on the left and
## a blue-bordered DEFENSE column on the right, each spelling out what the tower's damage / range /
## fire-rate and damage-triangle special (stun for melee, crit for ranged) would be in that stance.
## The active stance's column is highlighted (a ● and full-bright heading) and updates live as the
## player right-clicks to toggle. A CREEP is shown as a single column of live HP / stats / status.
##
## Hover is transparent. A pinned inspector accepts scrolling while retaining readable text.
## TDField owns target selection, positioning and visibility; inspection never mutates combat.
class_name TDPreviewPopup
extends PanelContainer

## Text roles (docs/systems/ui/text.md). This popup floats over the live play surface, so
## every string in it is outlined — the field behind it is bright, animated and arbitrary.
## TITLE keeps its authored 22 px (the 320 px popup is laid out around it) and gains the
## size-proportional outline; the rest take their role's base directly.
## Theme context for this popup's text roles (Unified Theme Editor → "Icons TD — In-Match").
const TEXT_CONTEXT: StringName = &"td_play"
const TITLE_BASE_PX: int = 22
const SUB_ROLE: UITextStandard.Role = UITextStandard.Role.BODY
const ROW_ROLE: UITextStandard.Role = UITextStandard.Role.HEADER
## Slightly smaller rows inside the narrow stance columns so the key/value pairs fit two-up.
const COL_ROW_ROLE: UITextStandard.Role = UITextStandard.Role.BODY

## Stance-column accents. The ATTACK column wears a red border, the DEFENSE column a blue one, so a
## glance tells the two profiles apart (matches the board's offensive-red / defensive-blue language).
const ATK_BORDER: Color = Color("#E74C3C")  # red — ATTACK stance column
const DEF_BORDER: Color = Color("#4488FF")  # blue — DEFENSE stance column
## Damage-triangle special tints (match the floating-combat-text callouts on the field).
const STUN_COLOR: Color = Color("#FFD54F")
const CRIT_COLOR: Color = Color("#FF7043")
const MUTED_COLOR: Color = UITextStandard.COLOR_MUTED

var _content_scroll: ScrollContainer
var _content_column: VBoxContainer
var _title: Label = null
var _subtitle: Label = null
var _rows: VBoxContainer = null

## The TDTower / TDEnemy currently displayed, so TDField can skip rebuilding the static rows when
## the same target stays shown (it only refreshes the live fields each frame instead).
var shown_ref: Object = null

## Live-updating value labels for a shown creep (null while a tower is shown).
var _hp_value: Label = null
var _shield_value: Label = null
var _status_value: Label = null

## Live-updating handles for a shown tower (null while a creep is shown): the two stance-column
## headings (for the active-stance highlight) and the kills value.
var _atk_heading: Label = null
var _def_heading: Label = null
var _kills_value: Label = null
var _lifetime_value: Label = null
var _shown_tower_stats: Array = []
## The shared rarity-coloured level + XP bar for a shown tower, and the level it was built at (a change
## triggers a full rebuild so the per-stance damage columns pick up the new level multiplier).
var _xp_widget: RarityXPBar = null
var _shown_level: int = 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_popup_panel(self)
	custom_minimum_size = Vector2(320.0, 0.0)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 3)
	_content_column = vb
	_content_scroll = ScrollContainer.new()
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_content_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_content_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content_scroll.follow_focus = true
	add_child(_content_scroll)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.add_child(vb)

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_role_text(_title, UITextStandard.Role.TITLE, {"context": TEXT_CONTEXT, "base_size": TITLE_BASE_PX, "keep_color": true})
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_title)

	_subtitle = Label.new()
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_role_text(_subtitle, SUB_ROLE, {"context": TEXT_CONTEXT, "color": Color(0.75, 0.78, 0.85), "outlined": true})
	vb.add_child(_subtitle)

	var sep: HSeparator = HSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sep)

	_rows = VBoxContainer.new()
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_theme_constant_override("separation", 3)
	vb.add_child(_rows)

# ---------------------------------------------------------------------------
# Tower — side-by-side ATTACK / DEFENSE stance comparison
# ---------------------------------------------------------------------------

func display_tower(t: TDTower) -> void:
	shown_ref = t
	_hp_value = null
	_shield_value = null
	_status_value = null
	_atk_heading = null
	_def_heading = null
	_kills_value = null
	_xp_widget = null
	_shown_level = t.level
	_shown_tower_stats = _tower_stats(t)
	var def: CardDefinition = t.definition
	if def == null:
		return
	_set_header(def.card_name, def.rarity, t.get_living_type(), "Support" if t.is_support else "Tower")
	_clear_rows()

	# Shared, stance-independent weapon facts (attack type · range · splash) above the columns. The
	# on-hit ELEMENT is shown per-stance INSIDE each column instead (a stance can fire a different
	# element — e.g. an elemental ward in DEFENSE), so range and element both live in the columns and
	# only the attack type + base reach + splash sit up here.
	var facts: PackedStringArray = [
		"%s · %.1f cells" % [TDFormat.attack_type_name(t.get_attack_type()), TDTower.range_cells_for(def)],
	]
	var facts_label: Label = Label.new()
	facts_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	facts_label.text = " · ".join(facts)
	_role_text(facts_label, SUB_ROLE, {"context": TEXT_CONTEXT, "color": Color(0.75, 0.78, 0.85), "outlined": true})
	facts_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	facts_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(facts_label)

	# The two stance columns: ATTACK (red, left) and DEFENSE (blue, right).
	var cols: HBoxContainer = HBoxContainer.new()
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cols.add_theme_constant_override("separation", 8)
	_rows.add_child(cols)
	_atk_heading = _build_stance_column(cols, t, Constants.Stance.ATTACK)
	_def_heading = _build_stance_column(cols, t, Constants.Stance.DEFENSE)

	# Footer: cost + kills (the active stance reads off the highlighted column heading).
	var foot_sep: HSeparator = HSeparator.new()
	foot_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(foot_sep)
	_add_row("Cost", "%d ⬡" % t.get_cost(), Color("#9CE0FF"))
	_kills_value = _add_row("Kills", str(t.kills), Color("#FFE08A"))
	if t.is_support:
		_lifetime_value = _add_row("Lifetime", "%.1f s" % t.remaining_lifetime, MUTED_COLOR)

	# Per-tower progression: the shared rarity-coloured level + XP bar (earned by dealing damage and
	# landing killing blows). Its level / XP captions live inside the component.
	var xp_sep: HSeparator = HSeparator.new()
	xp_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(xp_sep)
	_xp_widget = RarityXPBar.new()
	_rows.add_child(_xp_widget)
	_xp_widget.set_progress(t.level, t.xp, t.xp_to_next(), t.is_max_level())

	if t.element_for_stance(Constants.Stance.ATTACK) == Constants.ElementType.HEAL or t.element_for_stance(Constants.Stance.DEFENSE) == Constants.ElementType.HEAL:
		var healing_note := Label.new()
		healing_note.text = "Healing: injured base in range first, otherwise Undead."
		healing_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_role_text(healing_note, SUB_ROLE, {"context": TEXT_CONTEXT})
		_rows.add_child(healing_note)
	_update_tower_active(t)

## Refreshes only the live fields of an already-shown tower: the active-stance highlight (it moves
## when the player right-clicks to toggle) and the running kill count. The per-stance stat columns are
## rebuilt when effective stats change, including timed Special buffs and their expiry.
func update_tower_dynamic(t: TDTower) -> void:
	if t == null:
		return
	# Effective stats can change on level-up or when a timed Special buff starts/expires.
	if t.level != _shown_level or _tower_stats(t) != _shown_tower_stats:
		display_tower(t)
		return
	if _kills_value != null:
		_kills_value.text = str(t.kills)
	if is_instance_valid(_lifetime_value):
		_lifetime_value.text = "%.1f s" % maxf(0.0, t.remaining_lifetime)
	if _xp_widget != null and is_instance_valid(_xp_widget):
		_xp_widget.set_progress(t.level, t.xp, t.xp_to_next(), t.is_max_level())
	_update_tower_active(t)

func _tower_stats(t: TDTower) -> Array:
	var values: Array = []
	for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		values.append(t.profile_for_stance(stance))
	return values


## Builds one stance column (a bordered PanelContainer) for stance `s` and returns its heading Label
## so the caller can move the active-stance highlight without a full rebuild.
func _build_stance_column(parent: HBoxContainer, t: TDTower, s: Constants.Stance) -> Label:
	var is_atk: bool = s == Constants.Stance.ATTACK
	var border: Color = ATK_BORDER if is_atk else DEF_BORDER

	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _column_stylebox(border))
	parent.add_child(panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)

	# Heading ("ATTACK" / "DEFENSE"), coloured; _update_tower_active appends a ● and brightens the
	# live stance's heading.
	var heading: Label = Label.new()
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_role_text(heading, ROW_ROLE, {"context": TEXT_CONTEXT, "keep_color": true, "outlined": true})
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(heading)

	# The ability that drives this stance (attack ability on the left, defense/ward on the right).
	var ab_name: String = t.get_attack_name() if is_atk else t.get_defense_name()
	var name_label: Label = Label.new()
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.text = ab_name if ab_name != "" else "—"
	_role_text(name_label, SUB_ROLE, {
		"context": TEXT_CONTEXT, "outlined": true,
		"color": Color(0.84, 0.87, 0.93) if ab_name != "" else MUTED_COLOR})
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(name_label)

	var sep: HSeparator = HSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	# Per-stance stats: damage, the on-hit element, range, fire rate, and the
	# special (stun/crit). The element row is the element THIS stance fires with (ATTACK uses the weapon;
	# DEFENSE an elemental ward, else the weapon) — the per-stance elements the player asked to see.
	var profile := t.profile_for_stance(s)
	_add_row_to(col, "HEAL" if profile.healing else "DMG", str(profile.damage), Constants.STAT_COLORS["dmg"], COL_ROW_ROLE)
	var el: Constants.ElementType = t.element_for_stance(s)
	_add_row_to(col, "ELEM", TDFormat.element_name(el), TDFormat.element_color(el), COL_ROW_ROLE)
	_add_row_to(col, "RNG", "%.2f" % profile.range, Color("#9CE0FF"), COL_ROW_ROLE)
	if int(profile.proc) > 0:
		_add_row_to(col, "PROC", "%d%%" % profile.proc, TDFormat.element_color(el), COL_ROW_ROLE)
	_add_row_to(col, "AREA", "%d cells" % profile.splash if int(profile.splash) > 0 else "Single", MUTED_COLOR, COL_ROW_ROLE)
	if int(profile.lifesteal) > 0:
		_add_row_to(col, "Drain", "%d HP/hit" % profile.lifesteal, Color("#9CE0FF"), COL_ROW_ROLE)
	var cd: float = t.cooldown_for_stance(s)
	var rate: String = ("%.2f/s" % (1.0 / cd)) if cd > 0.0 else "—"
	_add_row_to(col, "RATE", rate, Constants.STAT_COLORS["spd"], COL_ROW_ROLE)
	var stun: float = t.stun_chance_for_stance(s)
	var crit: float = t.crit_chance_for_stance(s)
	if stun > 0.0:
		_add_row_to(col, "Stun", "%d%%" % roundi(stun * 100.0), STUN_COLOR, COL_ROW_ROLE)
		_add_row_to(col, "Hold", "%.2fs" % profile.stun_seconds, STUN_COLOR, COL_ROW_ROLE)
		_add_row_to(col, "Recover", "%.2fs" % Constants.TD_MELEE_STUN_RECOVERY_SECONDS, MUTED_COLOR, COL_ROW_ROLE)
	elif crit > 0.0:
		_add_row_to(col, "Crit", "%d%% +50%%" % roundi(crit * 100.0), CRIT_COLOR, COL_ROW_ROLE)
		if profile.execution:
			_add_row_to(col, "Finish", "+%d%%" % roundi((Constants.TD_EXECUTION_DAMAGE_MULT - 1.0) * 100.0), CRIT_COLOR, COL_ROW_ROLE)
			_add_row_to(col, "At HP", "≤%d%%" % roundi(Constants.TD_EXECUTION_HP_FRACTION * 100.0), MUTED_COLOR, COL_ROW_ROLE)
			_add_row_to(col, "Shield", "Empty", MUTED_COLOR, COL_ROW_ROLE)
	else:
		_add_row_to(col, "Special", "—", MUTED_COLOR, COL_ROW_ROLE)
	return heading

## Moves the active-stance highlight: the live stance's heading shows a ● and its accent colour at
## full brightness, the other dims. Cheap enough to call every frame (update_tower_dynamic).
func _update_tower_active(t: TDTower) -> void:
	var atk_on: bool = t.stance == Constants.Stance.ATTACK
	if _atk_heading != null:
		_atk_heading.text = "ATTACK ●" if atk_on else "ATTACK"
		_atk_heading.add_theme_color_override("font_color",
			ATK_BORDER if atk_on else UITextStandard.ensure_legible(ATK_BORDER.darkened(0.35)))
	if _def_heading != null:
		_def_heading.text = "DEFENSE ●" if not atk_on else "DEFENSE"
		_def_heading.add_theme_color_override("font_color",
			DEF_BORDER if not atk_on else UITextStandard.ensure_legible(DEF_BORDER.darkened(0.35)))

## A translucent-fill, coloured-border box for a stance column.
func _column_stylebox(border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(border.r, border.g, border.b, 0.10)
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 7.0
	sb.content_margin_right = 7.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	return sb

# ---------------------------------------------------------------------------
# Creep
# ---------------------------------------------------------------------------

func display_special(card: CardDefinition, info: Dictionary, preview: Dictionary) -> void:
	shown_ref = null
	_atk_heading = null
	_def_heading = null
	_xp_widget = null
	_set_header(card.card_name, card.rarity, card.living_type, "Special")
	_clear_rows()
	_add_row("Special", "Unlocked" if bool(info.get("unlocked", false)) else "Unlock: %d Essence" % int(info.get("cost", 0)), Color("#9CE0FF"))
	_add_row("Cooldown", "%.1f / %.0fs" % [float(info.get("cooldown_remaining", 0.0)), float(info.get("cooldown_seconds", 0.0))], Color.WHITE)
	_add_row("Radius", "%.1f cells" % float(info.get("radius_cells", 0)), Color.WHITE)
	_add_row("Targets", "%d creeps · %d towers%s" % [preview.get("enemies", []).size(),
		preview.get("towers", []).size(), " · base" if bool(preview.get("base", false)) else ""], Color.WHITE)
	var text := Label.new()
	text.text = String(info.get("description", ""))
	if bool(preview.get("needs_destination", false)):
		text.text += "\nSelect a tower, then a buildable destination."
	elif not bool(preview.get("valid", false)):
		text.text += "\n" + String(preview.get("reason", "No eligible target."))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 0
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_role_text(text, SUB_ROLE, {"context": TEXT_CONTEXT, "outlined": true})
	_rows.add_child(text)


func display_creep(e: TDEnemy) -> void:
	shown_ref = e
	_atk_heading = null
	_def_heading = null
	_kills_value = null
	_shield_value = null
	_xp_widget = null  # freed by _clear_rows below (it lived under _rows)
	_shown_level = 0
	var inst: TCGCardInstance = e.inst
	if inst == null or inst.definition == null:
		return
	var def: CardDefinition = inst.definition
	var element: Constants.ElementType = def.get_attack_element()
	_set_header(def.card_name, def.rarity, inst.get_effective_living_type(), "Creep")
	_clear_rows()
	_hp_value = _add_row("HP", _hp_text(inst), Constants.STAT_COLORS["hp"])
	_add_row("Attack", str(def.attack), Constants.STAT_COLORS["dmg"])
	# Creeps fight in DEFENSE stance, so a shielded creep shows its live ward (current / spawn-max, which
	# grows with the wave durability mult); an unshielded creep just shows its base Defense.
	if e.has_shield():
		_shield_value = _add_row("Shield", _shield_text(e), Constants.STAT_COLORS["shd"])
	else:
		_add_row("Defense", str(def.defense), Constants.STAT_COLORS["shd"])
	_add_row("Speed", str(def.speed), Constants.STAT_COLORS["spd"])
	_add_row("Element", TDFormat.element_name(element), TDFormat.element_color(element))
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
	if _shield_value != null:
		_shield_value.text = _shield_text(e)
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
	_subtitle.text = "%s · Special" % RarityBadge.get_rarity_display_name(rarity) if role == "Special" else "%s · %s · %s" % [RarityBadge.get_rarity_display_name(rarity), TDFormat.living_name(living), role]

func _clear_rows() -> void:
	_lifetime_value = null
	# Detach immediately (then free deferred) so a rebuild frame doesn't briefly stack the old rows
	# under the new ones and double the panel's size.
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()

## Adds a "Label  value" row to the main rows column and returns the value Label for live updates.
func _add_row(key: String, value: String, value_color: Color) -> Label:
	return _add_row_to(_rows, key, value, value_color, ROW_ROLE)

## Adds a "Label  value" row to an arbitrary container (the main column or a stance column) and
## returns the value Label so callers can live-update it.
func _add_row_to(parent: Container, key: String, value: String, value_color: Color, role: UITextStandard.Role = ROW_ROLE) -> Label:
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var key_label: Label = Label.new()
	key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_label.text = key
	_role_text(key_label, role, {"context": TEXT_CONTEXT, "color": Color(0.70, 0.73, 0.80), "outlined": true})
	key_label.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(key_label)

	var val_label: Label = Label.new()
	val_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	val_label.text = value
	_role_text(val_label, role, {"context": TEXT_CONTEXT, "color": value_color, "outlined": true})
	val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	_role_text(note, SUB_ROLE, {"context": TEXT_CONTEXT, "color": Color(0.65, 0.80, 0.95), "outlined": true})
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(200.0, 0.0)
	_rows.add_child(note)

# ---------------------------------------------------------------------------
# Text / colour helpers
# ---------------------------------------------------------------------------

func _hp_text(inst: TCGCardInstance) -> String:
	return "%d / %d" % [maxi(inst.current_hp, 0), inst.max_hp]

## A shown creep's live shield readout: remaining / spawn-capacity (the DEFENSE-stance shield, scaled
## by the wave durability mult). Only used for creeps that spawned with a shield (e.has_shield()).
func _shield_text(e: TDEnemy) -> String:
	if e.inst == null:
		return "0 / 0"
	return "%d / %d" % [maxi(e.inst.current_shield, 0), e.shield_max()]

## A short readout of a creep's active control / element status, or "—" if none.
func _creep_status_text(e: TDEnemy) -> String:
	var inst: TCGCardInstance = e.inst
	if inst == null:
		return "—"
	var parts: PackedStringArray = []
	if inst.is_frozen:
		parts.append("Frozen")
	if e.triangle_stun_remaining > 0.000001:
		parts.append("Interrupted %.1fs" % e.triangle_stun_remaining)
	elif e.triangle_recovery_remaining > 0.000001:
		parts.append("Recovering %.1fs" % e.triangle_recovery_remaining)
	if inst.is_stunned or e.stun_remaining > 0.000001:
		parts.append("Stunned")
	for el: int in inst.element_stacks:
		var n: int = int(inst.element_stacks[el])
		if n > 0:
			parts.append("%s x%d" % [TDFormat.element_name(el), n])
	if parts.is_empty():
		return "—"
	return ", ".join(parts)

## Hover remains transparent; clicking the inspected entity pins a scrollable readable card.
func constrain_to(available:Vector2, pinned:bool) -> Vector2:
	var width := minf(360,maxf(1,available.x))
	custom_minimum_size.x = width
	mouse_filter = Control.MOUSE_FILTER_STOP if pinned else Control.MOUSE_FILTER_IGNORE
	_content_scroll.mouse_filter = Control.MOUSE_FILTER_STOP if pinned else Control.MOUSE_FILTER_IGNORE
	_content_scroll.focus_mode = Control.FOCUS_ALL if pinned else Control.FOCUS_NONE
	tooltip_text = "Scroll to inspect" if pinned else "Click the tower or creep to pin and scroll details"
	var natural := _content_column.get_combined_minimum_size().y + 32
	return Vector2(width,minf(maxf(96,natural),maxf(1,available.y)))

func _role_text(label: Control, role: UITextStandard.Role, options: Dictionary) -> void:
	var settings := options.duplicate()
	settings["base_size"] = 24 if role == UITextStandard.Role.TITLE else 18
	UITextStandard.attach(label, role, settings)
