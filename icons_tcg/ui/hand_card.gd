## HandCard — a card in the player's hand, portrait-oriented for the drop-up panel.
##
## StyleBox caching: art panel, type row, and stance cell StyleBoxes are shared across
## all instances via static dictionaries. Cards of the same guild/rarity/element share
## the same StyleBox object — safe for static display, never modify after setup.
class_name HandCard
extends PanelContainer

# Shared StyleBox caches — created once per unique key, reused across all HandCard instances.
static var _shared_art_styles: Dictionary = {}        # faction int -> StyleBoxFlat

signal hand_card_clicked(hand_index: int)
signal hand_card_double_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)
signal hand_card_hovered(hand_index: int)
signal hand_card_hover_exited()

var hand_index: int = -1

## When true this tile prints the card's PRINTED stats straight off its CardDefinition instead of
## the instance's live effective ones. Set by the catalogue browsers (card browser, deck builder,
## shop), where a tile is a listing rather than a card in play.
##
## The two differ because a fresh TCGCardInstance spawns in ATTACK stance, so its effective attack
## already carries `attack_ability.damage_modifier` — a Recruit would list DMG 3 in the shop while
## its card face and every printed reference say 2. Stance-modified values belong on the detail
## panel, which shows both stances as an explicit "(AS/DF)" pair; a small tile has room for one
## number, so it prints the one the card is actually printed with.
##
## Left false for cards in hand and on the board, where the live value IS the useful one.
var show_base_stats: bool = false

var _card: TCGCardInstance = null
var _dimmed: bool = false

## Shop lock state — see set_locked. The banner is built on first use and reused after that.
var _locked: bool = false
var _locked_banner: PanelContainer = null

## Grey applied to a locked tile, and the washed-gold its LOCKED banner is drawn in.
const LOCKED_TINT: Color = Color(0.42, 0.42, 0.48, 0.85)
const LOCKED_LABEL_COLOR: Color = Color("#E8D9A0")

# Tile width (px) the hard-coded font / icon / margin sizes below were authored against: the width
# the WIDEST card in the catalogue needs to draw its face unscaled. Measured at 190 px over all 492
# cards (il_gem_and_zozo — two modifier pills plus an attack-type icon in one stance cell); the rest
# is headroom for the panel margins and for font metrics, which do not round linearly with the
# scale. Below this width every authored size shrinks by the same factor. Content is never scaled
# UP, so at this width and above the tile looks exactly as authored.
#
# WHY this exists at all: the deck builder sizes its tiles to fit 4 across a 40%-wide panel, and
# `keep_height` shrinks the logical width on any non-16:9 panel (1440 logical at 4:3, 1350 at 5:4),
# which drops the tile to ~134/125 px. Unscaled content that wide simply refused to fit, and — see
# the plain-Control host in _build_ui — used to drag the tile's own minimum size out with it, so the
# FlowContainer wrapped early and the "4 equal columns" grid came out ragged at 2–3 uneven ones.
# Verified headless over 400 cards: at tile widths 100/125/134/162/185/240 px no card's face
# exceeds its tile, and no tile exceeds the width its host asked for.
const REF_TILE_WIDTH: float = 205.0
const MIN_CONTENT_SCALE: float = 0.45
# Hysteresis on the content scale: ignore changes smaller than this so dragging the window edge
# doesn't re-render every tile's stance cells on every frame.
const CONTENT_SCALE_EPSILON: float = 0.02

## One-letter stat tag stamped on every modifier pill. WHY: the pill's tint used to be the ONLY
## thing saying which stat it modifies, and SHD blue vs SPD purple are perceptually the same colour
## under deuteranopia — a player who cannot separate them cannot read "+2 Shield" from "+2 Speed".
## The letter makes colour redundant reinforcement instead of the sole channel. "P" stands in for
## SPD because "S" is already SHD's. Keyed to Constants.STAT_COLORS.
const STAT_PILL_GLYPHS: Dictionary = {
	"hp": "H",
	"dmg": "D",
	"shd": "S",
	"spd": "P",
}

