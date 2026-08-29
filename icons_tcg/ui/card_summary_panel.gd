## CardSummaryPanel — a reusable full-screen overlay that conveys a creature's combat profile "at a
## glance" using the shared chart family (WindroseChart / BarChart / DonutChart / LineChart) plus
## element pips and identity badges, and doubles as a 1-vs-1 card-comparison view. Driven entirely by
## CardSummaryProfile so its scoring matches anywhere a profile is built.
##
## Host wiring (the Card Editor):
##   var panel := CardSummaryPanel.new()
##   layer.add_child(panel)                     # a CanvasLayer, so it sits above top_level highlights
##   panel.compare_requested.connect(...)       # open a card picker, then call show_profiles(a, b)
##   panel.closed.connect(...)                  # hide / restore
##   panel.show_profiles(CardSummaryProfile.from_definition(def))
class_name CardSummaryPanel
extends Control

signal compare_requested
signal closed

## Series colours. A single card charts ATTACK-stance vs DEFENSE-stance (red/blue, echoing the card's
## ATK/DEF cells); a comparison charts card A vs card B (gold/cyan, distinct from any faction tint).
const ATTACK_COLOR: Color = Color("#D85656")
const DEFENSE_COLOR: Color = Color("#4488FF")
const CARD_A_COLOR: Color = Color("#FFC23B")
const CARD_B_COLOR: Color = Color("#4FC3F7")
const TITLE_GOLD: Color = Color("#FFC23B")

const STAT_AXES: Array[String] = ["DMG", "SHD", "SPD", "HP"]

## Survival-windrose series colours (melee vs ranged incoming hits).
const MELEE_COLOR: Color = Color("#E8763A")
const RANGED_COLOR: Color = Color("#4FC3F7")

## Combat-role chips: keyword-tech bucket key -> display label + chip colour (the deck pillar
## hues from TCGDeckMetrics, so a card's role chip matches the deck pillar it feeds).
const BUCKET_DISPLAY: Dictionary = {
	"offensive": {"label": "Burst", "color": Color("#E8763A")},
	"defensive": {"label": "Guard", "color": Color("#4FC3F7")},
	"auras": {"label": "Aura", "color": Color("#E87BA4")},
	"sustain": {"label": "Sustain", "color": Color("#2FAF8F")},
	"hp_scalers": {"label": "HP Scaler", "color": Color("#22CC22")},
}

## When true the panel renders INLINE inside a host container (the Card Editor's dynamic settings
## panel) instead of as a full-screen popup: it drops the dim backdrop, the centring, the Close button,
## and the Escape-to-close handling, and fills its parent. The host owns its visibility (which edit mode
## is shown) and frames it. Set before add_child() so _ready() sees it.
var embedded: bool = false

var _panel: PanelContainer = null
var _content: VBoxContainer = null
var _compare_btn: Button = null
var _profile_a: CardSummaryProfile = null
var _profile_b: CardSummaryProfile = null

func _ready() -> void:
	if embedded:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
	_build_chrome()
	visible = false

## Builds the framed panel once. The content VBox is refilled per show. Popup mode adds a dim,
## click-away backdrop with the panel centred over it; embedded mode skips both and lets the panel fill
## the host slot (the dynamic settings area frames it).
func _build_chrome() -> void:
	if embedded:
		_panel = PanelContainer.new()
		_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		# No popup chrome inline — let the editor's own background show through, matching the other
		# dynamic-panel edit modes (plain scrolls with no framed panel).
		_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		add_child(_panel)
	else:
		var dim := ColorRect.new()
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.color = Color(0.0, 0.0, 0.0, 0.62)
		dim.mouse_filter = Control.MOUSE_FILTER_STOP
		dim.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
					and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_close())
		add_child(dim)

		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)

		_panel = PanelContainer.new()
		MenuStyle.apply_popup_panel(_panel)
		_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		center.add_child(_panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(scroll)

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 14)
	scroll.add_child(_content)