var _selected: bool = false
var _guild_color: Color = Color.GRAY
var _guild_accent: Color = Color.GRAY

## Current font/icon scale (see REF_TILE_WIDTH), driven by this tile's live width.
var _content_scale: float = 1.0

## Plain Control (NOT a Container) hosting everything drawn on the tile. See _build_ui.
var _content_host: Control = null

var _base_style: StyleBoxFlat = null
var _stats_panel: PanelContainer = null
var _stats_panel_style: StyleBoxFlat = null
var _art_panel: PanelContainer = null
var _art_rect: TextureRect = null
var _guild_fallback: ColorRect = null
var _fallback_name_label: Label = null
var _hp_label: Label = null
var _d_label: Label = null
var _s_label: Label = null
var _t_label: Label = null
var _type_row_panel: PanelContainer = null
var _type_label: Label = null
var _spawn_cost_label: Label = null
var _stance_row: HBoxContainer = null
var _name_panel: PanelContainer = null
var _name_panel_style: StyleBoxFlat = null
var _name_label: Label = null
var _atk_cell: PanelContainer = null
var _atk_mod_container: HBoxContainer = null
var _def_cell: PanelContainer = null
var _def_mod_container: HBoxContainer = null
var _gear_type_label: Label = null
var _locked_label: Label = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	# The tile's own width is the content scale's authority — and it is a HONEST width only because
	# _content_host severs the minimum-size chain (see _build_ui), so `size.x` follows the width the
	# host asked for instead of being clamped back up to the content's own minimum.
	resized.connect(_sync_content_scale)
	ResponsiveUI.make_children_mouse_passthrough(self)
	_update_font_sizes()

## Scales an authored pixel size (font size, outline, icon side, margin) by the current content
## scale, never below 1 px.
func _scaled(px: int) -> int:
	return maxi(1, int(round(float(px) * _content_scale)))

## Recomputes the content scale from the tile's live width and re-applies it when it moved
## meaningfully. Width only: a tile is always laid out at the standard 240:340 card proportions
## (card_browser_controller._recompute_card_size) or the hand's 5:7, so height tracks width and a
## second term would only ever re-derive the same number.
func _sync_content_scale() -> void:
	if size.x <= 0.0:
		return
	var target: float = clampf(size.x / REF_TILE_WIDTH, MIN_CONTENT_SCALE, 1.0)
	if absf(target - _content_scale) < CONTENT_SCALE_EPSILON:
		return
	_content_scale = target
	_apply_content_scale()

## Re-applies every scale-dependent size. The stats bar, the type row and the stance cells write
## their own font sizes and margins as they render, so all three are re-rendered rather than patched.
func _apply_content_scale() -> void:
	_update_font_sizes()
	if _card == null:
		return
	_update_stat_labels(_card)
	_update_type_row(_card)
	_update_bottom_row(_card)

func _update_font_sizes() -> void:
	if _hp_label == null:
		return
	for lbl: Label in [_hp_label, _d_label, _s_label, _t_label]:
		lbl.add_theme_font_size_override("font_size", _scaled(26))
		lbl.add_theme_constant_override("outline_size", _scaled(5))
		lbl.add_theme_color_override("font_outline_color", Color.WHITE)
	# Gaps count toward the content's width just like the glyphs do, so they scale with it.
	if _stance_row != null:
		_stance_row.add_theme_constant_override("separation", _scaled(2))