## Show one card (b == null) or a comparison of two, rebuilding the content. The popup mode sizes the
## framed panel to a fraction of the viewport and shows itself; the embedded mode fills the host slot and
## leaves visibility to the host (which edit mode is selected).
func show_profiles(a: CardSummaryProfile, b: CardSummaryProfile = null) -> void:
	_profile_a = a
	_profile_b = b
	if not embedded:
		var vp: Vector2 = get_viewport_rect().size
		_panel.custom_minimum_size = Vector2(vp.x * 0.82, vp.y * 0.84)
	_rebuild()
	if not embedded:
		visible = true

func _rebuild() -> void:
	for child: Node in _content.get_children():
		child.queue_free()
	_content.add_child(_build_header())
	if _profile_b == null:
		_build_single(_profile_a)
	else:
		_build_comparison(_profile_a, _profile_b)

# ---------------------------------------------------------------------------
# Header (title + Compare + Close)
# ---------------------------------------------------------------------------

func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "Card Summary" if _profile_b == null else "Compare Cards"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", TITLE_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)

	_compare_btn = Button.new()
	_compare_btn.text = "Compare…" if _profile_b == null else "Change B…"
	MenuStyle.style_menu_button(_compare_btn, 15, 0, 36)
	_compare_btn.pressed.connect(func() -> void: compare_requested.emit())
	row.add_child(_compare_btn)

	if _profile_b != null:
		var clear_btn := Button.new()
		clear_btn.text = "Clear B"
		MenuStyle.style_menu_button(clear_btn, 15, 0, 36)
		clear_btn.pressed.connect(func() -> void: show_profiles(_profile_a, null))
		row.add_child(clear_btn)

	# Popup mode carries a Close button; embedded mode has no overlay to close (the host switches away
	# from the summary edit mode by clicking another card region).
	if not embedded:
		var close_btn := Button.new()
		close_btn.text = "Close"
		MenuStyle.style_menu_button(close_btn, 15, 0, 36)
		MenuStyle.style_exit_button(close_btn)
		close_btn.pressed.connect(_close)
		row.add_child(close_btn)
	return row

# ---------------------------------------------------------------------------
# Single-card view
# ---------------------------------------------------------------------------