# modifier pills use per-pill Label font overrides set in _add_modifier_pill
	if _gear_type_label != null:
		_gear_type_label.add_theme_font_size_override("font_size", _scaled(24))
		_gear_type_label.add_theme_constant_override("outline_size", _scaled(4))
		_gear_type_label.add_theme_color_override("font_color", Color("#888888"))
		_gear_type_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	if _type_label != null:
		_type_label.add_theme_font_size_override("font_size", _scaled(26))
		_type_label.add_theme_constant_override("outline_size", _scaled(4))
		_type_label.add_theme_color_override("font_outline_color", Color.BLACK)
	if _spawn_cost_label != null:
		_spawn_cost_label.add_theme_font_size_override("font_size", _scaled(22))
		_spawn_cost_label.add_theme_constant_override("outline_size", _scaled(3))
		_spawn_cost_label.add_theme_color_override("font_color", Color.WHITE)
		_spawn_cost_label.add_theme_color_override("font_outline_color", Color.BLACK)
	if _name_label != null:
		_name_label.add_theme_font_size_override("font_size", _scaled(22))
		_name_label.add_theme_constant_override("outline_size", _scaled(4))
	if _name_panel_style != null:
		_name_panel_style.content_margin_left = _scaled(3)
		_name_panel_style.content_margin_right = _scaled(3)
		_name_panel_style.content_margin_top = _scaled(1)
		_name_panel_style.content_margin_bottom = _scaled(1)
	if _fallback_name_label != null:
		_fallback_name_label.add_theme_font_size_override("font_size", _scaled(11))
		_fallback_name_label.add_theme_constant_override("outline_size", _scaled(3))
	if _locked_label != null:
		_locked_label.add_theme_font_size_override("font_size", _scaled(18))
		_locked_label.add_theme_constant_override("outline_size", _scaled(4))

func _build_ui() -> void:
	custom_minimum_size = Vector2(100, 130)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Backstop for the scale floor: content that still cannot fit at MIN_CONTENT_SCALE is trimmed at
	# the tile edge rather than spilling over its neighbours in the grid.
	clip_contents = true

	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = Color("#2A2A3E")
	_base_style.set_border_width_all(2)
	_base_style.border_color = Color("#444466")
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(2)
	add_theme_stylebox_override("panel", _base_style)

	# ---------------------------------------------------------------------
	# THE TILE-SIZING INVARIANT — read before reparenting anything below.
	#
	# A tile's size must be decided by whoever lays the tile out (the deck builder / card browser
	# grid via custom_minimum_size, the hand panel via the same), never by what card it happens to
	# be showing. Godot containers propagate a child's minimum size upward, and a PanelContainer's
	# own minimum IS its children's — so the widest cards (~190 px of content) used to push this
	# tile out to that width no matter how narrow a tile the grid asked for. The FlowContainer then
	# wrapped early and the deliberate 4-equal-column grid came out as 2–3 uneven ones.
	#
	# A plain Control is NOT a Container: it reports no minimum size for its children and does not
	# resize them (they ride its rect via anchors). Hosting the whole card face under one severs
	# that chain, so this tile's minimum is exactly the custom_minimum_size its host set, and the
	# content is fitted to it by scaling instead (see REF_TILE_WIDTH) with clip_contents as the
	# backstop. Mirrors CardSlot's `_card_body`, which exists for the same reason.
	# ---------------------------------------------------------------------
	_content_host = Control.new()
	_content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content_host)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 1)
	_content_host.add_child(vbox)

	# Stats bar (top) — PanelContainer with guild dark color, 4 bold numbers: HP/D/S/T
	_stats_panel = PanelContainer.new()
	_stats_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stats_panel.size_flags_stretch_ratio = 1.0
	_stats_panel_style = StyleBoxFlat.new()
	_stats_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_stats_panel_style.set_content_margin_all(0)
	_stats_panel.add_theme_stylebox_override("panel", _stats_panel_style)
	vbox.add_child(_stats_panel)

	var stats_row: HBoxContainer = HBoxContainer.new()
	stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_theme_constant_override("separation", 0)
	_stats_panel.add_child(stats_row)

	_hp_label = _make_stat_label()
	_d_label = _make_stat_label()
	_s_label = _make_stat_label()
	_t_label = _make_stat_label()
	stats_row.add_child(_hp_label)
	stats_row.add_child(_d_label)
	stats_row.add_child(_s_label)
	stats_row.add_child(_t_label)

	# Art panel (middle, fills remaining space)
	_art_panel = PanelContainer.new()
	_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_stretch_ratio = 6.0
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = Color(0.2, 0.2, 0.3, 0.5)
	art_style.set_corner_radius_all(2)
	_art_panel.add_theme_stylebox_override("panel", art_style)
	vbox.add_child(_art_panel)

	_guild_fallback = ColorRect.new()
	_guild_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guild_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)
	_art_panel.add_child(_guild_fallback)

	_fallback_name_label = Label.new()
	_fallback_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fallback_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fallback_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fallback_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fallback_name_label.add_theme_font_size_override("font_size", 11)
	_fallback_name_label.add_theme_color_override("font_color", Color.WHITE)
	_fallback_name_label.add_theme_constant_override("outline_size", 3)
	_fallback_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_fallback_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guild_fallback.add_child(_fallback_name_label)

	_art_rect = TextureRect.new()
	_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	_art_panel.add_child(_art_rect)

	# Name cell (below art, above stance row) — guild-colored background, bold white text
	_name_panel = PanelContainer.new()
	_name_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_stretch_ratio = 1.0
	_name_panel_style = StyleBoxFlat.new()
	_name_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_name_panel_style.set_border_width_all(1)
	_name_panel_style.border_color = Color("#444466")
	_name_panel_style.content_margin_left = 3
	_name_panel_style.content_margin_right = 3
	_name_panel_style.content_margin_top = 1
	_name_panel_style.content_margin_bottom = 1
	_name_panel.add_theme_stylebox_override("panel", _name_panel_style)
	vbox.add_child(_name_panel)

	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.add_theme_color_override("font_color", Color.WHITE)
	_name_label.add_theme_constant_override("outline_size", 4)
	_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_name_panel.add_child(_name_label)

	# Stance row (bottom — two element-colored cells with modifier numbers)
	_stance_row = HBoxContainer.new()
	_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stance_row.size_flags_stretch_ratio = 1.0
	_stance_row.add_theme_constant_override("separation", 2)
	vbox.add_child(_stance_row)

	_atk_cell = PanelContainer.new()
	_atk_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(_atk_cell)

	_atk_mod_container = HBoxContainer.new()
	_atk_mod_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_atk_mod_container.add_theme_constant_override("separation", 3)
	_atk_mod_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atk_mod_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_atk_cell.add_child(_atk_mod_container)

	_def_cell = PanelContainer.new()
	_def_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(_def_cell)

	_def_mod_container = HBoxContainer.new()
	_def_mod_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_def_mod_container.add_theme_constant_override("separation", 3)
	_def_mod_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_mod_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_def_cell.add_child(_def_mod_container)

	_gear_type_label = Label.new()
	_gear_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gear_type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gear_type_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gear_type_label.visible = false
	_stance_row.add_child(_gear_type_label)

	# Type row (bottom — rarity-colored panel with card type and spawn cost)
	_type_row_panel = PanelContainer.new()
	_type_row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_row_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_type_row_panel.size_flags_stretch_ratio = 1.0
	vbox.add_child(_type_row_panel)

	var type_row_content: HBoxContainer = HBoxContainer.new()
	type_row_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_row_panel.add_child(type_row_content)

	_type_label = Label.new()
	_type_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	type_row_content.add_child(_type_label)

	_spawn_cost_label = Label.new()
	_spawn_cost_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_spawn_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	type_row_content.add_child(_spawn_cost_label)


func _set_stat_label(label: Label, value: int, default_value: int, stat_color: Color) -> void:
	if value == default_value:
		label.text = "●"
		label.add_theme_font_size_override("font_size", _scaled(13))
		label.add_theme_color_override("font_color", stat_color)
		label.add_theme_constant_override("outline_size", _scaled(3))
		label.add_theme_color_override("font_outline_color", Color.WHITE)
	else:
		label.text = str(value)
		label.add_theme_font_size_override("font_size", _scaled(26))
		label.add_theme_color_override("font_color", stat_color)
		label.add_theme_constant_override("outline_size", _scaled(5))
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	return lbl