func _build_single(p: CardSummaryProfile) -> void:
	if p == null:
		return
	_content.add_child(_build_identity_row(p, Color.WHITE))
	if not p.is_creature():
		var note := Label.new()
		note.text = "Stat profile is shown for creatures (Icons & Minions). This card is a %s." \
			% Constants.CardClass.keys()[p.card_class].capitalize()
		note.add_theme_color_override("font_color", Color(0.8, 0.8, 0.6))
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_content.add_child(note)
		return

	# Headline potentials.
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 12)
	tiles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tiles.add_child(_make_stat_tile("Damage Potential", _fmt(p.damage_potential),
		"ATK %d–%d × SPD %d–%d" % [p.atk_range.x, p.atk_range.y, p.spd_range.x, p.spd_range.y], ATTACK_COLOR))
	tiles.add_child(_make_stat_tile("Defense Rating", _fmt(p.defense_rating),
		p.defense_breakdown, DEFENSE_COLOR))
	tiles.add_child(_make_stat_tile("Survivability (HP)", str(p.hp_value),
		"SHD %d–%d" % [p.shd_range.x, p.shd_range.y], Constants.STAT_COLORS.hp))
	_content.add_child(tiles)

	# Balance-audit metrics: the card's slice of the numbers the deck pillar strip / Deck Stats
	# tab aggregate (same TCGDeckMetrics formulas, so card and deck views always agree).
	var tiles2 := HBoxContainer.new()
	tiles2.add_theme_constant_override("separation", 12)
	tiles2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tiles2.add_child(_make_stat_tile("Spawn Cost", str(p.spawn_cost),
		"of the %d spawn points per turn" % Constants.SPAWN_POINTS_PER_TURN, Color("#FFC23B")))
	tiles2.add_child(_make_stat_tile("Resist Retention", "%d%%" % int(round(p.two_resist_retention * 100.0)),
		"damage kept vs two 50% resists", Color("#4FC3F7")))
	var pressure_sub: String = "no element stacks on hit"
	if p.stack_pressure > 0.0 and p.stack_element >= 0:
		pressure_sub = "%s stacks per landed hit" % Constants.ElementType.keys()[p.stack_element].capitalize()
	tiles2.add_child(_make_stat_tile("Element Pressure",
		("%.2f" % p.stack_pressure) if p.stack_pressure > 0.0 else "—", pressure_sub, Color("#AA44FF")))
	_content.add_child(tiles2)

	# Combat-role chips: which keyword-tech buckets (deck pillars) this card feeds.
	_content.add_child(_build_roles_row(p))

	# Charts row: stance windrose + potentials bar.
	var charts := HBoxContainer.new()
	charts.add_theme_constant_override("separation", 18)
	charts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	charts.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var rose_series: Array = [
		{"label": "Attack stance", "color": ATTACK_COLOR, "values": p.stance_values(p.attack_stance)},
		{"label": "Defense stance", "color": DEFENSE_COLOR, "values": p.stance_values(p.defense_stance)},
	]
	charts.add_child(_chart_section("Stat Profile (by stance)",
		_make_windrose(STAT_AXES, rose_series, _axis_max(rose_series)),
		_legend(rose_series)))

	var bars: Array = [
		{"label": "Damage", "value": p.damage_potential, "color": ATTACK_COLOR},
		{"label": "Defense", "value": p.defense_rating, "color": DEFENSE_COLOR},
	]
	var bar := BarChart.new()
	bar.set_data(bars, {})
	charts.add_child(_chart_section("Damage vs Defense Potential", _sized(bar), null))
	_content.add_child(charts)

	# Secondary charts: stat-budget donut + damage-ramp line.
	var charts2 := HBoxContainer.new()
	charts2.add_theme_constant_override("separation", 18)
	charts2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	charts2.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var budget: Array = _stat_budget_segments(p)
	var donut := DonutChart.new()
	donut.set_data(budget, {"center_text": "Build", "center_color": Color.WHITE})
	charts2.add_child(_chart_section("Stat Budget (attack stance)", _sized(donut), _legend(budget)))

	var ramp := LineChart.new()
	ramp.set_series([{
		"label": "Cumulative damage",
		"color": ATTACK_COLOR,
		"points": _damage_ramp(p),
	}], {"x_labels": _ramp_labels(p), "show_points": true})
	charts2.add_child(_chart_section("Damage Ramp (per attack)", _sized(ramp), null))
	_content.add_child(charts2)

	# Survivability windrose: how much of an incoming hit lands, per element, melee vs ranged.
	var survival_series: Array = [
		{"label": "vs Melee", "color": MELEE_COLOR, "values": _survival_values(p.survival_vs_melee)},
		{"label": "vs Ranged", "color": RANGED_COLOR, "values": _survival_values(p.survival_vs_ranged)},
	]
	_content.add_child(_chart_section(
		"Incoming Damage Survival by Element (% of hit that lands — smaller shape = tougher)",
		_make_windrose(_element_axes(), survival_series, _survival_axis_max(survival_series)),
		_legend(survival_series)))

## The combat-role chip row: one coloured chip per keyword-tech bucket the card contributes to
## (hover a chip for the exact keywords), or a quiet note when the card carries no tech.
func _build_roles_row(p: CardSummaryProfile) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var caption := Label.new()
	caption.text = "Combat roles:"
	caption.add_theme_font_size_override("font_size", UITouch.font_px(14))
	caption.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	row.add_child(caption)

	if p.keyword_buckets.is_empty():
		var none := Label.new()
		none.text = "statline only — no keyword tech"
		none.add_theme_font_size_override("font_size", UITouch.font_px(13))
		none.add_theme_color_override("font_color", Color(0.6, 0.6, 0.68))
		row.add_child(none)
		return row

	for bucket: String in BUCKET_DISPLAY:
		if not p.keyword_buckets.has(bucket):
			continue
		var info: Dictionary = BUCKET_DISPLAY[bucket]
		var keywords: Array = p.keyword_buckets[bucket]
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		chip.tooltip_text = "%s tech: %s" % [String(info["label"]), ", ".join(keywords)]
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.08, 0.12, 0.9)
		style.border_color = info["color"]
		style.set_border_width_all(1)
		style.set_corner_radius_all(10)
		style.content_margin_left = 10.0
		style.content_margin_right = 10.0
		style.content_margin_top = 3.0
		style.content_margin_bottom = 3.0
		chip.add_theme_stylebox_override("panel", style)
		var inner := HBoxContainer.new()
		inner.add_theme_constant_override("separation", 6)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot := ColorRect.new()
		dot.color = info["color"]
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(dot)
		var label := Label.new()
		label.text = "%s ×%d" % [String(info["label"]), keywords.size()]
		label.add_theme_font_size_override("font_size", UITouch.font_px(13))
		label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(label)
		chip.add_child(inner)
		row.add_child(chip)
	return row