func setup(card: TCGCardInstance, index: int) -> void:
	_card = card
	hand_index = index
	if card == null:
		return

	# Re-sync before rendering anything: `resized` may not have fired yet for the tile size the host
	# just set. Cheap and idempotent — it early-outs unless the scale actually moved.
	_sync_content_scale()

	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(card.definition.faction, guild_fill)
	var guild_dark: Color = Constants.GUILD_COLORS.get(card.definition.faction, Color(0.08, 0.08, 0.12))
	_guild_color = guild_accent
	_guild_accent = guild_accent

	# Stats bar: mid-translucent blend — brighter than full guild_dark but not full fill
	var stats_bg: Color = guild_dark.lerp(guild_fill, 0.35)
	stats_bg.a = 0.55
	_stats_panel_style.bg_color = stats_bg
	_stats_panel_style.border_color = guild_accent
	_stats_panel_style.set_border_width_all(1)

	_update_stat_labels(card)

	# Accent-colored border, fill-tinted card background
	_base_style.border_color = guild_accent
	_base_style.bg_color = Color("#2A2A3E").lerp(guild_fill, 0.1)

	# Art panel: minimal tint overlay + guild accent border (cached per faction)
	var faction_key: int = card.definition.faction
	var art_style: StyleBoxFlat
	if not _shared_art_styles.has(faction_key):
		art_style = StyleBoxFlat.new()
		art_style.bg_color = guild_fill * Color(1, 1, 1, 0.05)
		art_style.set_corner_radius_all(2)
		art_style.set_border_width_all(1)
		_shared_art_styles[faction_key] = art_style
	else:
		art_style = _shared_art_styles[faction_key]
	art_style.border_color = guild_accent
	_art_panel.add_theme_stylebox_override("panel", art_style)
	_guild_fallback.color = guild_fill * Color(1, 1, 1, 0.3)

	# Card art — resolves the player's active variant theme (DEFAULT == base art). A cache hit
	# applies synchronously; a miss loads on the ResourceLoader's background thread and swaps
	# in when it lands (the guild-colored fallback shows meanwhile), so a grid full of
	# first-seen cards never stalls the frame on art loads. The id check drops a stale
	# delivery when this pooled card is re-bound to a different card mid-load.
	var art_card_id: StringName = card.definition.id
	_art_rect.visible = false
	_guild_fallback.visible = true
	_fallback_name_label.text = card.definition.card_name
	CardDatabase.get_active_card_texture_async(art_card_id, func(texture: Texture2D) -> void:
		if _card == null or _card.definition.id != art_card_id:
			return
		if texture != null:
			_art_rect.texture = texture
			_art_rect.visible = true
			_guild_fallback.visible = false
	)

	# Name cell: same guild-colored bg as stats bar and type row
	var name_bg: Color = guild_dark.lerp(guild_fill, 0.35)
	name_bg.a = 0.55
	_name_panel_style.bg_color = name_bg
	_name_panel_style.border_color = guild_accent
	_name_label.text = card.definition.card_name

	_update_type_row(card)
	_update_bottom_row(card)

## Stats bar: HP (green), D/attack (red), S/shield (blue), T/speed (purple).
##
## Which numbers depends on why this tile exists (see show_base_stats): a card in play prints its
## LIVE values, a card in a catalogue prints the PRINTED ones off its definition. SPD is mapped
## through StatDisplay either way — Gear and Specials have no speed at all, so the field's
## default of 1 collapses to the empty-stat circle instead of reading as a real value.
func _update_stat_labels(card: TCGCardInstance) -> void:
	var d: CardDefinition = card.definition
	if show_base_stats:
		_set_stat_label(_hp_label, d.hp, 0, Constants.STAT_COLORS.hp)
		_set_stat_label(_d_label, d.attack, 0, Constants.STAT_COLORS.dmg)
		_set_stat_label(_s_label, d.defense, 0, Constants.STAT_COLORS.shd)
		_set_stat_label(_t_label, StatDisplay.speed_display_value(d.card_class, d.speed),
			0, Constants.STAT_COLORS.spd)
	else:
		_set_stat_label(_hp_label, card.current_hp, 0, Constants.STAT_COLORS.hp)
		_set_stat_label(_d_label, card.get_effective_attack(), 0, Constants.STAT_COLORS.dmg)
		_set_stat_label(_s_label, card.current_shield, 0, Constants.STAT_COLORS.shd)
		_set_stat_label(_t_label, StatDisplay.speed_display_value(
			d.card_class, card.get_effective_speed()), 0, Constants.STAT_COLORS.spd)