## Element axis labels for the survival windrose, in element-enum order.
func _element_axes() -> Array[String]:
	var out: Array[String] = []
	for elem: int in TCGDeckMetrics.ALL_ELEMENTS:
		out.append(Constants.ElementType.keys()[elem].capitalize())
	return out

## Survival fractions as percentages, negatives (healed instead of hurt) floored to 0.
func _survival_values(fractions: Array[float]) -> Array:
	var out: Array = []
	for f: float in fractions:
		out.append(maxf(f, 0.0) * 100.0)
	return out

## Every survival spoke shares the 100% ceiling so shapes compare honestly; a spoke only grows
## past it when a hit is amplified there (HEAL into an Undead body reaches 150%).
func _survival_axis_max(series: Array) -> Array:
	var out: Array = []
	for ai: int in range(TCGDeckMetrics.ALL_ELEMENTS.size()):
		var m: float = 100.0
		for s: Dictionary in series:
			var vals: Array = s.get("values", [])
			if ai < vals.size():
				m = maxf(m, float(vals[ai]))
		out.append(m)
	return out

## Donut segments for a stance's stat budget (each stat's share of the total), in stat colours.
func _stat_budget_segments(p: CardSummaryProfile) -> Array:
	var s: Dictionary = p.attack_stance
	return [
		{"label": "DMG", "value": float(s.get("atk", 0)), "color": Constants.STAT_COLORS.dmg},
		{"label": "SHD", "value": float(s.get("shd", 0)), "color": Constants.STAT_COLORS.shd},
		{"label": "SPD", "value": float(s.get("spd", 0)), "color": Constants.STAT_COLORS.spd},
		{"label": "HP", "value": float(s.get("hp", 0)), "color": Constants.STAT_COLORS.hp},
	]

## Cumulative attack-stance damage after each of the creature's successive attacks (speed = attacks).
func _damage_ramp(p: CardSummaryProfile) -> Array:
	var per_hit: int = int(p.attack_stance.get("atk", 0))
	var hits: int = int(p.attack_stance.get("spd", 1))
	var out: Array = []
	for i: int in range(1, hits + 1):
		out.append(float(per_hit * i))
	return out

func _ramp_labels(p: CardSummaryProfile) -> Array:
	var hits: int = int(p.attack_stance.get("spd", 1))
	var out: Array = []
	for i: int in range(1, hits + 1):
		out.append("#%d" % i)
	return out

# ---------------------------------------------------------------------------
# Comparison view
# ---------------------------------------------------------------------------