func _update_type_row(card: TCGCardInstance) -> void:
	var type_str: String = Constants.CardClass.keys()[card.definition.card_class]
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#835220"))
	var guild_dark_col: Color = Constants.GUILD_COLORS.get(card.definition.faction, Color(0.08, 0.08, 0.12))
	var guild_fill_col: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)

	# Rarity footer: same translucent bg as stats bar so both sections share identical styling
	var type_row_bg: Color = guild_dark_col.lerp(guild_fill_col, 0.35)
	type_row_bg.a = 0.55
	var rarity_style := StyleBoxFlat.new()
	rarity_style.bg_color = type_row_bg
	rarity_style.border_color = _guild_accent
	rarity_style.set_border_width_all(1)
	rarity_style.corner_radius_bottom_left = 2
	rarity_style.corner_radius_bottom_right = 2
	rarity_style.content_margin_left = _scaled(4)
	rarity_style.content_margin_right = _scaled(4)
	rarity_style.content_margin_top = _scaled(1)
	rarity_style.content_margin_bottom = _scaled(1)
	_type_row_panel.add_theme_stylebox_override("panel", rarity_style)

	_type_label.text = type_str
	_type_label.add_theme_color_override("font_color", rarity_color)
	_type_label.add_theme_font_size_override("font_size", _scaled(26))

	var cost := card.get_spawn_cost()
	if card.definition.card_class in [Constants.CardClass.ICON, Constants.CardClass.MINION]:
		_spawn_cost_label.text = str(cost)
		_spawn_cost_label.visible = true
	else:
		_spawn_cost_label.visible = false

func _update_bottom_row(card: TCGCardInstance) -> void:
	if card.definition.card_class == Constants.CardClass.GEAR:
		_atk_cell.visible = false
		_def_cell.visible = false
		_gear_type_label.visible = true
		_gear_type_label.text = _get_gear_subtype_name(card.definition)
	elif card.definition.card_class == Constants.CardClass.SPECIAL:
		_atk_cell.visible = false
		_def_cell.visible = false
		_gear_type_label.visible = true
		# Show the Special's subclass (e.g. "SCROLL" in S25; later seasons use other
		# subclasses), falling back to the generic "SPECIAL" when none is authored.
		var subclass: String = card.definition.subclass
		_gear_type_label.text = subclass.to_upper() if subclass != "" else "SPECIAL"
	else:
		_atk_cell.visible = true
		_def_cell.visible = true
		_gear_type_label.visible = false
		_update_stance_cells(card)

func _get_gear_subtype_name(definition: CardDefinition) -> String:
	# Check card_class FIRST — Special cards have their own class
	if definition.card_class == Constants.CardClass.SPECIAL:
		return "SPECIAL"
	if definition.get("gear_subtype") != null:
		var key: String = Constants.GearSubtype.keys()[definition.gear_subtype]
		if key == "CONSUMABLE":
			return "POTION"
		return key
	var subclass: String = definition.subclass.to_upper() if definition.subclass != "" else ""
	if "WEAPON" in subclass or "SWORD" in subclass or "BOW" in subclass:
		return "WEAPON"
	elif "SHIELD" in subclass:
		return "SHIELD"
	elif "ARMOR" in subclass:
		return "ARMOR"
	elif "AMULET" in subclass:
		return "AMULET"
	elif "POTION" in subclass or "CONSUMABLE" in subclass:
		return "POTION"
	elif "SPECIAL" in subclass:
		return "SPECIAL"
	return "GEAR"

func _update_stance_cells(card: TCGCardInstance) -> void:
	var atk_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var atk_ability: CardAbility = null
	if card.definition.attack_ability != null:
		atk_element = card.definition.attack_ability.element
		atk_ability = card.definition.attack_ability

	var def_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var def_ability: CardAbility = null
	if card.definition.defense_ability != null:
		def_element = card.definition.defense_ability.element
		def_ability = card.definition.defense_ability

	var atk_color: Color = Constants.ELEMENT_COLORS.get(atk_element, Color("#947A66"))
	var def_color: Color = Constants.ELEMENT_COLORS.get(def_element, Color("#947A66"))
	_style_cell(_atk_cell, _atk_mod_container, atk_color, atk_ability, true)
	_style_cell(_def_cell, _def_mod_container, def_color, def_ability, false)