func _build_comparison(a: CardSummaryProfile, b: CardSummaryProfile) -> void:
	var ident := HBoxContainer.new()
	ident.add_theme_constant_override("separation", 12)
	ident.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ident.add_child(_compare_column(a, CARD_A_COLOR))
	ident.add_child(_compare_column(b, CARD_B_COLOR))
	_content.add_child(ident)

	# Grouped bar comparison of the headline metrics.
	var cats: Array = ["Damage", "Defense", "HP"]
	var series: Array = [
		{"label": a.card_name, "color": CARD_A_COLOR,
			"values": [a.damage_potential, a.defense_rating, float(a.hp_value)]},
		{"label": b.card_name, "color": CARD_B_COLOR,
			"values": [b.damage_potential, b.defense_rating, float(b.hp_value)]},
	]
	var bar := BarChart.new()
	bar.set_grouped(cats, series, {})
	_content.add_child(_chart_section("Headline Metrics", _sized(bar), _legend(series)))

	# Overlaid windrose (attack stance) — the two creatures' shapes on shared axes.
	var rose_series: Array = [
		{"label": a.card_name, "color": CARD_A_COLOR, "values": a.stance_values(a.attack_stance)},
		{"label": b.card_name, "color": CARD_B_COLOR, "values": b.stance_values(b.attack_stance)},
	]
	_content.add_child(_chart_section("Stat Profile (attack stance)",
		_make_windrose(STAT_AXES, rose_series, _axis_max(rose_series)), _legend(rose_series)))

	# Survivability overlay: whose shape shrinks where (smaller = tougher against that element).
	var survival_series: Array = [
		{"label": a.card_name, "color": CARD_A_COLOR, "values": _survival_values(a.survival_vs_melee)},
		{"label": b.card_name, "color": CARD_B_COLOR, "values": _survival_values(b.survival_vs_melee)},
	]
	_content.add_child(_chart_section(
		"Incoming Damage Survival by Element (melee, % of hit that lands)",
		_make_windrose(_element_axes(), survival_series, _survival_axis_max(survival_series)),
		_legend(survival_series)))

## One card's column in the comparison header: name (in its series colour) + badges + key numbers.
func _compare_column(p: CardSummaryProfile, accent: Color) -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	var name_lbl := Label.new()
	name_lbl.text = p.card_name
	name_lbl.add_theme_font_size_override("font_size", UITouch.font_px(20))
	name_lbl.add_theme_color_override("font_color", accent)
	col.add_child(name_lbl)
	col.add_child(_build_identity_row(p, accent))
	var nums := Label.new()
	nums.text = "DMG potential %s   ·   DEF rating %s   ·   HP %d   ·   Cost %d" \
		% [_fmt(p.damage_potential), _fmt(p.defense_rating), p.hp_value, p.spawn_cost]
	nums.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	nums.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(nums)
	return col

# ---------------------------------------------------------------------------
# Identity row (living badge + faction + rarity + type + element pips + ranges)
# ---------------------------------------------------------------------------

func _build_identity_row(p: CardSummaryProfile, _accent: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	row.add_child(_make_living_badge(p.living_type))

	var faction_lbl := Label.new()
	faction_lbl.text = Constants.GUILD_DISPLAY_NAMES.get(p.faction, "")
	faction_lbl.add_theme_color_override("font_color",
		ColorUtil.readable_on_dark(Constants.GUILD_FILL_COLORS.get(p.faction, Color.GRAY), 0.4, 0.4))
	row.add_child(faction_lbl)

	var rarity_lbl := Label.new()
	rarity_lbl.text = Constants.Rarity.keys()[p.rarity].capitalize()
	rarity_lbl.add_theme_color_override("font_color",
		ColorUtil.readable_on_dark(Constants.RARITY_COLORS.get(p.rarity, Color.GRAY), 0.4, 0.4))
	row.add_child(rarity_lbl)

	var type_lbl := Label.new()
	type_lbl.text = Constants.CardClass.keys()[p.card_class].capitalize()
	type_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.88))
	row.add_child(type_lbl)

	# Element pips ("double yellow = pure storm").
	for elem: Dictionary in p.stance_elements:
		row.add_child(_make_element_chip(elem))

	# Attack / defense ranges (the numeric spread across stances).
	var ranges := Label.new()
	ranges.text = "   ATK %d–%d  DEF %d–%d" % [p.atk_range.x, p.atk_range.y, p.shd_range.x, p.shd_range.y]
	ranges.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	row.add_child(ranges)
	return row

# ---------------------------------------------------------------------------
# Small reusable widgets
# ---------------------------------------------------------------------------