func _style_cell(cell: PanelContainer, mod_container: HBoxContainer, element_color: Color, ability: CardAbility, is_attack_cell: bool) -> void:
	# Element bg + guild accent border (fresh per call — border varies per guild)
	var style := StyleBoxFlat.new()
	style.bg_color = element_color
	style.border_color = _guild_color
	style.set_border_width_all(1)
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	style.content_margin_top = _scaled(2)
	style.content_margin_bottom = _scaled(2)
	style.content_margin_left = _scaled(2)
	style.content_margin_right = _scaled(2)
	cell.add_theme_stylebox_override("panel", style)

	# Unparent before freeing: a queued node keeps its place in this HBoxContainer's layout until the
	# end of the frame, so re-rendering a card twice in one frame would leave two expand-fill rows
	# splitting the cell and overflowing it. Mirrors CardSlot._style_cell, where board repaints made
	# that visible as icons and pills flickering out during an attack.
	for child: Node in mod_container.get_children():
		mod_container.remove_child(child)
		child.queue_free()

	# Attack-type icon followed by one bordered pill per modified stat. Each pill
	# is tinted to match its stat type (HP green, DMG red, SHD blue, SPD purple);
	# unmodified stats are omitted entirely.
	var inner := HBoxContainer.new()
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", _scaled(2))
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mod_container.add_child(inner)

	if ability != null:
		_add_attack_type_icon(inner, ability, is_attack_cell)
		if ability.damage_modifier != 0:
			_add_modifier_pill(inner, ability.damage_modifier, "dmg")
		if ability.shield_modifier != 0:
			_add_modifier_pill(inner, ability.shield_modifier, "shd")
		if ability.speed_modifier != 0:
			_add_modifier_pill(inner, ability.speed_modifier, "spd")
		if ability.health_modifier != 0:
			_add_modifier_pill(inner, ability.health_modifier, "hp")

func _add_attack_type_icon(container: HBoxContainer, ability: CardAbility, is_attack_cell: bool) -> void:
	var tex: Texture2D = Constants.get_attack_type_icon(ability.attack_type)
	if tex == null:
		return
	# Bordered background matching the stat-modifier pills: always red in the
	# attack cell, always blue in the defense cell, with a black border.
	var bg := PanelContainer.new()
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Constants.STAT_COLORS.dmg if is_attack_cell else Constants.STAT_COLORS.shd
	bg_style.set_corner_radius_all(3)
	bg_style.set_border_width_all(1)
	bg_style.border_color = Color.BLACK
	bg_style.content_margin_top = _scaled(1)
	bg_style.content_margin_bottom = _scaled(1)
	bg_style.content_margin_left = _scaled(2)
	bg_style.content_margin_right = _scaled(2)
	bg.add_theme_stylebox_override("panel", bg_style)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(bg)

	var icon := TextureRect.new()
	icon.texture = tex
	icon.custom_minimum_size = Vector2(_scaled(20), _scaled(20))
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(icon)