## A bordered metric tile: big value over a caption, with a sub-line beneath, tinted `accent`.
func _make_stat_tile(caption: String, value: String, sub: String, accent: Color) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12, 0.9)
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var cap := Label.new()
	cap.text = caption
	cap.add_theme_font_size_override("font_size", UITouch.font_px(14))
	cap.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(cap)

	var val := Label.new()
	val.text = value
	val.add_theme_font_size_override("font_size", 34)
	val.add_theme_color_override("font_color", accent)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(val)

	var sub_lbl := Label.new()
	sub_lbl.text = sub
	sub_lbl.add_theme_font_size_override("font_size", UITouch.font_px(12))
	sub_lbl.add_theme_color_override("font_color", Color(0.65, 0.65, 0.72))
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(sub_lbl)
	return panel

## A colour dot (element colour, contrast-bordered) + its label, e.g. "ATK Fire".
func _make_element_chip(elem: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(16, 16)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col: Color = elem.get("color", Color.WHITE)
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = col
	dot_style.set_corner_radius_all(8)
	dot_style.set_border_width_all(1)
	dot_style.border_color = Color(0.9, 0.9, 0.9, 0.9) if ColorUtil.luminance(col) < 0.5 else Color(0.1, 0.1, 0.1, 0.9)
	dot.add_theme_stylebox_override("panel", dot_style)
	row.add_child(dot)
	var lbl := Label.new()
	lbl.text = String(elem.get("label", ""))
	lbl.add_theme_font_size_override("font_size", UITouch.font_px(13))
	lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	row.add_child(lbl)
	return row

## The living-type glyph (heart/skull/cog) on the card's light-grey badge backing.
func _make_living_badge(living_type: int) -> Control:
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(28, 28)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.82, 0.82, 0.82, 0.95)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(3)
	badge.add_theme_stylebox_override("panel", style)
	var icon := TextureRect.new()
	icon.texture = Constants.get_living_type_icon(living_type)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(22, 22)
	badge.add_child(icon)
	return badge

## A captioned chart block: title, the chart body (height-floored), and an optional legend below.
func _chart_section(title: String, body: Control, legend: Control) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	var cap := Label.new()
	cap.text = title
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", UITouch.font_px(16))
	cap.add_theme_color_override("font_color", Color(0.82, 0.82, 0.9))
	box.add_child(cap)
	box.add_child(body)
	if legend != null:
		box.add_child(legend)
	return box

## Floors a chart's height so it always renders at a usable size inside the scroll content.
func _sized(chart: Control) -> Control:
	chart.custom_minimum_size = Vector2(0, 220)
	chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return chart

func _make_windrose(axes: Array[String], series: Array, axis_max: Array) -> Control:
	var rose := WindroseChart.new()
	rose.set_axes_series(axes, series, {"axis_max": axis_max})
	return _sized(rose)

## Per-axis ceilings from the max value seen on each axis across all series (floored so a tiny stat
## still reads). Keeps differently-scaled stats (HP vs SPD) each filling their spoke fairly.
func _axis_max(series: Array) -> Array:
	var out: Array = []
	for ai: int in range(STAT_AXES.size()):
		var m: float = 1.0
		for s: Dictionary in series:
			var vals: Array = s.get("values", [])
			if ai < vals.size():
				m = maxf(m, float(vals[ai]))
		out.append(m)
	return out

## A horizontal legend from a series/segments array ({label, color}).
func _legend(items: Array) -> Control:
	var legend := ChartLegend.new()
	legend.set_items(items, {"vertical": false, "font_size": 14})
	return legend

# ---------------------------------------------------------------------------
# Helpers + close
# ---------------------------------------------------------------------------

func _fmt(v: float) -> String:
	return str(int(round(v))) if is_equal_approx(v, round(v)) else "%.1f" % v

func _unhandled_key_input(event: InputEvent) -> void:
	# Embedded mode has no overlay to dismiss, so it never claims Escape (the card editor handles it).
	if embedded or not visible:
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		_close()
		get_viewport().set_input_as_handled()

func _close() -> void:
	visible = false
	closed.emit()