## Adds one "<glyph><signed value>" pill (e.g. "D+2") tinted to `stat_key`'s colour. The glyph is
## what makes the pill readable without colour vision — see STAT_PILL_GLYPHS.
func _add_modifier_pill(container: HBoxContainer, value: int, stat_key: String) -> void:
	var pill := PanelContainer.new()
	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = Constants.STAT_COLORS.get(stat_key, Color.GRAY)
	pill_style.set_corner_radius_all(3)
	pill_style.set_border_width_all(1)
	pill_style.border_color = Color.BLACK
	pill_style.content_margin_top = _scaled(1)
	pill_style.content_margin_bottom = _scaled(1)
	# 3 px rather than the original 4: the glyph costs the pill a character of width, and trimming
	# the side padding pays most of it back so a four-pill stance cell still fits its cell.
	pill_style.content_margin_left = _scaled(3)
	pill_style.content_margin_right = _scaled(3)
	pill.add_theme_stylebox_override("panel", pill_style)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(pill)

	var num_label := Label.new()
	num_label.text = "%s%s%d" % [STAT_PILL_GLYPHS.get(stat_key, "?"), "+" if value > 0 else "", value]
	num_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 20, down from 24: the glyph adds a character, and the pill is secondary information sitting
	# next to a 26 px stat number — shrinking it is what keeps a four-pill stance cell inside the
	# card at the narrow tile widths the scale above bottoms out at.
	num_label.add_theme_font_size_override("font_size", _scaled(20))
	num_label.add_theme_color_override("font_color", Color.WHITE)
	num_label.add_theme_constant_override("outline_size", _scaled(3))
	num_label.add_theme_color_override("font_outline_color", Color.BLACK)
	num_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(num_label)

func set_dimmed(dimmed: bool) -> void:
	_dimmed = dimmed
	_apply_tint()

## Marks this tile as LOCKED — listed in the shop but not yet buyable. Greys the whole card and
## stamps a "LOCKED" banner across it, so a locked card reads as unavailable at a glance while
## still showing what it IS (the player can still click it to price its unlock).
##
## Kept separate from set_dimmed, which is the transient "can't play this right now" state used
## in-match: a card can be both, and the two must not fight over `modulate` — see _apply_tint.
func set_locked(locked: bool) -> void:
	if _locked == locked:
		return
	_locked = locked
	if _locked_banner == null:
		_build_locked_banner()
	_locked_banner.visible = locked
	_apply_tint()

## Resolves the card's overall tint from both greying states at once. Locked wins where they
## overlap: it is the stronger statement, and a locked card is never playable anyway.
func _apply_tint() -> void:
	if _locked:
		modulate = LOCKED_TINT
	elif _dimmed:
		modulate = Color(0.5, 0.5, 0.5, 0.7)
	else:
		modulate = Color.WHITE

## Builds the LOCKED banner lazily — most tiles never need one. A centred label over a translucent
## black band across the card's middle, mouse-transparent so it never eats the tile's own clicks.
func _build_locked_banner() -> void:
	_locked_banner = PanelContainer.new()
	_locked_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_locked_banner.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_locked_banner.anchor_right = 1.0
	_locked_banner.anchor_top = 0.42
	_locked_banner.anchor_bottom = 0.58
	_locked_banner.offset_left = 0.0
	_locked_banner.offset_right = 0.0
	_locked_banner.offset_top = 0.0
	_locked_banner.offset_bottom = 0.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.72)
	style.border_color = LOCKED_LABEL_COLOR
	style.set_border_width_all(1)
	_locked_banner.add_theme_stylebox_override("panel", style)

	var label: Label = Label.new()
	label.text = "LOCKED"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", _scaled(18))
	label.add_theme_color_override("font_color", LOCKED_LABEL_COLOR)
	label.add_theme_constant_override("outline_size", _scaled(4))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_locked_banner.add_child(label)
	_locked_label = label
	# Parented to the anchor-driven host, not to this PanelContainer: a container would fit the
	# banner to the whole card rect and its anchors (the 42%–58% middle band) would be ignored.
	_content_host.add_child(_locked_banner)

func set_selected(selected: bool) -> void:
	_selected = selected
	if selected:
		_base_style.border_color = Color.GOLD
		_base_style.set_border_width_all(3)
	else:
		_base_style.border_color = _guild_color
		_base_style.set_border_width_all(2)

func _on_mouse_entered() -> void:
	hand_card_hovered.emit(hand_index)

func _on_mouse_exited() -> void:
	hand_card_hover_exited.emit()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			# Godot delivers the second press of a double click as a separate event with
			# double_click set; route it to its own signal so listeners (e.g. the deck
			# builder's add/remove) can act on double clicks without the single-click path.
			if mb.double_click:
				hand_card_double_clicked.emit(hand_index)
			else:
				hand_card_clicked.emit(hand_index)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			hand_card_right_clicked.emit(hand_index)
			accept_event()
